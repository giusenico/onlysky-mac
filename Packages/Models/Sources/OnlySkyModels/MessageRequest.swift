// OnlySkyModels — the part of the Messages API request (POST /v1/messages) that this project uses.
// Wire format verified on https://platform.claude.com/docs/en/api/messages/create (December 2026).
import Foundation

public struct MessageRequest: Encodable, Equatable, Sendable {
    /// A top-level system text block; `cacheBreakpoint` adds `cache_control: {"type": "ephemeral"}`
    /// (5-minute cache) so everything up to and including this block can be read from the prompt cache. `lastsAnHour`: with
    /// `"ttl": "1h"`, for what is asked again after minutes of silence (https://platform.claude.com/docs/en/build-with-claude/prompt-caching:
    /// the write costs more, each read starts the hour again, and breakpoints that last 5 minutes come after it).
    public struct SystemBlock: Encodable, Equatable, Sendable {
        public var text: String
        public var cacheBreakpoint: Bool
        public var lastsAnHour: Bool

        public init(_ text: String, cacheBreakpoint: Bool = false, lastsAnHour: Bool = false) {
            self.text = text
            self.cacheBreakpoint = cacheBreakpoint
            self.lastsAnHour = lastsAnHour
        }

        private enum CodingKeys: String, CodingKey { case type, text, cacheControl = "cache_control" }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
            if cacheBreakpoint { try container.encode(lastsAnHour ? CacheControl.hour : .ephemeral, forKey: .cacheControl) }
        }
    }

    /// `system` is for mid-conversation operator messages on models that accept them.
    public enum Role: String, Encodable, Sendable {
        case user, assistant, system
    }

    public enum ContentBlock: Encodable, Equatable, Sendable {
        case text(String, cacheBreakpoint: Bool = false)
        /// Base64 image (`image/jpeg`, `image/png`, `image/gif`, `image/webp`). Only the vision planner and the screen judge send these.
        case image(mediaType: String, base64Data: String)
        case toolResult(toolUseID: String, content: [ContentBlock], isError: Bool)
        /// Any block passed through verbatim, e.g. an assistant `tool_use` or `thinking` block sent back unchanged.
        case raw(JSONValue)

        private enum CodingKeys: String, CodingKey {
            case type, text, source, content
            case cacheControl = "cache_control"
            case toolUseID = "tool_use_id"
            case isError = "is_error"
        }

        private enum SourceKeys: String, CodingKey {
            case type, data
            case mediaType = "media_type"
        }

        public func encode(to encoder: Encoder) throws {
            switch self {
            case .text(let text, let cacheBreakpoint):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode("text", forKey: .type)
                try container.encode(text, forKey: .text)
                if cacheBreakpoint { try container.encode(CacheControl.ephemeral, forKey: .cacheControl) }
            case .image(let mediaType, let base64Data):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode("image", forKey: .type)
                var source = container.nestedContainer(keyedBy: SourceKeys.self, forKey: .source)
                try source.encode("base64", forKey: .type)
                try source.encode(mediaType, forKey: .mediaType)
                try source.encode(base64Data, forKey: .data)
            case .toolResult(let toolUseID, let content, let isError):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode("tool_result", forKey: .type)
                try container.encode(toolUseID, forKey: .toolUseID)
                try container.encode(content, forKey: .content)
                if isError { try container.encode(true, forKey: .isError) }
            case .raw(let value):
                try value.encode(to: encoder)
            }
        }
    }

    public struct Message: Encodable, Equatable, Sendable {
        public var role: Role
        public var content: [ContentBlock]

        public init(role: Role, content: [ContentBlock]) {
            self.role = role
            self.content = content
        }

        public static func user(_ text: String) -> Message {
            Message(role: .user, content: [.text(text)])
        }
    }

    /// `output_config.effort`. Haiku 5.5, Sonnet 5.6, Opus 5.6 and Opus 5.5 default to `medium`; Sonnet 5.5 and Fable 5.2 to `high`.
    public enum Effort: String, Encodable, Sendable {
        case low, medium, high, xhigh, max
    }

    /// `thinking.type`. Which values a model accepts differs: Haiku 5.5 accepts `disabled` at effort
    /// `high` or below; Sonnet 5.5 rejects `disabled` and turns thinking off with `between_tools`;
    /// Sonnet 5.6, Opus 5.6, Opus 5.5 and Fable 5.2 always think (omit the field).
    public enum Thinking: Encodable, Equatable, Sendable {
        case adaptive, disabled, betweenTools

        private enum CodingKeys: String, CodingKey { case type }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .adaptive: try container.encode("adaptive", forKey: .type)
            case .disabled: try container.encode("disabled", forKey: .type)
            case .betweenTools: try container.encode("between_tools", forKey: .type)
            }
        }
    }

    public var model: String
    public var maxTokens: Int
    public var system: [SystemBlock]
    public var messages: [Message]
    /// Tool declarations (server tools, the computer-use toolset, custom tools) as opaque JSON.
    public var tools: [JSONValue]?
    public var effort: Effort?
    public var thinking: Thinking?
    /// The client always sends `true`.
    public var stream: Bool

    public init(
        model: String,
        maxTokens: Int,
        system: [SystemBlock] = [],
        messages: [Message],
        tools: [JSONValue]? = nil,
        effort: Effort? = nil,
        thinking: Thinking? = nil,
        stream: Bool = true
    ) {
        self.model = model
        self.maxTokens = maxTokens
        self.system = system
        self.messages = messages
        self.tools = tools
        self.effort = effort
        self.thinking = thinking
        self.stream = stream
    }

    private enum CodingKeys: String, CodingKey {
        case model, system, messages, tools, thinking, stream
        case maxTokens = "max_tokens"
        case outputConfig = "output_config"
    }

    private struct OutputConfig: Encodable {
        let effort: Effort
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(maxTokens, forKey: .maxTokens)
        if !system.isEmpty { try container.encode(system, forKey: .system) }
        try container.encode(messages, forKey: .messages)
        try container.encodeIfPresent(tools, forKey: .tools)
        if let effort { try container.encode(OutputConfig(effort: effort), forKey: .outputConfig) }
        try container.encodeIfPresent(thinking, forKey: .thinking)
        try container.encode(stream, forKey: .stream)
    }

    /// Deterministic encoder: sorted keys, so the same request is byte-identical every time and the
    /// cached prefix (tools → system → messages) keeps matching.
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

private struct CacheControl: Encodable {
    var type = "ephemeral"
    /// Left out: 5 minutes.
    var ttl: String?
    static let ephemeral = CacheControl()
    static let hour = CacheControl(ttl: "1h")
}

/// Opaque JSON, for tool declarations and blocks passed through unchanged.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

extension JSONValue: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(nilLiteral: ()) { self = .null }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .integer(value) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(stringLiteral value: String) { self = .string(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

extension JSONValue {
    /// Decoding calls itself once per level, and a few hundred overflow the stack. The deepest thing the app writes, its tools, has ten.
    static let maxDepth = 64

    /// True when the arrays and objects of `json` are nested past `maxDepth`: to ask before decoding it. One pass over the bytes, valid
    /// JSON or not; brackets inside a string are text. A zero byte is refused too: no JSON has one, but the decoder takes it for UTF-16, where
    /// this count would not hold.
    static func isTooDeep(_ json: String) -> Bool {
        var (depth, inString, escaped) = (0, false, false)
        for byte in json.utf8 {
            if byte == 0 { return true }
            if inString {
                if escaped { escaped = false } else if byte == UInt8(ascii: "\\") { escaped = true } else if byte == UInt8(ascii: "\"") { inString = false }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): inString = true
            case UInt8(ascii: "["), UInt8(ascii: "{"):
                depth += 1
                if depth > maxDepth { return true }
            case UInt8(ascii: "]"), UInt8(ascii: "}"): depth -= 1
            default: break
            }
        }
        return false
    }

    /// The value at `key` when this is an object, else nil.
    subscript(key: String) -> JSONValue? {
        guard case .object(let fields) = self else { return nil }
        return fields[key]
    }

    /// The string when this is a string, else nil.
    var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }
}
