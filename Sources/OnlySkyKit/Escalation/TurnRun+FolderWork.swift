// OnlySkyKit — before a background task starts: room for it and, when the owner's words name a folder of theirs, which one it is and their
// click for it (`SafetyGate.decideWork`). Only their words count: nothing on the screen or in a file ever names a folder. And «annulla» right after such a task.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

extension TurnRun {
    /// `EscalationContext.prepareBackground`.
    func prepareBackground(_ task: String) async -> [BackgroundWork] {
        let room = Session.maxBackgroundTasks - session.shared.withLock { $0.background.count }
        guard room > 0 else { return refuse(Messages.backgroundBusy) }
        guard let folders = deps.folders else { return note([BackgroundWork(task: task)]) }
        // The disk may be slow, and the first time macOS asks the owner: a stop waits for neither.
        let (mention, urls) = await awaitUnlessCancelled(fallback: (FolderMention.none, [NamedFolder: URL]())) {
            let mention = FolderPhrases.find(in: task, files: folders.files, list: folders.names)
            let named = switch mention {
            case .folder(let folder): [folder]
            case .folders(let tasks): tasks.map(\.folder)
            default: [NamedFolder]()
            }
            return (mention, named.reduce(into: [:]) { $0[$1] = folders.url($1) })
        }
        guard !isCancelled else { return [] }
        let tasks: [FolderTask]
        switch mention {
        case .none: return note([BackgroundWork(task: task)])
        case .missing(let name): return refuse(Messages.folderMissing(name))
        case .ambiguous(let name, let candidates): return refuse(Messages.folderAmbiguous(name, candidates.map(\.name)))
        case .several: return refuse(Messages.folderSeveral)
        case .forbidden: return refuse(Messages.folderForbidden)
        case .unknownException(let name): return refuse(Messages.folderExceptionMissing(name))
        case .folder(let folder): tasks = [FolderTask(folder, task)]
        case .folders(let several): tasks = several
        }
        guard tasks.count <= room else { return refuse(Messages.folderTooMany(room: room)) }
        var works: [BackgroundWork] = []
        for task in tasks {
            guard let url = urls[task.folder] else { return refuse(Messages.folderMissing(task.folder.name)) }
            guard !session.isAtWork(in: task.folder) else { return refuse(Messages.folderAtWork(task.folder.name)) }
            works.append(BackgroundWork(task: task.task, folder: BackgroundWork.Folder(named: task.folder, url: url, except: task.except)))
        }
        return await approves(tasks) ? note(works) : []
    }

    private func note(_ works: [BackgroundWork]) -> [BackgroundWork] {
        backgroundTask = works.first.map { JournalTask($0) }
        return works
    }

    /// Nothing starts: said in one line, and the turn's error in the journal.
    private func refuse(_ line: String) -> [BackgroundWork] {
        stopBeforeFinishing(line)
        return []
    }

    /// Asked once for each folder, before anything in it is read; for several, in one question. With something to be left alone the yes is for this time:
    /// it is not one for the whole folder.
    private func approves(_ tasks: [FolderTask]) async -> Bool {
        let folders = tasks.map(\.folder)
        let leaving = tasks.flatMap(\.except.names)
        let approved = session.shared.withLock { $0.approvedFolders }
        let decision = deps.gate.decideWork(in: folders, leaving: leaving, approved: approved)
        guard case .confirm(let reason) = decision.verdict else { return decision.verdict == .allow }
        let asked = SafetyGate.toApprove(folders, approved: approved)
        let (answer, waitMs) = await askConfirmer(FolderQuestion.request(asked, leaving: leaving, reason: reason))
        // Not `.acting`: the owner may use the Mac at once, and nothing here is done with its mouse or keyboard.
        session.setState(.thinking, for: control)
        noteConfirmation(code: decision.reasonCode, reason: reason, waitMs: waitMs, result: isCancelled ? .cancelled : answer.journaled)
        recorder.record.actions.append(Self.folderWorkLine)
        guard !isCancelled else {
            recorder.record.outcomes.append("cancelled")
            return false
        }
        guard answer == .answered(true) else {
            let line = answer == .corrected ? Messages.plannerConfirmationCorrected : Messages.plannerNotConfirmed(timedOut: answer == .timedOut)
            recorder.record.outcomes.append("denied: \(line)")
            noteReason(answer == .timedOut ? .confirmationTimeout : .confirmationDenied, line)
            session.emit(.skipped(line))
            return false
        }
        recorder.record.outcomes.append("ok")
        if leaving.isEmpty { session.shared.withLock { $0.approvedFolders.formUnion(asked) } }
        return true
    }

    static let folderWorkLine = "work_in_folder"

    /// «Annulla» when the last thing done is a task in a folder: it is put back, instead of ⌘Z in whatever app is in front. No click: it only
    /// undoes what OnlySky did, and the owner asked.
    func undoesFolderWork() async -> Bool {
        guard mode == .act, let folders = deps.folders, session.canUndoFolderWork, case .instant(let actions) = deps.router.route(utterance, snapshot: nil),
              actions == [.key(KeyChord(modifiers: [.cmd], key: "z"))], let record = session.takeFolderUndo() else { return false }
        self.record(.instant([]))
        let control = self.control
        let (undo, rest) = await Task.detached {
            var rest = record
            let undo = folders.undo(&rest) { control.isCancelled }
            return (undo, rest)
        }.value
        guard !rest.isEmpty else {
            speak(Messages.folderUndone(undo))
            return true
        }
        // Stopped: what is back stays back, and the next «annulla» goes on from there.
        session.giveBackFolderUndo(rest)
        stopBeforeFinishing(Messages.folderUndoStopped(undo), voiced: false)
        return true
    }
}
