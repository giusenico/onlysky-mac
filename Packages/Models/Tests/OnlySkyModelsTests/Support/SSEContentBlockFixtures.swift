// SSE fixtures for complete content blocks: thinking signatures, redacted thinking, tool calls of a
// client toolset. Shapes from https://platform.claude.com/docs/en/build-with-claude/streaming.
import Foundation

extension SSE {
    /// A signature with characters JSON may escape ("/", "+", "=").
    static let sampleSignature = "EqQBCgIYAhIM1gbcDa9GJwZA2b3hGgxBdjrk+/zLoky3dl1pkiMOYds/9w=="

    static func signatureDelta(_ signature: String, index: Int) -> String {
        event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"signature_delta","signature":\#(jsonString(signature))}}"#)
    }

    static func thinkingTextDelta(_ text: String, index: Int) -> String {
        event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"thinking_delta","thinking":\#(jsonString(text))}}"#)
    }

    /// A complete thinking block: start, one thinking delta (empty by default, as with display "omitted"), signature, stop.
    static func thinkingBlock(index: Int, text: String = "", signature: String = sampleSignature) -> String {
        thinkingBlockStart(index: index) + thinkingTextDelta(text, index: index) + signatureDelta(signature, index: index) + blockStop(index: index)
    }

    /// `redacted_thinking` arrives whole in its start event.
    static func redactedThinkingBlock(index: Int, data: String) -> String {
        event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"redacted_thinking","data":\#(jsonString(data))}}"#)
            + blockStop(index: index)
    }

    /// A tool_use block of a client toolset member, its input split into `parts` deltas.
    static func toolsetToolUse(id: String, name: String, input: String, index: Int, toolset: String = "computer", parts: Int = 2) -> String {
        let start = event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"\#(id)","name":"\#(name)","toolset_name":"\#(toolset)","input":{}}}"#)
        let size = max(1, input.count / max(1, parts))
        var deltas = ""
        var rest = Substring(input)
        while !rest.isEmpty {
            deltas += inputJSONDelta(String(rest.prefix(size)), index: index)
            rest = rest.dropFirst(size)
        }
        return start + deltas + blockStop(index: index)
    }
}
