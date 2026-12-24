// OnlySkyKit — what the owner wants remembered for good («per la posta uso Outlook», «rispondi in modo breve»): one list of short lines, written in
// the Settings or said (`Session+Preferences`), kept by the app. Read when a turn starts, so a change counts from the next one and rebuilds nothing.
//
// They go nowhere but in OnlySky's own requests (planner, executor, conversation), as preferences: never in an event but the reply that repeats them to
// the owner, never in the journal, the session's memory or a log. Nothing but the owner's words and the Settings writes here: no model has a tool for it.
import Foundation
import OnlySkyCore

public final class OwnerPreferences: Sendable {
    public static let maxLines = 20
    public static let maxLineLength = 200
    /// All of them together: they go with every request.
    public static let maxLength = 1_200

    enum Addition: Equatable, Sendable { case added, full, tooLong }

    private let list: LockedState<[String]>
    private let changed: @Sendable ([String]) -> Void

    /// `changed` gets the whole list after each change asked for in words, for the app to keep and show. Called on any thread.
    public init(_ lines: [String] = [], changed: @escaping @Sendable ([String]) -> Void = { _ in }) {
        list = LockedState(Self.kept(lines))
        self.changed = changed
    }

    public var lines: [String] { list.withLock { $0 } }

    /// As written in the Settings.
    public func replace(with lines: [String]) {
        list.withLock { $0 = Self.kept(lines) }
    }

    /// The `lines` that fit, in order, each trimmed and without the empty ones.
    public static func kept(_ lines: [String]) -> [String] {
        var left = maxLength
        return Array(lines.lazy.map(clean).filter { !$0.isEmpty && $0.count <= maxLineLength }.prefix(maxLines)).prefix { line in
            left -= line.count
            return left >= 0
        }
    }

    /// What the Settings' text box may hold: `text` cut where the lines that fit end.
    public static func fitting(_ text: String) -> String {
        var left = maxLength
        let lines = text.components(separatedBy: "\n").prefix(maxLines).map { line in
            let line = line.prefix(min(maxLineLength, left))
            left -= line.count
            return line
        }
        return lines.joined(separator: "\n")
    }

    /// Said again, a line takes the place of the same one.
    func add(_ line: String) -> Addition {
        let line = Self.clean(line)
        guard !line.isEmpty, line.count <= Self.maxLineLength else { return .tooLong }
        let lines = list.withLock { lines -> [String]? in
            let new = lines.filter { TextNormalizer.normalize($0) != TextNormalizer.normalize(line) } + [line]
            guard Self.kept(new).count == new.count else { return nil }
            lines = new
            return new
        }
        guard let lines else { return .full }
        changed(lines)
        return .added
    }

    /// The lines about `subject`, now forgotten.
    func forget(about subject: String) -> [String] {
        let (gone, left) = list.withLock { lines -> ([String], [String]) in
            let found = Set(PreferencePhrases.lines(about: subject, in: lines))
            let gone = found.sorted().map { lines[$0] }
            lines = lines.indices.filter { !found.contains($0) }.map { lines[$0] }
            return (gone, lines)
        }
        if !gone.isEmpty { changed(left) }
        return gone
    }

    /// Of these very `lines`, the ones still there, now forgotten.
    func forget(_ lines: [String]) -> [String] {
        let (gone, left) = list.withLock { all -> ([String], [String]) in
            let gone = all.filter(lines.contains)
            all.removeAll(where: lines.contains)
            return (gone, all)
        }
        if !gone.isEmpty { changed(left) }
        return gone
    }

    /// Those that were there.
    func forgetAll() -> [String] {
        let gone = list.withLock { lines in
            defer { lines = [] }
            return lines
        }
        if !gone.isEmpty { changed([]) }
        return gone
    }

    /// The lines `command` would add, or drop (`toForget`); nil when it would change nothing: it is refused, there is no room, or none is about that.
    func change(_ command: PreferenceCommand) -> (lines: [String], toForget: Bool)? {
        let (kept, gone): ([String], [String])
        switch command {
        case .recall: return nil
        case .remember(let line):
            let line = Self.clean(line)
            kept = lines.filter { TextNormalizer.normalize($0) != TextNormalizer.normalize(line) } + [line]
            guard !line.isEmpty, line.count <= Self.maxLineLength, !PreferencePhrases.dropsConfirmations(line), Self.kept(kept).count == kept.count,
                  kept.count > lines.count else { return nil }
            return ([line], false)
        case .forget(let subject):
            gone = PreferencePhrases.lines(about: subject, in: lines).sorted().map { lines[$0] }
        case .forgetAll: gone = lines
        }
        return gone.isEmpty ? nil : (gone, true)
    }

    private static func clean(_ line: String) -> String {
        line.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}
