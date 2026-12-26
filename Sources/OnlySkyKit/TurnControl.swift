// OnlySkyKit — the handle of one running turn: cancel it with a reason, wait for it to end.
import Foundation

final class TurnControl: @unchecked Sendable {
    private struct State {
        var task: Task<Void, Never>?
        var reason: String?
        var completion: TurnCompletion?
        var finished = false
        var isTalk = false
        var onlyLooks: Bool
        var heardMore = false
        var onHeardMore: (@Sendable () -> Void)?
        var isOwners = false
        var resumedGoal: String?
        var firedAlert: StandingAlert?
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state: LockedState<State>
    /// The turn may only look (`Admission.look`): what is said meanwhile is not for it but for the next turn. Talk may
    /// become a look (`Admission.talkOrLook`), never the other way round.
    var onlyLooks: Bool { state.withLock { $0.onlyLooks } }

    init(onlyLooks: Bool = false) {
        state = LockedState(State(onlyLooks: onlyLooks))
    }

    func becomeLook() {
        state.withLock { state in
            state.isTalk = false
            state.onlyLooks = true
        }
    }

    /// Why the turn was cancelled (shown to the user), or nil while it is not.
    var cancelReason: String? { state.withLock { $0.reason } }
    var isCancelled: Bool { cancelReason != nil }
    var isFinished: Bool { state.withLock { $0.finished } }
    /// How the turn ended, set once its record is about to be written; nil while it runs.
    var completion: TurnCompletion? { state.withLock { $0.completion } }

    /// The turn only answers in words (`TurnRun.converse`).
    var isTalk: Bool {
        get { state.withLock { $0.isTalk } }
        set { state.withLock { $0.isTalk = newValue } }
    }

    /// Its request was surely said to OnlySky (`Standing`): whoever asked for it is talking with OnlySky for as long as it runs.
    var isOwners: Bool {
        get { state.withLock { $0.isOwners } }
        set { state.withLock { $0.isOwners = newValue } }
    }

    /// The turn goes on by itself with this request, which the owner's hands had suspended (`Session+HandsPause`).
    var resumedGoal: String? {
        get { state.withLock { $0.resumedGoal } }
        set { state.withLock { $0.resumedGoal = newValue } }
    }

    /// The turn does what the owner had asked for when this happened (`Session+Alerts`).
    var firedAlert: StandingAlert? {
        get { state.withLock { $0.firedAlert } }
        set { state.withLock { $0.firedAlert = newValue } }
    }

    /// An instruction was accepted for this turn, whatever became of it (`Session.hasLaterWords`).
    var heardMore: Bool { state.withLock { $0.heardMore } }
    func noteHeardMore() {
        let heard = state.withLock { state in
            state.heardMore = true
            return state.onHeardMore
        }
        heard?()
    }

    /// Called at each of those, with the session's lock held: it must not call the session.
    func onHeardMore(_ body: @escaping @Sendable () -> Void) {
        state.withLock { $0.onHeardMore = body }
    }

    func markCompletion(_ completion: TurnCompletion) {
        state.withLock { $0.completion = completion }
    }

    /// Binds the task running the turn; cancels it at once if `cancel` came first.
    func attach(_ task: Task<Void, Never>) {
        let cancelNow = state.withLock { state -> Bool in
            state.task = task
            return state.reason != nil
        }
        if cancelNow { task.cancel() }
    }

    /// The first reason wins; ignored once the turn has finished.
    func cancel(reason: String) {
        let task = state.withLock { state -> Task<Void, Never>? in
            guard !state.finished, state.reason == nil else { return nil }
            state.reason = reason
            return state.task
        }
        task?.cancel()
    }

    func markFinished() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.finished = true
            defer { state.waiters = [] }
            return state.waiters
        }
        waiters.forEach { $0.resume() }
    }

    /// Returns once the turn has written its record and emitted `finished`.
    func completion() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let done = state.withLock { state -> Bool in
                if state.finished { return true }
                state.waiters.append(continuation)
                return false
            }
            if done { continuation.resume() }
        }
    }
}

/// How a turn ended, for what was said for it meanwhile (`Session+Conversation`).
enum TurnCompletion: Equatable, Sendable {
    /// It finished what it was asked (a reply, a question, the actions done): its queued instructions become
    /// the next turn.
    case normal
    /// The owner stopped it (a stop word, «aspetta», Esc, the mouse, the talk key, a new command, the kill
    /// switch): what was said for it is dropped.
    case ownerStop
    /// A limit, a denial, an error, or the guide's own stop: its queued instructions are not run, and its reply
    /// names them.
    case cutShort
}
