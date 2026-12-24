import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Haiku executor")
struct HaikuExecutorTests {
    private let turn = ExecutorTurn(
        utterance: "clicca invia",
        snapshot: snapshot([element(1, label: "Invia"), element(2, role: "AXTextField", label: "A", value: "x")]),
        recentActions: []
    )

    private func run(_ deltas: [String], stop: String = "end_turn") async throws -> ([String], FakeHTTP) {
        let http = FakeHTTP(.sse(SSE.textResponse(deltas, stop: stop)))
        let executor = HaikuExecutor(client: makeClient(http))
        return (try await collect(executor.lines(for: turn)), http)
    }

    @Test(#"deltas "press #1\nsay \"ok" + "\"\n" → "press #1" then "say \"ok\"""#)
    func linesAsTheyComplete() async throws {
        let (lines, _) = try await run(["press #1\nsay \"ok", "\"\n"])
        #expect(lines == ["press #1", #"say "ok""#])
    }

    @Test("each line is yielded as soon as its newline arrives, before the stream ends")
    func yieldsEarly() async throws {
        // The response never finishes: the first line must still come out.
        let partial = SSE.messageStart() + SSE.textBlockStart() + SSE.textDelta("press #1\npress")
        let executor = HaikuExecutor(client: makeClient(FakeHTTP(.sse(partial))))
        var iterator = executor.lines(for: turn).makeAsyncIterator()
        let first = try await iterator.next()
        #expect(first == "press #1")
        await #expect(throws: ClaudeError.malformedStream) { _ = try await iterator.next() }
    }

    @Test("a trailing unterminated line is yielded at the end")
    func trailingLine() async throws {
        let (lines, _) = try await run(["press #1\n", "done"])
        #expect(lines == ["press #1", "done"])
    }

    @Test("end_turn / stop_sequence: the unterminated last line is complete and is yielded", arguments: ["end_turn", "stop_sequence"])
    func tailKeptOnCleanStop(stop: String) async throws {
        let (lines, _) = try await run(["press #1\npress #1"], stop: stop)
        #expect(lines == ["press #1", "press #1"])
    }

    @Test("max_tokens / refusal / unknown: a cut-off last line is dropped and the stream throws",
          arguments: ["max_tokens", "refusal", "pause_turn", "tool_use"])
    func tailDroppedOnOtherStop(stop: String) async {
        // "press #1" may be the start of "press #12": it must never run.
        let http = FakeHTTP(.sse(SSE.textResponse(["press #1\npress #1"], stop: stop)))
        let (lines, error) = await collectResult(HaikuExecutor(client: makeClient(http)).lines(for: turn))
        #expect(lines == ["press #1"])
        #expect(error as? ClaudeError == .malformedStream)
    }

    @Test("max_tokens with no partial line: the complete lines come out, then the stream still throws")
    func maxTokensWithoutTail() async {
        let http = FakeHTTP(.sse(SSE.textResponse(["press #1\nscroll down 3\n"], stop: "max_tokens")))
        let (lines, error) = await collectResult(HaikuExecutor(client: makeClient(http)).lines(for: turn))
        #expect(lines == ["press #1", "scroll down 3"])
        #expect(error as? ClaudeError == .malformedStream)
    }

    @Test("a response with no stop reason drops the last line and throws")
    func noStopReason() async {
        // message_stop arrives without any message_delta: the client reports stop reason "unknown".
        let sse = SSE.messageStart() + SSE.textBlockStart() + SSE.textDelta("press #1\nscroll down 1")
            + SSE.blockStop() + SSE.messageStop
        let (lines, error) = await collectResult(HaikuExecutor(client: makeClient(FakeHTTP(.sse(sse)))).lines(for: turn))
        #expect(lines == ["press #1"])
        #expect(error as? ClaudeError == .malformedStream)
    }

    @Test("done before a max_tokens stop ends the turn cleanly")
    func doneBeforeMaxTokens() async throws {
        let (lines, _) = try await run(["press #1\ndone\npress #", "2"], stop: "max_tokens")
        #expect(lines == ["press #1", "done"])
    }

    @Test("lines are trimmed, blank lines dropped, CRLF tolerated")
    func trimmed() async throws {
        let (lines, _) = try await run(["  press #1  \r\n\n\n", "\tkey cmd+s\r\n"])
        #expect(lines == ["press #1", "key cmd+s"])
    }

    @Test("nothing is yielded after done")
    func stopsAfterDone() async throws {
        let (lines, _) = try await run(["press #1\ndone\npress #2\n"])
        #expect(lines == ["press #1", "done"])
    }

    @Test("the request: model, stream, cache point on the system prompt, no image, low effort, no thinking, 300 tokens")
    func requestShape() async throws {
        let (_, http) = try await run(["done"])
        let request = try #require(http.requests.first)
        let body = try bodyJSON(request)
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect(body["stream"] as? Bool == true)
        #expect(body["max_tokens"] as? Int == 300)
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect((body["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        let system = try #require(body["system"] as? [[String: Any]])
        #expect(system.count == 1)
        #expect(system[0]["text"] as? String == PromptBuilder.executorSystem())
        #expect((system[0]["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["role"] as? String == "user")
        let text = bodyString(request)
        #expect(!text.contains(#""type":"image""#))
        #expect(!text.contains("base64"))
        #expect(body["tools"] == nil)
    }

    @Test("the system prompt is byte-identical across turns (so the cache hits)")
    func systemStableAcrossTurns() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["done"])))
        let executor = HaikuExecutor(client: makeClient(http))
        _ = try await collect(executor.lines(for: turn))
        let other = ExecutorTurn(utterance: "scorri giù", snapshot: snapshot([element(9, label: "Altro")], app: "Safari"), recentActions: ["press #1"])
        _ = try await collect(executor.lines(for: other))
        let systems = try http.requests.map { try #require(try bodyJSON($0)["system"] as? [[String: Any]])[0]["text"] as? String }
        #expect(systems.count == 2)
        #expect(systems[0] == systems[1])
    }

    @Test("a custom model is used as given")
    func customModel() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["done"])))
        _ = try await collect(HaikuExecutor(client: makeClient(http), model: "claude-sonnet-5-5").lines(for: turn))
        let body = try bodyJSON(try #require(http.requests.first))
        #expect(body["model"] as? String == "claude-sonnet-5-5")
        #expect((body["thinking"] as? [String: Any])?["type"] as? String == "between_tools")
    }

    @Test("client errors surface to the caller")
    func errorsPropagate() async {
        let executor = HaikuExecutor(client: makeClient(FakeHTTP(.error(status: 401))))
        await #expect(throws: ClaudeError.unauthorized) { _ = try await collect(executor.lines(for: turn)) }
    }

    @Test("usage is still recorded when lines stop at done")
    func usageAfterDone() async throws {
        let recorder = UsageRecorder()
        let http = FakeHTTP(.sse(SSE.textResponse(["press #1\ndone\n", "extra\n"], input: 100, output: 9)))
        let lines = try await collect(HaikuExecutor(client: makeClient(http, usage: recorder)).lines(for: turn))
        #expect(lines == ["press #1", "done"])
        // The drain after `done` runs in the background; wait for it briefly.
        for _ in 0..<100 where recorder.usages.isEmpty { try await Task.sleep(nanoseconds: 2_000_000) }
        #expect(recorder.usages.first?.outputTokens == 9)
    }
}
