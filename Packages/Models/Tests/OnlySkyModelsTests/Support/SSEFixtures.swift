// Hand-written SSE fixtures in the documented Messages streaming format
// (https://platform.claude.com/docs/en/build-with-claude/streaming).
import Foundation

enum SSE {
    static func event(_ name: String, _ json: String) -> String {
        "event: \(name)\ndata: \(json)\n\n"
    }

    static func jsonString(_ text: String) -> String {
        let data = try! JSONEncoder().encode(text)
        return String(decoding: data, as: UTF8.self)
    }

    static func messageStart(
        model: String = "claude-haiku-5-5",
        input: Int = 25,
        cacheRead: Int = 0,
        cacheWrite: Int = 0,
        cacheWriteHour: Int? = nil,
        output: Int = 1
    ) -> String {
        let creation = cacheWriteHour.map {
            #""cache_creation":{"ephemeral_5m_input_tokens":\#(cacheWrite - $0),"ephemeral_1h_input_tokens":\#($0)},"#
        } ?? ""
        return event("message_start", """
        {"type":"message_start","message":{"id":"msg_test","type":"message","role":"assistant","content":[],\
        "model":"\(model)","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":\(input),\
        "cache_creation_input_tokens":\(cacheWrite),"cache_read_input_tokens":\(cacheRead),\(creation)"output_tokens":\(output)}}}
        """)
    }

    static func textBlockStart(index: Int = 0) -> String {
        event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"text","text":""}}"#)
    }

    static func thinkingBlockStart(index: Int = 0) -> String {
        event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"thinking","thinking":"","signature":""}}"#)
    }

    static func thinkingDelta(index: Int = 0) -> String {
        event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"thinking_delta","thinking":""}}"#)
    }

    static func textDelta(_ text: String, index: Int = 0) -> String {
        event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"text_delta","text":\#(jsonString(text))}}"#)
    }

    static func toolUseStart(id: String, name: String, index: Int) -> String {
        event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":{}}}"#)
    }

    static func inputJSONDelta(_ partial: String, index: Int) -> String {
        event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"input_json_delta","partial_json":\#(jsonString(partial))}}"#)
    }

    static func blockStop(index: Int = 0) -> String {
        event("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#)
    }

    static func messageDelta(stop: String = "end_turn", output: Int) -> String {
        event("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"\#(stop)","stop_sequence":null},"usage":{"output_tokens":\#(output)}}"#)
    }

    static let messageStop = event("message_stop", #"{"type":"message_stop"}"#)

    static let ping = event("ping", #"{"type": "ping"}"#)

    static func error(type: String, message: String) -> String {
        event("error", #"{"type":"error","error":{"type":"\#(type)","message":\#(jsonString(message))}}"#)
    }

    /// A complete text response: start, one text block with `deltas`, stop.
    static func textResponse(
        _ deltas: [String],
        model: String = "claude-haiku-5-5",
        input: Int = 25,
        cacheRead: Int = 0,
        cacheWrite: Int = 0,
        output: Int = 7,
        stop: String = "end_turn"
    ) -> String {
        messageStart(model: model, input: input, cacheRead: cacheRead, cacheWrite: cacheWrite)
            + textBlockStart()
            + ping
            + deltas.map { textDelta($0) }.joined()
            + blockStop()
            + messageDelta(stop: stop, output: output)
            + messageStop
    }
}
