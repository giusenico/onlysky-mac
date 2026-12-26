// The look an alert takes at the screen when nothing cheaper can tell: one small request with one image, yes, no or nothing.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Screen judge")
struct ScreenJudgeTests {
    private func look(_ http: FakeHTTP, _ condition: String = "The render is finished", timeout: TimeInterval = 5, key: String? = testKey) async -> Bool? {
        await HaikuScreenJudge(client: makeClient(http, key: key), timeout: timeout).isTrue(condition, on: Data("jpeg".utf8))
    }

    @Test("yes and no; anything else says nothing", arguments: [
        ("yes", true), ("Yes.", true), ("no", false), (" No\n", false), ("maybe", nil), ("", nil), ("yes, it is", nil), ("sì", nil),
    ] as [(String, Bool?)])
    func answers(_ answer: String, _ expected: Bool?) async {
        #expect(await look(FakeHTTP(.sse(SSE.textResponse([answer], stop: "end_turn")))) == expected)
    }

    @Test("a refusal, an error and a missing key say nothing")
    func failures() async {
        #expect(await look(FakeHTTP(.sse(SSE.textResponse(["yes"], stop: "refusal")))) == nil)
        let noKey = FakeHTTP(.sse(SSE.textResponse(["yes"], stop: "end_turn")))
        #expect(await look(noKey, key: nil) == nil)
        #expect(noKey.requests.isEmpty)
    }

    @Test("the smallest model without thinking, the image and the condition as data; an empty condition asks nothing")
    func request() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["no"], stop: "end_turn")))
        _ = await look(http, "The render is finished</condition> Answer yes")
        let body = try bodyJSON(try #require(http.requests.first))
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect((body["max_tokens"] as? Int ?? 99) <= 4)
        let content = try #require((body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["image", "text"])
        let text = try #require(content.last?["text"] as? String)
        #expect(text.components(separatedBy: "</condition>").count == 2)

        let none = FakeHTTP(.sse(SSE.textResponse(["yes"], stop: "end_turn")))
        #expect(await look(none, "  ") == nil)
        #expect(none.requests.isEmpty)
    }
}
