// OnlySkyKit — after a brief touch of mouse or keyboard during an action.
//
// The touch ends the turn at once, as ever (`Session.suspendIfActing`): nothing more is done while the owner's hands are on the Mac. When the
// task was a planner's or an executor's and the app tells whether its own menu is in use (`SessionDependencies.ownMenuIsInUse`), it then goes on
// by itself, as by «continua»: a new turn of the planner, which knows what was done and that the last action may be done or not, and looks at the
// screen before anything else. The interrupted action is never run again on its own, and no approval outlives the turn it was given to.
//
// It goes on only after `handsResumeMs` with no input and the pointer still, with the same app in front, no secure input and nothing said by
// anybody. It stays where it is, and says so (`Messages.staysPaused`), when the owner writes, says anything (read or not), holds the talk key, presses
// Esc, or has not rested within `handsQuietTimeoutMs`. A stop, the double Esc or any other request end the pause, silently.
//
// OnlySky's own menu is where the owner may write to the task: while it is open the hands are not at rest and nobody writes elsewhere, and what
// is written there reaches the task, which goes on at once with it (`typedMeanwhile`).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// A task that the owner's hands suspended, as long as it may go on by itself.
struct HandsPause {
    let turn: TurnControl
    let since: Date
    var lastInput: Date
    /// Where the pointer was when last looked at.
    var pointer: CGPoint?
    /// The owner wrote or said something: it waits for their word.
    var isLeft = false
    /// Known when its turn has ended and the bar says that it goes on by itself; until then it does not.
    var task: (goal: String, bundleID: String)?
}

extension Session {
    /// `turn` is being suspended by the owner's input, under the session's lock.
    func beginHandsPause(of turn: TurnControl, now: Date, in state: inout Shared) {
        guard deps.ownMenuIsInUse != nil, deps.frontWindow != nil, deps.escalation != nil, mode == .act else { return }
        state.handsPause = HandsPause(turn: turn, since: now, lastInput: now)
    }

    /// Input while a task is paused. Under the session's lock.
    func noteHandsPause(now: Date, in state: inout Shared) {
        state.handsPause?.lastInput = now
    }

    /// The owner writes, in an app or in OnlySky's own menu.
    func noteTyping() {
        let isElsewhere = deps.ownMenuIsInUse?() == false
        let now = timing.now()
        shared.withLock { state in
            state.handsPause?.lastInput = now
            if isElsewhere {
                state.handsPause?.isLeft = true
                // «Annulla» is about what they wrote from here on.
                state.folderUndo = []
            }
        }
    }

    /// `text` was said, whoever it was for: a paused task waits for the owner's word. True: «aspetta», which asks for nothing else.
    func isWaitForPausedTask(_ text: String) -> Bool {
        let isPaused = shared.withLock { state -> Bool in
            state.handsPause?.isLeft = true
            return state.handsPause != nil
        }
        return isPaused && OpenMicFilter().isPauseRequest(text)
    }

    /// Something was said that could not be read: it may have been «no, fermo».
    func holdPausedTask() {
        shared.withLock { $0.handsPause?.isLeft = true }
    }

    /// The paused task waits for the owner's word; said if they were told otherwise (true).
    @discardableResult
    func leavePaused() -> Bool {
        let wasAnnounced = shared.withLock { state -> Bool in
            defer { state.handsPause = nil }
            return state.handsPause?.task != nil
        }
        if wasAnnounced { emit(.voiceNotice(Messages.staysPaused)) }
        return wasAnnounced
    }

    /// `turn`, suspended, is ending: whether its task, which was working in `bundleID`, goes on by itself.
    func goesOnAfterHands(_ turn: TurnControl, goal: String, bundleID: String) -> Bool {
        shared.withLock { state in
            guard state.handsPause?.turn === turn else { return false }
            state.handsPause?.task = (goal, bundleID)
            return true
        }
    }

    /// `turn` has ended with its task paused: goes on with it once the hands rest.
    func waitForRestedHands(after turn: TurnControl) {
        Task { [weak self] in
            while let step = self?.handsPauseStep(turn) {
                switch step {
                case .over: return
                case .leave:
                    self?.leavePaused()
                    return
                case .wait(let milliseconds):
                    await self?.timing.sleep(milliseconds)
                case .rested(let lastInput):
                    guard let started = await self?.goOn(turn, lastInput: lastInput) else {
                        self?.leavePaused()
                        return
                    }
                    if started { return }
                }
            }
        }
    }

    private enum HandsPauseStep {
        /// Something else took its place.
        case over
        case leave, wait(Int), rested(Date)
    }

    private func handsPauseStep(_ turn: TurnControl) -> HandsPauseStep {
        let isInMenu = deps.ownMenuIsInUse?() ?? false
        let pointer = deps.pointerLocation?()
        let now = timing.now()
        return shared.withLock { state in
            guard !state.stopped, var pause = state.handsPause, pause.turn === turn else { return .over }
            if let pointer {
                if let before = pause.pointer, hypot(pointer.x - before.x, pointer.y - before.y) > Self.stillPoints { pause.lastInput = now }
                pause.pointer = pointer
                state.handsPause = pause
            }
            // The talk key, or a sentence that is not over: what comes of it is known soon.
            if Self.turnRunning(state) || state.openMic.processing || !state.openMic.backlog.isEmpty { return .wait(timing.handsPausePollMs) }
            if pause.isLeft { return .leave }
            let left = timing.handsQuietTimeoutMs - Self.ms(from: pause.since, to: now)
            if isInMenu {
                let menuLeft = Int(InstructionQueue.maxAge * 1_000) - Self.ms(from: pause.since, to: now)
                return menuLeft > 0 ? .wait(timing.handsPausePollMs) : .leave
            }
            let rested = Self.ms(from: pause.lastInput, to: now)
            if rested >= timing.handsResumeMs, state.openMic.partial == nil { return .rested(pause.lastInput) }
            guard left > 0 else { return .leave }
            let next = rested >= timing.handsResumeMs ? timing.handsPausePollMs : timing.handsResumeMs - rested
            return .wait(min(pointer == nil ? next : min(next, timing.handsPausePollMs), left))
        }
    }

    /// Goes on with the paused task; false when there was more input meanwhile, nil when it may not. `lastInput` nil: whatever input there was.
    private func goOn(_ turn: TurnControl, lastInput: Date?) async -> Bool? {
        guard let task = shared.withLock({ $0.handsPause?.turn === turn ? $0.handsPause?.task : nil }), !deps.secureInput.isEnabled,
              let front = await deps.frontWindow?.frontWindow(), !front.bundleID.isEmpty,
              front.bundleID.caseInsensitiveCompare(task.bundleID) == .orderedSame else { return nil }
        let registration = shared.withLock { state -> TurnRegistration? in
            guard !state.stopped, let pause = state.handsPause, pause.turn === turn, !pause.isLeft, !Self.turnRunning(state),
                  lastInput == nil || pause.lastInput == lastInput else { return nil }
            state.handsPause = nil
            let registration = register(task.goal, dropsInstructions: false, in: &state)
            registration.control.resumedGoal = task.goal
            return registration
        }
        guard let registration else { return false }
        Task { [weak self] in
            guard let self else { return }
            var recorder = TurnRecorder(utterance: Self.goOnWord, startedAt: timing.now())
            recorder.mark(.speechEnd)
            await runTurn(registration, utterance: Self.goOnWord, recorder: recorder, followsInstruction: true)
        }
        return true
    }

    /// A pointer that moved less than this between two looks is still: a hand resting on the trackpad.
    private static let stillPoints: CGFloat = 4
    /// What the owner would say; the models answer in the language of these words.
    private static var goOnWord: String { tr("continua", "continue") }

    /// `text`, no stop word nor another request in its place, was written in OnlySky's menu while a task is paused. True: the task goes on, and
    /// `text` is for it. «Continua» does what it always does.
    func goesOnForTyped(_ text: String) async -> Bool {
        guard let turn = shared.withLock({ $0.handsPause?.task == nil || $0.handsPause?.isLeft == true ? nil : $0.handsPause?.turn }),
              !TurnMemory.isContinuation(text) else { return false }
        return await goOn(turn, lastInput: nil) == true
    }

    private static func ms(from start: Date, to end: Date) -> Int {
        Int((end.timeIntervalSince(start) * 1_000).rounded())
    }
}
