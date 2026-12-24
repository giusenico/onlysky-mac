// OnlySkyKit — the owner's hands while the turn only waits.
//
// Real mouse or keyboard input while a turn acts ends it (`Session.suspendIfActing`), except while there is nothing to
// take over: from the start of a `wait` until the next action that posts input or opens something. Input there is noted.
// That next action then needs `handsQuietMs` without any; after `handsQuietTimeoutMs` with no such pause the turn ends
// as it would have at once. From then on, and during every other action, input ends the turn as always; after a brief
// touch the task may then go on by itself (`Session+HandsPause`).
//
// What the plan chose on the screen before the input is not done: the planner is told to look again, an executor plans
// again on a fresh table. Opening an app lands on nothing the owner may have moved, so it only needs the quiet. Words the
// owner says while the turn waits for that quiet are read before the action, an `open` too (`SpeechHold`).
//
// Not input to note: a single Esc (`.escapePressed`, which ends the turn here as its `userActivity` does elsewhere), the
// double Esc, keys that answer the approval panel or come up within its graces, and a guided run's steps.
import Foundation
import OnlySkyContract

/// The owner's input while `turn` has only waited since its last action.
struct OwnerHands {
    let turn: TurnControl
    /// The last input (session clock), nil with none.
    var lastInput: Date?
    var inputs = 0
    /// There was some since the planner last looked at the screen (or since an executor's plan).
    var sinceLook = false

    mutating func note(_ now: Date) {
        lastInput = now
        inputs += 1
        sinceLook = true
    }
}

extension Session {
    /// A `wait` of `control` starts: until its next action the owner's input does not end it.
    func letHandsWork(for control: TurnControl) {
        shared.withLock { state in
            guard state.turn === control, state.ownerHands?.turn !== control else { return }
            state.ownerHands = OwnerHands(turn: control)
        }
    }

    /// The planner is about to look at the screen: input before now is in what it will see.
    func noteLook(for control: TurnControl) {
        shared.withLock { state in
            if state.ownerHands?.turn === control { state.ownerHands?.sinceLook = false }
        }
    }

    /// Before an action on the Mac: waits for the owner's hands to rest, then input ends the turn again. `touched`: there was
    /// input since the last look; `waited`: they were not resting yet. nil when the turn is over (the hands never rested, or it
    /// was cancelled).
    func waitForQuietHands(_ control: TurnControl) async -> (touched: Bool, waited: Bool)? {
        enum Step {
            case quiet(Bool), wait(Int), never
        }
        let start = timing.now()
        let (quietMs, timeoutMs) = (timing.handsQuietMs, timing.handsQuietTimeoutMs)
        var waited = false
        while true {
            let now = timing.now()
            let step = shared.withLock { state -> Step in
                guard let hands = state.ownerHands, hands.turn === control else { return .quiet(false) }
                let rested = hands.lastInput.map { Self.ms(from: $0, to: now) } ?? quietMs
                let left = timeoutMs - Self.ms(from: start, to: now)
                guard rested < quietMs, left > 0 else {
                    // Checked and closed under one lock: input from now on is during the action.
                    state.ownerHands = nil
                    guard rested >= quietMs else {
                        state.instructions.discardAll()
                        return .never
                    }
                    return .quiet(hands.sinceLook)
                }
                return .wait(min(quietMs - rested, left))
            }
            switch step {
            case .quiet(let touched):
                return control.isCancelled ? nil : (touched, waited)
            case .never:
                control.cancel(reason: Messages.suspendedByUser)
                return nil
            case .wait(let milliseconds):
                waited = true
                await timing.sleep(milliseconds)
                if control.isCancelled || Task.isCancelled { return nil }
            }
        }
    }

    private static func ms(from start: Date, to end: Date) -> Int {
        Int((end.timeIntervalSince(start) * 1_000).rounded())
    }
}

/// The owner's hands before an action (`TurnRun.restHands`).
enum HandsRest {
    /// `waited`: the turn stood still for them; words accepted meanwhile come before the action (`TurnRun.heldForWords`).
    case quiet(waited: Bool)
    case turnOver
}

extension TurnRun {
    /// Before an action that posts input or opens an app.
    func restHands(before action: Action) async -> HandsRest {
        guard mode == .act, Self.needsFrontmostApp(action) || Self.opensApp(action) else { return .quiet(waited: false) }
        // The owner's time, not the turn's.
        watchdog.pause()
        defer { watchdog.resume() }
        guard let rest = await session.waitForQuietHands(control) else { return .turnOver }
        if rest.touched { ownerTouchedScreen = .now }
        return .quiet(waited: rest.waited)
    }

    /// `action` was chosen on the screen as it was before the owner's input: not done.
    func chosenBeforeHands(_ action: Action) -> Bool {
        guard ownerTouchedScreen != .no, Self.touchesFrontmostApp(action) else { return false }
        session.emit(.skipped(Messages.screenChangedSinceScreenshot))
        recorder.append(action, outcome: .staleTarget)
        noteReason(.screenChangedSinceScreenshot, Messages.screenChangedSinceScreenshot)
        staleFromScreenChange = true
        // The first time it is no strike against the plan (`escalationStep`).
        staleFromHands = ownerTouchedScreen == .now
        // A planner must look first; an executor is asked again with a fresh table.
        ownerTouchedScreen = inSessionEscalation ? .before : .no
        return true
    }
}

/// Whether the owner used mouse or keyboard since the plan last saw the screen.
enum OwnerTouch {
    case no
    /// Found out before the current action.
    case now
    /// The planner was told already and has not looked since.
    case before
}
