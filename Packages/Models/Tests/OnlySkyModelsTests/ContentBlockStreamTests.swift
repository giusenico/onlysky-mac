import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Claude client: complete content blocks")
struct ContentBlockStreamTests {
    private static let keyInput = #"{"text":"cmd+space"}"#
    private static let clickInput = #"{"coordinate":[640,400]}"#

    /// thinking (empty text, signature) → text → two computer tool calls.
    private static let fixture = SSE.messageStart(model: "claude-sonnet-5-5", input: 50, cacheRead: 7, cacheWrite: 3)
        + SSE.thinkingBlock(index: 0)
        + SSE.textBlockStart(index: 1) + SSE.ping + SSE.textDelta("Apro ", index: 1) + SSE.textDelta("Spotlight.", index: 1) + SSE.blockStop(index: 1)
        + SSE.toolsetToolUse(id: "toolu_1", name: "key", input: keyInput, index: 2)
        + SSE.toolsetToolUse(id: "toolu_2", name: "left_click", input: clickInput, index: 3, parts: 3)
        + SSE.messageDelta(stop: "tool_use", output: 40) + SSE.messageStop

    private static let expectedBlocks: [JSONValue] = [
        ["type": "thinking", "thinking": "", "signature": .string(SSE.sampleSignature)],
        ["type": "text", "text": "Apro Spotlight."],
        ["type": "tool_use", "id": "toolu_1", "name": "key", "toolset_name": "computer", "input": ["text": "cmd+space"]],
        ["type": "tool_use", "id": "toolu_2", "name": "left_click", "toolset_name": "computer", "input": ["coordinate": [640, 400]]],
    ]

    private static let expectedEvents: [StreamEvent] = [
        .textDelta("Apro "), .textDelta("Spotlight."),
        .toolUse(id: "toolu_1", name: "key", inputJSON: keyInput),
        .toolUse(id: "toolu_2", name: "left_click", inputJSON: clickInput),
        .usage(Usage(model: "claude-sonnet-5-5", inputTokens: 50, cacheReadTokens: 7, cacheWriteTokens: 3, outputTokens: 40)),
        .stop(reason: "tool_use"),
    ]

    private func request() -> MessageRequest {
        MessageRequest(model: "claude-sonnet-5-5", maxTokens: 100, messages: [.user("x")])
    }

    private func split(_ events: [ResponseStreamEvent]) -> (events: [StreamEvent], blocks: [JSONValue]) {
        var plain: [StreamEvent] = []
        var blocks: [JSONValue] = []
        for event in events {
            switch event {
            case .event(let inner): plain.append(inner)
            case .contentBlock(let block): blocks.append(block)
            case .callStarted: break
            }
        }
        return (plain, blocks)
    }

    @Test("every completed block comes out verbatim, in order: thinking with its signature, text, tool_use with full input and toolset_name")
    func completeBlocks() async throws {
        let events = try await collect(makeClient(FakeHTTP(.sse(Self.fixture))).streamWithContentBlocks(request()))
        let (plain, blocks) = split(events)
        #expect(blocks == Self.expectedBlocks)
        #expect(plain == Self.expectedEvents)
    }

    @Test("the signature is byte-equal after encoding it into the next request")
    func signatureRoundTrip() async throws {
        let events = try await collect(makeClient(FakeHTTP(.sse(Self.fixture))).streamWithContentBlocks(request()))
        let thinking = try #require(split(events).blocks.first)
        let body = try MessageRequest.encoder.encode(MessageRequest(
            model: "m", maxTokens: 1, messages: [.init(role: .assistant, content: [.raw(thinking)])]
        ))
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try #require(json["messages"] as? [[String: Any]])
        let block = try #require((messages.first?["content"] as? [[String: Any]])?.first)
        #expect(block["signature"] as? String == SSE.sampleSignature)
        #expect(block["thinking"] as? String == "")
    }

    @Test("a block is emitted right after the events of the SSE event that completed it")
    func ordering() async throws {
        let events = try await collect(makeClient(FakeHTTP(.sse(Self.fixture))).streamWithContentBlocks(request()))
        let firstTool = try #require(events.firstIndex(of: .event(.toolUse(id: "toolu_1", name: "key", inputJSON: Self.keyInput))))
        #expect(events[firstTool + 1] == .contentBlock(Self.expectedBlocks[2]))
        #expect(events.first == .contentBlock(Self.expectedBlocks[0]))
    }

    @Test("a tool call is announced by its name as soon as it begins, before its input; other blocks are not")
    func callStarted() async throws {
        let http = FakeHTTP([.open(SSE.messageStart(model: "claude-sonnet-5-5") + SSE.thinkingBlock(index: 0) + SSE.textBlockStart(index: 1)
            + SSE.textDelta("Apro.", index: 1) + SSE.blockStop(index: 1)
            + SSE.toolsetToolUse(id: "toolu_1", name: "key", input: Self.keyInput, index: 2) + SSE.toolUseStart(id: "toolu_2", name: "ask_user", index: 3))])
        var events: [ResponseStreamEvent] = []
        for try await event in makeClient(http).streamWithContentBlocks(request()) {
            events.append(event)
            if event == .callStarted(name: "ask_user", toolset: nil) { http.finish(SSE.blockStop(index: 3) + SSE.messageDelta(stop: "tool_use", output: 1) + SSE.messageStop) }
        }
        let first = try #require(events.firstIndex(of: .callStarted(name: "key", toolset: "computer")))
        #expect(events[first + 1] == .event(.toolUse(id: "toolu_1", name: "key", inputJSON: Self.keyInput)))
        #expect(events.count { if case .callStarted = $0 { true } else { false } } == 2)
    }

    @Test("the same blocks however the bytes are chunked", arguments: [1, 5, 17, 64])
    func chunking(parts: Int) async throws {
        let events = try await collect(makeClient(FakeHTTP(.sse(Self.fixture, splitInto: parts))).streamWithContentBlocks(request()))
        #expect(split(events).blocks == Self.expectedBlocks)
    }

    @Test("stream(_:) is unchanged: the same events as before, no block events")
    func plainStreamUnchanged() async throws {
        let events = try await collect(makeClient(FakeHTTP(.sse(Self.fixture))).stream(request()))
        #expect(events == Self.expectedEvents)
    }

    @Test("redacted_thinking is preserved verbatim")
    func redactedThinking() async throws {
        let body = SSE.messageStart(model: "claude-opus-5-5")
            + SSE.redactedThinkingBlock(index: 0, data: "EmwKAhgBEgy3va3pzix/LafPsn4aDFIT2Xlxh0L5L8rLVyIwxtE3rAFBa8cr3qpP")
            + SSE.toolsetToolUse(id: "toolu_9", name: "screenshot", input: "{}", index: 1)
            + SSE.messageDelta(stop: "tool_use", output: 9) + SSE.messageStop
        let events = try await collect(makeClient(FakeHTTP(.sse(body))).streamWithContentBlocks(request()))
        #expect(split(events).blocks == [
            ["type": "redacted_thinking", "data": "EmwKAhgBEgy3va3pzix/LafPsn4aDFIT2Xlxh0L5L8rLVyIwxtE3rAFBa8cr3qpP"],
            ["type": "tool_use", "id": "toolu_9", "name": "screenshot", "toolset_name": "computer", "input": [:]],
        ])
    }

    @Test("thinking text deltas accumulate; a tool call with no input deltas keeps its start input")
    func accumulation() async throws {
        let body = SSE.messageStart(model: "claude-opus-5-5")
            + SSE.thinkingBlockStart(index: 0) + SSE.thinkingTextDelta("Devo ", index: 0) + SSE.thinkingTextDelta("aprire Mail.", index: 0)
            + SSE.signatureDelta("c2ln", index: 0) + SSE.blockStop(index: 0)
            + SSE.toolUseStart(id: "toolu_3", name: "ask_user", index: 1) + SSE.blockStop(index: 1)
            + SSE.messageDelta(stop: "tool_use", output: 9) + SSE.messageStop
        let events = try await collect(makeClient(FakeHTTP(.sse(body))).streamWithContentBlocks(request()))
        #expect(split(events).blocks == [
            ["type": "thinking", "thinking": "Devo aprire Mail.", "signature": "c2ln"],
            ["type": "tool_use", "id": "toolu_3", "name": "ask_user", "input": [:]],
        ])
    }

    @Test("unparsable tool input: the block keeps {} (never invalid JSON), the toolUse event keeps the raw text as before")
    func unparsableInput() async throws {
        let body = SSE.messageStart(model: "claude-sonnet-5-5")
            + SSE.toolsetToolUse(id: "toolu_4", name: "key", input: "not json", index: 0)
            + SSE.messageDelta(stop: "tool_use", output: 2) + SSE.messageStop
        let (plain, blocks) = split(try await collect(makeClient(FakeHTTP(.sse(body))).streamWithContentBlocks(request())))
        #expect(blocks == [["type": "tool_use", "id": "toolu_4", "name": "key", "toolset_name": "computer", "input": [:]]])
        #expect(plain.first == .toolUse(id: "toolu_4", name: "key", inputJSON: "not json"))
    }

    @Test("an interrupted stream throws as before, with no block for the unfinished one, and usage reported once")
    func interrupted() async {
        let body = SSE.messageStart(model: "claude-sonnet-5-5", input: 30) + SSE.thinkingBlock(index: 0)
            + SSE.toolsetToolUse(id: "toolu_5", name: "key", input: Self.keyInput, index: 1).components(separatedBy: "event: content_block_stop").first!
        let recorder = UsageRecorder()
        let (events, error) = await collectResult(makeClient(FakeHTTP(.sse(body)), usage: recorder).streamWithContentBlocks(request()))
        #expect(error as? ClaudeError == .malformedStream)
        #expect(split(events).blocks == [Self.expectedBlocks[0]])
        #expect(recorder.usages.count == 1)
        #expect(recorder.usages.first?.inputTokens == 30)
    }
}
