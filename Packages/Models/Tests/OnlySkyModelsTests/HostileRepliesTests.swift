// Replies no real server sends: numbers no Int holds, JSON nested without end, an event that never closes. Each of them ended the app
// (a trap or an overflowed stack), or filled its memory. Now the worst that happens is one failed request.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let request = MessageRequest(model: "claude-haiku-5-5", maxTokens: 16, messages: [.user("ciao")])

private func nested(_ depth: Int) -> String { String(repeating: "[", count: depth) + String(repeating: "]", count: depth) }

/// A reply with one tool call: `start` is the input of its first event, `streamed` the input that then comes in pieces.
private func toolReply(start: String = "{}", streamed: String = "") -> String {
    SSE.messageStart()
        + SSE.event("content_block_start", #"{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"t1","name":"n","input":\#(start)}}"#)
        + (streamed.isEmpty ? "" : SSE.inputJSONDelta(String(streamed.prefix(100)), index: 0) + SSE.inputJSONDelta(String(streamed.dropFirst(100)), index: 0))
        + SSE.blockStop() + SSE.messageDelta(stop: "tool_use", output: 3) + SSE.messageStop
}

@Suite("Hostile replies")
struct HostileRepliesTests {
    // MARK: Numbers

    @Test("read_text: a part no Int holds is the nearest there is", arguments: [
        ("1e300", 3), ("-1e300", 1), ("9223372036854775807", 3), ("-9223372036854775808", 1), ("2.4", 2), ("-1", 3),
    ])
    func hugePart(_ json: String, _ expected: Int) throws {
        let input = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"part":\#(json)}"#.utf8))
        let window = PlannerText(text: String(repeating: "a", count: 2 * PlannerPrompt.maxReadTextLength + 1), isComplete: true)
        #expect(PlannerPrompt.readTextResult(window, part: PlannerPrompt.readTextPart(input))?.contains("Part \(expected) of 3") == true)
    }

    @Test("read_text: a part that is not a number is none", arguments: [Double.nan, .infinity, -.infinity])
    func notANumber(_ part: Double) {
        #expect(PlannerPrompt.readTextPart(["part": .number(part)]) == nil)
    }

    @Test("retry-after: only a plausible number of seconds counts", arguments: [
        ("1e300", nil), ("inf", nil), ("nan", nil), ("-1", nil), ("86401", nil), ("86400", 86_400), ("0", 0), (" 7 ", 7),
    ] as [(String, TimeInterval?)])
    func retryAfter(_ header: String, _ expected: TimeInterval?) async {
        #expect(ClaudeClient.parseRetryAfter(header) == expected)
        let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 429, headers: ["retry-after": header]))).stream(request))
        #expect(error as? ClaudeError == .rateLimited(retryAfter: expected))
    }

    @Test("token counts past Int's range in all, or below zero, are priced without a trap")
    func hugeUsage() async throws {
        let (meter, recorder) = (CostMeter(), UsageRecorder())
        _ = try await collect(makeClient(FakeHTTP(.sse(SSE.textResponse(["x"], input: .max, cacheRead: 1, output: 1))), usage: meter).stream(request))
        #expect(meter.totalUSD > 1e11 && meter.totalUSD.isFinite)
        _ = try await collect(makeClient(FakeHTTP(.sse(SSE.textResponse(["x"], input: -5, cacheRead: .min, cacheWrite: -1, output: -7))), usage: recorder).stream(request))
        #expect(recorder.usages == [Usage(model: "claude-haiku-5-5", inputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)])
        // A negative count never lowers what was spent, nor hides a long prompt.
        #expect(Pricing.usd(for: Usage(model: "claude-haiku-5-5", inputTokens: 200_000, cacheReadTokens: -150_000, cacheWriteTokens: 0, outputTokens: 0))
            == Pricing.usd(for: Usage(model: "claude-haiku-5-5", inputTokens: 200_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)))
    }

    // MARK: Depth

    @Test("JSON nested past the limit ends the stream before it is decoded, in the event itself or in a streamed input", arguments: [65, 500, 100_000])
    func tooDeep(_ depth: Int) async {
        for reply in [toolReply(start: nested(depth)), toolReply(streamed: nested(depth))] {
            let (events, error) = await collectResult(makeClient(FakeHTTP(.sse(reply))).streamWithContentBlocks(request))
            #expect(error as? ClaudeError == .malformedStream)
            // Of a streamed input, that a call had begun.
            #expect(events.allSatisfy { $0 == .callStarted(name: "n", toolset: nil) })
        }
        // Without the blocks, whoever reads the input decodes it.
        let (events, error) = await collectResult(makeClient(FakeHTTP(.sse(toolReply(streamed: nested(depth))))).stream(request))
        #expect(error as? ClaudeError == .malformedStream && events.isEmpty)
    }

    @Test("nor in UTF-16, which the decoder reads too and where half a letter looks like a quote")
    func tooDeepInUTF16() async {
        let utf16 = (#"{"a":"∀","b":"# + nested(500) + "}").data(using: .utf16LittleEndian)!
        let (events, error) = await collectResult(makeClient(FakeHTTP(.sse(toolReply(streamed: String(decoding: utf16, as: UTF8.self))))).streamWithContentBlocks(request))
        #expect(error as? ClaudeError == .malformedStream && events == [.callStarted(name: "n", toolset: nil)])
    }

    @Test("an error body nested without end is an error like any other")
    func deepErrorBody() async {
        for depth in [500, 30_000] {
            let body = #"{"type":"error","detail":\#(nested(depth)),"error":{"type":"api_error","message":"m"}}"#
            let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 500, body: body))).stream(request))
            #expect(error is ClaudeError)
        }
    }

    @Test("at the limit it passes, and brackets inside a string are text")
    func deepEnough() async throws {
        let text = String(repeating: "[{", count: 300) + #"\"[[ \\"#
        let input = #"{"a":\#(nested(63)),"text":"\#(text)"}"#
        let events = try await collect(makeClient(FakeHTTP(.sse(toolReply(streamed: input)))).streamWithContentBlocks(request))
        #expect(events.contains(.event(.toolUse(id: "t1", name: "n", inputJSON: input))))
        let block = try #require(events.compactMap { if case .contentBlock(let block) = $0 { block } else { nil } }.first)
        #expect(block["input"]?["text"]?.stringValue == String(repeating: "[{", count: 300) + #""[[ \"#)
    }

    @Test("what the app itself sends is far from the limit")
    func ownDepth() throws {
        func depth(_ value: JSONValue) -> Int {
            switch value {
            case .object(let fields): 1 + (fields.values.map(depth).max() ?? 0)
            case .array(let items): 1 + (items.map(depth).max() ?? 0)
            default: 0
            }
        }
        for tools in [PlannerPrompt.tools, PlannerPrompt.guideTools] {
            #expect(depth(.array(tools)) <= JSONValue.maxDepth / 4)
        }
    }

    // MARK: Size

    @Test("an event past its limit ends the stream, in one line, in many, or in one piece")
    func eventTooLong() {
        let line = "data: " + String(repeating: "a", count: 93) + "\n"
        for chunks in [[String(repeating: "a", count: 1_001)], Array(repeating: line, count: 11), [String(repeating: line, count: 11) + "\n"]] {
            var parser = SSEParser(maxEventBytes: 1_000)
            #expect(throws: ClaudeError.malformedStream) { for chunk in chunks { _ = try parser.feed(Data(chunk.utf8)) } }
        }
        // Each event has the whole limit to itself.
        var parser = SSEParser(maxEventBytes: 1_000)
        #expect(throws: Never.self) { for _ in 0..<5 { _ = try parser.feed(Data((String(repeating: line, count: 9) + "\n").utf8)) } }
    }

    @Test("a reply past its limit ends the stream, however small its events")
    func replyTooLong() {
        var parser = SSEParser(maxReplyBytes: 1_000)
        #expect(throws: ClaudeError.malformedStream) { for _ in 0..<100 { _ = try parser.feed(Data(SSE.ping.utf8)) } }
    }

    @Test("the limits: 16 MB for an event, 64 MB for a reply")
    func limits() {
        #expect(SSEParser.maxEventBytes == 16 * 1024 * 1024 && SSEParser.maxReplyBytes == 64 * 1024 * 1024)
    }

    @Test("the client gives up on a line that never ends, and closes the connection", .timeLimit(.minutes(1)))
    func endlessLine() async {
        var response = FakeResponse.open(SSE.messageStart() + SSE.textBlockStart() + SSE.textDelta("x"))
        response.chunks += Array(repeating: Data(repeating: 0x61, count: 1 << 20), count: 17)
        let http = FakeHTTP(response)
        let (events, error) = await collectResult(makeClient(http).stream(request))
        #expect(events == [.textDelta("x")])
        #expect(error as? ClaudeError == .malformedStream)
        #expect(http.cancelledBodies == 1)
    }
}
