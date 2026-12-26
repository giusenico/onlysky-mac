// OnlySkyKit — start while speaking (K2, continuous listening only, behind `SharedSettings.quickReaction`).
//
// The listener transcribes the open sentence while it is still being spoken (`SpeechPartial`). Kit:
// - drops a partial whose segment is no longer the open one (`ContinuousListening.openSegmentID`), one in
//   OnlySky's own voice, and every partial while the microphone is muted or held by push-to-talk;
// - shows the sentence forming (`.partial(text)`) only while Core's filter judges it at least `.likelyCommand`
//   (or a stop-listening phrase): speech that would be ignored never reaches the bar;
// - holds the running task before its next action while such a sentence is being spoken, unless it counts only for the
//   conversation window (`SpeechHold`, `Session.isForTask`);
// - acts on a partial in one case only: while a turn runs, a stop word (`InstantGrammar.isStop`, running)
//   stops it at once, as the stop word's own turn would (instructions dropped, speech stopped, the task
//   forgotten); that sentence's final then starts nothing, unless it goes on with a new request («Lascia stare, apri
//   Spotify»: `Session.heardAfterItsStop`);
// - asks the listener to close the sentence early (`closeSegmentEarly`) once a partial with all its words (stable, or read
//   after the last of them: `SpeechPartial.coversSpeech`) is a complete command Core's filter is certain about (`.command`
//   in context) that the instant grammar parses (after the name, for «OnlySky, …»), or a question that looks addressed
//   (`isFinishedQuestion`): `.certain`, about four tenths of a second of silence. Any other sentence that looks addressed and
//   sounds finished (`OpenMicFilter.looksFinished`, or `soundsWhole` with no mark at its end) is only `.likely`, half a second:
//   its full stop may be a pause. The rest waits for its whole silence. Once per text and degree: new words make a new request
//   possible. What comes after a sentence cut too soon is an instruction for the task it started;
// - asks it to wait longer than that (`expectMore`) while the words cannot be the end of a request: «apri la…», "search for…"
//   (`OpenMicFilter.isPlainlyUnfinished`).
// - opens the app the sentence needs before it is over, and at its first silence makes ready what comes next (`Session+HeadStart`).
// The final transcript stays the single source of truth for everything else that runs. Every sentence that showed a partial
// ends on the bar with its turn's `.heard`, or with `.partial("")` (ignored, queued, dropped, listening off, or
// discarded by Speech with no final: `SpeechPartial.discarded`, which also forgets what its partials did).
// Partial text is never journaled, logged or stored: it lives in `OpenMicState.partial` until its final.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkySpeech

/// A continuous listener that can transcribe the open sentence while it is spoken (`VADContinuousListener`).
protocol PartialTranscriberSetting: Sendable {
    /// A transcriber turns partials on; nil turns them off.
    func setPartialTranscriber(_ transcriber: (any SpeechTranscribing)?)
}

extension VADContinuousListener: PartialTranscriberSetting {}

/// The open sentence as its partials show it (`OpenMicState.partial`).
struct PartialSegment: Sendable {
    let id: Int
    var text: String
    /// When `text` first appeared (session clock): the sentence's last words were in place from then on.
    var wordsSince: Date
    /// `.partial(text)` was sent for this sentence at least once.
    var shown = false
    /// `closeSegmentEarly` was asked for the current text, this surely (new words reset it: the request lapsed).
    var closeAsked: EarlyCloseConfidence?
    /// The connection to the API was seen to for this sentence (`openConnectionWhileSpeaking`).
    var connectionSeenTo = false
    /// The step the last partial began with, and the one taken for this sentence (`Session+HeadStart`).
    var leadingStep: Action?
    var headStart: HeadStart?
    /// What was made ready at a first silence after `text`, and how many times the judge was asked then.
    var early: EarlyReading?
    var earlyJudgements = 0
    /// How many times the planner was asked ahead (`PreparedScreen`).
    var earlyRequests = 0
    /// A stop word in it stopped the running turn; `InstructionQueue.ownerActs` right after. Its final starts nothing,
    /// unless a new request follows the stop word («Lascia stare, apri Spotify»: `heardAfterItsStop`).
    var stoppedAt: Int?
    var stoppedTurn: Bool { stoppedAt != nil }
}

/// How continuous listening heard a sentence that became a turn, for the journal.
struct ListeningNote: Sendable, Equatable {
    /// The sentence was asked to close early: its partial was a complete command, a question or sounded finished.
    var earlyClose = false
    /// When the final's words were already all in a partial (session clock); nil when the final says something
    /// else (no measure then).
    var wordsSince: Date?
    /// Whose voice it was, when it could be told; the journal gets its label.
    var speaker: SentenceSpeaker?
    /// How long the addressee judge took to say that it was for OnlySky; nil when it was not asked.
    var judgeMs: Int?
    /// It was asked before the sentence was known to be over (`EarlyReading`).
    var judgedEarly = false
    /// The app opened, or the step taken, while the sentence was still being said.
    var headStart: HeadStart?
    /// People seemed to be talking to each other when it was heard.
    var peopleTalking = false
    /// How long it had been silent when it was taken as over; nil when it was cut while still being said.
    var closingSilenceMs: Int?
}

extension Session {
    /// Listening starts: partials on (with the session's transcriber) or off, as `deps.quickReaction` says.
    /// Returns whether to read them.
    func configurePartials(_ listener: any ContinuousListening) -> Bool {
        guard let setting = listener as? PartialTranscriberSetting else { return false }
        setting.setPartialTranscriber(deps.quickReaction ? deps.transcriber : nil)
        return deps.quickReaction
    }

    /// The bar's forming sentence is gone: `.partial("")` if one is up.
    func clearPartialOnBar(_ state: inout Shared) {
        guard state.openMic.barText != nil else { return }
        state.openMic.barText = nil
        emit(.partial(""))
    }

    /// Speech dropped segment `id` after showing a partial of it, with no final (`SpeechPartial.discarded`): its
    /// forming line leaves the bar, and what its partials did is forgotten, so the next final does not take its
    /// partial (and is not swallowed when that partial had stopped the turn).
    private func discardedPartial(segment id: Int, generation: Int) {
        shared.withLock { state in
            guard state.openMic.generation == generation else { return }
            boardSentenceIsOver(id, in: &state)
            guard let tracked = state.openMic.partial, tracked.id == id else { return }
            state.openMic.partial = nil
            releaseSpeechHold(segment: id, in: &state)
            if tracked.shown { clearPartialOnBar(&state) }
        }
    }

    /// The open sentence is discarded (muted, push-to-talk took the microphone): forgotten, and off the bar.
    func dropOpenPartial(_ state: inout Shared) {
        releaseSpeechHold(segment: state.openMic.partial?.id, in: &state)
        if let id = state.openMic.partial?.id { boardSentenceIsOver(id, in: &state) }
        guard state.openMic.partial != nil || state.openMic.barText != nil else { return }
        state.openMic.partial = nil
        clearPartialOnBar(&state)
    }

    private struct PartialReaction {
        var stop: TurnControl?
        var stoppedAt = 0
        var backgroundRuns = false
        var close: (segment: Int, confidence: EarlyCloseConfidence)?
        var expectsMore = false
        var opensConnection = false
    }

    /// One partial of the open sentence (see the file's header).
    func heardPartial(_ partial: SpeechPartial, generation: Int) {
        guard let listener = deps.continuousListener else { return }
        if partial.discarded {
            discardedPartial(segment: partial.segmentID, generation: generation)
            return
        }
        let text = partial.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Stale: its sentence has ended (its final is the truth now) or another one is open.
        guard !text.isEmpty, listener.openSegmentID == partial.segmentID else { return }
        if heardForDictation(partial, text: text, listener: listener, generation: generation) { return }
        // While the live board draws, the words are its own (`Session+Board`).
        if heardForBoard(partial, text: text, listener: listener, generation: generation) { return }
        let now = timing.now()
        let context = openMicContext(now: now)
        let filter = OpenMicFilter()
        let judged = filter.judge(text, context: context)
        let addressed = switch judged {
        case .command, .likelyCommand: true
        case .ignore, .unsure: false
        }
        // One of the numbers that are up (`Session+Numbers`).
        let isNumber = isForNumbers(text) && (Conversation.saysName(text) || !peopleTalking(now: now))
        let visible = addressed || isNumber || filter.isStopListening(text)
        // «Annulla…» may go on with «l'avviso»: with one standing, the word stops the task only once nothing follows it.
        let mayBeOfAlerts = !partial.coversSpeech && mayOpenAlertCommand(text)
        let stops = !mayBeOfAlerts && deps.router.grammar.isStop(text, whileRunning: true)
        // Of a locked Mac only a stop counts (`Session+ContinuousListening`).
        if !stops, deps.screenIsLocked?() == true || followsCutDictation(text) { return }
        // Right after something was done the next step is likely: it only shortens the wait.
        let mayBeNext = addressed || afterActing(context, now: now).map { next in
            switch filter.judge(text, context: next) {
            case .command, .likelyCommand: true
            case .ignore, .unsure: false
            }
        } ?? false
        // A text to write is a whole command wherever it stops: «scrivi ci vediamo domani con» is not over all the same.
        let isUnfinished = !stops && filter.isPlainlyUnfinished(text)
        let complete: EarlyCloseConfidence? = if isNumber {
            !(partial.isStable || partial.coversSpeech) ? nil : NumberPhrases.mayGoOn(text) ? .likely : .certain
        } else if isUnfinished {
            nil
        } else if (partial.isStable || partial.coversSpeech)
            && (isCertainCommand(text, judged: judged) || numbersCommand(text) != nil || isSurelyForHelp(text) || (addressed && Self.isFinishedQuestion(text))) {
            .certain
        } else if partial.coversSpeech, mayBeNext, filter.looksFinished(text) || filter.soundsWhole(text) {
            .likely
        } else {
            nil
        }
        let holds = context.turnRunning && (mayBeOfAlerts || addressed && Self.isForTask(text) && filter.mayCorrect(text))
        let lead = isNumber ? nil : leadingStep(in: text, context: context)
        let opensAhead = lead != nil && opensAhead(judged, context: context, now: now)
        let pauses = pausesAfterApp(lead, in: text, covers: partial.coversSpeech)
        let early = partial.coversSpeech && !isNumber ? earlyPlan(for: text, judged: judged, context: context, now: now) : nil
        let reaction = shared.withLock { state -> PartialReaction? in
            guard state.openMic.generation == generation, state.openMic.status == .on, !state.stopped,
                  state.openMic.speaking == 0, state.pushToTalkHold == nil,
                  !state.openMic.isOwnVoice(text, now: now) else { return nil }
            var tracked = state.openMic.partial.flatMap { $0.id == partial.segmentID ? $0 : nil }
                ?? PartialSegment(id: partial.segmentID, text: text, wordsSince: now)
            if tracked.text != text {
                tracked.text = text
                tracked.wordsSince = now
                tracked.closeAsked = nil
                tracked.early = nil
            }
            var reaction = PartialReaction()
            if stops, !tracked.stoppedTurn, let turn = state.turn, !turn.isFinished {
                // What the stop word's own turn would do, without a turn: nothing of the partial is recorded.
                state.instructions.discardAll()
                tracked.stoppedAt = state.instructions.ownerActs
                reaction.stoppedAt = state.instructions.ownerActs
                reaction.stop = turn
                reaction.backgroundRuns = !state.background.isEmpty
            }
            // While the owner's voice is learned the words are no command: only a stop word counts.
            let learning = state.enrolment != nil
            if visible, !learning {
                tracked.shown = true
                if state.openMic.barText != text {
                    state.openMic.barText = text
                    emit(.partial(text))
                }
            } else {
                clearPartialOnBar(&state)
            }
            // The task waits before its next action while someone may be correcting it (`SpeechHold`).
            noteSpeechHold(segment: tracked.id, addressed: holds && !learning && !tracked.stoppedTurn, now: now, in: &state)
            // A stopped turn's sentence closes at once too: its final is dropped anyway.
            if let wanted = tracked.stoppedTurn ? .certain : (learning ? nil : complete), tracked.closeAsked != .certain, tracked.closeAsked != wanted {
                tracked.closeAsked = wanted
                reaction.close = (tracked.id, wanted)
            }
            // At every silence it is still so: speech, even with no new word, made the pause the usual one again.
            reaction.expectsMore = isUnfinished && partial.coversSpeech && !learning && tracked.closeAsked == nil
            if addressed, !learning, !tracked.connectionSeenTo {
                tracked.connectionSeenTo = true
                reaction.opensConnection = true
            }
            noteLeadingStep(lead, opens: opensAhead, pauses: pauses, tracked: &tracked, now: now, generation: generation, in: &state)
            if let early { readEarly(early, tracked: &tracked, now: now, generation: generation, in: &state) }
            state.openMic.partial = tracked
            return reaction
        }
        guard let reaction else { return }
        if let turn = reaction.stop {
            turn.cancel(reason: Messages.stoppedByVoice)
            takeNumbersAway()
            cancelTalkBeside(reason: Messages.stoppedByVoice)
            stopSpeech()
            if reaction.backgroundRuns, !deps.router.grammar.stopsEverything(text), let line = backgroundContinuesLine { announce(line) }
            // A stop word ends the task too: the next utterance starts afresh (after the stopped turn is remembered,
            // unless a newer turn already started).
            Task { [weak self] in
                await turn.completion()
                self?.forgetStoppedTask(ownerActs: reaction.stoppedAt)
            }
        }
        if let (segment, confidence) = reaction.close {
            listenerCalls.enqueue { await listener.closeSegmentEarly(segment, confidence: confidence) }
        }
        if reaction.expectsMore { listenerCalls.enqueue { await listener.expectMore(in: partial.segmentID) } }
        if reaction.opensConnection { openConnectionWhileSpeaking() }
    }

    /// A complete command Core's filter is certain about (`.command` in context) that the instant grammar
    /// parses, after the name for «OnlySky, …».
    private func isCertainCommand(_ text: String, judged: OpenMicVerdict) -> Bool {
        guard case .command = judged else { return false }
        let bare = Conversation.withoutName(text).trimmingCharacters(in: Self.leadingNoise)
        guard case .instant(let actions) = deps.router.route(bare, snapshot: nil), !actions.isEmpty else { return false }
        return true
    }

    /// At least three words that end with the transcriber's own question mark, which it also puts after «…questa pagina che?»: the last
    /// word must not lean on a next one. If more words come, the request to close lapses and the final has them all.
    static func isFinishedQuestion(_ text: String) -> Bool {
        text.hasSuffix("?") && text.split(whereSeparator: \.isWhitespace).count >= 3 && OpenMicFilter().looksFinished(text)
    }

    private static let leadingNoise = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    /// The journal's note for a final whose sentence showed `partial`, or whose voice is known (`speaker`).
    static func listeningNote(_ partial: PartialSegment?, final text: String, speaker: SentenceSpeaker?) -> ListeningNote? {
        guard let partial else { return speaker.map { ListeningNote(speaker: $0) } }
        let same = TextNormalizer.normalize(partial.text) == TextNormalizer.normalize(text)
        return ListeningNote(
            earlyClose: partial.closeAsked != nil, wordsSince: same ? partial.wordsSince : nil, speaker: speaker, headStart: partial.headStart
        )
    }
}

extension TurnRun {
    /// At routing: how long since the sentence's last words were in place (continuous listening, partials).
    func noteSpeechToRoute() {
        guard speechToRouteMs == nil, let since = listening?.wordsSince else { return }
        speechToRouteMs = elapsedMs(since: since)
    }
}
