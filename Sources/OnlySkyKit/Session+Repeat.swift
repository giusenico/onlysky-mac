// OnlySkyKit — «ancora», «di più», «altre due volte» right after a step that needed no model (`RepeatPhrases`): the same step again, at once.
//
// Only for `repeatWindowMs` from it, with nothing said or done by OnlySky in between: after an answer "more" is about the answer. Only in the same
// app, but for the sound and the brightness. People say these words to each other: with a voice near the microphone that was not for OnlySky they are
// nobody's order (`Session+PeopleTalking`).
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The last turn's steps, all of them done, that may be done again.
struct RepeatableSteps {
    let actions: [Action]
    /// The bundle ID of the app they were done in.
    let app: String
    let until: Date
    /// Of a scroll that went on by itself until it was stopped: «continua» takes it up, as it was.
    var scroll: SteadyScroll?

    /// ⌥⌫ was for the text it was said about: in another app the same key takes away something else.
    func isFor(_ appInFront: String) -> Bool {
        app == appInFront || actions.allSatisfy(RepeatPhrases.isOfTheMac)
    }

    func again(_ text: String) -> RepeatableSteps? {
        if scroll != nil { return TurnMemory.isContinuation(text) ? self : nil }
        return RepeatPhrases.actions(text, after: actions).map { RepeatableSteps(actions: $0, app: app, until: until) }
    }
}

extension Session {
    /// What `text` does again now; nil when it is about something else.
    func repeats(_ text: String, now: Date) -> RepeatableSteps? {
        shared.withLock { state in
            guard let last = state.repeatable, now < last.until, !Self.turnRunning(state), state.memoryAsked.isEmpty, state.handsPause == nil, !peopleTalking(state, now: now) else { return nil }
            return last.again(text)
        }
    }

    /// The same for the turn of `text`, which has begun: whatever it does, the steps before it are no longer the last thing done. Only the stop
    /// that ended a scroll leaves it to be taken up.
    func takeRepeated(_ text: String, now: Date) -> RepeatableSteps? {
        let isStop = deps.router.grammar.isStop(text, whileRunning: true)
        return shared.withLock { state in
            defer { if !isStop || state.repeatable?.scroll == nil { state.repeatable = nil } }
            guard let last = state.repeatable, now < last.until, state.memoryAsked.isEmpty else { return nil }
            return last.again(text)
        }
    }

    /// `actions` were just done, all of them, in `app`; `scroll`: until it was stopped.
    func noteRepeatable(_ actions: [Action], in app: String, scroll: SteadyScroll? = nil) {
        guard !actions.isEmpty, actions.allSatisfy(RepeatPhrases.isHarmless) else { return }
        let until = timing.now().addingTimeInterval(Double(timing.repeatWindowMs) / 1_000)
        shared.withLock { $0.repeatable = RepeatableSteps(actions: actions, app: app, until: until, scroll: scroll) }
    }
}
