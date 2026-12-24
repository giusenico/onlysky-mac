// OnlySkyCore — turns streamed model text into actions, one per completed line.
import Foundation
import OnlySkyContract

/// Accumulates text chunks and parses each line as soon as its newline arrives.
/// Blank lines are skipped; malformed lines come back as `.failure` in their place, so the caller can
/// log them and keep going. `finish()` parses whatever is left after the last newline.
public struct ActionLineStream: Sendable {
    /// A line longer than this (UTF-8 bytes) without a newline is reported once as `.malformed` and
    /// discarded up to the next newline, so a runaway stream cannot grow the buffer without bound.
    static let maxLineLength = 16_384

    private var buffer = ""
    private var discarding = false

    public init() {}

    public mutating func feed(_ chunk: String) -> [Result<Action, ActionParseError>] {
        var results: [Result<Action, ActionParseError>] = []
        var rest = Substring(chunk)
        while let newline = rest.unicodeScalars.firstIndex(of: "\n") {
            let head = Substring(rest.unicodeScalars[..<newline])
            rest = Substring(rest.unicodeScalars[rest.unicodeScalars.index(after: newline)...])
            let line = buffer + head
            buffer = ""
            if discarding {
                discarding = false
            } else if let result = Self.result(for: line) {
                results.append(result)
            }
        }
        if discarding { return results }
        buffer += rest
        if buffer.utf8.count > Self.maxLineLength {
            results.append(.failure(.malformed("line longer than \(Self.maxLineLength) bytes")))
            buffer = ""
            discarding = true
        }
        return results
    }

    /// Parses the unterminated last line. Call it only when the model's stream ended cleanly: after a
    /// cancellation, a network error or a stop, the tail may be a truncated line (`type "Ciao Ma` → nothing,
    /// but `press #1` cut from `press #12` would parse) — drop the stream instead of finishing it.
    public mutating func finish() -> [Result<Action, ActionParseError>] {
        defer {
            buffer = ""
            discarding = false
        }
        guard !discarding, let result = Self.result(for: buffer) else { return [] }
        return [result]
    }

    private static func result(for line: String) -> Result<Action, ActionParseError>? {
        guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        do {
            return .success(try ActionParser.parse(line))
        } catch let error as ActionParseError {
            return .failure(error)
        } catch {
            return .failure(.malformed(line))
        }
    }
}
