// OnlySkyKit — the session's single background task (level 6). A turn launches it and ends;
// the session keeps consuming its updates, announces how it ended (spoken, never blocking), and goes back
// to idle. While it runs the session rests in `.background` instead of `.idle`. Double Escape, `cancel()`
// and `stop()` cancel it: ending the update stream makes the runner terminate the child's process group.
// A barge-in or a new command does not.
import Foundation
import OnlySkyContract
import OnlySkyPlatform

extension Session {
    /// Whether a background task is running (also while a turn runs, when `state` is not `.background`).
    /// The app can use it to warn before rebuilding the session, which cancels the task.
    public var hasBackgroundTask: Bool { shared.withLock { $0.background != nil } }

    /// Reserves the single slot, calls `start` (which launches the process) and keeps consuming its
    /// updates in a task owned by the session. Returns after the first update: `.started` (then
    /// `onStarted` has run, before any later update is handled), `.failed` with the runner's message, or
    /// `.busy` without calling `start` when a task is already running. A turn cancelled by the time the
    /// slot is reserved launches nothing (`.failed(cancelled)`) and frees the slot: a double Escape that
    /// came just before the reservation found no task to cancel. `onStarted` is kept for the task's
    /// lifetime: it must not hold the turn.
    func launchBackground(
        _ start: () -> AsyncStream<BackgroundTaskUpdate>,
        isCancelled: () -> Bool,
        onStarted: @escaping @Sendable () -> Void
    ) async -> BackgroundLaunch {
        let job = BackgroundJob()
        let reserved = shared.withLock { state -> Bool in
            guard !state.stopped, state.background == nil else { return false }
            state.background = job
            return true
        }
        guard reserved else { return .busy }
        guard !isCancelled() else {
            shared.withLock { state in
                if state.background === job { state.background = nil }
            }
            return .failed(Messages.cancelled)
        }
        shared.withLock { $0.lastBackground = job }
        let updates = start()
        let launch = OneShot<BackgroundLaunch>()
        let consumer = Task { [weak self] in
            var started = false
            for await update in updates {
                if job.isCancelled { break }
                // Billed per use instead of the plan login: OnlySky does not meter that credit, so the task
                // stops at once (cancelling the job makes the runner terminate its process group).
                if update.apiKeySource != nil {
                    job.cancel()
                    if started {
                        self?.announceBackground(Messages.backgroundUsesAPICredit)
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
                    onStarted()
                    launch.resolve(.started)
                }
                switch update.kind {
                case .finished:
                    job.succeeded = true
                    self?.announceBackground(Messages.backgroundFinished(update.text))
                case .failed:
                    self?.announceBackground(Messages.backgroundFailed(update.text))
                case .started, .progress:
                    continue
                }
            }
            launch.resolve(.failed(Messages.backgroundEndedEarly))
            self?.endBackground(job)
        }
        job.attach(consumer)
        return await launch.value()
    }

    /// Cancels the running background task, if any. Its process is terminated by the runner.
    func cancelBackground() {
        let job = shared.withLock { state -> BackgroundJob? in
            defer { state.background = nil }
            return state.background
        }
        guard let job else { return }
        job.cancel()
        emit(.skipped(Messages.backgroundCancelled))
    }

    /// The state when no turn, voice capture or pending utterance is left.
    func restingState(_ state: Shared) -> SessionState {
        state.background == nil ? .idle : .background
    }

    /// `spoke` plus the voice, without waiting for it (outside any turn). While the microphone is open (a
    /// capture in progress) the line is shown only: spoken, it would be picked up into the utterance; it is
    /// not spoken later either (it would talk over the turn that follows).
    func announceBackground(_ text: String) {
        emit(.spoke(text))
        guard !shared.withLock({ $0.capture != nil }) else { return }
        say(text)
    }

    private func endBackground(_ job: BackgroundJob) {
        shared.withLock { state in
            guard state.background === job else { return }
            state.background = nil
            guard state.turn == nil, state.capture == nil, state.pending == nil else { return }
            transition(&state, to: .idle)
        }
    }
}

/// A running background task: the session's task consuming its updates.
final class BackgroundJob: Sendable {
    private let state = LockedState((task: Task<Void, Never>?.none, cancelled: false, succeeded: false))

    var isCancelled: Bool { state.withLock { $0.cancelled } }

    /// Claude Code reported a result (`finished`); false while running, and after a failure or cancellation.
    var succeeded: Bool {
        get { state.withLock { $0.succeeded } }
        set { state.withLock { $0.succeeded = newValue } }
    }

    /// Returns once the consumer has ended (after a cancellation: the runner has terminated the process).
    func ended() async {
        let task = state.withLock { $0.task }
        await task?.value
    }

    /// Binds the consumer; cancels it at once if `cancel()` came first.
    func attach(_ task: Task<Void, Never>) {
        let cancelNow = state.withLock { state -> Bool in
            state.task = task
            return state.cancelled
        }
        if cancelNow { task.cancel() }
    }

    func cancel() {
        let task = state.withLock { state -> Task<Void, Never>? in
            state.cancelled = true
            return state.task
        }
        task?.cancel()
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
