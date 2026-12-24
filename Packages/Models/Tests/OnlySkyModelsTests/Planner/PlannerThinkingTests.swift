// Assistant turns go back verbatim (thinking with its signature, redacted_thinking, text, tool_use),
// thinking is dropped only when pruning has changed the history before it, and usage has one source.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "apri Spotlight"
private let keyInput = #"{"text":"cmd+space"}"#
private let clickInput = #"{"coordinate":[640,400]}"#
private let tabKey = Action.key(KeyChord(modifiers: [], key: "tab"))

/// The recorded request at `index`; a missing request fails the test instead of crashing the run.
private func sent(_ http: FakeHTTP, _ index: Int) throws -> URLRequest {
    let requests = http.requests
    try #require(requests.count > index, "request \(index + 1) was never sent")
    return requests[index]
}

/// The body of a recorded request as JSONValue (parsed JSON, as the API compares it).
private func body(_ request: URLRequest) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: try #require(request.httpBody))
}

private func messages(_ request: URLRequest) throws -> [JSONValue] {
    guard case .array(let messages) = try body(request)["messages"] else { return [] }
    return messages
}

private func content(_ message: JSONValue) -> [JSONValue] {
    guard case .array(let blocks) = message["content"] else { return [] }
    return blocks
}

/// Signatures of every thinking block in the request's assistant messages, in order.
private func signatures(_ request: URLRequest) throws -> [String] {
    try messages(request)
        .filter { $0["role"] == "assistant" }
        .flatMap(content)
        .filter { $0["type"] == "thinking" }
        .compactMap { $0["signature"]?.stringValue }
}

/// One step: a thinking block with `signature`, then a Tab key press (which changes the screen).
/// Step 1 asks for the screen (nothing else may run before a screenshot); later steps press Tab. Either
/// way the next request carries one more screenshot, inside the tool_result.
private func thinkingStep(_ number: Int, model: String = "claude-sonnet-5-6") -> FakeResponse {
    let call = number == 1
        ? SSE.toolsetToolUse(id: "t\(number)", name: "screenshot", input: "{}", index: 1)
        : SSE.toolsetToolUse(id: "t\(number)", name: "key", input: #"{"text":"Tab"}"#, index: 1)
    return .sse(SSE.messageStart(model: model) + SSE.thinkingBlock(index: 0, signature: "sig-\(number)")
        + call + SSE.messageDelta(stop: "tool_use", output: 9) + SSE.messageStop)
}

@Suite("Vision planner: assistant turns sent back verbatim")
struct PlannerVerbatimTurnTests {
    @Test("thinking + signature + text + two tool_use blocks → the next request has the same blocks, in order, signature byte-equal")
    func verbatimTurn() async throws {
        let first = SSE.messageStart(model: "claude-sonnet-5-6")
            + SSE.thinkingBlock(index: 0)
            + SSE.textBlockStart(index: 1) + SSE.textDelta("Apro Spotlight.", index: 1) + SSE.blockStop(index: 1)
            + SSE.toolsetToolUse(id: "toolu_1", name: "key", input: keyInput, index: 2)
            + SSE.toolsetToolUse(id: "toolu_2", name: "left_click", input: clickInput, index: 3, parts: 3)
            + SSE.messageDelta(stop: "tool_use", output: 40) + SSE.messageStop
        let http = FakeHTTP([PlannerSSE.look(), .sse(first, splitInto: 7), PlannerSSE.done()])
        let host = FakeHost()
        #expect(await makePlanner(http).run(goal: goal, host: host) == .done(summary: "Fatto."))
        #expect(host.performed == [.key(KeyChord(modifiers: [.cmd], key: "space")), .clickPoint(x: 720, y: 450)])

        // Goal, screenshot turn, its result, the turn under test, its results.
        let second = try messages(try sent(http, 2))
        #expect(second.count == 5)
        #expect(second[3]["role"] == "assistant")
        #expect(content(second[3]) == [
            ["type": "thinking", "thinking": "", "signature": .string(SSE.sampleSignature)],
            ["type": "text", "text": "Apro Spotlight."],
            ["type": "tool_use", "id": "toolu_1", "name": "key", "toolset_name": "computer", "input": ["text": "cmd+space"]],
            ["type": "tool_use", "id": "toolu_2", "name": "left_click", "toolset_name": "computer", "input": ["coordinate": [640, 400]]],
        ])
        // Byte-equal: the signature appears in the raw body exactly as streamed (no escaping of "/").
        let raw = String(decoding: try #require(try sent(http, 2).httpBody), as: UTF8.self)
        #expect(raw.contains(#""signature":"\#(SSE.sampleSignature)""#))
        // tool_results follow, in the same order, echoing toolset_name.
        #expect(content(second[4]).map { $0["tool_use_id"] } == ["toolu_1", "toolu_2"])
        #expect(content(second[4]).allSatisfy { $0["toolset_name"] == "computer" })
    }

    @Test("a redacted_thinking block is preserved verbatim")
    func redactedThinking() async throws {
        let data = "EmwKAhgBEgy3va3pzix/LafPsn4aDFIT2Xlxh0L5L8rLVyIwxtE3rAFBa8cr3qpP"
        let first = SSE.messageStart(model: "claude-sonnet-5-6")
            + SSE.redactedThinkingBlock(index: 0, data: data)
            + SSE.thinkingBlock(index: 1, signature: "c2lnLTE=")
            + SSE.toolsetToolUse(id: "t1", name: "key", input: #"{"text":"Tab"}"#, index: 2)
            + SSE.messageDelta(stop: "tool_use", output: 9) + SSE.messageStop
        let http = FakeHTTP([.sse(first), PlannerSSE.done()])
        _ = await makePlanner(http).run(goal: goal, host: FakeHost())
        let second = try messages(try sent(http, 1))
        #expect(content(second[1]) == [
            ["type": "redacted_thinking", "data": .string(data)],
            ["type": "thinking", "thinking": "", "signature": "c2lnLTE="],
            ["type": "tool_use", "id": "t1", "name": "key", "toolset_name": "computer", "input": ["text": "Tab"]],
        ])
    }

    @Test("every assistant turn of the run stays in history verbatim while nothing before it was pruned")
    func historyKeepsEveryTurn() async throws {
        let http = FakeHTTP([thinkingStep(1), thinkingStep(2), PlannerSSE.done()])
        _ = await makePlanner(http).run(goal: goal, host: FakeHost())
        #expect(try signatures(try sent(http, 1)) == ["sig-1"])
        #expect(try signatures(try sent(http, 2)) == ["sig-1", "sig-2"])
    }

    @Test("6 screenshots: nothing replaced, every thinking block kept; the 7th: 3 remain and all earlier thinking is left out as a whole run; kept again until the next prune")
    func batchPruningAndThinking() async throws {
        let http = FakeHTTP((1...11).map { thinkingStep($0) } + [PlannerSSE.done()])
        // No escalation in this run (it would start a fresh conversation).
        _ = await makePlanner(http, models: PlannerModels(escalateAfterSteps: 25)).run(goal: goal, host: FakeHost())
        #expect(http.requests.count == 12)
        // Request n holds screenshots 1…n−1 (the first request has none).
        let expected: [[Int]] = [
            [], [1], [1, 2], [1, 2, 3], [1, 2, 3, 4], [1, 2, 3, 4, 5], [1, 2, 3, 4, 5, 6], // up to 6 screenshots: none replaced
            // 7th screenshot: prune to 3. Turn 1 saw no screenshot, so nothing before it changed, but
            // keeping it while 2–6 go would leave a gap: the whole older run is left out.
            [], [8], [8, 9], [8, 9, 10],
            [], // 11th screenshot: next prune
        ]
        let images = [0, 1, 2, 3, 4, 5, 6, 3, 4, 5, 6, 3]
        for (index, request) in http.requests.enumerated() {
            #expect(try signatures(request) == expected[index].map { "sig-\($0)" }, "request \(index + 1)")
            #expect(try SentRequest(request).imageData.count == images[index], "request \(index + 1)")
            let toolUses = try messages(request).flatMap(content).filter { $0["type"] == "tool_use" }.count
            #expect(toolUses == index, "request \(index + 1)")
        }
    }
}

/// `value` with every `cache_control` field removed, at any depth.
private func unmarked(_ value: JSONValue) -> JSONValue {
    switch value {
    case .object(let fields):
        var copy = fields
        copy["cache_control"] = nil
        return .object(copy.mapValues(unmarked))
    case .array(let items):
        return .array(items.map(unmarked))
    default:
        return value
    }
}

@Suite("Vision planner: a 20-step run under the batch schedule")
struct PlannerLongRunTests {
    @Test("never more than 6 images in a request; always the newest; prefix identical between prunes; at most 4 cache points")
    func twentySteps() async throws {
        let http = FakeHTTP((1...20).map { thinkingStep($0) } + [PlannerSSE.done()])
        let host = FakeHost()
        // No escalation in this run (it would start a fresh conversation).
        let planner = makePlanner(http, models: PlannerModels(escalateAfterSteps: 25))
        #expect(await planner.run(goal: goal, host: host) == .done(summary: "Fatto."))
        let requests = http.requests
        #expect(requests.count == 21)
        // Request n holds screenshots 1…n−1 (none in the first); `counts` are the ones not replaced.
        let counts = [0, 1, 2, 3, 4, 5, 6, 3, 4, 5, 6, 3, 4, 5, 6, 3, 4, 5, 6, 3, 4]
        for (index, request) in requests.enumerated() {
            let total = index
            let sent = try SentRequest(request)
            #expect(sent.imageData.count <= PlannerConversation.maxScreenshots, "request \(index + 1)")
            #expect(sent.imageData == (total - counts[index] + 1..<total + 1).map(FakeHost.base64), "request \(index + 1)")
            let raw = String(decoding: try #require(request.httpBody), as: UTF8.self)
            #expect(raw.components(separatedBy: "\"cache_control\"").count - 1 <= 4, "request \(index + 1)")
        }
        // Between prunes, request n+1 starts with request n's messages, unchanged (cache markers aside).
        for index in 0..<(requests.count - 1) where counts[index + 1] == counts[index] + 1 {
            let current = try messages(requests[index]).map(unmarked)
            let next = try messages(requests[index + 1]).map(unmarked)
            #expect(Array(next.prefix(current.count)) == current, "request \(index + 1) → \(index + 2)")
        }
    }
}

@Suite("Vision planner: thinking validity under pruning")
struct PlannerThinkingPruningTests {
    private func thinking(_ signature: String) -> PlannerBlock {
        .raw(["type": "thinking", "thinking": "", "signature": .string(signature)])
    }

    private func toolUse(_ id: String) -> PlannerBlock {
        .raw(["type": "tool_use", "id": .string(id), "name": "key", "toolset_name": "computer", "input": ["text": "Tab"]])
    }

    private func result(_ id: String, image: Int?) -> PlannerBlock {
        .toolResult(toolUseID: id, toolset: "computer", content: [.text("OK")] + (image.map { [.image(base64: "img-\($0)")] } ?? []), isError: false)
    }

    private func renderedSignatures(_ conversation: PlannerConversation) -> [String] {
        conversation.render()
            .filter { $0.role == .assistant }
            .flatMap(\.content)
            .compactMap { block -> String? in
                guard case .raw(let value) = block, value["type"] == "thinking" else { return nil }
                return value["signature"]?.stringValue
            }
    }

    private func screenshotTurn(_ conversation: inout PlannerConversation, _ number: Int, image: Int?) {
        conversation.appendAssistant([thinking("s\(number)"), toolUse("a\(number)")])
        conversation.appendUser([result("a\(number)", image: image)])
    }

    @Test("thinking stays while nothing is replaced, new screenshots included; a prune drops every earlier block; turns after it are kept until the next prune")
    func validity() {
        var conversation = PlannerConversation()
        conversation.appendUser([.text("goal"), .image(base64: "img-1")])
        for number in 1...5 { screenshotTurn(&conversation, number, image: number + 1) } // 6 screenshots
        #expect(renderedSignatures(conversation) == ["s1", "s2", "s3", "s4", "s5"])
        screenshotTurn(&conversation, 6, image: nil)
        #expect(renderedSignatures(conversation) == ["s1", "s2", "s3", "s4", "s5", "s6"])

        screenshotTurn(&conversation, 7, image: 7) // prune: 3 remain
        #expect(renderedSignatures(conversation) == [])

        screenshotTurn(&conversation, 8, image: 8)
        screenshotTurn(&conversation, 9, image: nil)
        screenshotTurn(&conversation, 10, image: 9)
        screenshotTurn(&conversation, 11, image: 10)
        #expect(renderedSignatures(conversation) == ["s8", "s9", "s10", "s11"])

        screenshotTurn(&conversation, 12, image: 11) // next prune
        #expect(renderedSignatures(conversation) == [])
    }

    @Test("only a newest unbroken run is sent: a still-valid older block is left out when a later one is dropped")
    func unbrokenRun() {
        var conversation = PlannerConversation()
        conversation.appendUser([.text("goal")]) // no screenshot yet: nothing before turn 1 can change
        conversation.appendAssistant([thinking("s1"), toolUse("a1")])
        conversation.appendUser([result("a1", image: 1)])
        for number in 2...6 { screenshotTurn(&conversation, number, image: number) } // 6 screenshots
        #expect(renderedSignatures(conversation) == ["s1", "s2", "s3", "s4", "s5", "s6"])

        screenshotTurn(&conversation, 7, image: 7) // prune: s2…s7 are invalid; s1 alone would leave a gap
        #expect(renderedSignatures(conversation) == [])
        screenshotTurn(&conversation, 8, image: nil)
        #expect(renderedSignatures(conversation) == ["s8"])
    }

    @Test("redacted_thinking follows the same rule as thinking")
    func redacted() {
        var conversation = PlannerConversation()
        conversation.appendUser([.text("goal"), .image(base64: "img-1")])
        conversation.appendAssistant([.raw(["type": "redacted_thinking", "data": "x"]), toolUse("a1")])
        conversation.appendUser([result("a1", image: 2)])
        for number in 2...5 {
            conversation.appendAssistant([toolUse("a\(number)")])
            conversation.appendUser([result("a\(number)", image: number + 1)])
        }
        #expect(conversation.render()[1].content.count == 2)
        conversation.appendAssistant([toolUse("a6")])
        conversation.appendUser([result("a6", image: 7)])
        #expect(conversation.render()[1].content == [.raw(["type": "tool_use", "id": "a1", "name": "key", "toolset_name": "computer", "input": ["text": "Tab"]])])
    }
}

@Suite("Vision planner: tool calls identified by the block's own fields")
struct PlannerToolsetFieldTests {
    @Test("a block named ask_user but carrying toolset_name \"computer\" is a computer call (unsupported), not a question")
    func askUserNameInToolset() async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("x1", "ask_user", #"{"question":"?"}"#)), PlannerSSE.done()])
        let host = FakeHost()
        #expect(await makePlanner(http).run(goal: goal, host: host) == .done(summary: "Fatto."))
        let results = try SentRequest(try sent(http, 1)).content(-1)
        #expect(results.first?["toolset_name"] as? String == "computer")
        #expect(results.first?["is_error"] as? Bool == true)
        #expect(host.performed.isEmpty)
    }

    @Test("a member name without toolset_name is not a computer action: error result with no toolset_name, nothing performed")
    func memberNameWithoutToolset() async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("x2", "left_click", clickInput, toolset: nil)), PlannerSSE.done()])
        let host = FakeHost()
        #expect(await makePlanner(http).run(goal: goal, host: host) == .done(summary: "Fatto."))
        let result = try #require(try SentRequest(try sent(http, 1)).content(-1).first)
        #expect(result["toolset_name"] == nil)
        #expect(result["is_error"] as? Bool == true)
        #expect(host.performed.isEmpty)
    }

    @Test("another toolset's call gets an error result echoing that toolset_name")
    func otherToolset() async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("x3", "key", #"{"text":"Tab"}"#, toolset: "other")), PlannerSSE.done()])
        let host = FakeHost()
        _ = await makePlanner(http).run(goal: goal, host: host)
        let result = try #require(try SentRequest(try sent(http, 1)).content(-1).first)
        #expect(result["toolset_name"] as? String == "other")
        #expect(result["is_error"] as? Bool == true)
        #expect(host.performed.isEmpty)
    }
}

@Suite("Vision planner: one source of truth for usage")
struct PlannerUsageSourceTests {
    @Test("the client's meter counts each response exactly once, an interrupted stream included")
    func eachResponseOnce() async throws {
        let interrupted = SSE.messageStart(model: "claude-sonnet-5-6", input: 900, cacheRead: 4100, cacheWrite: 0, output: 1)
            + SSE.thinkingBlock(index: 0)
        let http = FakeHTTP([
            .sse(PlannerSSE.response(calls: [look()], input: 1200, cacheRead: 4000, cacheWrite: 600, output: 30)),
            .sse(interrupted),
        ])
        let meter = UsageRecorder()
        let planner = ComputerUsePlanner(client: makeClient(http, usage: meter))
        let host = FakeHost()
        guard case .failed = await planner.run(goal: goal, host: host) else {
            Issue.record("an interrupted stream must end the run with failed")
            return
        }
        #expect(host.captures == 1)
        #expect(meter.usages == [
            Usage(model: "claude-sonnet-5-6", inputTokens: 1200, cacheReadTokens: 4000, cacheWriteTokens: 600, outputTokens: 30),
            Usage(model: "claude-sonnet-5-6", inputTokens: 900, cacheReadTokens: 4100, cacheWriteTokens: 0, outputTokens: 1),
        ])
    }

    private func look() -> ScriptedCall { ScriptedCall("s1", "screenshot") }
}
