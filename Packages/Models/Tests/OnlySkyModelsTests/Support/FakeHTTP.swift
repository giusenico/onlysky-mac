// Test doubles for the Models package. No test ever talks to the real Anthropic API.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

/// Obviously fake credential used by every test. It must never appear in errors or descriptions.
let testKey = "test-key"

/// One scripted HTTP exchange.
struct FakeResponse: Sendable {
    var status: Int = 200
    var headers: [String: String] = ["content-type": "text/event-stream"]
    /// Body chunks, delivered in order.
    var chunks: [Data] = []
    /// Thrown by the body stream after the chunks (a connection that drops mid-stream).
    var endError: (any Error & Sendable)?
    /// Thrown by `send` itself (no response at all).
    var sendError: (any Error & Sendable)?
    /// The body stays open after the chunks (a response still streaming) until the request is cancelled.
    var holdsOpen = false

    static func sse(_ text: String, splitInto parts: Int = 1) -> FakeResponse {
        FakeResponse(chunks: Data(text.utf8).split(into: parts))
    }

    static func sse(chunks: [String]) -> FakeResponse {
        FakeResponse(chunks: chunks.map { Data($0.utf8) })
    }

    /// A response still streaming: `text` has arrived, the rest is up to the test (`FakeHTTP.write`, `finish`).
    static func open(_ text: String) -> FakeResponse {
        var response = sse(text)
        response.holdsOpen = true
        return response
    }

    static func error(status: Int, headers: [String: String] = [:], body: String = "") -> FakeResponse {
        FakeResponse(status: status, headers: headers, chunks: body.isEmpty ? [] : [Data(body.utf8)])
    }
}

/// Fake `HTTPStreaming`: records every request and replays scripted responses in order.
/// When the script runs out, the last response is repeated.
final class FakeHTTP: HTTPStreaming, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [FakeResponse]
    private var recorded: [URLRequest] = []
    /// Continuations of bodies held open, kept alive until the test ends, in the order they were sent.
    private var openBodies: [AsyncThrowingStream<Data, Error>.Continuation] = []
    private var cancelledCount = 0
    /// Written to a body before it was sent: it goes out with it. nil is the end of the body.
    private var early: [Int: [Data?]] = [:]

    init(_ responses: [FakeResponse]) {
        script = responses
    }

    convenience init(_ response: FakeResponse) {
        self.init([response])
    }

    var requests: [URLRequest] {
        lock.withLock { recorded }
    }

    /// How many bodies held open were cancelled by their reader.
    var cancelledBodies: Int { lock.withLock { cancelledCount } }

    /// How many bodies held open have been sent so far.
    var openCount: Int { lock.withLock { openBodies.count } }

    /// Writes the next piece of the open body number `index` (0-based, among those held open).
    func write(_ text: String, toOpen index: Int = 0) {
        write(data: Data(text.utf8), toOpen: index)
    }

    func write(data: Data, toOpen index: Int = 0) {
        deliver(data, toOpen: index)
    }

    private func deliver(_ piece: Data?, toOpen index: Int) {
        let body: AsyncThrowingStream<Data, Error>.Continuation? = lock.withLock {
            guard openBodies.indices.contains(index) else {
                early[index, default: []].append(piece)
                return nil
            }
            return openBodies[index]
        }
        if let body { Self.put(piece, in: body) }
    }

    private static func put(_ piece: Data?, in body: AsyncThrowingStream<Data, Error>.Continuation) {
        if let piece { body.yield(piece) } else { body.finish() }
    }

    /// Writes the last piece of an open body and ends it.
    func finish(_ text: String = "", open index: Int = 0) {
        write(text, toOpen: index)
        deliver(nil, toOpen: index)
    }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let response: FakeResponse = lock.withLock {
            recorded.append(request)
            if script.count > 1 { return script.removeFirst() }
            return script.first ?? FakeResponse()
        }
        if let error = response.sendError { throw error }
        let http = HTTPURLResponse(
            url: request.url!,
            statusCode: response.status,
            httpVersion: "HTTP/2",
            headerFields: response.headers
        )!
        let body = AsyncThrowingStream<Data, Error> { continuation in
            for chunk in response.chunks { continuation.yield(chunk) }
            if response.holdsOpen {
                continuation.onTermination = { [weak self] reason in
                    guard case .cancelled = reason, let self else { return }
                    self.lock.withLock { self.cancelledCount += 1 }
                }
                let written = lock.withLock {
                    openBodies.append(continuation)
                    return early.removeValue(forKey: openBodies.count - 1) ?? []
                }
                for piece in written { Self.put(piece, in: continuation) }
            } else if let error = response.endError {
                continuation.finish(throwing: error)
            } else {
                continuation.finish()
            }
        }
        return (http, body)
    }
}

/// Records usage reported by the client.
final class UsageRecorder: UsageReporting, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Usage] = []

    var usages: [Usage] { lock.withLock { items } }

    func record(_ usage: Usage) {
        lock.withLock { items.append(usage) }
    }
}

/// Scripted monotonic clock in nanoseconds.
final class ScriptedClock: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UInt64]

    init(milliseconds: [Double]) {
        values = milliseconds.map { UInt64($0 * 1_000_000) }
    }

    func now() -> UInt64 {
        lock.withLock { values.isEmpty ? 0 : values.removeFirst() }
    }
}

extension Data {
    /// Splits into `parts` byte ranges of near-equal size (arbitrary byte boundaries).
    func split(into parts: Int) -> [Data] {
        guard parts > 1, count > 1 else { return [self] }
        let size = Swift.max(1, count / parts)
        var result: [Data] = []
        var start = startIndex
        for part in 0..<parts {
            let end = part == parts - 1 ? endIndex : Swift.min(endIndex, start + size)
            result.append(self[start..<end])
            start = end
        }
        return result.filter { !$0.isEmpty }
    }
}

// MARK: - Request inspection

func bodyJSON(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

func bodyString(_ request: URLRequest) -> String {
    request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
}

// MARK: - Stream helpers

func collect<T>(_ stream: AsyncThrowingStream<T, Error>) async throws -> [T] {
    var items: [T] = []
    for try await item in stream { items.append(item) }
    return items
}

/// Collects until the stream ends or throws; returns what arrived and the error, if any.
func collectResult<T>(_ stream: AsyncThrowingStream<T, Error>) async -> ([T], Error?) {
    var items: [T] = []
    do {
        for try await item in stream { items.append(item) }
        return (items, nil)
    } catch {
        return (items, error)
    }
}

// MARK: - Fixtures

func makeClient(_ http: FakeHTTP, usage: UsageReporting? = nil, key: String? = testKey) -> ClaudeClient {
    ClaudeClient(keyProvider: { key }, http: http, usage: usage)
}

func element(
    _ id: Int,
    role: String = "AXButton",
    label: String,
    value: String? = nil,
    enabled: Bool = true,
    focused: Bool = false,
    secure: Bool = false,
    frame: CGRect = rect(0, 0, 10, 10)
) -> UIElement {
    UIElement(
        id: id,
        role: role,
        label: label,
        value: value,
        frame: frame,
        enabled: enabled,
        focused: focused,
        secure: secure
    )
}

/// `CGRect(x:y:width:height:)` is not available with Foundation alone.
func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
}

func snapshot(_ elements: [UIElement], app: String = "Mail", window: String? = "Inbox") -> UISnapshot {
    UISnapshot(
        appName: app,
        bundleID: "com.apple.mail",
        windowTitle: window,
        elements: elements,
        takenAt: Date(timeIntervalSince1970: 0)
    )
}
