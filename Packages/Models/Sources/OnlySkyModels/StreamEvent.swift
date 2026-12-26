// OnlySkyModels — events of a streamed Messages API response, and the state machine that builds them
// from SSE events. Event shapes verified on https://platform.claude.com/docs/en/build-with-claude/streaming.
import Foundation
import OnlySkyContract

public enum StreamEvent: Equatable, Sendable {
    /// A piece of the visible answer, as soon as it arrives.
    case textDelta(String)
    /// A complete client tool call (its input JSON assembled from `input_json_delta` parts).
    case toolUse(id: String, name: String, inputJSON: String)
    /// Final token usage, emitted once just before `stop`.
    case usage(Usage)
    /// `stop_reason` of the message: `end_turn`, `max_tokens`, `tool_use`, `refusal`, …
    case stop(reason: String)
}

/// One event of `ClaudeClient.streamWithContentBlocks(_:)`: every `StreamEvent` of `stream(_:)`, in the
/// same order, plus the start of each tool call and each content block of the response once it is complete.
public enum ResponseStreamEvent: Equatable, Sendable {
    case event(StreamEvent)
    /// The model has begun to write a client tool call: its name and `toolset_name`, before any of its input. Only a hint of what
    /// is coming: the call is there with its `contentBlock`, or never if the stream is cut.
    case callStarted(name: String, toolset: String?)
    /// A complete assistant content block exactly as the API built it: `text`, `tool_use` (full `input`,
    /// `toolset_name` and any other field it carries), `thinking` with its `signature`,
    /// `redacted_thinking`, or a block type this code does not know. Emitted right after the events of
    /// the SSE event that completed it (`content_block_stop`), in content order. A block whose stream was
    /// cut before its stop is never emitted.
    case contentBlock(JSONValue)
}

/// Turns SSE events into `StreamEvent`s. Unknown event types and content blocks are ignored
/// (the API may add new ones); a known event whose JSON does not decode is `malformedStream`.
struct StreamAssembler {
    private(set) var isComplete = false
    private var sawMessageStart = false
    private var model: String
    private var inputTokens = 0
    private var cacheReadTokens = 0
    private var cacheWriteTokens = 0
    private var cacheWriteHourTokens = 0
    private var outputTokens = 0
    private var stopReason: String?
    private var toolBlocks: [Int: ToolBlock] = [:]
    private let scrubber: Scrubber
    /// Off unless asked for: then `content_block_*` events are also read as raw JSON (see `RawBlock`).
    private let capturesBlocks: Bool
    private var openBlocks: [Int: RawBlock] = [:]
    private var completedBlocks: [JSONValue] = []
    private var startedCalls: [(name: String, toolset: String?)] = []

    private struct ToolBlock {
        let id: String
        let name: String
        var json = ""
    }

    init(requestModel: String, scrubber: Scrubber, capturesBlocks: Bool = false) {
        model = requestModel
        self.scrubber = scrubber
        self.capturesBlocks = capturesBlocks
    }

    /// Blocks completed since the last call, in content order (always empty unless `capturesBlocks`).
    mutating func takeCompletedBlocks() -> [JSONValue] {
        defer { completedBlocks = [] }
        return completedBlocks
    }

    /// Tool calls begun since the last call (always empty unless `capturesBlocks`).
    mutating func takeStartedCalls() -> [(name: String, toolset: String?)] {
        defer { startedCalls = [] }
        return startedCalls
    }

    var usage: Usage {
        Usage(
            model: model,
            inputTokens: inputTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            cacheWriteHourTokens: cacheWriteHourTokens,
            outputTokens: outputTokens
        )
    }

    /// Usage known so far, once the message has started (input tokens are billed from then on).
    var partialUsage: Usage? {
        sawMessageStart ? usage : nil
    }

    mutating func handle(_ event: SSEEvent) throws -> [StreamEvent] {
        guard !isComplete else { return [] }
        guard !JSONValue.isTooDeep(event.data) else { throw ClaudeError.malformedStream }
        let data = Data(event.data.utf8)
        let name = event.event ?? (try? JSONDecoder().decode(TypeOnly.self, from: data))?.type
        switch name {
        case "message_start":
            let payload = try decode(MessageStartPayload.self, data)
            sawMessageStart = true
            if let model = payload.message.model, !model.isEmpty { self.model = model }
            if let usage = payload.message.usage { merge(usage) }
            return []
        case "content_block_start":
            let payload = try decode(ContentBlockStartPayload.self, data)
            if payload.contentBlock.type == "tool_use", let id = payload.contentBlock.id, let name = payload.contentBlock.name {
                toolBlocks[payload.index] = ToolBlock(id: id, name: name)
            }
            if capturesBlocks, case .object(let fields) = try decode(RawBlockStartPayload.self, data).contentBlock {
                openBlocks[payload.index] = RawBlock(fields: fields)
                if let name = toolBlocks[payload.index]?.name { startedCalls.append((name, fields["toolset_name"]?.stringValue)) }
            }
            return []
        case "content_block_delta":
            let payload = try decode(ContentBlockDeltaPayload.self, data)
            if capturesBlocks, openBlocks[payload.index] != nil {
                let delta = try decode(RawDeltaPayload.self, data).delta
                openBlocks[payload.index]?.apply(delta)
            }
            switch payload.delta.type {
            case "text_delta":
                guard let text = payload.delta.text, !text.isEmpty else { return [] }
                return [.textDelta(text)]
            case "input_json_delta":
                if let part = payload.delta.partialJSON { toolBlocks[payload.index]?.json += part }
                return []
            default:
                return [] // thinking_delta, signature_delta, citations_delta, future types
            }
        case "content_block_stop":
            let payload = try decode(ContentBlockStopPayload.self, data)
            let (raw, tool) = (openBlocks.removeValue(forKey: payload.index), toolBlocks.removeValue(forKey: payload.index))
            // The input is JSON inside JSON: whole only now, and decoded here and by whoever takes the call.
            guard !JSONValue.isTooDeep(raw?.inputJSON ?? tool?.json ?? "") else { throw ClaudeError.malformedStream }
            if let raw { completedBlocks.append(raw.value) }
            guard let block = tool else { return [] }
            return [.toolUse(id: block.id, name: block.name, inputJSON: block.json.isEmpty ? "{}" : block.json)]
        case "message_delta":
            let payload = try decode(MessageDeltaPayload.self, data)
            if let reason = payload.delta?.stopReason { stopReason = reason }
            if let usage = payload.usage { merge(usage) }
            return []
        case "message_stop":
            isComplete = true
            return [.usage(usage), .stop(reason: stopReason ?? "unknown")]
        case "error":
            let payload = try decode(ErrorPayload.self, data)
            throw streamError(type: payload.error.type, message: payload.error.message ?? "")
        default:
            return [] // ping and event types added after this code was written
        }
    }

    /// Usage counts in `message_delta` are cumulative: a present field replaces the earlier value. One below zero is none.
    private mutating func merge(_ usage: UsagePayload) {
        if let value = usage.inputTokens { inputTokens = max(0, value) }
        if let value = usage.cacheReadInputTokens { cacheReadTokens = max(0, value) }
        if let value = usage.cacheCreationInputTokens { cacheWriteTokens = max(0, value) }
        if let value = usage.cacheCreation?.hourTokens { cacheWriteHourTokens = max(0, value) }
        if let value = usage.outputTokens { outputTokens = max(0, value) }
    }

    /// Error events map to the case of their nominal HTTP status (`overloaded_error` is a 529); the
    /// others keep the API's detail in `.api`.
    private func streamError(type: String, message: String) -> ClaudeError {
        let status: Int
        switch type {
        case "overloaded_error": return .overloaded
        case "rate_limit_error": return .rateLimited(retryAfter: nil)
        case "authentication_error": return .unauthorized
        case "invalid_request_error": status = 400
        case "billing_error": status = 402
        case "permission_error": status = 403
        case "not_found_error": status = 404
        case "request_too_large": status = 413
        case "api_error": status = 500
        case "timeout_error": status = 504
        default: return .transport(scrubber.clean("stream error \(type): \(message)"))
        }
        return .api(status: status, type: type, message: message, scrubber: scrubber)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw ClaudeError.malformedStream
        }
    }
}

// MARK: - Raw content blocks

/// One content block being assembled from its `content_block_start` object and its deltas, the way the
/// docs describe them: `text_delta` appends to `text`, `thinking_delta` to `thinking`, `signature_delta`
/// sets `signature` (sent once, just before the stop), `citations_delta` appends to `citations`, and the
/// `input_json_delta` parts are joined and parsed into `input` at the stop (an empty or unparsable input
/// keeps the start's value, so the block is always valid JSON). Blocks that arrive whole
/// (`redacted_thinking`, server tool results) keep their start object. Unknown delta types are ignored.
private struct RawBlock {
    var fields: [String: JSONValue]
    var inputJSON = ""

    mutating func apply(_ delta: [String: JSONValue]) {
        switch delta["type"]?.stringValue {
        case "text_delta": append(delta["text"], to: "text")
        case "thinking_delta": append(delta["thinking"], to: "thinking")
        case "signature_delta": if let signature = delta["signature"] { fields["signature"] = signature }
        case "input_json_delta": inputJSON += delta["partial_json"]?.stringValue ?? ""
        case "citations_delta":
            guard let citation = delta["citation"] else { return }
            if case .array(let list) = fields["citations"] ?? .null {
                fields["citations"] = .array(list + [citation])
            } else {
                fields["citations"] = .array([citation])
            }
        default: return
        }
    }

    private mutating func append(_ part: JSONValue?, to key: String) {
        guard let part = part?.stringValue else { return }
        fields[key] = .string((fields[key]?.stringValue ?? "") + part)
    }

    var value: JSONValue {
        var result = fields
        if !inputJSON.isEmpty, let input = try? JSONDecoder().decode(JSONValue.self, from: Data(inputJSON.utf8)) {
            result["input"] = input
        }
        return .object(result)
    }
}

// MARK: - Wire payloads (only the fields this client reads)

private struct TypeOnly: Decodable {
    let type: String
}

struct UsagePayload: Decodable {
    let inputTokens: Int?
    let outputTokens: Int?
    let cacheCreationInputTokens: Int?
    let cacheReadInputTokens: Int?
    let cacheCreation: CacheCreation?

    /// How long what was written lasts.
    struct CacheCreation: Decodable {
        let hourTokens: Int?
        private enum CodingKeys: String, CodingKey { case hourTokens = "ephemeral_1h_input_tokens" }
    }

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheCreation = "cache_creation"
    }
}

private struct MessageStartPayload: Decodable {
    struct Message: Decodable {
        let model: String?
        let usage: UsagePayload?
    }

    let message: Message
}

private struct ContentBlockStartPayload: Decodable {
    struct Block: Decodable {
        let type: String
        let id: String?
        let name: String?
    }

    let index: Int
    let contentBlock: Block

    private enum CodingKeys: String, CodingKey {
        case index
        case contentBlock = "content_block"
    }
}

/// The whole `content_block` object, only read when blocks are captured.
private struct RawBlockStartPayload: Decodable {
    let contentBlock: JSONValue

    private enum CodingKeys: String, CodingKey {
        case contentBlock = "content_block"
    }
}

/// The whole `delta` object, only read when blocks are captured.
private struct RawDeltaPayload: Decodable {
    let delta: [String: JSONValue]
}

private struct ContentBlockDeltaPayload: Decodable {
    struct Delta: Decodable {
        let type: String
        let text: String?
        let partialJSON: String?

        private enum CodingKeys: String, CodingKey {
            case type, text
            case partialJSON = "partial_json"
        }
    }

    let index: Int
    let delta: Delta
}

private struct ContentBlockStopPayload: Decodable {
    let index: Int
}

private struct MessageDeltaPayload: Decodable {
    struct Delta: Decodable {
        let stopReason: String?

        private enum CodingKeys: String, CodingKey {
            case stopReason = "stop_reason"
        }
    }

    let delta: Delta?
    let usage: UsagePayload?
}

struct ErrorPayload: Decodable {
    struct Body: Decodable {
        let type: String
        let message: String?
    }

    let error: Body
}
