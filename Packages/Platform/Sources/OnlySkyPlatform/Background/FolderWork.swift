// Carries out a `FolderPlan`: the only part of a folder task that touches the owner's files, and it is not the model.
//
// The whole plan is read first: one path that leaves the folder, is hidden, goes through a link or into an app, or turns a file into another kind,
// and nothing of it is done. Then one step at a time, through folders opened one name at a time without following links, so that nothing swapped
// meanwhile can lead elsewhere. A rename never replaces (`RENAME_EXCL`): a taken name gets « 2», as in the Finder. Nothing is deleted and no
// file is opened for writing but the new ones. Every step is noted for `undo`.
import Foundation
import OnlySkyContract

public enum FolderProblem: Equatable, Sendable {
    /// The plan asks for something it may not: nothing was done. Why, for the owner.
    case refused(String)
    /// It stopped at this name.
    case failed(String)
    case cancelled
}

public struct FolderOutcome: Sendable {
    public var moved = 0
    public var newFiles = 0
    public var newFolders = 0
    /// What the plan would have moved and stays where it is (`LeftAlone`), by name.
    public var left: [String] = []
    /// Nil when everything was done.
    public var problem: FolderProblem?
    public var record: FolderRecord
}

/// What was done, in order, to put it back. Kept in memory only.
public struct FolderRecord: Sendable {
    enum Step: Sendable {
        case moved(from: [String], to: [String], FileIdentity)
        case wrote([String], WrittenFile)
        case madeFolder([String])
    }

    public let id = UUID()
    let folder: URL
    var steps: [Step] = []
    public var isEmpty: Bool { steps.isEmpty }

    /// The new files, by their path in the folder.
    var written: [String] {
        steps.compactMap { if case .wrote(let path, _) = $0 { path.joined(separator: "/") } else { nil } }
    }
}

public struct FolderUndo: Equatable, Sendable {
    /// Moves and new files put back, and those left where they are: changed since, or gone.
    public var restored: Int
    public var left: Int

    public init(restored: Int, left: Int) {
        self.restored = restored
        self.left = left
    }
}

public enum FolderWork {
    /// - Parameter exceptions: what the owner wants left alone there.
    public static func carryOut(_ plan: FolderPlan, in folder: URL, leaving exceptions: FolderExceptions = .none, isCancelled: () -> Bool) -> FolderOutcome {
        var outcome = FolderOutcome(record: FolderRecord(folder: folder))
        guard let root = OpenFolder(path: folder.path) else {
            outcome.problem = .failed(folder.lastPathComponent)
            return outcome
        }
        let steps: [Step]
        switch check(plan, in: folder, leaving: exceptions) {
        case .success(let checked): (steps, outcome.left) = checked
        case .failure(let refusal):
            outcome.problem = .refused(refusal.why)
            return outcome
        }
        for step in steps {
            guard !isCancelled() else {
                outcome.problem = .cancelled
                break
            }
            guard carryOut(step, in: root, &outcome) else {
                outcome.problem = .failed(TaskText.oneLine(step.name, maxLength: 60))
                break
            }
        }
        return outcome
    }

    /// Everything in reverse. What fails is left where it is, and the rest goes on: the more is back, the better. Stopped, it ends at the next
    /// file, and `record` keeps what is still to be put back.
    /// - Parameter trash: moves a file to the Trash.
    public static func undo(
        _ record: inout FolderRecord, isCancelled: () -> Bool, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) -> FolderUndo {
        var undo = FolderUndo(restored: 0, left: 0)
        let root = OpenFolder(path: record.folder.path)
        while !isCancelled(), let step = record.steps.popLast() {
            switch step {
            case .moved(let from, let to, let identity):
                if let root, let now = root.open(to.dropLast()), now.identity(of: to[to.count - 1]) == identity, let back = root.open(from.dropLast(), making: { _ in }),
                   now.rename(to[to.count - 1], to: from[from.count - 1], in: back) != nil {
                    undo.restored += 1
                } else {
                    undo.left += 1
                }
            case .wrote(let path, let file):
                // With the owner's own words in it, it is theirs.
                if let root, let now = root.open(path.dropLast()), now.written(path[path.count - 1]) == file,
                   (try? trash(record.folder.appendingPathComponent(path.joined(separator: "/")))) != nil {
                    undo.restored += 1
                } else {
                    undo.left += 1
                }
            case .madeFolder(let path):
                root?.open(path.dropLast())?.removeIfEmpty(path[path.count - 1])
            }
        }
        return undo
    }

    // MARK: - The plan, before anything is done

    private enum Step {
        case move(FolderPath, FolderPath)
        case write(FolderPath, String)

        var name: String {
            switch self {
            case .move(let from, _): from.name
            case .write(let path, _): path.name
            }
        }
    }

    private struct Refusal: Error { let why: String }

    private static func check(_ plan: FolderPlan, in folder: URL, leaving exceptions: FolderExceptions) -> Result<([Step], left: [String]), Refusal> {
        guard plan.moves.count <= FolderPlan.maxMoves, plan.newFiles.count <= FolderPlan.maxNewFiles, plan.newFiles.allSatisfy({ $0.text.count <= FolderPlan.maxTextLength }) else {
            return .failure(Refusal(why: RunnerMessages.planTooLong))
        }
        var steps: [Step] = []
        var left: [String] = []
        let leftAlone = LeftAlone(in: folder)
        // Hundreds of files are in a few folders.
        var throughFolders: [[String]: Bool] = [:]
        func isInside(_ path: FolderPath) -> Bool {
            let parents = Array(path.parents)
            if let known = throughFolders[parents] { return known }
            let isPlain = !parents.contains(where: FolderPath.isPackage) && goesThroughFolders(parents, in: folder)
            throughFolders[parents] = isPlain
            return isPlain
        }
        for move in plan.moves {
            guard let (from, to) = paths(of: move, in: folder, after: steps), isInside(from), isInside(to), !to.parents.starts(with: from.names) else {
                return .failure(Refusal(why: RunnerMessages.planLeaves))
            }
            if let touched = exceptions.touched(by: from) ?? exceptions.touched(by: to) ?? exceptions.kind(inside: from, of: folder) { return .failure(Refusal(why: RunnerMessages.planTouches(touched))) }
            guard FolderPath.keepsKind(from: from.name, to: to.name) else { return .failure(Refusal(why: RunnerMessages.planChangesKind)) }
            guard from != to else { continue }
            if leftAlone.holds(from, to: to) {
                left.append(TaskText.oneLine(from.name, maxLength: 60))
            } else {
                steps.append(.move(from, to))
            }
        }
        for file in plan.newFiles {
            guard let path = FolderPath(file.path), isInside(path) else { return .failure(Refusal(why: RunnerMessages.planLeaves)) }
            guard FolderPath.newFileKinds.contains(FolderPath.kind(of: path.name)) else { return .failure(Refusal(why: RunnerMessages.planChangesKind)) }
            if let touched = exceptions.touched(by: path, isNew: true) { return .failure(Refusal(why: RunnerMessages.planTouches(touched))) }
            if leftAlone.holds(newFile: path) {
                left.append(TaskText.oneLine(path.name, maxLength: 60))
            } else {
                steps.append(.write(path, file.text))
            }
        }
        return .success((steps, left))
    }

    /// Where a step goes from and to, however the model wrote it: a folder with its slash; «PDF/», into that folder with its own name; «Foto/Mare/», which
    /// ends with it already. A name that has an invisible mark keeps it: it is so on the disk, and no other name may have one.
    private static func paths(of move: FolderPlan.Move, in folder: URL, after steps: [Step]) -> (FolderPath, FolderPath)? {
        guard let from = FolderPath(move.from.hasSuffix("/") ? String(move.from.dropLast()) : move.from, isKnown: { _ in true }) else { return nil }
        if from.isMarked {
            let isMade = steps.contains { if case .move(_, let to) = $0 { to == from } else { false } }
            guard isMade || (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(from.names.joined(separator: "/")).path)) != nil else { return nil }
        }
        var to = move.to
        if to.hasSuffix("/") {
            to.removeLast()
            if to.split(separator: "/").last.map(String.init) != from.name { to += "/" + from.name }
        }
        return FolderPath(to, isKnown: { from.names.contains($0) }).map { (from, $0) }
    }

    /// Of `names`, those already there are folders: no link, no package. The rest will be made.
    private static func goesThroughFolders(_ names: [String], in folder: URL) -> Bool {
        var url = folder
        for name in names {
            url.appendPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isPackageKey]) else { return true }
            if values.isSymbolicLink == true || values.isPackage == true { return false }
        }
        return true
    }

    // MARK: - One step

    private static func carryOut(_ step: Step, in root: OpenFolder, _ outcome: inout FolderOutcome) -> Bool {
        var made: [[String]] = []
        defer { outcome.newFolders += made.count }
        func open(_ path: FolderPath) -> OpenFolder? { root.open(path.parents) { made.append($0) } }
        // The folders come before what went into them: undo empties them first.
        func note(_ step: FolderRecord.Step?) {
            outcome.record.steps += made.map { .madeFolder($0) } + (step.map { [$0] } ?? [])
        }
        switch step {
        case .move(let from, let to):
            guard let source = root.open(from.parents), let identity = source.identity(of: from.name) else { return false }
            guard let target = open(to), let name = source.rename(from.name, to: to.name, in: target) else {
                note(nil)
                return false
            }
            note(.moved(from: from.names, to: to.parents + [name], identity))
            outcome.moved += 1
        case .write(let path, let text):
            guard let target = open(path), let (name, file) = target.write(Data(text.utf8), as: path.name) else {
                note(nil)
                return false
            }
            note(.wrote(path.parents + [name], file))
            outcome.newFiles += 1
        }
        return true
    }
}

extension FolderExceptions {
    /// What of these a step on `path` would touch: the thing itself, something in it, or a folder it is in. On a Mac's disk «banca» is «Banca».
    fileprivate func touched(by path: FolderPath, isNew: Bool = false) -> String? {
        if let left = paths.first(where: { left in zip(left, path.names).allSatisfy { $0.compare($1, options: .caseInsensitive) == .orderedSame } }) {
            return TaskText.oneLine(left.joined(separator: "/"), maxLength: 60)
        }
        return !isNew && endings.contains(FolderPath.kind(of: path.name)) ? TaskText.oneLine(path.name, maxLength: 60) : nil
    }

    /// A file of these kinds inside the folder at `path`, which would move with it. One with too much in it to know counts as having some.
    fileprivate func kind(inside path: FolderPath, of folder: URL) -> String? {
        let url = folder.appendingPathComponent(path.names.joined(separator: "/"))
        guard !endings.isEmpty, let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return nil }
        for (count, file) in inside.lazy.compactMap({ $0 as? URL }).enumerated() where count > 20_000 || endings.contains(FolderPath.kind(of: file.lastPathComponent)) {
            return TaskText.oneLine(count > 20_000 ? path.name : file.lastPathComponent, maxLength: 60)
        }
        return nil
    }
}
