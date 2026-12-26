// OnlySkyKit — the session's background tasks (level 6), up to `maxBackgroundTasks` at once. A turn launches one and ends;
// the session keeps consuming its updates, announces how it ended with a few words of what was asked (spoken, never blocking), and goes
// back to idle after the last. While any runs the session rests in `.background` instead of `.idle`. Double Escape, `cancel()`
// and `stop()` cancel them all: ending the update stream makes the runner terminate the child's process group.
// A barge-in or a new command does not. A task in a folder of the owner's ends with the plan carried out (`Session+FolderWork`).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

extension Session {
    static let maxBackgroundTasks = 3
    /// The journal's route of the line written when a background task ends: no turn, only `JournalDetails.task`.
    static let backgroundEndRouteName = "background-end"

    /// How many background tasks are running (also while a turn runs, when `state` is not `.background`).
    /// After `handOver(to:)`: how many are about to be stopped.
    public var backgroundTaskCount: Int { shared.withLock { $0.background.count } }
    var hasBackgroundTask: Bool { backgroundTaskCount > 0 }

    /// Makes room for `work`, calls `start` (which launches the process) and keeps consuming its
    /// updates in a task owned by the session. Returns after the first update: `.started` (then
    /// `onStarted` has run, before any later update is handled), `.failed` with the runner's message, or
    /// `.busy` without calling `start` when as many as there may be are running. A turn cancelled by the time the
    /// room is taken launches nothing (`.failed(cancelled)`) and gives it back: a double Escape that
    /// came just before found no task to cancel. `onStarted` is kept for the task's
    /// lifetime: it must not hold the turn.
    func launchBackground(
        _ work: BackgroundWork,
        start: () -> AsyncStream<BackgroundTaskUpdate>,
        isCancelled: () -> Bool,
        onStarted: @escaping @Sendable () -> Void
    ) async -> BackgroundLaunch {
        let job = BackgroundJob(work, of: self)
        let reserved = shared.withLock { state -> Bool in
            guard !state.stopped, state.background.count < Self.maxBackgroundTasks else { return false }
            state.background.append(job)
            return true
        }
        guard reserved else { return .busy }
        guard !isCancelled() else {
            job.tell { $0.endBackground(job, started: false) }
            return .failed(Messages.cancelled)
        }
        shared.withLock { $0.lastBackground = job }
        let updates = start()
        let launch = OneShot<BackgroundLaunch>()
        let consumer = Task {
            var started = false
            var place = work.folder?.url
            for await update in updates {
                if job.isCancelled { break }
                // Billed per use instead of the plan login: OnlySky does not meter that credit, so the task
                // stops at once (cancelling the job makes the runner terminate its process group).
                if update.apiKeySource != nil {
                    job.ending.result = .failed
                    job.cancel()
                    if started {
                        job.tell { $0.announceBackground(Messages.backgroundUsesAPICredit) }
                    } else {
                        launch.resolve(.failed(Messages.backgroundUsesAPICredit))
                    }
                    break
                }
                if !started {
                    guard update.kind != .failed else {
                        launch.resolve(.failed(Messages.scrub(update.text)))
                        break
                    }
                    started = true
                    if update.kind == .started { place = URL(fileURLWithPath: update.text, isDirectory: true) }
                    onStarted()
                    launch.resolve(.started)
                }
                switch update.kind {
                case .finished:
                    if let folder = work.folder, let plan = update.plan {
                        Self.carryOut(plan, in: folder, for: job)
                    } else {
                        job.ending.result = .done
                        let files = place.map { TaskFiles(writtenIn: $0) }
                        job.tell { session in
                            let written = session.noteResult(of: work, files)
                            session.announceBackground(Messages.backgroundFinished(work.task, update.text, files: written))
                        }
                    }
                case .failed:
                    job.ending.result = .failed
                    job.tell { session in
                        session.noteResult(of: work, nil)
                        session.announceBackground(Messages.backgroundFailed(work.task, update.text))
                    }
                case .started, .progress:
                    continue
                }
            }
            launch.resolve(.failed(Messages.backgroundEndedEarly))
            let wasStarted = started
            job.tell { $0.endBackground(job, started: wasStarted) }
        }
        job.attach(consumer)
        return await launch.value()
    }

    /// Cancels the running background tasks, if any, and gives the line that says so. Their processes are terminated by the runner.
    @discardableResult
    func cancelBackground() -> String? {
        let jobs = shared.withLock { state -> [BackgroundJob] in
            defer { state.background = [] }
            return state.background
        }
        guard !jobs.isEmpty else { return nil }
        jobs.forEach { $0.cancel() }
        let line = jobs.count == 1 ? Messages.backgroundCancelled : Messages.backgroundsCancelled(jobs.count)
        emit(.skipped(line))
        return line
    }

    /// The state when no turn, voice capture or pending utterance is left.
    func restingState(_ state: Shared) -> SessionState {
        state.background.isEmpty ? .idle : .background
    }

    /// `spoke` plus the voice, without waiting for it (outside any turn). While words are being heard (`isListenedTo`)
    /// the line is shown only: spoken, it would be picked up into the utterance or lose it; it is
    /// not spoken later either (it would talk over the turn that follows).
    func announceBackground(_ text: String) {
        emit(.spoke(text))
        let isHearing = deps.continuousListener?.openSegmentID != nil
        guard !shared.withLock({ $0.stopped || isListenedTo($0, isHearing: isHearing) }) else { return }
        say(text)
    }

    /// «Ferma» stopped the turn only: how to stop the tasks behind it too. Nil when there are none.
    var backgroundContinuesLine: String? {
        switch shared.withLock({ $0.background.count }) {
        case 0: nil
        case 1: Messages.backgroundContinues
        default: Messages.backgroundsContinue
        }
    }

    func endBackground(_ job: BackgroundJob, started: Bool) {
        if started { journalEnd(of: job) }
        removeFromBackground([job])
    }

    func removeFromBackground(_ jobs: [BackgroundJob]) {
        shared.withLock { state in
            let count = state.background.count
            state.background.removeAll { job in jobs.contains { $0 === job } }
            guard state.background.isEmpty, count > 0, state.turn == nil, state.capture == nil, state.pending == nil else { return }
            transition(&state, to: .idle)
        }
    }

    private func journalEnd(of job: BackgroundJob) {
        guard let journal = deps.journal as? any ReasonedJournalWriting else { return }
        var ending = job.ending
        if ending.result == nil { ending.result = job.isCancelled ? .cancelled : .failed }
        journal.append(TurnRecord(startedAt: timing.now(), route: Self.backgroundEndRouteName), details: JournalDetails(task: ending))
        tellOfUnwrittenJournal()
    }
}

/// A value set once (the first `resolve` wins) and awaited by any number of callers.
final class OneShot<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Value?
    private var waiters: [CheckedContinuation<Value, Never>] = []

    func resolve(_ value: Value) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = value
        let pending = waiters
        waiters = []
        lock.unlock()
        pending.forEach { $0.resume(returning: value) }
    }

    func value() async -> Value {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(returning: result)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }
}
