// OnlySkyKit — the run's time limit while nothing else checks it.
//
// `RunBudget` is checked before each action and each screenshot; a model request in between (the executor
// stream, a planner turn) can last minutes. The watchdog cancels the whole turn (executor and planner
// alike) through its `TurnControl` once `maxSeconds` of turn time have passed, with the limit message.
//
// Turn time is the session clock (`SessionTiming.now`) since the turn started, minus the time spent with
// the confirmation panel up: the user's deliberation is not the agent's run, and the panel has its own
// 30 s timeout. `pause()` when the panel opens, `resume()` when it closes; the budget checks between
// actions read the same paused-aware clock (`now()`), so they agree with the watchdog.
//
// Nor does the time the Mac slept count: on waking the task goes on with what it had left.
//
// The limit is for a task left to itself: what the owner says to it while it runs starts the time again (`renew()`).
//
// It polls every `watchdogPollMs` of real time (not through `SessionTiming.sleep`), so tests decide by
// moving the session clock. It is stopped when the turn ends. Background tasks are not turns: they keep
// their own 30-minute limit (`ClaudeCodeRunner`).
import Foundation

final class TurnWatchdog: @unchecked Sendable {
    private struct State {
        var paused: Int = 0
        var pausedSince: Date?
        var pausedTotal: TimeInterval = 0
        var task: Task<Void, Never>?
        var stopped = false
    }

    /// The session clock with the time asleep taken out.
    private let clock: @Sendable () -> Date
    private let state = LockedState(State())

    private let startedAt: Date

    /// `startedAt`: nil is now. `asleep`: the seconds the Mac has slept so far, since any moment.
    init(clock: @escaping @Sendable () -> Date, startedAt: Date? = nil, asleep: @escaping @Sendable () -> TimeInterval = { 0 }) {
        let before = asleep()
        self.clock = { clock().addingTimeInterval(before - asleep()) }
        self.startedAt = startedAt ?? clock()
    }

    /// The seconds the Mac has slept since it was started: one of these clocks stops meanwhile, the other does not.
    static let secondsAsleep: @Sendable () -> TimeInterval = {
        let (all, awake) = (clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        return Double(all > awake ? all - awake : 0) / 1_000_000_000
    }

    /// From now on `now()` counts as if the turn had just started.
    func renew() {
        let current = clock()
        state.withLock { state in
            if state.paused > 0 { state.pausedSince = current }
            state.pausedTotal = max(state.pausedTotal, current.timeIntervalSince(startedAt))
        }
    }

    /// The session clock with the paused time taken out: what the run's limits compare with.
    func now() -> Date {
        let current = clock()
        return state.withLock { state in
            let ongoing = state.pausedSince.map { current.timeIntervalSince($0) } ?? 0
            return current.addingTimeInterval(-(state.pausedTotal + max(0, ongoing)))
        }
    }

    /// Starts polling: once `now() - start > limitSeconds` while not paused, calls `expire` once and ends.
    func start(from start: Date, limitSeconds: Double, pollMs: Int, expire: @escaping @Sendable () -> Void) {
        let poll = UInt64(max(1, pollMs)) * 1_000_000
        let task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: poll)
                guard let self, !Task.isCancelled else { return }
                if self.isPaused { continue }
                if self.now().timeIntervalSince(start) > limitSeconds {
                    expire()
                    return
                }
            }
        }
        let cancelNow = state.withLock { state -> Bool in
            state.task = task
            return state.stopped
        }
        if cancelNow { task.cancel() }
    }

    /// The confirmation panel is up: the time does not count until `resume()`.
    func pause() {
        let current = clock()
        state.withLock { state in
            if state.paused == 0 { state.pausedSince = current }
            state.paused += 1
        }
    }

    func resume() {
        let current = clock()
        state.withLock { state in
            guard state.paused > 0 else { return }
            state.paused -= 1
            if state.paused == 0, let since = state.pausedSince {
                state.pausedTotal += max(0, current.timeIntervalSince(since))
                state.pausedSince = nil
            }
        }
    }

    /// The turn ended: no cancellation after this.
    func stop() {
        let task = state.withLock { state -> Task<Void, Never>? in
            state.stopped = true
            return state.task
        }
        task?.cancel()
    }

    private var isPaused: Bool { state.withLock { $0.paused > 0 } }
}
