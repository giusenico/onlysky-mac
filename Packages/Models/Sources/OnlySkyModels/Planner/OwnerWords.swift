// OnlySkyModels — the owner's words during a planner run: taking them from the host, remembering which were
// sent and answered, and letting them interrupt what is in progress.
//
// What they interrupt, and how:
// - a `wait`: it ends (its task is cancelled) and the calls after it are not run;
// - a model request: until its first tool call or text block is complete, the request is cancelled and sent again
//   with the words. From then on the response is read to its end, and the words ride on the next request.
//   `ResponseGate` decides which of the two came first, once and for good;
// - a batch: between two calls (`PlannerBatch`). An action being performed, and a confirmation being asked, are
//   never raced: they end by themselves.
//
// `PlannerHost.waitForInstruction()` only wakes the race. What counts is what `pendingInstructions()` then gives:
// when it gives nothing (the host refuses for now: an approval panel is up) nothing is interrupted, and the same
// wait or request is not raced again, so words that cannot be taken never make the run spin.
//
// Every race is a task group: the loser is cancelled and has ended before the race returns, so no task outlives it, and
// the host is never waited on twice at once: the race for a response's first call is over when its first `wait` starts.
import OnlySkyContract
import Synchronization

/// The words of one run. Used only from the run's own task.
final class OwnerWords {
    let host: any PlannerHost
    /// Every word taken so far, cleaned, oldest first.
    private(set) var all: [String] = []
    /// Words taken, as the host gave them, that no answered request has carried yet.
    private(set) var unanswered: [String] = []
    /// Of those, the ones no request has carried at all.
    private(set) var unsent: [String] = []

    /// `carried`: words an earlier attempt of the same run took and nobody answered.
    init(host: any PlannerHost, carried: [String] = []) {
        self.host = host
        keep(carried)
    }

    var hasUnsent: Bool { !unsent.isEmpty }

    /// Takes the host's new words (blank ones dropped); true when there were any. Nothing is taken once the run
    /// is cancelled.
    func take() async -> Bool {
        guard !Task.isCancelled else { return false }
        return keep(await host.pendingInstructions())
    }

    @discardableResult
    private func keep(_ given: [String]) -> Bool {
        let kept = given.filter { !PlannerPrompt.sanitizedInstruction($0).isEmpty }
        all += kept.map(PlannerPrompt.sanitizedInstruction)
        unanswered += kept
        unsent += kept
        return !kept.isEmpty
    }

    /// The words to put in the next request, which are then sent.
    func send() -> [String] {
        defer { unsent = [] }
        return unsent
    }

    /// A response came back and is used: the model has seen every word sent so far.
    func noteAnswered() {
        unanswered = unsent
    }

    // MARK: - Races

    private enum Racer<Value: Sendable>: Sendable {
        case ended(Value)
        /// `waitForInstruction()` returned; false when only because it was cancelled.
        case woken(Bool)
    }

    /// Runs `work` until it ends or the owner's words are taken: it is then cancelled, and its value awaited all
    /// the same (`cut`).
    func race<Value: Sendable>(_ work: @escaping @Sendable () async -> Value) async -> (value: Value, cut: Bool) {
        let result = await race(work, interrupts: { true })
        return (result.value, result.cut)
    }

    /// The same for work that stops being interruptible at some point. `interrupts` is asked before the words
    /// are taken (false: they stay with the host), `cut` right after (false: the work became uninterruptible
    /// while they were being taken); either way the work then goes on to its end. `spoken`: the owner spoke while
    /// it went on, whether the words were taken or not.
    func race<Value: Sendable>(
        _ work: @escaping @Sendable () async -> Value, interrupts: () -> Bool, cut: () -> Bool = { true }
    ) async -> (value: Value, cut: Bool, spoken: Bool) {
        let host = host
        return await withTaskGroup(of: Racer<Value>.self) { group in
            group.addTask { .ended(await work()) }
            group.addTask {
                await host.waitForInstruction()
                return .woken(!Task.isCancelled)
            }
            var value: Value?
            var wasCut = false
            var spoken = false
            while let racer = await group.next() {
                switch racer {
                case .ended(let ended):
                    value = ended
                    group.cancelAll() // the watch; it may still have been woken in this same moment
                case .woken(false):
                    break
                case .woken(true):
                    guard value == nil, interrupts() else {
                        spoken = true
                        break
                    }
                    guard await take() else { break }
                    spoken = true
                    if cut() {
                        wasCut = true
                        group.cancelAll()
                    }
                }
            }
            // The work always ends: a cancelled one included.
            return (value!, wasCut, spoken)
        }
    }
}

/// Which came first for one response: something complete to use, or the owner's words. The first answer stands.
final class ResponseGate: Sendable {
    private enum State { case open, used, dropped }
    private let state = Mutex(State.open)

    var isOpen: Bool { state.withLock { $0 == .open } }

    /// The response has something to use (or has ended): false when it was already dropped.
    @discardableResult
    func use() -> Bool { settle(.used) }

    /// The words take the place of the response: false when it is already being used.
    func drop() -> Bool { settle(.dropped) }

    private func settle(_ wanted: State) -> Bool {
        state.withLock { state in
            if state == .open { state = wanted }
            return state == wanted
        }
    }
}
