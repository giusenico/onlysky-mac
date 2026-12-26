// OnlySkyKit — what a session hands to the one that takes its place when a setting changes, as with the board (`keepBoard`): the folders approved,
// what «annulla» would put back, what «aprilo» would open, the alerts (`Session+KeptAlerts`), a dictation (`Session+KeptDictation`) and the background tasks still
// running, which end and are told of in the new one. The tasks stay only where OnlySky may act: in Guide it could not have started them.
import Foundation
import OnlySkyContract
import OnlySkyPlatform

public struct KeptWork: Sendable {
    var jobs: [BackgroundJob] = []
    var approvedFolders: Set<NamedFolder> = []
    var folderUndo: [FolderRecord] = []
    var replaced: ReplacedText?
    var taskResults = TaskResults()
    var alerts: KeptAlerts?
    var dictation: KeptDictation?

    public init() {}
}

extension Session {
    /// Before `stopForSettingsChange()`, which ends what is left here. What it gives is for `keep(_:)` of the next session, whose mode is `mode`: until
    /// then the tasks go on and say nothing.
    public func handOver(to mode: ExecutionMode) -> KeptWork {
        let running = shared.withLock { $0.stopped || mode != .act ? [] : $0.background }
        // Outside the lock: a task may be ending right now, and does so in this session before it leaves.
        running.forEach { $0.leave() }
        return shared.withLock { state in
            var kept = KeptWork()
            kept.jobs = state.background.filter { job in running.contains { $0 === job } }
            state.background.removeAll { job in running.contains { $0 === job } }
            kept.approvedFolders = state.approvedFolders
            kept.folderUndo = state.folderUndo
            kept.replaced = state.replaced
            kept.taskResults = state.taskResults
            kept.alerts = handOverAlerts(&state)
            kept.dictation = handOverDictation(&state, to: mode)
            return kept
        }
    }

    public func keep(_ work: KeptWork) {
        shared.withLock { state in
            state.background = work.jobs + state.background
            state.approvedFolders.formUnion(work.approvedFolders)
            state.folderUndo = work.folderUndo + state.folderUndo
            state.replaced = state.replaced ?? work.replaced
            state.taskResults.putBefore(work.taskResults)
            if !work.jobs.isEmpty, state.state == .idle { transition(&state, to: .background) }
        }
        work.jobs.forEach { $0.arrive(in: self) }
        if let alerts = work.alerts { keepAlerts(alerts) }
        if let dictation = work.dictation { keepDictation(dictation) }
    }
}
