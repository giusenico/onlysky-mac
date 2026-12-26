import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Planner conversation: screenshot history and cache points")
struct PlannerConversationTests {
    private func conversation(screenshots: Int) -> PlannerConversation {
        var conversation = PlannerConversation()
        conversation.appendUser([.text("goal"), .image(base64: "img-1")])
        for number in 2...max(2, screenshots) where number <= screenshots {
            conversation.appendAssistant([.toolUse(id: "t\(number)", name: "key", input: ["text": "Tab"], toolset: "computer")])
            conversation.appendUser([
                .toolResult(toolUseID: "t\(number)", toolset: "computer", content: [.text("OK"), .image(base64: "img-\(number)")], isError: false),
            ])
        }
        return conversation
    }

    private func images(_ messages: [MessageRequest.Message]) throws -> [String] {
        let data = try MessageRequest.encoder.encode(MessageRequest(model: "m", maxTokens: 1, messages: messages))
        let request = SentRequest(json: try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]))
        return request.imageData
    }

    /// Rendered messages with every cache_control marker removed (markers are not part of the cached prefix).
    private func unmarked(_ messages: ArraySlice<MessageRequest.Message>) -> [MessageRequest.Message] {
        messages.map { message in
            MessageRequest.Message(role: message.role, content: message.content.map { block in
                guard case .raw(.object(var object)) = block else { return block }
                object["cache_control"] = nil
                return .raw(.object(object))
            })
        }
    }

    private func placeholders(_ messages: [MessageRequest.Message]) throws -> Int {
        let data = try MessageRequest.encoder.encode(MessageRequest(model: "m", maxTokens: 1, messages: messages))
        return String(decoding: data, as: UTF8.self).components(separatedBy: PlannerConversation.prunedPlaceholder).count - 1
    }

    @Test("the schedule's two numbers are named constants: up to 6 screenshots, 3 left after a prune")
    func constants() {
        #expect(PlannerConversation.maxScreenshots == 6)
        #expect(PlannerConversation.keepAfterPrune == 3)
    }

    @Test("up to 6 screenshots: none replaced")
    func keepsUpToSix() throws {
        let rendered = conversation(screenshots: 6).render()
        #expect(try images(rendered) == (1...6).map { "img-\($0)" })
        #expect(try placeholders(rendered) == 0)
    }

    @Test("the 7th screenshot replaces the oldest 4 in one step: exactly 3 remain")
    func seventhPrunesToThree() throws {
        let rendered = conversation(screenshots: 7).render()
        #expect(try images(rendered) == ["img-5", "img-6", "img-7"])
        #expect(try placeholders(rendered) == 4)
        // The first user message keeps its text and gets the placeholder instead of the image.
        #expect(rendered[0].content.count == 2)
    }

    @Test("between prunes nothing more is replaced; the next prune comes when a 7th would be kept again", arguments: [
        (8, 5...8), (9, 5...9), (10, 5...10), (11, 9...11), (14, 9...14), (15, 13...15),
    ])
    func betweenPrunes(screenshots: Int, kept: ClosedRange<Int>) throws {
        let rendered = conversation(screenshots: screenshots).render()
        #expect(try images(rendered) == kept.map { "img-\($0)" })
        #expect(try placeholders(rendered) == kept.lowerBound - 1)
    }

    @Test("several screenshots in one turn past the limit still leave exactly 3")
    func severalInOneTurn() throws {
        var conversation = conversation(screenshots: 6)
        conversation.appendAssistant([.toolUse(id: "t7", name: "screenshot", input: [:], toolset: "computer")])
        conversation.appendUser([
            .toolResult(toolUseID: "t7", toolset: "computer", content: [.image(base64: "img-7")], isError: false),
            .toolResult(toolUseID: "t8", toolset: "computer", content: [.text("OK"), .image(base64: "img-8")], isError: false),
        ])
        #expect(try images(conversation.render()) == ["img-6", "img-7", "img-8"])
    }

    /// (message index, block index) of every block carrying cache_control.
    private func cacheMarks(_ messages: [MessageRequest.Message]) -> [[Int]] {
        var marks: [[Int]] = []
        for (messageIndex, message) in messages.enumerated() {
            for (blockIndex, block) in message.content.enumerated() {
                if case .raw(.object(let object)) = block, object["cache_control"] == ["type": "ephemeral"] {
                    marks.append([messageIndex, blockIndex])
                }
            }
        }
        return marks
    }

    /// Screenshots so far, and where the cache points are. Image n (n ≥ 2) is in the tool_result message at index 2(n−1); image 1 is in
    /// message 0.
    private static let expectedMarks: [(Int, [[Int]])] = [
        (1, [[0, 1]]),
        (2, [[0, 1], [2, 0]]),
        (6, [[8, 0], [10, 0]]),
        (7, [[6, 0], [12, 0]]),            // first prune: images 1–4, image 4 in message 6
        (8, [[6, 0], [12, 0], [14, 0]]),
        (10, [[6, 0], [16, 0], [18, 0]]),
        (11, [[6, 0], [14, 0], [20, 0]]),  // second prune: images 5–8, image 8 in message 14
        (12, [[14, 0], [20, 0], [22, 0]]), // what the first prune cached is not looked for any more
        (14, [[14, 0], [24, 0], [26, 0]]),
        (15, [[14, 0], [22, 0], [28, 0]]), // third prune: images 9–12
    ]

    @Test("cache points: the end of the conversation, plus the end of the previous request and of the last prune, or in the request of a prune the ends of the last two", arguments: expectedMarks)
    func cachePoints(screenshots: Int, marks: [[Int]]) {
        #expect(cacheMarks(conversation(screenshots: screenshots).render()) == marks)
    }

    /// The end of each position the API looks back through, 20 from a cache point, that one included (prompt-caching docs): a block, or
    /// a run of tool_use or of tool_result.
    private func positions(_ messages: [MessageRequest.Message]) -> [[Int]] {
        var (ends, last): ([[Int]], String?) = ([], nil)
        for (messageIndex, message) in messages.enumerated() {
            for (blockIndex, block) in message.content.enumerated() {
                guard case .raw(let value) = block else { continue }
                let type = value["type"]?.stringValue
                if type == last, type == "tool_use" || type == "tool_result" { ends.removeLast() }
                ends.append([messageIndex, blockIndex])
                last = type
            }
        }
        return ends
    }

    @Test("however many calls a response has, each with a thinking block before it, the next request finds what the one before cached", arguments: [1, 9, 10, 12, 40])
    func foundAfterManyCalls(calls: Int) throws {
        var conversation = conversation(screenshots: 3)
        let before = conversation.render()
        conversation.appendAssistant((1...calls).flatMap { (call: Int) -> [PlannerBlock] in
            [.raw(["type": "thinking", "thinking": "", "signature": .string("s\(call)")]),
             .toolUse(id: "c\(call)", name: "key", input: ["text": "Tab"], toolset: "computer")]
        })
        conversation.appendUser((1...calls).map { .toolResult(toolUseID: "c\($0)", toolset: "computer", content: [.text("OK")], isError: false) })
        let after = conversation.render()
        #expect(unmarked(after[0..<before.count]) == unmarked(before[...]))
        let ends = positions(after)
        let marked = try #require(cacheMarks(before).last)
        let cached = try #require(ends.firstIndex(of: marked))
        let found = cacheMarks(after).compactMap { ends.firstIndex(of: $0) }.contains { (end: Int) in cached <= end && end - cached < 20 }
        #expect(found)
    }

    @Test("between prunes each request repeats the previous one unchanged (cache markers aside), so the cache is read up to the previous turn")
    func prefixStableBetweenPrunes() {
        for screenshots in 1..<20 where ![6, 10, 14, 18].contains(screenshots) {
            let current = conversation(screenshots: screenshots).render()
            let next = conversation(screenshots: screenshots + 1).render()
            #expect(unmarked(current[...]) == unmarked(next[0..<current.count]), "\(screenshots) → \(screenshots + 1)")
        }
    }

    @Test("at a prune, the prefix up to the previous prune's cache point is unchanged and still marked, so it is read back")
    func prefixStableAcrossPrune() throws {
        for screenshots in [10, 14, 18] {
            let before = conversation(screenshots: screenshots).render()
            let after = conversation(screenshots: screenshots + 1).render()
            let marks = cacheMarks(before)
            try #require(marks.count >= 2, "no previous prune's cache point before screenshot \(screenshots + 1)")
            let boundary = marks[0][0]
            #expect(cacheMarks(after).contains([boundary, 0]), "\(screenshots) → \(screenshots + 1)")
            #expect(unmarked(before[0...boundary]) == unmarked(after[0...boundary]), "\(screenshots) → \(screenshots + 1)")
        }
    }

    @Test("member tool_use and tool_result echo toolset_name; a non-member does not")
    func toolsetName() throws {
        var conversation = PlannerConversation()
        conversation.appendUser([.text("goal")])
        conversation.appendAssistant([
            .text("Apro il menu."),
            .toolUse(id: "a", name: "left_click", input: ["coordinate": [1, 2]], toolset: "computer"),
            .toolUse(id: "b", name: "ask_user", input: ["question": "?"], toolset: nil),
        ])
        conversation.appendUser([
            .toolResult(toolUseID: "a", toolset: "computer", content: [.text("OK")], isError: false),
            .toolResult(toolUseID: "b", toolset: nil, content: [.text("no")], isError: true),
        ])
        let data = try MessageRequest.encoder.encode(MessageRequest(model: "m", maxTokens: 1, messages: conversation.render()))
        let request = SentRequest(json: try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]))
        let assistant = request.content(1)
        #expect(assistant.map { $0["type"] as? String } == ["text", "tool_use", "tool_use"])
        #expect(assistant[1]["toolset_name"] as? String == "computer")
        #expect(assistant[2]["toolset_name"] == nil)
        let results = request.content(2)
        #expect(results[0]["toolset_name"] as? String == "computer")
        #expect(results[0]["is_error"] == nil)
        #expect(results[1]["toolset_name"] == nil)
        #expect(results[1]["is_error"] as? Bool == true)
    }
}
