// What Claude Code proposes for a folder of the owner's: which files to move or rename, and which new ones to write. Only words, until
// `FolderWork` has checked every path and carries it out.
//
// `--json-schema` "JSON Schema for structured output validation (only works with --print)"; in `stream-json` the last message, `type` "result" and
// `subtype` "success", carries the object in `structured_output`, and `subtype` is "error_max_structured_output_retries" when no answer passed the
// schema (https://code.claude.com/docs/en/headless, .../cli-reference, .../agent-sdk/structured-outputs, December 2026; not tried with a real run).
// The schema's bounds are the model's to respect: they are checked again here.
import Foundation

public struct FolderPlan: Equatable, Sendable {
    /// Paths relative to the folder, as the model wrote them.
    public struct Move: Equatable, Sendable {
        public var from: String
        public var to: String

        public init(from: String, to: String) {
            self.from = from
            self.to = to
        }
    }

    public struct NewFile: Equatable, Sendable {
        public var path: String
        public var text: String

        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    public static let maxMoves = 1000
    public static let maxNewFiles = 20
    public static let maxTextLength = 100_000

    public var moves: [Move]
    public var newFiles: [NewFile]
    /// For the owner: what was put where, or the answer when nothing is to be moved.
    public var summary: String

    public init(moves: [Move], newFiles: [NewFile], summary: String) {
        self.moves = moves
        self.newFiles = newFiles
        self.summary = summary
    }

    enum Unreadable: Error { case malformed, tooLong }

    /// The `structured_output` of a result.
    init(structuredOutput: Any?) throws(Unreadable) {
        guard let object = structuredOutput as? [String: Any], let moves = object["moves"] as? [[String: Any]], let files = object["newFiles"] as? [[String: Any]],
              let summary = object["summary"] as? String else { throw .malformed }
        guard moves.count <= Self.maxMoves, files.count <= Self.maxNewFiles else { throw .tooLong }
        self.moves = []
        newFiles = []
        self.summary = TaskText.multiline(summary, maxLength: ClaudeStreamParser.maxResultLength)
        for move in moves {
            guard let from = move["from"] as? String, let to = move["to"] as? String else { throw .malformed }
            self.moves.append(Move(from: from, to: to))
        }
        for file in files {
            guard let path = file["path"] as? String, let text = file["text"] as? String else { throw .malformed }
            guard text.count <= Self.maxTextLength else { throw .tooLong }
            newFiles.append(NewFile(path: path, text: text))
        }
    }

    static let schema = """
    {"type":"object","additionalProperties":false,"required":["moves","newFiles","summary"],"properties":{\
    "moves":{"type":"array","maxItems":\(maxMoves),"items":{"type":"object","additionalProperties":false,"required":["from","to"],\
    "properties":{"from":{"type":"string"},"to":{"type":"string"}}}},\
    "newFiles":{"type":"array","maxItems":\(maxNewFiles),"items":{"type":"object","additionalProperties":false,"required":["path","text"],\
    "properties":{"path":{"type":"string"},"text":{"type":"string","maxLength":\(maxTextLength)}}}},\
    "summary":{"type":"string"}}}
    """
}
