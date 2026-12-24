// One lost connection or a busy server does not end a task. A request that has had no answer yet has caused nothing: it goes again, soon
// and few times. And what each request was, in numbers: without them nobody can say why a round took three seconds.
import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkyModels

private let request = MessageRequest(model: "claude-sonnet-5-6", maxTokens: 16, messages: [.user("ciao")], effort: .low)
private let good = FakeResponse.sse(SSE.textResponse(["ecco"], input: 30, cacheRead: 900, cacheWrite: 20, output: 5))

private final class Waits: Sendable {
    private let all = Mutex<[TimeInterval]>([])
    var seconds: [TimeInterval] { all.withLock { $0 } }
    func wait(_ seconds: TimeInterval) async throws { all.withLock { $0.append(seconds) } }
}

private func lost(_ code: URLError.Code) -> FakeResponse {
    var response = FakeResponse()
    response.sendError = URLError(code)
    return response
}

private func run(_ script: [FakeResponse], delays: [TimeInterval] = [0.5, 2]) async -> (events: [StreamEvent], error: Error?, sent: Int, waits: [TimeInterval], log: [RequestReport]) {
    let (http, waits, log) = (FakeHTTP(script), Waits(), RequestLog())
    let client = ClaudeClient(keyProvider: { testKey }, http: http, log: log, retryDelays: delays, wait: { try await waits.wait($0) })
    let (events, error) = await collectResult(client.stream(request))
    return (events, error, http.requests.count, waits.seconds, log.since(0))
}

@Suite("A request with no answer goes again")
struct ClientRetryTests {
    @Test("A busy server, a lost connection: the task never knows", arguments: [
        FakeResponse.error(status: 529), .error(status: 500), .error(status: 502), .error(status: 503), .error(status: 429), lost(.networkConnectionLost), lost(.timedOut),
        lost(.notConnectedToInternet), .sse(SSE.messageStart() + SSE.error(type: "overloaded_error", message: "Overloaded")),
    ])
    func again(_ bad: FakeResponse) async {
        let once = await run([bad, good])
        #expect(once.error == nil && once.sent == 2 && once.waits == [0.5])
        #expect(once.events.first == .textDelta("ecco"))
        let twice = await run([bad, bad, good])
        #expect(twice.error == nil && twice.sent == 3 && twice.waits == [0.5, 2])
        let never = await run([bad])
        #expect(never.error != nil && never.sent == 3)
    }

    @Test("What asking again cannot mend is said at once", arguments: [
        FakeResponse.error(status: 400), .error(status: 401), .error(status: 404), .error(status: 413), .error(status: 429, headers: ["retry-after": "40"]),
    ])
    func atOnce(_ bad: FakeResponse) async {
        let result = await run([bad, good])
        #expect(result.error != nil && result.sent == 1 && result.waits.isEmpty)
    }

    @Test("The server's own time is kept when it is short")
    func retryAfter() async {
        let result = await run([.error(status: 429, headers: ["retry-after": "4"]), good])
        #expect(result.error == nil && result.waits == [4])
    }

    @Test("Once something of the answer has come, never: it may have been acted on")
    func neverHalfway() async {
        var cut = FakeResponse.sse(SSE.messageStart() + SSE.textBlockStart() + SSE.textDelta("pr"))
        cut.endError = URLError(.networkConnectionLost)
        let result = await run([cut, good])
        #expect(result.sent == 1 && result.error != nil)
        #expect(result.events == [StreamEvent.textDelta("pr")])
    }

    @Test("Stopped while it waits: it is not sent")
    func cancelled() async {
        let http = FakeHTTP([.error(status: 529), good])
        let waiting = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let client = ClaudeClient(keyProvider: { testKey }, http: http, retryDelays: [1], wait: { _ in
            await withCheckedContinuation { continuation in waiting.withLock { $0 = continuation } }
            try Task.checkCancellation()
        })
        let task = Task { await collectResult(client.stream(request)) }
        while waiting.withLock({ $0 == nil }) { await Task.yield() }
        task.cancel()
        waiting.withLock { $0?.resume() }
        _ = await task.value
        #expect(http.requests.count == 1)
    }

    @Test("Unless told otherwise a client sends once")
    func plain() async {
        let http = FakeHTTP([.error(status: 529), good])
        _ = await collectResult(makeClient(http).stream(request))
        #expect(http.requests.count == 1)
    }
}

@Suite("Every request in numbers")
struct RequestLogTests {
    @Test("Model, effort, size, pictures, times, tokens, how it ended")
    func whole() async throws {
        let log = RequestLog()
        let clock = ScriptedClock(milliseconds: [0, 120, 900, 1500])
        let picture = MessageRequest.ContentBlock.toolResult(toolUseID: "t", content: [.image(mediaType: "image/jpeg", base64Data: "QUJD")], isError: false)
        let raw = MessageRequest.ContentBlock.raw(["type": "tool_result", "content": [["type": "image", "source": ["data": "QUJD"]]]])
        let big = MessageRequest(model: "claude-sonnet-5-6", maxTokens: 16, messages: [.init(role: .user, content: [picture, raw])], effort: .low)
        let client = ClaudeClient(keyProvider: { testKey }, http: FakeHTTP(good), log: log, clock: { clock.now() })
        _ = try await collect(client.stream(big))
        let report = try #require(log.since(0).first)
        #expect(report.model == "claude-sonnet-5-6" && report.effort == "low" && report.images == 2 && report.tries == 1)
        #expect(report.headersMs == 120 && report.firstMs == 900 && report.totalMs == 1500)
        #expect(report.input == 30 && report.cacheRead == 900 && report.cacheWrite == 20 && report.output == 5)
        #expect(report.end == "end_turn" && report.bytes > 100)
    }

    @Test("A failure by its kind, never its text; the tries it took")
    func failed() async {
        let gone = await run([.error(status: 529)])
        #expect(gone.log.map(\.end) == ["overloaded"])
        #expect(gone.log.map(\.tries) == [3])
        let busy = await run([.error(status: 529), good])
        #expect(busy.log.map(\.end) == ["end_turn"])
        #expect(busy.log.map(\.tries) == [2])
        #expect(await run([lost(.timedOut)]).log.map(\.end) == ["network"])
    }

    @Test("From a point on; the oldest are forgotten, the count is not")
    func since() {
        let log = RequestLog()
        for n in 0..<(RequestLog.kept + 10) { log.add(RequestReport(model: "\(n)")) }
        let mark = log.count
        #expect(mark == RequestLog.kept + 10 && log.since(mark).isEmpty)
        log.add(RequestReport(model: "last"))
        #expect(log.since(mark).map(\.model) == ["last"])
        #expect(log.since(0).count == RequestLog.kept)
    }
}
