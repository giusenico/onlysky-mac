// OnlySkyKit — the task waits while the owner is correcting it (continuous listening with partials).
//
// While a turn runs, a partial that Core's filter judges at least `.likelyCommand`, with words that may correct what is
// being done (`OpenMicFilter.mayCorrect`: «no», «invece», «quello»), holds the turn before its NEXT action on the Mac.
// Anything else said meanwhile stops nothing: the work goes on while the owner speaks, and takes the words when they are
// accepted. It is held until that sentence is accepted, dropped or discarded, and at most `SessionTiming.speechHoldMs`
// after its last partial (or until a partial no longer looks addressed). So «no, quello sotto» is heard before the
// click it corrects. A sentence that counts only because OnlySky has just replied holds nothing: it may be a voice in
// the room (`Session.isForTask`). If the words were accepted for the task, the held action is not performed: the
// planner is told and takes them; an executor's turn goes on with the planner (`TurnRun+Executor`), or, without one,
// ends there and the words are the next turn. Words that only add a request («e aprimi il calendario»,
// `OpenMicFilter.isAddition`) correct nothing: the held action goes on, with all its checks, and they are taken after
// it, as words that came during it. Never after an approval, nor after the owner's hands.
//
// It never holds inside an action, and asks nothing: a confirmation is shown, answered and followed by its action as
// if nobody spoke. Whatever cancels the turn ends the hold at once. The time held is not the turn's time (the
// watchdog is paused, as for a confirmation). Kept in memory only, without the words.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The open sentence that holds the running turn.
struct SpeechHold: Sendable {
    /// Its segment (`SpeechPartial.segmentID`).
    let segment: Int
    /// `speechHoldMs` after its last partial (session clock).
    var until: Date
}

extension Session {
    /// A partial of `segment`, `addressed` or not, while the session's lock is held.
    func noteSpeechHold(segment: Int, addressed: Bool, now: Date, in state: inout Shared) {
        guard addressed, let turn = state.turn, !turn.isFinished, !turn.isCancelled else {
            releaseSpeechHold(segment: segment, in: &state)
            return
        }
        state.speechHold = SpeechHold(segment: segment, until: now.addingTimeInterval(Double(timing.speechHoldMs) / 1_000))
    }

    /// The sentence was accepted, dropped or discarded (nil: whatever holds, listening is over).
    func releaseSpeechHold(segment: Int?, in state: inout Shared) {
        guard let hold = state.speechHold, segment == nil || hold.segment == segment else { return }
        state.speechHold = nil
        state.speechHoldWaiter?.yield()
    }

    /// Waits while a sentence holds `control`'s turn; false when none does. Ends at once when the calling task is
    /// cancelled.
    func waitWhileHeld(_ control: TurnControl) async -> Bool {
        var waited = false
        while !Task.isCancelled {
            let (stream, wake) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
            let now = timing.now()
            let until = shared.withLock { state -> Date? in
                guard let hold = state.speechHold, state.turn === control, !control.isCancelled, hold.until > now else { return nil }
                state.speechHoldWaiter = wake
                return hold.until
            }
            guard let until else { break }
            waited = true
            let sleep = timing.sleep
            await withTaskGroup(of: Void.self) { group in
                group.addTask { for await _ in stream { break } }
                group.addTask { await sleep(Int((until.timeIntervalSince(now) * 1_000).rounded(.up))) }
                await group.next()
                group.cancelAll()
            }
            shared.withLock { state in
                state.speechHoldWaiter = nil
                // Its time is up, with no partial since.
                if state.speechHold?.until == until { state.speechHold = nil }
            }
        }
        return waited
    }
}

extension TurnRun {
    /// Before an action on the Mac: waits while the owner is speaking to OnlySky. True when words were accepted for
    /// this turn meanwhile: they come before `action`, which is not performed. `waitedForHands`: the turn has just stood
    /// still for the owner's hands, and words accepted then count too. `approved`: the owner approved it on the planner's
    /// panel, which words accepted since then have voided, held or not. Words that all only add a request leave `action`
    /// right and stay queued, except in those two cases.
    func heldForWords(_ action: Action, waitedForHands: Bool, approved: Bool) async -> Bool {
        guard mode == .act, Self.needsFrontmostApp(action) || Self.opensApp(action) else { return false }
        let start = timing.now()
        watchdog.pause()
        let waited = await session.waitWhileHeld(control)
        watchdog.resume()
        if waited {
            holds += 1
            holdMs += elapsedMs(since: start)
        }
        guard waited || waitedForHands || approved, !isCancelled else { return false }
        let words = session.waitingInstructions(for: control)
        guard !words.isEmpty else { return false }
        let filter = OpenMicFilter()
        if !waitedForHands, !approved, words.allSatisfy(filter.isAddition) { return false }
        recordSkipped(action, .ownerSpoke, Messages.heldForWords)
        return true
    }

    static func opensApp(_ action: Action) -> Bool {
        if case .open = action { return true }
        return false
    }
}
