// OnlySkyModels — errors of the Claude client. What sending again could not mend (`ClaudeClient.retryDelays`) goes up to Kit.
import Foundation

public enum ClaudeError: Error, Equatable {
    /// No API key (nil, empty, or the key store failed). Raised before any network activity.
    case missingKey
    /// HTTP 401 / `authentication_error`.
    case unauthorized
    /// HTTP 429 / `rate_limit_error`; `retryAfter` from the `retry-after` header, in seconds.
    case rateLimited(retryAfter: TimeInterval?)
    /// HTTP 529, or `overloaded_error` with any status or in the stream.
    case overloaded
    /// Any other HTTP error status whose body is not the API's error JSON.
    case http(Int)
    /// Any other HTTP error status (or a known error event in the stream, with its nominal status)
    /// whose body is the API's error JSON: its `type`, and its `message` scrubbed of keys, without
    /// control characters, at most `ClaudeError.maxAPIMessageLength` characters.
    case api(status: Int, type: String, message: String)
    /// The connection failed or dropped. The text is sanitized: no key, no control characters, short.
    case transport(String)
    /// The event stream ended early or carried data that is not the documented format.
    case malformedStream
}

extension ClaudeError: CustomStringConvertible, LocalizedError {
    public var description: String {
        switch self {
        case .missingKey: "Claude API key missing"
        case .unauthorized: "Claude API key rejected (401)"
        case .rateLimited(let retryAfter):
            retryAfter.map { "Claude API rate limit (429), retry after \($0) s" } ?? "Claude API rate limit (429)"
        case .overloaded: "Claude API overloaded"
        case .http(let status): "Claude API error (HTTP \(status))"
        case .api(let status, let type, let message):
            message.isEmpty ? "Claude API error (HTTP \(status), \(type))" : "Claude API error (HTTP \(status), \(type)): \(message)"
        case .transport(let message): "Network error: \(message)"
        case .malformedStream: "Claude API stream interrupted or malformed"
        }
    }

    public var errorDescription: String? { description }

    /// Longest API error message kept in `.api`.
    public static let maxAPIMessageLength = 300
    /// Longest API error type kept in `.api`.
    static let maxAPITypeLength = 60

    /// `.api` from a parsed error payload, with both texts cleaned by `scrubber`.
    static func api(status: Int, type: String, message: String?, scrubber: Scrubber) -> ClaudeError {
        .api(
            status: status,
            // One character is kept for the ellipsis of a cut text.
            type: scrubber.clean(type, maxLength: maxAPITypeLength - 1),
            message: scrubber.clean(message ?? "", maxLength: maxAPIMessageLength - 1)
        )
    }
}

/// Removes secrets and noise from text that may end up in an error, a log or the journal.
struct Scrubber: Sendable {
    static let maxLength = 200
    static let redacted = "[redacted]"

    /// The key of the current request; any occurrence is removed.
    let secret: String?

    func clean(_ text: String) -> String {
        clean(text, maxLength: Self.maxLength)
    }

    /// Keys removed, control characters and line breaks turned into spaces, the first `maxLength`
    /// characters kept, plus an ellipsis when cut.
    func clean(_ text: String, maxLength: Int) -> String {
        var result = text
        if let secret, secret.count >= 4 {
            result = result.replacingOccurrences(of: secret, with: Self.redacted)
        }
        // Defence in depth: anything shaped like an Anthropic key.
        result = result.replacingOccurrences(
            of: #"sk-ant-[A-Za-z0-9_\-]+"#,
            with: Self.redacted,
            options: .regularExpression
        )
        result = String(result.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar)
                ? " " : Character(scalar)
        })
        if result.count > maxLength {
            result = String(result.prefix(maxLength)) + "…"
        }
        return result
    }
}
