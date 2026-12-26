// OnlySkyKit — whom the owner is talking to: whether people are talking to each other near the open microphone.
//
// A sentence that was not for OnlySky says so (Core's filter: `.notARequest`; the addressee judge: a clear no), and so does
// a command taken from the end of a longer one (`TurnRun.trailingCommand`): what came before it was said to somebody else.
// So do two sentences in two voices, unless both were for OnlySky (`Session+Speaker`), and one that only the owner may say.
// For `peopleTalkingMs` from the last one:
// - an open conversation with OnlySky counts for nothing when a sentence arrives with no task running, so no follow-up and
//   no order skips the judge because of it, and no look is taken without asking (`Admission.talkOrLook`);
// - the judge is told, always, also for what is said during a task;
// - with no verdict a sentence heard with no task running is dropped, a likely one too.
// Plain commands, stop words, the answer to OnlySky's own question and what is said during a task keep their rules.
// OnlySky's name in a sentence and the talk key end it at once; so does switching listening off.
//
// Once the owner's voice was learned, one such sentence in it, or in a voice that cannot be told, is not enough: the owner thinks aloud, too.
// It takes a second one within the same time, with nothing said to OnlySky between them. Somebody else's voice says it at once. And a no
// of the judge that was told that people are talking is no new sign, or that would go on for as long as somebody speaks.
//
// Whatever is going on, right after OnlySky spoke or did something an order that only a Mac can carry out is for it (`isNextOrder`).
//
// To read an alert aloud asks for more (`isOverheard`): there any voice of the last seconds counts.
//
// Not a sign of it: a sentence that says OnlySky's name, whatever became of it; an acknowledgement, a noise, a fragment, a
// doubt, a sentence dropped for a limit, a confirmation or a turn that was over. Privacy: only the date of the last sign is
// kept, in memory. Nothing of what was said is kept, logged, journaled or sent; the judge gets a yes or no.
import Foundation
import OnlySkyCore

extension Session {
    /// `sentence`, or what came before the command at its end, was not for OnlySky. Its name in it says otherwise.
    /// `speaker`: whose voice it was, as far as it is known by now; nil when voices are not told apart.
    func notePeopleTalking(after sentence: String, by speaker: SentenceSpeaker?) {
        guard !Conversation.saysName(sentence) else { return }
        guard let speaker, speaker.fact != .someoneElse else {
            notePeopleTalking()
            return
        }
        let now = timing.now()
        let isSecond = shared.withLock { state -> Bool in
            guard state.openMic.status == .on else { return false }
            defer { state.openMic.remarkAt = now }
            return peopleTalking(state, now: now)
                || state.openMic.remarkAt.map { now.timeIntervalSince($0) * 1_000 < Double(timing.peopleTalkingMs) } ?? false
        }
        if isSecond { notePeopleTalking() }
    }

    /// Something said just now was not for OnlySky. Nothing once listening is off.
    func notePeopleTalking() {
        let now = timing.now()
        shared.withLock { state in
            if state.openMic.status == .on { state.openMic.peopleTalkingAt = now }
        }
    }

    /// The owner speaks to OnlySky: its name in a sentence, the talk key.
    func endPeopleTalking() {
        shared.withLock { state in
            (state.openMic.peopleTalkingAt, state.openMic.remarkAt) = (nil, nil)
            state.openMic.voices.forgetConversation()
        }
    }

    /// The next step of what OnlySky just said or did, though people are talking: nobody else in the room could carry it out.
    func isNextOrder(_ text: String, now: Date) -> Bool {
        let isRecent = shared.withLock { state in
            [state.conversationUntil, state.actedUntil].contains { $0.map { now < $0 } ?? false }
        }
        return isRecent && peopleTalking(now: now) && OpenMicFilter().isOrderForAMac(text)
    }

    /// Under the lock: somebody else may hear what is said aloud now. People are talking, or a voice that is not surely the owner's has just said
    /// something, whatever it was and whomever it was for, or is saying it (`isHearing`).
    func isOverheard(_ state: Shared, isHearing: Bool, now: Date) -> Bool {
        let isRecent = { (date: Date) in now.timeIntervalSince(date) * 1_000 < Double(self.timing.overheardMs) }
        let mic = state.openMic
        return isHearing || mic.partial != nil || mic.processing || !mic.backlog.isEmpty || peopleTalking(state, now: now)
            || mic.voices.sentences.contains { sentence in if case .other = sentence.voice { isRecent(sentence.at) } else { false } }
            || mic.letGoAt.map(isRecent) ?? false
    }

    func peopleTalking(now: Date) -> Bool {
        shared.withLock { peopleTalking($0, now: now) }
    }

    /// The same, under the session's lock.
    func peopleTalking(_ state: Shared, now: Date) -> Bool {
        state.openMic.peopleTalkingAt.map { now.timeIntervalSince($0) * 1_000 < Double(timing.peopleTalkingMs) } ?? false
    }

    /// How many sentences were let go since this was last asked, by reason.
    func takeLetGo() -> [String: Int] {
        shared.withLock { state in
            defer { state.openMic.letGo = [:] }
            return state.openMic.letGo
        }
    }
}
