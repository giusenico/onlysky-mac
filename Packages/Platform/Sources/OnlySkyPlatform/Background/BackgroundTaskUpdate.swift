import Foundation

/// One update of a background task run by `ClaudeCodeRunner`. A run yields `started` once, any number
/// of `progress`, then exactly one `finished` or `failed`, and ends.
public struct BackgroundTaskUpdate: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The task is running. `text` is the path of its working folder.
        case started
        /// A short line (at most 140 characters) about what Claude Code is doing.
        case progress
        /// The final result written by Claude Code.
        case finished
        /// The task could not run or did not complete. `text` is a readable message.
        case failed
    }

    public var kind: Kind
    public var text: String
    /// Set on the `progress` update that reports Claude Code authenticating with an API key (the
    /// `apiKeySource` of its init message, any value but "none"): the task is billed per use, outside the
    /// plan, so the session should warn. nil on every other update.
    public var apiKeySource: String?

    /// Set on the `finished` update of a task in a folder of the owner's, and only there: what to do with the files. `text` is its summary.
    public var plan: FolderPlan?

    public init(kind: Kind, text: String, apiKeySource: String? = nil, plan: FolderPlan? = nil) {
        self.kind = kind
        self.text = text
        self.apiKeySource = apiKeySource
        self.plan = plan
    }

    var isTerminal: Bool { kind == .finished || kind == .failed }
}
