// OnlySkyKit — guide mode («Guida», K2): what dry-run becomes for planner work. The planner runs in
// `PlannerMode.guide`: it looks at the screen, points at where the owner should act (`.guidancePoint`), waits for
// the owner's own step (`.guidanceWaiting`) and never acts.
//
// The guided run:
// - starts when the planner is about to run (`EscalationContext.guidanceStarted`): its hard cap
//   (`SessionTiming.guidanceRunMaxMs`, waits included) starts, and the owner's clicks and keys stop being a
//   takeover (`Session.suspendIfActing`): they are the steps OnlySky waits for;
// - ends when the handler returns, for any reason: the cap stops, the owner's hands are a takeover again, and a
//   mark still up is cleared (`.guidanceCleared`, before the turn's `finished`).
//
// In act mode («Azione») the same run is the part of a task in which the owner asked to be shown or taught. It starts by itself with the
// first mark or wait, and ends with the planner's next action or request for approval («fallo tu»), or with the turn; it may start again.
// While it lasts the owner's hands are noted (`OwnerHands`) as well: the first action after it waits for them to rest, and is
// not done if it was chosen before their last input. A mark the owner did not act on when the turn ends is the answer («dov'è …»): it
// stays, for `Session+Drawings` to take away.
//
// The wait for the owner's step (`waitForOwnerStep`), a small state machine on the session clock:
// - waiting: no click or key yet. «fatto» (or «ok fatto», «avanti», «done»…) on the open microphone, by
//   push-to-talk or typed → settling; an instruction accepted for the turn → `.acted` at once (the planner gets
//   it next); a single Esc → the guided run ends (a written reply with the «continua» hint), it is not the step;
//   `guidanceWaitTimeoutMs` with nothing → `.timedOut`;
// - acting: the owner clicked or typed (the input monitor's activity: clicks, scrolls, keys; never pointer
//   movement). `guidanceQuietMs` after the last one, or `guidanceActingMaxMs` after the first, → settling;
// - settling: the screen gets at most `guidanceSettleTimeoutMs` to stop changing (the settler compares frames
//   from the same capturer that leaves OnlySky's windows out) → `.acted`;
// - from any state: the turn cancelled (a stop word, the kill switch, the talk key, a new command, the guided
//   cap) or over → `.stopped`; secure keyboard input on (the owner typing in a password field), checked at every
//   poll, the last one right before settling → the run ends with a written reply and the «continua» hint,
//   nothing more is captured (not even the settle's frames), `.stopped`.
// `.guidanceWaiting(true)` goes out when the wait starts and `.guidanceWaiting(false)` whenever it ends. The
// time spent waiting is paused on the turn's watchdog: it does not count toward the turn's time limit.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

/// The owner's side of one guided wait: their clicks and keys and «fatto» on the open microphone, recorded only
/// while OnlySky waits (`begin()` … `end()`).
final class GuidanceWaiter: @unchecked Sendable {
    private struct State {
        var waiting = false
        var firstActivity: Date?
        var lastActivity: Date?
        var done = false
        var spoke = false
    }

    private let state = LockedState(State())

    var isWaiting: Bool { state.withLock { $0.waiting } }
    /// The owner's first and last click or key of the current wait (session clock).
    var firstActivity: Date? { state.withLock { $0.firstActivity } }
    var lastActivity: Date? { state.withLock { $0.lastActivity } }
    /// The owner said the step is done.
    var isDone: Bool { state.withLock { $0.done } }
    /// The owner gave an instruction during the wait (`Session.queueInstruction`): the planner takes it next.
    var spoke: Bool { state.withLock { $0.spoke } }

    /// A wait starts: nothing from before it counts.
    func begin() {
        state.withLock { $0 = State(waiting: true) }
    }

    func end() {
        state.withLock { $0.waiting = false }
    }

    /// A click or key at `time`; ignored outside a wait.
    func noteActivity(at time: Date) {
        state.withLock { state in
            guard state.waiting else { return }
            if state.firstActivity == nil { state.firstActivity = time }
            state.lastActivity = time
        }
    }

    /// An instruction accepted during the wait: it ends at once; ignored outside a wait.
    func noteInstruction() {
        state.withLock { state in
            if state.waiting { state.spoke = true }
        }
    }

    /// «fatto»: true when a wait took it.
    func noteDone() -> Bool {
        state.withLock { state -> Bool in
            guard state.waiting else { return false }
            state.done = true
            return true
        }
    }
}

/// A guided run in progress, as the session sees it.
struct GuidedRun {
    let turn: TurnControl
    let waiter: GuidanceWaiter
}

/// What the owner says on the open microphone to tell OnlySky the step it showed is done.
enum GuidancePhrases {
    static let done: Set<String> = [
        "fatto", "ok fatto", "okay fatto", "ho fatto", "fatto ok", "avanti", "vai avanti",
    ]

    /// «Fallo tu», «ok, continua tu»: the owner hands the rest of a taught task over.
    static func handsOver(_ text: String) -> Bool {
        let words = TextNormalizer.normalize(Conversation.withoutName(text)).split(separator: " ").map(String.init)
        // «Fallo per me» needs its «per».
        return [words, words.filter { !softening.contains($0) && !EnglishPhrases.softening.contains($0) }].contains { said in
            let said = said.joined(separator: " ")
            return handOver.contains(said) || EnglishPhrases.handOver.contains(said)
        }
    }

    private static let handOver: Set<String> = [
        "fallo tu", "falla tu", "fai tu", "continua tu", "vai avanti tu", "vai tu", "pensaci tu", "finisci tu", "finiscilo tu", "fallo te", "fai te", "fallo per me",
    ]
    private static let softening: Set<String> = ["ok", "okay", "no", "dai", "allora", "va", "bene", "ma", "e", "per", "favore", "grazie", "pure", "ora", "adesso"]

    /// The whole sentence (the name in front allowed) is one of `done`.
    static func isDone(_ text: String) -> Bool {
        let normalized = TextNormalizer.normalize(Conversation.withoutName(text))
        return done.contains(normalized) || EnglishPhrases.stepDone.contains(normalized)
    }
}

extension TurnRun {
    /// The longest note shown with a mark (the planner already keeps it to 80 characters).
    static let maxGuidanceNoteLength = 200
    /// The journal's limit name for the guided run's hard cap (`ended`: `limit:guide-time`).
    static let guidedLimitName = "guide-time"

    /// The planner is about to run in guide mode, or points in act mode: the cap starts and the owner's hands become the steps.
    func startGuidedRun() {
        guard guidanceWaiter == nil, !isCancelled else { return }
        guided = true
        guidanceWaiter = session.beginGuidedRun(for: control)
        if mode == .act { session.letHandsWork(for: control) }
        let control = self.control
        let progress = self.progress
        let seconds = timing.guidanceRunMaxMs / 1_000
        let message = mode == .act ? Messages.teachingCap(seconds: seconds) : Messages.guidanceRunCap(seconds: seconds)
        let cap = TurnWatchdog(clock: timing.now, asleep: timing.asleep)
        guidanceCap = cap
        cap.start(from: timing.now(), limitSeconds: Double(timing.guidanceRunMaxMs) / 1_000, pollMs: timing.watchdogPollMs) {
            control.cancel(reason: message)
            if control.cancelReason == message {
                progress.withLock { progress in
                    progress.limitReached = true
                    if progress.limit == nil { progress.limit = Self.guidedLimitName }
                }
            }
        }
    }

    /// The handler returned: the cap stops, the owner's hands are a takeover again, the mark goes. In act mode one that is the
    /// answer stays (`Session.keepMark`), unless the planner acts now (`handedOver`).
    func endGuidedRun(handedOver: Bool = false) {
        guard guidanceWaiter != nil else { return }
        guidanceCap?.stop()
        session.endGuidedRun(for: control)
        guidanceWaiter = nil
        guard guidanceMarkShown else { return }
        guidanceMarkShown = false
        let isAnswer = mode == .act && !handedOver && !guidanceStepDone && !isCancelled && failure == nil
        if isAnswer { session.keepMark() } else { session.emit(.guidanceCleared) }
    }

    /// Act mode: the planner goes on by itself, so what the owner does is no step any more.
    func takeOverFromOwner() {
        if mode == .act { endGuidedRun(handedOver: true) }
    }

    /// `point_at`: the mark at `point` (global screen points) with `note` (model text, kept plain), replacing
    /// the previous one.
    func showGuidancePoint(_ point: CGPoint, note: String) {
        guard !ended, !isCancelled else { return }
        if mode == .act { startGuidedRun() }
        guard guidanceWaiter != nil else { return }
        pointsShown += 1
        guidanceMarkShown = true
        guidanceStepDone = false
        session.markTaken()
        // `scrub` adds «…» to a clipped text: the whole note stays within the bound.
        session.emit(.guidancePoint(point: point, note: Messages.scrub(note, maxLength: Self.maxGuidanceNoteLength - 1)))
    }

    /// `wait_for_user`: the owner's step (see the file's header).
    func waitForOwnerStep() async -> GuidanceWait {
        guard !ended, !isCancelled else { return .stopped }
        if mode == .act { startGuidedRun() }
        guard let waiter = guidanceWaiter else { return .stopped }
        let start = timing.now()
        // Recording starts before the owner is told: a click right after `.guidanceWaiting(true)` counts.
        waiter.begin()
        watchdog.pause()
        session.emit(.guidanceWaiting(true))
        let answer = await ownerStep(waiter, since: start)
        waiter.end()
        watchdog.resume()
        guidanceWaitMs += elapsedMs(since: start)
        if answer == .acted, !waiter.spoke { guidanceStepDone = true }
        session.emit(.guidanceWaiting(false))
        return answer
    }

    private func ownerStep(_ waiter: GuidanceWaiter, since start: Date) async -> GuidanceWait {
        let poll = UInt64(max(1, timing.guidancePollMs)) * 1_000_000
        while true {
            if isCancelled || ended { return .stopped }
            // The owner may be typing a secret now (a password field): the run ends, nothing is captured. This is
            // also the last look before settling (no suspension point between here and the settle's frames).
            if endIfSecureInput() != nil { return .stopped }
            // The owner spoke an instruction: the planner gets it with its next request, now. Nothing was done on
            // the screen, so no settle.
            if waiter.spoke { return .acted }
            if waiter.isDone { break }
            let now = timing.now()
            if let first = waiter.firstActivity, let last = waiter.lastActivity {
                if Self.ms(from: last, to: now) >= timing.guidanceQuietMs
                    || Self.ms(from: first, to: now) >= timing.guidanceActingMaxMs {
                    break
                }
            } else if Self.ms(from: start, to: now) >= timing.guidanceWaitTimeoutMs {
                return .timedOut
            }
            // Real time: the comparisons above read the session clock.
            try? await Task.sleep(nanoseconds: poll)
        }
        _ = await deps.settler.waitForSettle(timeoutMs: timing.guidanceSettleTimeoutMs)
        return isCancelled || ended ? .stopped : .acted
    }

    private static func ms(from start: Date, to end: Date) -> Int {
        Int((end.timeIntervalSince(start) * 1_000).rounded())
    }
}

extension Session {
    /// A guided run of `control` starts: the owner's clicks and keys go to its waiter, never suspend it.
    func beginGuidedRun(for control: TurnControl) -> GuidanceWaiter {
        let waiter = GuidanceWaiter()
        shared.withLock { $0.guidedRun = GuidedRun(turn: control, waiter: waiter) }
        return waiter
    }

    func endGuidedRun(for control: TurnControl) {
        shared.withLock { state in
            if state.guidedRun?.turn === control { state.guidedRun = nil }
        }
    }

    /// The owner said the step is done (`GuidancePhrases`): true when the running guided run was waiting for it.
    func noteGuidanceDone() -> Bool {
        let waiter = shared.withLock { state -> GuidanceWaiter? in
            guard let run = state.guidedRun, run.turn === state.turn, !run.turn.isFinished else { return nil }
            return run.waiter
        }
        return waiter?.noteDone() ?? false
    }

    /// A single Esc while the running guided run waits for the owner's step: not the step, the end of the run
    /// (`Messages.guidanceEndedByEscape`, or act mode's own, resumable with «continua»). Nothing outside a wait.
    func endGuidedWaitByEscape() {
        let turn = shared.withLock { state -> TurnControl? in
            guard let run = state.guidedRun, run.turn === state.turn, !run.turn.isFinished, run.waiter.isWaiting else {
                return nil
            }
            return run.turn
        }
        turn?.cancel(reason: mode == .act ? Messages.teachingEndedByEscape : Messages.guidanceEndedByEscape)
    }

    /// What the owner says to a guided wait: «fatto», or in act mode «fallo tu», which the same task gets as its next words. True:
    /// it was that, and is taken.
    func answersGuidedWait(_ text: String) -> Bool {
        if GuidancePhrases.isDone(text) { return noteGuidanceDone() }
        guard mode == .act, GuidancePhrases.handsOver(text) else { return false }
        // Between two steps too, while OnlySky looks at the screen.
        let isTeaching = shared.withLock { state in
            state.guidedRun.map { $0.turn === state.turn && !$0.turn.isFinished && !$0.turn.isCancelled } ?? false
        }
        return isTeaching && queueInstruction(text)
    }

    /// Real input during the running turn's guided run: the owner doing the step, recorded if OnlySky waits for
    /// it. True when the turn is guided (it is then never suspended).
    func noteGuidedActivity(_ state: Shared, at time: Date) -> Bool {
        guard let run = state.guidedRun, run.turn === state.turn, !run.turn.isFinished else { return false }
        run.waiter.noteActivity(at: time)
        return true
    }
}
