// OnlySkyKit — what the journal keeps of a background task: which kind, how it ended and how many files, never a name nor a word of them.
import OnlySkyPlatform

public struct JournalTask: Codable, Equatable, Sendable {
    /// Where it works: the empty folder made for it, or one of the owner's.
    public enum Kind: String, Codable, Sendable {
        case ownFolder = "own-folder"
        case namedFolder = "named-folder"
    }

    /// `refused`: the plan asked for something it may not, and nothing was done.
    public enum Result: String, Codable, Sendable {
        case done, failed, refused, cancelled
    }

    public var kind: Kind
    /// Nil on the line of the turn that launched it.
    public var result: Result?
    /// Of a task in a folder of the owner's, once it ended.
    public var moved: Int?
    public var newFiles: Int?
    public var newFolders: Int?

    init(_ work: BackgroundWork) {
        kind = work.folder == nil ? .ownFolder : .namedFolder
    }

    mutating func note(_ outcome: FolderOutcome) {
        (moved, newFiles, newFolders) = (outcome.moved, outcome.newFiles, outcome.newFolders)
        result = switch outcome.problem {
        case nil: .done
        case .refused: .refused
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }
}
