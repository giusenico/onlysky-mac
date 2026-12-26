// OnlySkyKit — what is said about OnlySky itself: where it writes (`Session+Bar`), what it drew (`Session+Drawings`), how fast it moves
// (`Session+Pace`), the numbers over the controls (`Session+Numbers`), what it remembers of the owner (`Session+Preferences`), what it is doing in
// the background (`Session+Background`), what it is waiting for (`Session+Alerts`) or rings for (`Session+Ring`), the end of a dictation
// (`Session+DictationMode`), what can be said to it (`Session+Help`). Never a turn nor an instruction for the running one: nothing is
// journaled or remembered with the turns, no planner is asked, and what runs goes on.
import Foundation
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

extension Session {
    /// Typed, or said with the talk key: the owner's, at once. False: it is about something else.
    @discardableResult
    func takesOwnWords(_ text: String) -> Bool {
        let isForHelp = changesHelp(text)
        guard isForHelp || quietsRing(text) || movesBar(text) || readsOn(text)
            || changesPace(text)
            || changesNumbers(text)
            || endsDictation(text)
            || changesAlerts(text)
            || changesPreferences(text)
            || tellsBackgroundTasks(text) || stopsBackgroundTasks(text) else { return false }
        // One of the sentences of the list, or any other: the list has done its work.
        if !isForHelp { closeHelp() }
        ownerIsHeard()
        somebodyIsHere()
        return true
    }

    /// A Mac used by voice alone looks idle to macOS: its display would go off before the answer is read.
    func somebodyIsHere() {
        if deps.screenIsLocked?() != true { deps.ownerIsHere?() }
    }

    /// What `takesOwnWords` would take.
    func isAboutItself(_ text: String) -> Bool {
        helpCommand(text) != nil || isAboutRing(text) || !BarPhrases.commands(text).isEmpty || asksToReadOn(text) || asksToClearDrawings(text)
            || paceCommand(text) != nil
            || numbersCommand(text) != nil
            || asksToEndDictation(text)
            || alertWords(text) != nil
            || preferenceCommand(text) != nil
            || BackgroundQuestion.isAsked(text) || backgroundStop(text) != nil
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
        // «Aiuto!» from the room is no request to be shown a list.
        if HelpPhrases.isCry(text), !Conversation.saysName(text), !context.inConversation || peopleTalking(now: timing.now()) { return false }
        // With a cut reply up, whoever says to read on is reading it. School has «compiti» too: with none here, it may be a question for somebody else.
        let isCertain = Conversation.saysName(text) || BarPhrases.isUnmistakable(text) || asksToReadOn(text) || isSurelyOfAlerts(text) || isAboutRunningTasks(text)
            || isSurelyForHelp(text) && !peopleTalking(now: timing.now())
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
