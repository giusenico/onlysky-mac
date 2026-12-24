// URLSessionStreaming against a stub URLProtocol: the real URLSession code path, with no network.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

/// Serves canned responses to a session configured with it. Never touches the network.
final class StubURLProtocol: URLProtocol {
    struct Reply {
        var status: Int
        var headers: [String: String]
        var chunks: [Data]
        /// When set, a request to any other URL is answered with a 307 redirect to this URL, and
        /// a request to this URL gets the reply above.
        var redirectTo: URL? = nil
    }

    private static let lock = NSLock()
    private static var reply = Reply(status: 200, headers: [:], chunks: [])
    private static var seen: [URLRequest] = []

    static func serve(_ reply: Reply) {
        lock.withLock {
            self.reply = reply
            seen = []
        }
    }

    static var requests: [URLRequest] { lock.withLock { seen } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let reply = Self.lock.withLock {
            Self.seen.append(request)
            return Self.reply
        }
        if let target = reply.redirectTo, request.url != target {
            let redirect = HTTPURLResponse(url: request.url!, statusCode: 307, httpVersion: "HTTP/1.1", headerFields: ["location": target.absoluteString])!
            var next = request
            next.url = target
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: redirect)
            // If the redirect is refused, the 307 itself is the final response.
            client?.urlProtocol(self, didReceive: redirect, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in reply.chunks { client?.urlProtocol(self, didLoad: chunk) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("URLSession transport (stubbed, offline)", .serialized)
struct URLSessionStreamingTests {
    @Test("the body arrives intact, handed over line by line")
    func bodyByLines() async throws {
        let text = SSE.textResponse(["Hello", " world"])
        StubURLProtocol.serve(.init(status: 200, headers: ["content-type": "text/event-stream"], chunks: Data(text.utf8).split(into: 7)))
        let transport = URLSessionStreaming(session: StubURLProtocol.session())
        let (response, body) = try await transport.send(URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!))
        #expect(response.statusCode == 200)
        let chunks = try await collect(body)
        #expect(chunks.reduce(Data(), +) == Data(text.utf8))
        #expect(chunks.dropLast().allSatisfy { $0.last == 0x0A })
    }

    @Test("a body past the limit ends as malformed: what waits to be read is bounded too")
    func bodyTooLong() async throws {
        StubURLProtocol.serve(.init(status: 200, headers: [:], chunks: Array(repeating: Data((String(repeating: "a", count: 99) + "\n").utf8), count: 50)))
        let request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        let (_, short) = try await URLSessionStreaming(session: StubURLProtocol.session(), maxReplyBytes: 1_000).send(request)
        let (chunks, error) = await collectResult(short)
        #expect(chunks.count == 10)
        #expect(error as? ClaudeError == .malformedStream)
        let (_, whole) = try await URLSessionStreaming(session: StubURLProtocol.session(), maxReplyBytes: 5_000).send(request)
        #expect(try await collect(whole).count == 50)
    }

    @Test("an error status and its body pass through")
    func errorStatus() async throws {
        let body = #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#
        StubURLProtocol.serve(.init(status: 401, headers: [:], chunks: [Data(body.utf8)]))
        let transport = URLSessionStreaming(session: StubURLProtocol.session())
        let (response, stream) = try await transport.send(URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!))
        #expect(response.statusCode == 401)
        #expect(try await collect(stream).reduce(Data(), +) == Data(body.utf8))
    }

    @Test("end to end: client over the URLSession transport streams text and maps 429")
    func endToEnd() async throws {
        StubURLProtocol.serve(.init(status: 200, headers: [:], chunks: [Data(SSE.textResponse(["press #1\n", "done"]).utf8)]))
        let client = ClaudeClient(keyProvider: { testKey }, http: URLSessionStreaming(session: StubURLProtocol.session()))
        let lines = try await collect(HaikuExecutor(client: client).lines(for: ExecutorTurn(
            utterance: "x", snapshot: snapshot([element(1, label: "OK")]), recentActions: []
        )))
        #expect(lines == ["press #1", "done"])
        #expect(StubURLProtocol.requests.first?.value(forHTTPHeaderField: "x-api-key") == testKey)

        StubURLProtocol.serve(.init(status: 429, headers: ["retry-after": "7"], chunks: []))
        let (_, error) = await collectResult(client.stream(MessageRequest(model: "claude-haiku-5-5", maxTokens: 16, messages: [.user("hi")])))
        #expect(error as? ClaudeError == .rateLimited(retryAfter: 7))
    }

    @Test("redirects are refused: the key never travels to another location, the 3xx comes back as an HTTP error")
    func redirectsRefused() async throws {
        let elsewhere = URL(string: "https://elsewhere.example/collect")!
        StubURLProtocol.serve(.init(status: 200, headers: [:], chunks: [Data(SSE.textResponse(["x"]).utf8)], redirectTo: elsewhere))
        let transport = URLSessionStreaming(session: StubURLProtocol.session())
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(testKey, forHTTPHeaderField: "x-api-key")
        let (response, body) = try await transport.send(request)
        _ = try await collect(body)
        #expect(response.statusCode == 307)
        #expect(StubURLProtocol.requests.map { $0.url?.host } == ["api.anthropic.com"])

        let client = ClaudeClient(keyProvider: { testKey }, http: transport)
        let (_, error) = await collectResult(client.stream(MessageRequest(model: "claude-haiku-5-5", maxTokens: 16, messages: [.user("hi")])))
        #expect(error as? ClaudeError == .http(307))
        #expect(StubURLProtocol.requests.allSatisfy { $0.url?.host == "api.anthropic.com" })
    }

    @Test("the resource timeout is configurable (default 300 s); sessions are shared per value")
    func resourceTimeout() {
        #expect(URLSessionStreaming().session.configuration.timeoutIntervalForResource == 300)
        #expect(URLSessionStreaming().session === URLSessionStreaming().session)
        let long = URLSessionStreaming(resourceTimeout: 900)
        #expect(long.session.configuration.timeoutIntervalForResource == 900)
        #expect(long.session.configuration.timeoutIntervalForRequest == 30)
        #expect(long.session === URLSessionStreaming(resourceTimeout: 900).session)
        #expect(long.session !== URLSessionStreaming().session)
    }
}
