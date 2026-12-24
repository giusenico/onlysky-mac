// OnlySkyKit — what is said about OnlySky itself: where it writes (`Session+Bar`), what it drew (`Session+Drawings`), how fast it moves
// (`Session+Pace`), what it remembers of the owner (`Session+Preferences`). Never a turn nor an instruction for the running one: nothing is
// journaled or remembered with the turns, no planner is asked, and what runs goes on.
import Foundation
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

extension Session {
    /// Typed, or said with the talk key: the owner's, at once. False: it is about something else.
    @discardableResult
    func takesOwnWords(_ text: String) -> Bool {
        movesBar(text) || changesPace(text) || changesPreferences(text)
    }

    /// What `takesOwnWords` would take.
    func isAboutItself(_ text: String) -> Bool {
        !BarPhrases.commands(text).isEmpty || asksToClearDrawings(text) || paceCommand(text) != nil || preferenceCommand(text) != nil
    }

    /// «Lascia stare, ricorda che…», «basta, spostati in alto»: what `text` asks of OnlySky itself after dropping the task. Nil when that is anything else.
    func ownWordsAfterDrop(_ text: String) -> String? {
        OpenMicFilter().replacement(in: text).flatMap { isAboutItself($0) ? $0 : nil }
    }

    /// Said to the open microphone. Words that anybody may say to a person («spostati») need a conversation with OnlySky or a running task, with
    /// nobody else talking, or the judge's word. True: nothing more to do with `text`.
    func takesOwnWordsBySpeech(_ text: String, context: OpenMicContext, speaker: SentenceSpeaker?, generation: Int) async -> Bool {
        if clearsDrawings(text) { return true }
        guard isAboutItself(text) else { return false }
        let isCertain = Conversation.saysName(text) || BarPhrases.isUnmistakable(text)
        // What is said while the board draws is for the diagram.
        guard isCertain || !shared.withLock({ $0.board?.isDrawing == true }) else { return false }
        if !isCertain, !(context.inConversation || context.turnRunning) || peopleTalking(now: timing.now()) {
            let verdict = await verdictWhileRunning(text, speaker: speaker).verdict
            guard isListening(generation) else { return true }
            guard verdict == .forAssistant || verdict == .conversation else {
                ignore(text, Messages.ignoredNotSure, wasForIt: false)
                return true
            }
        }
        return await takesOwnWords(text, of: speaker, generation: generation)
    }

    /// The same, for words known to be for OnlySky, in the voice of `speaker`. What lasts beyond a turn is the owner's to say: a voice that is
    /// not surely theirs (none learned, not sure, a video playing) is asked about with a click.
    func takesOwnWords(_ text: String, of speaker: SentenceSpeaker?, generation: Int) async -> Bool {
        guard let command = preferenceCommand(text) else { return takesOwnWords(text) }
        let verdict = await speaker?.verdict(timing: timing)
        // A double Escape came while the voice was being told apart.
        guard isListening(generation) else { return true }
        switch verdict {
        case .owner: return takesOwnWords(text)
        case .other:
            emit(.voiceNotice(Messages.preferencesOfOwner))
            return true
        case .unsure(leansToOwner: true) where speaker.map({ followsOwner($0) }) == true: return takesOwnWords(text)
        case .unsure, nil: return asksBeforeChanging(command, whileListening: generation) || takesOwnWords(text)
        }
    }
}
