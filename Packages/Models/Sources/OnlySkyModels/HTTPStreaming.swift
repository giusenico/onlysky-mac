// OnlySkyModels — the HTTP transport seam. Tests inject a fake; the app uses URLSession.
import Foundation
import Synchronization

/// Sends one HTTP request and returns the response head plus the body as a stream of chunks.
/// Implementations must not retry: errors go up to the caller.
public protocol HTTPStreaming: Sendable {
    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>)
}

/// `URLSession` transport: one shared session per resource timeout, so the TLS + HTTP/2 connection to
/// the API host is negotiated once (ALPN) and kept alive in the session's pool for every later request.
/// Redirects are never followed: the request carries the API key, which must not go anywhere else.
/// A 3xx comes back as the response, and the client reports it as an HTTP error.
public struct URLSessionStreaming: HTTPStreaming {
    /// Request (idle) timeout: no bytes for this long ends the request with `URLError.timedOut`.
    static let requestTimeout: TimeInterval = 30
    /// Default limit for a whole request, streaming included.
    static let defaultResourceTimeout: TimeInterval = 300

    private static let sessions = Mutex<[TimeInterval: URLSession]>([:])
    private static let redirectRefuser = RedirectRefuser()

    static func sharedSession(resourceTimeout: TimeInterval) -> URLSession {
        sessions.withLock { cache in
            if let session = cache[resourceTimeout] { return session }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = requestTimeout
            configuration.timeoutIntervalForResource = resourceTimeout
            configuration.waitsForConnectivity = false
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            let session = URLSession(configuration: configuration)
            cache[resourceTimeout] = session
            return session
        }
    }

    let session: URLSession
    /// The parser has the same limit, but reads later: here it bounds what waits in between.
    private let maxReplyBytes: Int

    /// - Parameter resourceTimeout: the longest a whole request may take, streaming included, in
    ///   seconds (the vision planner may need more than the default 300). Transports with the same
    ///   value share one session and its connections.
    public init(resourceTimeout: TimeInterval = 300) {
        self.init(session: Self.sharedSession(resourceTimeout: resourceTimeout))
    }

    init(session: URLSession, maxReplyBytes: Int = SSEParser.maxReplyBytes) {
        self.session = session
        self.maxReplyBytes = maxReplyBytes
    }

    public func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let (bytes, response) = try await session.bytes(for: request, delegate: Self.redirectRefuser)
        guard let http = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        let body = AsyncThrowingStream<Data, Error> { continuation in
            let reader = Task {
                // Hand each line over as soon as its newline arrives, so SSE events are not held back.
                var buffer = Data()
                buffer.reserveCapacity(4096)
                var received = 0
                do {
                    for try await byte in bytes {
                        buffer.append(byte)
                        if byte == 0x0A || buffer.count >= 16_384 {
                            received += buffer.count
                            guard received <= maxReplyBytes else { throw ClaudeError.malformedStream }
                            continuation.yield(buffer)
                            buffer.removeAll(keepingCapacity: true)
                        }
                    }
                    if !buffer.isEmpty { continuation.yield(buffer) }
                    continuation.finish()
                } catch {
                    bytes.task.cancel()
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason {
                    reader.cancel()
                    bytes.task.cancel()
                }
            }
        }
        return (http, body)
    }
}

/// Task delegate that refuses every HTTP redirect, so the 3xx response itself completes the task.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
