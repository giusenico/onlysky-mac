// OnlySkyModels — streaming client for the Claude Messages API, written directly on HTTPStreaming
// (there is no Anthropic SDK for Swift). Headers and version verified on
// https://platform.claude.com/docs/en/api/versioning and .../build-with-claude/streaming (December 2026).
//
// The API key is asked from `keyProvider` on every request and goes only into the `x-api-key`
// header: never into the body, URL, errors, logs or descriptions.
//
// Sending again (`retryDelays`, none by default): only while nothing of the answer has come, so nothing can have been done because of it, and
// only for what may be over in a moment (a busy server, a lost connection, a short `retry-after`). Its time counts in the caller's own limits.
import Foundation
import OnlySkyContract
import os

public struct ClaudeClient: Sendable {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    static let requestTimeout: TimeInterval = 30
    static let maxErrorBodyBytes = 64 * 1024

    private static let log = Logger(subsystem: "OnlySky", category: "ClaudeClient")

    private let keyProvider: @Sendable () throws -> String?
    private let http: HTTPStreaming
    private let usage: UsageReporting?
    private let log: RequestLog?
    private let retryDelays: [TimeInterval]
    private let wait: @Sendable (TimeInterval) async throws -> Void
    private let clock: @Sendable () -> UInt64

    /// The live app's `retryDelays`: a blip is over in half a second, a short outage in a few.
    public static let usualRetryDelays: [TimeInterval] = [0.5, 2]
    /// A longer `retry-after` is not waited for: the owner is told.
    static let maxRetryAfter: TimeInterval = 8
    /// A `retry-after` past a day is not a time to wait: it is ignored, as one that is not a number.
    static let maxPlausibleRetryAfter: TimeInterval = 86_400

    public init(
        keyProvider: @escaping @Sendable () throws -> String?,
        http: HTTPStreaming = URLSessionStreaming(),
        usage: UsageReporting? = nil,
        log: RequestLog? = nil,
        retryDelays: [TimeInterval] = [],
        wait: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
        clock: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }
    ) {
        self.keyProvider = keyProvider
        self.http = http
        self.usage = usage
        self.log = log
        self.retryDelays = retryDelays
        self.wait = wait
        self.clock = clock
    }

    /// Streams one request. `request.stream` is forced to `true`.
    /// Cancelling the consumer cancels the HTTP request.
    public func stream(_ request: MessageRequest) -> AsyncThrowingStream<StreamEvent, Error> {
        makeStream(request, capturesBlocks: false) { event in
            guard case .event(let inner) = event else { return nil }
            return inner
        }
    }

    /// Like `stream(_:)` — same request, same events in the same order, same errors, same usage reporting
    /// (to this client's `usage`, complete or interrupted) — plus every complete assistant content block,
    /// verbatim, for callers that must send the assistant turn back unchanged (thinking blocks with their
    /// signatures inside a tool-use loop).
    public func streamWithContentBlocks(_ request: MessageRequest) -> AsyncThrowingStream<ResponseStreamEvent, Error> {
        makeStream(request, capturesBlocks: true) { $0 }
    }

    private func makeStream<Element: Sendable>(
        _ request: MessageRequest,
        capturesBlocks: Bool,
        transform: @escaping @Sendable (ResponseStreamEvent) -> Element?
    ) -> AsyncThrowingStream<Element, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(request, capturesBlocks: capturesBlocks) { event in
                        if let element = transform(event) { continuation.yield(element) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason { task.cancel() }
            }
        }
    }

    /// Opens the TLS + HTTP/2 connection to the API host ahead of the first real request, so that
    /// request skips DNS, TCP and TLS. It sends an unauthenticated `HEAD /v1/messages` with no body:
    /// no key, no content, nothing the API can bill (the docs define no no-op endpoint; whatever error
    /// status comes back, the connection stays in the shared session's pool). An API path is used rather
    /// than `/` so no redirect can lead to another host. Errors are ignored.
    public func prewarm() async {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        do {
            let (_, body) = try await http.send(request)
            for try await _ in body {}
        } catch {
            // Best effort only.
        }
    }

    // MARK: - Request

    /// The key as sent: trimmed of surrounding whitespace and newlines (a pasted key often ends in "\n").
    private func resolveKey() throws -> String {
        let raw: String?
        do {
            raw = try keyProvider()
        } catch {
            throw ClaudeError.missingKey
        }
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw ClaudeError.missingKey
        }
        return key
    }

    func urlRequest(for request: MessageRequest, key: String) throws -> URLRequest {
        var body = request
        body.stream = true
        var urlRequest = URLRequest(url: Self.endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = Self.requestTimeout
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.httpBody = try MessageRequest.encoder.encode(body)
        return urlRequest
    }

    // MARK: - Streaming

    private func run(
        _ request: MessageRequest,
        capturesBlocks: Bool,
        emit: (ResponseStreamEvent) -> Void
    ) async throws {
        let key = try resolveKey()
        let scrubber = Scrubber(secret: key)
        let urlRequest = try urlRequest(for: request, key: key)
        var report = RequestReport(model: request.model, effort: request.effort?.rawValue)
        report.bytes = urlRequest.httpBody?.count ?? 0
        report.images = request.imageCount
        defer { log?.add(report) }

        while true {
            let start = clock()
            func elapsed() -> Int { Int((Double(clock() &- start) / 1_000_000).rounded()) }
            (report.headersMs, report.firstMs, report.callMs) = (nil, nil, nil)
            do {
                try await send(request, urlRequest, scrubber: scrubber, capturesBlocks: capturesBlocks, headers: { report.headersMs = elapsed() }) { event in
                    // The start of a call is nothing yet: a request broken off there is sent again.
                    if case .callStarted = event { return emit(event) }
                    if report.firstMs == nil { report.firstMs = elapsed() }
                    switch event {
                    case .event(.toolUse) where report.callMs == nil: report.callMs = elapsed()
                    case .event(.stop(let reason)): report.end = reason
                    case .event(.usage(let usage)):
                        (report.input, report.cacheRead) = (usage.inputTokens, usage.cacheReadTokens)
                        (report.cacheWrite, report.output) = (usage.cacheWriteTokens, usage.outputTokens)
                    default: break
                    }
                    emit(event)
                }
                report.totalMs = elapsed()
                return
            } catch {
                report.totalMs = elapsed()
                report.end = RequestReport.kind(of: error)
                guard report.firstMs == nil, report.tries <= retryDelays.count, !Task.isCancelled,
                      let delay = Self.delay(before: retryDelays[report.tries - 1], after: error) else { throw error }
                try await wait(delay)
                try Task.checkCancellation()
                report.tries += 1
            }
        }
    }

    /// How long to wait before sending again after `error`; nil: sending again cannot mend it.
    static func delay(before usual: TimeInterval, after error: Error) -> TimeInterval? {
        switch error as? ClaudeError {
        case .overloaded?, .transport?: usual
        case .rateLimited(let retryAfter)?: (retryAfter ?? 0) <= maxRetryAfter ? max(usual, retryAfter ?? 0) : nil
        case .http(let status)?, .api(let status, _, _)?: [500, 502, 503, 504].contains(status) ? usual : nil
        case .missingKey?, .unauthorized?, .malformedStream?, nil: nil
        }
    }

    /// Whether what caused `error` may be over later: the seconds the server asks to wait (0: it does not say), nil when waiting
    /// mends nothing. A stream that just stops is a lost connection too.
    static func mayPass(_ error: Error) -> TimeInterval? {
        switch error as? ClaudeError {
        case .rateLimited(let retryAfter)?: retryAfter ?? 0
        case .malformedStream?: 0
        default: delay(before: 0, after: error)
        }
    }

    /// Sends `urlRequest` once and reads its answer.
    private func send(
        _ request: MessageRequest, _ urlRequest: URLRequest, scrubber: Scrubber, capturesBlocks: Bool,
        headers: () -> Void, emit: (ResponseStreamEvent) -> Void
    ) async throws {
        let response: HTTPURLResponse
        let body: AsyncThrowingStream<Data, Error>
        do {
            (response, body) = try await http.send(urlRequest)
        } catch {
            throw Self.transportError(error, scrubber: scrubber)
        }
        headers()

        guard (200..<300).contains(response.statusCode) else {
            let data = await Self.readErrorBody(body)
            throw Self.httpError(
                status: response.statusCode,
                retryAfter: response.value(forHTTPHeaderField: "retry-after"),
                body: data,
                scrubber: scrubber
            )
        }

        var parser = SSEParser()
        var assembler = StreamAssembler(requestModel: request.model, scrubber: scrubber, capturesBlocks: capturesBlocks)
        var reported = false
        defer {
            // Interrupted after the message started: report what is known, so spend is never under-counted.
            if !reported, let partial = assembler.partialUsage { usage?.record(partial) }
        }

        func deliver(_ events: [SSEEvent]) throws {
            for event in events {
                for output in try assembler.handle(event) {
                    if case .usage(let final) = output {
                        usage?.record(final)
                        reported = true
                    }
                    emit(.event(output))
                }
                for call in assembler.takeStartedCalls() { emit(.callStarted(name: call.name, toolset: call.toolset)) }
                for block in assembler.takeCompletedBlocks() { emit(.contentBlock(block)) }
                if assembler.isComplete { return }
            }
        }

        do {
            for try await chunk in body {
                try Task.checkCancellation()
                try deliver(parser.feed(chunk))
                if assembler.isComplete { return }
            }
            try deliver(parser.finish())
        } catch {
            throw Self.transportError(error, scrubber: scrubber)
        }
        guard assembler.isComplete else { throw ClaudeError.malformedStream }
    }

    // MARK: - Error mapping

    static func transportError(_ error: Error, scrubber: Scrubber) -> Error {
        if let error = error as? ClaudeError { return error }
        if error is CancellationError { return error }
        if let error = error as? URLError {
            if error.code == .cancelled { return CancellationError() }
            return ClaudeError.transport(scrubber.clean("URLError \(error.code.rawValue): \(error.localizedDescription)"))
        }
        return ClaudeError.transport(scrubber.clean(error.localizedDescription))
    }

    static func httpError(status: Int, retryAfter: String?, body: Data, scrubber: Scrubber) -> ClaudeError {
        let apiError = (try? JSONDecoder().decode(ErrorPayload.self, from: body))?.error
        if let apiError {
            log.error("HTTP \(status, privacy: .public) \(apiError.type, privacy: .public): \(scrubber.clean(apiError.message ?? ""), privacy: .private)")
        }
        switch status {
        case 401: return .unauthorized
        case 429: return .rateLimited(retryAfter: parseRetryAfter(retryAfter))
        case 529: return .overloaded
        default:
            guard let apiError else { return .http(status) }
            if apiError.type == "overloaded_error" { return .overloaded }
            // The API's own detail is kept (scrubbed): a 400 is otherwise impossible to diagnose.
            return .api(status: status, type: apiError.type, message: apiError.message, scrubber: scrubber)
        }
    }

    static func parseRetryAfter(_ value: String?) -> TimeInterval? {
        guard let value, let seconds = TimeInterval(value.trimmingCharacters(in: .whitespaces)),
              (0...maxPlausibleRetryAfter).contains(seconds) else {
            return nil
        }
        return seconds
    }

    private static func readErrorBody(_ body: AsyncThrowingStream<Data, Error>) async -> Data {
        var data = Data()
        do {
            for try await chunk in body {
                data.append(chunk)
                if data.count >= maxErrorBodyBytes { break }
            }
        } catch {
            // The status alone decides the error.
        }
        return data
    }
}
