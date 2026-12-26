// OnlySkyKit — talk: a sentence that only asks for words gets the responder's written reply (`ConversationResponding`,
// one small text-only request with no tools). Nothing of the Mac is read, captured or done for it.
//
// Which sentences: `Conversation.wantsOnlyWords` for what is certainly a request to OnlySky (typed, push-to-talk, or
// heard and admitted as a command), and whatever the addressee judge calls `talk`. How a sentence was admitted goes
// with it (`Admission`): when the responder says that the Mac is needed, a request goes to the planner, while one
// admitted only as talk never does: OnlySky offers to look instead (`Messages.offerToLook`). The offer is no question
// like the others: for `openMicAnswerWindowMs` a plain yes or no, however it is said, answers it (`offerAnswer`) and
// anything else is judged as if nothing had been asked. The yes runs that same sentence, and only looks
// (`Admission.look`): it never acts, so nobody in the room can turn talk into an action. In an open conversation, on the
// judge's own word that the sentence is for OnlySky, it looks without asking (`Admission.talkOrLook`), just as harmlessly.
//
// With no task running it is a turn of its own, route `conversation` (`TurnRun+Talk`). While a task runs it is
// answered beside it (here): the task's turn, live text, state and error are untouched, the text goes out as
// `.aside`, and it has its own journal record. One such reply at a time (a newer one takes its place); a stop word,
// a pause, the kill switch, `cancel()` and a new command end it. It runs in a task of its own, so the open microphone
// keeps hearing stop words meanwhile. Its spend is in the same meter as the running turn's, so it is counted in that
// turn's record (as the addressee judge's is); its own says 0.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

/// How far an utterance may be read as an order to OnlySky from its first word to its last (`TurnRun.trailingCommand`).
enum Standing: Sendable {
    /// Typed, or said with the talk key.
    case direct
    /// Heard by the open microphone and admitted: certain for Core's filter, or a clear yes of the addressee judge.
    case heard
    /// Heard, and nobody could say whom it was for; or passed on from another turn.
    case unsure
}

/// What a sentence was admitted as: what may come of it.
enum Admission: Equatable, Sendable {
    /// Typed, push-to-talk, an instruction, or heard and admitted as a request to OnlySky: every route.
    case request
    /// Heard and admitted only as conversation (the judge's `talk`): words, never the planner nor an action.
    case talk
    /// Talk that the judge said is for OnlySky, with a conversation open: when the answer needs the Mac it becomes `look` at
    /// once instead of asking «Vuoi che guardi lo schermo?».
    case talkOrLook
    /// Talk again, after a plain yes to «Vuoi che guardi lo schermo?»: the planner, which may look at the screen, wait
    /// and answer. Kit refuses everything else it asks for (`TurnRun.act`, `confirmForPlanner`).
    case look
    /// The no to that offer: nothing is looked at.
    case declined
    /// A number that is over a control now (`Session+Numbers`): that control, and no route.
    case numbered(NumberedOrder)

    /// Not a request: nothing said here may act on the Mac.
    var isOnlyTalk: Bool {
        switch self {
        case .talk, .talkOrLook, .look: true
        case .request, .declined, .numbered: false
        }
    }
}

/// What a sentence answers to «Vuoi che guardi lo schermo?».
enum OfferAnswer: Equatable, Sendable {
    /// Look, for the sentence the offer was about.
    case look(String)
    case declined
}

/// How one reply of the responder ended.
enum TalkOutcome: Sendable {
    case reply(String)
    /// The answer needs the Mac: nothing was written.
    case needsMac
    case failed(Error)
    case cancelled
}

extension Session {
    /// The journal's route (Core's `Route` has none for it: nothing is routed anywhere).
    static let talkRouteName = "conversation"

    /// `utterance`, certainly said to OnlySky, takes the talk route: it only wants words, there is a responder, and
    /// it is no stop word, instant command or background request. Or the Mac answers it by itself (`Session+MacAnswers`).
    func takesTalkRoute(_ utterance: String, whileRunning: Bool) -> Bool {
        if macAnswer(utterance) != nil { return true }
        guard deps.conversationResponder != nil, Conversation.wantsOnlyWords(utterance), !AlertPhrases.isForLater(utterance) else { return false }
        switch deps.router.route(utterance, snapshot: nil, whileRunning: whileRunning) {
        case .stop, .instant, .webSearch, .background: return false
        case .element, .executor, .planner: return true
        }
    }

    /// How the date is written for the responder: as the Mac writes it, when that is in the interface's language.
    static func ownerLocale(system: Locale) -> Locale {
        system.language.languageCode?.identifier == AppLanguage.current.rawValue ? system : AppLanguage.current.locale
    }

    /// One reply; `written` gets the whole text so far. The recent turns' note goes with it, and `runningTask`.
    func talk(_ utterance: String, runningTask: String?, written: (String) -> Void) async -> TalkOutcome {
        if let answer = macAnswer(utterance) {
            written(answer)
            return .reply(answer)
        }
        guard let responder = deps.conversationResponder else { return .needsMac }
        let now = timing.now()
        let context = ConversationReplyContext(
            recentTurns: memoryContext(for: utterance, now: now), runningTask: runningTask, now: now, locale: Self.ownerLocale(system: .current), preferences: preferences
        )
        var text = ""
        do {
            for try await event in responder.reply(to: utterance, context: context) {
                guard !Task.isCancelled else { return .cancelled }
                switch event {
                case .text(let piece):
                    text += piece
                    written(Messages.scrub(text, maxLength: Messages.maxTalkLength))
                case .needsMac:
                    return .needsMac
                case .finished:
                    break
                }
            }
        } catch {
            if Task.isCancelled { return .cancelled }
            // A cancellation nobody asked for is a reply that never came: the owner is told.
            return .failed(error is CancellationError ? ConversationReplyError.noText : error)
        }
        guard !Task.isCancelled else { return .cancelled }
        let reply = Messages.scrub(text, maxLength: Messages.maxTalkLength).trimmingCharacters(in: .whitespacesAndNewlines)
        return reply.isEmpty ? .failed(ConversationReplyError.noText) : .reply(reply)
    }

    // MARK: - Beside a running task

    enum BesideStart {
        case started(TurnControl)
        /// No task runs any more (it ended normally): the sentence is a turn of its own.
        case nothingRuns
        /// A stop, a takeover, a pause or a new command came meanwhile (`InstructionTicket`): dropped.
        case turnOver
    }

    /// Answers `text` beside the running task, if `ticket` (taken when the sentence was heard) still holds.
    func startTalkBeside(
        _ text: String, admission: Admission, recorder: TurnRecorder, ticket: InstructionTicket, speaker: SentenceSpeaker? = nil
    ) -> BesideStart {
        let control = TurnControl()
        let start = shared.withLock { state -> (start: BesideStart, previous: TurnControl?, goal: String?) in
            guard !state.stopped, Self.admits(ticket, state) else { return (.turnOver, nil, nil) }
            guard Self.turnRunning(state) else { return (.nothingRuns, nil, nil) }
            defer { state.besideReply = control }
            // Chat is no task to be told of.
            return (.started(control), state.besideReply, state.turn?.isTalk == true ? nil : state.runningGoal)
        }
        guard case .started = start.start else { return start.start }
        start.previous?.cancel(reason: Messages.replacedByCommand)
        control.attach(Task { [self] in
            // The one before has cleared its text before this one writes.
            await start.previous?.completion()
            await runTalkBeside(
                text, admission: admission, recorder: recorder, ticket: ticket, control: control, goal: start.goal, speaker: speaker
            )
        })
        return start.start
    }

    /// Ends the reply being written beside a task, if any.
    func cancelTalkBeside(reason: String) {
        shared.withLock { $0.besideReply }?.cancel(reason: reason)
    }

    private func runTalkBeside(
        _ text: String, admission: Admission, recorder: TurnRecorder, ticket: InstructionTicket, control: TurnControl, goal: String?,
        speaker: SentenceSpeaker?
    ) async {
        var recorder = recorder
        recorder.record.route = Self.talkRouteName
        recorder.mark(.routed)
        var shown = false
        var firstWordsMs: Int?
        let outcome: TalkOutcome
        let refusal = control.isCancelled || macAnswer(text) != nil ? nil : monthlyRefusal()
        if refusal == nil {
            outcome = await talk(text, runningTask: goal) { written in
                guard !control.isCancelled else { return }
                if firstWordsMs == nil {
                    recorder.mark(.firstToken)
                    firstWordsMs = recorder.msSinceSpeech
                }
                shown = true
                emit(.aside(written, done: false))
            }
        } else {
            outcome = .cancelled
        }

        var reply: String?
        var error: String?
        var ending = TurnEnding.done
        var looksLater = false
        if let refusal, !control.isCancelled {
            (reply, error, ending) = (refusal, refusal, .failed(refusal))
        } else if control.isCancelled {
            let reason = control.cancelReason ?? Messages.cancelled
            (error, ending) = (reason, .stopped(reason))
            if shown { emit(.aside("", done: true)) }
        } else {
            switch outcome {
            case .reply(let answer):
                reply = answer
            case .needsMac where admission == .request:
                endTalkBeside(control)
                offerInstruction(text, ticket: ticket)
                return
            case .needsMac where admission == .talkOrLook && !Conversation.asksForAnswer(text) && takesWords(ticket):
                // No question, and no words can answer it: it is about what is being done («tipo dei disegni…»).
                endTalkBeside(control)
                offerInstruction(text, ticket: ticket)
                return
            case .needsMac where admission == .talkOrLook:
                looksLater = true
                reply = Messages.needsMacSoon
            case .needsMac:
                reply = Messages.needsMacLater
            case .failed(let failed):
                let message = talkFailure(failed)
                (reply, error, ending) = (message, message, .failed(message))
            case .cancelled:
                error = Messages.cancelled
                ending = .stopped(Messages.cancelled)
                if shown { emit(.aside("", done: true)) }
            }
        }
        let warning = recordMonthlySpend()
        if let reply {
            let line = warning.map { Messages.replyWithNote(reply, $0) } ?? reply
            emit(.aside(line, done: true))
            say(line)
            openConversationWindow()
        } else if let warning {
            emit(.aside(warning, done: true))
        }
        recorder.record.error = error
        rememberTurn(TurnNote(
            utterance: text, route: Self.talkRouteName, actions: [], ending: ending, stoppedByLimit: false, endedAt: timing.now(),
            reply: error == nil ? reply : nil, isRequest: admission == .request,
            closing: ending == .done ? reply.flatMap(ReplyClosing.init(of:)) : nil
        ))
        let voice = speaker?.measure
        let details = JournalDetails(
            reply: reply.map { ReasonedJSONLJournal.clip(Messages.scrub($0), JournalDetails.maxReplyLength) },
            firstWordsMs: firstWordsMs, speaker: speaker?.label, speakerScore: voice?.score, speakerSeconds: voice?.seconds,
            speakerLate: voice?.isLate ?? false, requests: takeRequests()
        )
        if let journal = deps.journal as? any ReasonedJournalWriting {
            journal.append(recorder.record, details: details)
        } else {
            deps.journal.append(recorder.record)
        }
        tellOfUnwrittenJournal()
        endTalkBeside(control)
        if looksLater { lookLater(text, ticket: ticket) }
    }

    private func endTalkBeside(_ control: TurnControl) {
        shared.withLock { state in
            if state.besideReply === control { state.besideReply = nil }
        }
        control.markFinished()
    }

    /// Why there was no reply, in words.
    func talkFailure(_ error: Error) -> String {
        if let error = error as? ConversationReplyError { return error.message }
        if case .missingKey? = error as? ClaudeError { return deps.keyUnavailableMessage?() ?? deps.modelUnavailableMessage }
        return Messages.model(error)
    }
}
