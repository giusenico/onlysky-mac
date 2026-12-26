import Foundation
import Testing
@testable import OnlySkyModels

@Suite("Message request encoding")
struct MessageRequestTests {
    private func json(_ request: MessageRequest) throws -> [String: Any] {
        let data = try MessageRequest.encoder.encode(request)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("snake_case wire names, system blocks with a cache breakpoint, effort inside output_config")
    func wireShape() throws {
        let request = MessageRequest(
            model: "claude-haiku-5-5",
            maxTokens: 300,
            system: [.init("rules", cacheBreakpoint: true)],
            messages: [.user("scorri giù")],
            effort: .low,
            thinking: .disabled
        )
        let body = try json(request)
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect(body["max_tokens"] as? Int == 300)
        #expect(body["stream"] as? Bool == true)
        let system = try #require(body["system"] as? [[String: Any]])
        #expect(system.count == 1)
        #expect(system[0]["type"] as? String == "text")
        #expect(system[0]["text"] as? String == "rules")
        #expect((system[0]["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect((body["thinking"] as? [String: Any])?["type"] as? String == "disabled")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages[0]["role"] as? String == "user")
        let content = try #require(messages[0]["content"] as? [[String: Any]])
        #expect(content[0]["type"] as? String == "text")
        #expect(content[0]["text"] as? String == "scorri giù")
        #expect(content[0]["cache_control"] == nil)
        #expect(body["tools"] == nil)
    }

    @Test("a system block that lasts an hour says so; one that lasts 5 minutes says nothing of it")
    func cacheLifetime() throws {
        let blocks: [MessageRequest.SystemBlock] = [.init("a", cacheBreakpoint: true, lastsAnHour: true), .init("b", cacheBreakpoint: true), .init("c", lastsAnHour: true)]
        let system = try #require(try json(MessageRequest(model: "m", maxTokens: 1, system: blocks, messages: [.user("x")]))["system"] as? [[String: Any]])
        #expect(system[0]["cache_control"] as? [String: String] == ["type": "ephemeral", "ttl": "1h"])
        #expect(system[1]["cache_control"] as? [String: String] == ["type": "ephemeral"])
        #expect(system[2]["cache_control"] == nil)
    }

    @Test("optional fields are omitted when unset")
    func omittedFields() throws {
        let body = try json(MessageRequest(model: "m", maxTokens: 1, messages: [.user("x")]))
        #expect(body["system"] == nil)
        #expect(body["output_config"] == nil)
        #expect(body["thinking"] == nil)
        #expect(body["tools"] == nil)
    }

    @Test("thinking variants use the documented type strings")
    func thinkingVariants() throws {
        for (thinking, type) in [(MessageRequest.Thinking.adaptive, "adaptive"), (.disabled, "disabled"), (.betweenTools, "between_tools")] {
            let body = try json(MessageRequest(model: "m", maxTokens: 1, messages: [.user("x")], thinking: thinking))
            #expect((body["thinking"] as? [String: Any])?["type"] as? String == type)
        }
    }

    @Test("image, tool_result and raw content blocks")
    func contentBlocks() throws {
        let message = MessageRequest.Message(role: .user, content: [
            .image(mediaType: "image/jpeg", base64Data: "AAAA"),
            .toolResult(toolUseID: "toolu_1", content: [.text("ok")], isError: true),
            .raw(["type": "text", "text": "raw block"]),
        ])
        let body = try json(MessageRequest(model: "m", maxTokens: 1, messages: [message]))
        let content = try #require((body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        #expect(content[0]["type"] as? String == "image")
        let source = try #require(content[0]["source"] as? [String: Any])
        #expect(source["type"] as? String == "base64")
        #expect(source["media_type"] as? String == "image/jpeg")
        #expect(source["data"] as? String == "AAAA")
        #expect(content[1]["type"] as? String == "tool_result")
        #expect(content[1]["tool_use_id"] as? String == "toolu_1")
        #expect(content[1]["is_error"] as? Bool == true)
        #expect(content[2]["text"] as? String == "raw block")
    }

    @Test("tools are passed through as opaque JSON, integers stay integers")
    func opaqueTools() throws {
        let tool: JSONValue = ["type": "computer_toolset_20260801", "name": "computer", "display_width_px": 1280, "scale": 0.5, "enabled": true]
        let request = MessageRequest(model: "m", maxTokens: 1, messages: [.user("x")], tools: [tool])
        let text = String(decoding: try MessageRequest.encoder.encode(request), as: UTF8.self)
        #expect(text.contains(#""display_width_px":1280"#))
        #expect(text.contains(#""scale":0.5"#))
        let tools = try #require(try json(request)["tools"] as? [[String: Any]])
        #expect(tools[0]["type"] as? String == "computer_toolset_20260801")
    }

    @Test("encoding is byte-stable (sorted keys) so the cached prefix matches across turns")
    func byteStable() throws {
        let tool: JSONValue = ["b": 1, "a": ["z": true, "y": nil]]
        let request = MessageRequest(model: "m", maxTokens: 1, system: [.init("s", cacheBreakpoint: true)], messages: [.user("x")], tools: [tool])
        let first = try MessageRequest.encoder.encode(request)
        let second = try MessageRequest.encoder.encode(request)
        #expect(first == second)
        let text = String(decoding: first, as: UTF8.self)
        #expect(text.range(of: #""a":"#)!.lowerBound < text.range(of: #""b":"#)!.lowerBound)
    }
}
