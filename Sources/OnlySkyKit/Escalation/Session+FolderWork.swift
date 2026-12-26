// OnlySkyKit — background tasks in a folder of the owner's: the plan Claude Code gave is checked and carried out here (`FolderWork`), and
// «annulla» puts everything back as long as nothing else was done since. What was done is kept in memory only, for the session.
import Foundation
import OnlySkyContract
import OnlySkyPlatform

/// The owner's folders as the session uses them: where they are, what is inside, how what was done there is undone, and how what a task wrote is shown.
struct OwnerFolders: Sendable {
    var names: @Sendable (NamedFolder) -> [String]
    /// What is there besides the folders.
    var files: @Sendable (NamedFolder) -> [String]
    var url: @Sendable (NamedFolder) -> URL?
    /// Stopped (`isCancelled`), it leaves in the record what is still to be put back.
    var undo: @Sendable (_ record: inout FolderRecord, _ isCancelled: @Sendable () -> Bool) -> FolderUndo
    var open: @Sendable (_ file: URL) -> Bool
    /// In the Finder: the file selected in the folder, or the folder.
    var show: @Sendable (_ file: URL?, _ folder: URL) -> Bool

    static var live: OwnerFolders {
        let access = FolderAccess()
        return OwnerFolders(
            names: { access.names(in: $0) }, files: { access.files(in: $0) }, url: { access.url(of: $0) }, undo: { FolderWork.undo(&$0, isCancelled: $1) },
            open: { TaskFiles.open($0) }, show: { TaskFiles.show($0, in: $1) }
        )
    }
}

enum FolderUndoOffer: Sendable { case no, now, afterTurn }

extension Session {
    /// On the task's own consumer, never on a turn. A stop ends it at the next file, and what was already moved can still be put back.
    static func carryOut(_ plan: FolderPlan, in folder: BackgroundWork.Folder, for job: BackgroundJob) {
        let outcome = FolderWork.carryOut(plan, in: folder.url, leaving: folder.except, isCancelled: { job.isCancelled })
        job.ending.note(outcome)
        // A stop before the first file was already told of.
        if outcome.problem == .cancelled, outcome.record.isEmpty { return }
        job.tell { session in
            let undo = session.offersUndo(of: outcome.record)
            let isRefused = if case .refused? = outcome.problem { true } else { false }
            session.noteResult(of: job.work, isRefused ? nil : TaskFiles(outcome.record))
            session.announceBackground(Messages.folderFinished(job.work.task, outcome, summary: plan.summary, undo: undo))
        }
    }

    /// Keeps `record` for «annulla», and says when that will do it: while a request is carried out it stops that one.
    private func offersUndo(of record: FolderRecord) -> FolderUndoOffer {
        guard !record.isEmpty, mode == .act, deps.folders != nil else { return .no }
        return shared.withLock { state in
            guard !state.stopped else { return .no }
            state.folderUndo.append(record)
            return state.turn.map { !$0.isFinished } == true ? .afterTurn : .now
        }
    }

    /// A request did something else: «annulla» is about that again. Only what there was to undo when it began (`records`): a task that ended
    /// meanwhile was told of after that, with how to undo it.
    func forgetFolderUndo(_ records: Set<UUID>) {
        shared.withLock { state in state.folderUndo.removeAll { records.contains($0.id) } }
    }

    var folderUndoIDs: Set<UUID> { shared.withLock { Set($0.folderUndo.map(\.id)) } }

    var canUndoFolderWork: Bool { shared.withLock { !$0.folderUndo.isEmpty } }

    /// What is still to be put back after an undo that was stopped.
    func giveBackFolderUndo(_ record: FolderRecord) {
        shared.withLock { $0.folderUndo.append(record) }
    }

    /// The last folder task's, once.
    func takeFolderUndo() -> FolderRecord? {
        shared.withLock { $0.folderUndo.popLast() }
    }

    /// `folder`, one that holds it or one inside it has a task at work: two plans for the same files would trip over each other.
    func isAtWork(in folder: NamedFolder) -> Bool {
        shared.withLock { state in
            state.background.contains { $0.work.folder.map { $0.named.holds(folder) || folder.holds($0.named) } ?? false }
        }
    }
}
