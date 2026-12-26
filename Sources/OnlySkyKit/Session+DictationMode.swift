// OnlySkyKit — a dictation that goes on: «inizia a dettare» … «fine dettatura».
//
// It opens on an order, a turn of its own (`TurnRun+DictationMode`), where the gate lets it write (`SafetyGate.dictationRefusal`). From then on,
// until it ends, what the open microphone hears is typed as it is where the cursor is: one space between sentences, a capital after a full stop
// (`DictatedText`), the line broken with a key that sends nothing (`SafetyGate.lineBreak`). These stay orders: the dictation's own few
// (`DictationPhrases`), stop words, the words that switch listening off, and a sentence that begins with OnlySky's name, which is a request like any
// other; what is heard while its turn runs is typed after it. A number is text, unless «OnlySky, mostra i numeri» was said in the dictation: then it
// is for the numbers, until the next sentence that is written takes them away.
//
// It ends by voice, with double Esc, after `dictationIdleMs` of silence, with another app or another field in front, a password field, a locked Mac or
// no microphone, and says why; aloud too when it is over by itself, for whoever dictates may not be looking. The field is looked at before every
// sentence: nothing is typed anywhere but where it began. A settings change does not end it (`Session+KeptDictation`).
//
// Privacy. What is dictated is the owner's text, not a request: no model sees it (no judge, no planner, nothing asked ahead), and it is never
// journaled, logged or remembered. It stays in memory for «cancella l'ultima frase» and «annulla», and afterwards as the text that a later send
// asks about (`TurnRun.draftsHere`).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import OnlySkySpeech

extension Session {
    /// The journal's route of a turn that began or ended a dictation.
    static let dictationRouteName = "dictation"

    var isDictating: Bool { shared.withLock { $0.dictation != nil } }

    // MARK: - On and off

    /// `words`: said in the same breath as the order. The microphone listens already.
    func beginDictation(in table: UISnapshot, field: UIElement?, identity: Int?, after before: String, saying words: String, startedListening: Bool) {
        // Those that come up from here on were asked for in the dictation.
        takeNumbersAway()
        let now = timing.now()
        let id = shared.withLock { state -> Int? in
            guard !state.stopped else { return nil }
            let previous = state.dictation
            previous?.writing?.cancel()
            previous?.watch?.cancel()
            // What is said is for one of the two; the microphone stays on.
            let gaveMicrophone = endDrawing(why: nil, in: &state)
            state.dictations += 1
            state.dictation = DictationState(
                id: state.dictations, field: DictationField(table, field: field, identity: identity),
                text: DictatedText(after: before), waiting: words.isEmpty ? [] : [DictationPhrases.pieces(in: words)],
                startedListening: startedListening || gaveMicrophone || previous?.startedListening == true, lastHeardAt: now, draft: state.nextDictatedDraft()
            )
            emit(.dictation(""))
            return state.dictations
        }
        if let id { watchDictation(id) }
    }

    func endDictation(_ why: DictationEnd) {
        let (isEnding, gaveMicrophone) = shared.withLock { ($0.dictation != nil, endDictation(why, in: &$0)) }
        if gaveMicrophone { turnOffContinuousListening(reason: nil) }
        if isEnding { sayDictationEnded(why) }
    }

    /// Once nothing is typed any more, and with the microphone muted meanwhile.
    func sayDictationEnded(_ why: DictationEnd) {
        if why.isByItself, let line = Messages.dictationEnded(why) { say(line) }
    }

    /// The same under the session's lock. True: it had switched the microphone on, the caller switches it off.
    @discardableResult
    func endDictation(_ why: DictationEnd, in state: inout Shared) -> Bool {
        guard let dictation = state.dictation else { return false }
        dictation.writing?.cancel()
        dictation.watch?.cancel()
        state.dictation = nil
        // What was said meanwhile was not said to OnlySky: what comes next is no follow-up.
        state.conversationUntil = nil
        state.actedUntil = nil
        emit(.dictation(nil))
        // Its owner was not asked, and may be speaking on.
        switch why {
        case .failed, .unreadable, .noMicrophone: state.dictationCutAt = timing.now()
        default: break
        }
        if let line = Messages.dictationEnded(why) { emit(.voiceNotice(line)) }
        // Read soon, for an alert set later too: what is deleted before it was ever found counts as still there (`Session+DictatedInSight`).
        Task { [weak self] in await self?.findDictated() }
        return dictation.startedListening
    }

    func watchDictation(_ id: Int) {
        let timing = self.timing
        let watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(timing.dictationPollMs))
                guard !Task.isCancelled, let self, await self.checkDictation(id) else { return }
            }
        }
        shared.withLock { state in
            if state.dictation?.id == id { state.dictation?.watch = watch } else { watch.cancel() }
        }
    }

    /// False once it is over.
    private func checkDictation(_ id: Int) async -> Bool {
        guard await dictationHasMicrophone(id) else { return false }
        let front = await deps.frontWindow?.frontWindow()?.bundleID
        let now = timing.now()
        let idle = Double(timing.dictationIdleMs) / 1_000
        let isSilent = shared.withLock { state -> Bool? in
            guard let dictation = state.dictation, dictation.id == id else { return nil }
            if Self.turnRunning(state) {
                state.dictation?.isUnsure = true
                state.dictation?.lastHeardAt = now
                return false
            }
            if let front, front != dictation.field.bundleID, !CaptureGuard.isExcluded(front, by: [CaptureGuard.ownBundleID]) { state.dictation?.needsLook = true }
            return now.timeIntervalSince(dictation.lastHeardAt) >= idle
        }
        guard let isSilent else { return false }
        if let why = isSilent ? .silence : stopsDictating() {
            endDictation(why)
            return false
        }
        writeDictated()
        return true
    }

    /// What ends it wherever the cursor is.
    func stopsDictating() -> DictationEnd? {
        if deps.screenIsLocked?() == true { return .locked }
        return deps.secureInput.isEnabled ? .password : nil
    }

    // MARK: - What is heard

    /// A sentence heard by the open microphone, past the stop words and past who may command. True: it was the dictation's.
    func dictationTakes(_ text: String) async -> Bool {
        guard isDictating else { return false }
        if isForShownNumbers(text) {
            // What was said before it is written first, and takes them away.
            await dictationIsWritten()
            if isForShownNumbers(text) { return false }
        }
        var said = text
        if DictationPhrases.isRequest(text) {
            said = OnlySkyName.dropped(from: text)
            guard DictationPhrases.isOrder(said) else {
                // What was said before the request is written before it.
                await dictationIsWritten()
                return false
            }
        }
        if let words = DictationPhrases.opening(text) { said = words }
        dictate(DictationPhrases.isNoise(said) ? [] : DictationPhrases.pieces(in: said), shown: said)
        return true
    }

    private func isForShownNumbers(_ text: String) -> Bool { isForNumbers(text) || [.hide, .more, .previous].contains(numbersCommand(text)) }

    /// «Fine dettatura» typed, or said with the talk key. With none going on it is a request like any other (`TurnRun.takesDictation`).
    func asksToEndDictation(_ text: String) -> Bool { isDictating && DictationPhrases.ends(text) }

    func endsDictation(_ text: String) -> Bool {
        guard asksToEndDictation(text) else { return false }
        dictate([.end])
        return true
    }

    /// A stop word with no task to stop, or «fine dettatura»: what was said before it is still written.
    func dictate(_ pieces: [DictatedPiece], shown: String = "") {
        let now = timing.now()
        shared.withLock { state in
            guard state.dictation != nil else { return }
            state.dictation?.lastHeardAt = now
            if !pieces.isEmpty { state.dictation?.waiting.append(pieces) }
            emit(.dictation(pieces.isEmpty ? "" : Self.dictationTail(shown)))
        }
        writeDictated()
    }

    /// One partial of the open sentence. True: it is being dictated, and it is nobody else's.
    func heardForDictation(_ partial: SpeechPartial, text: String, listener: any ContinuousListening, generation: Int) -> Bool {
        guard deps.screenIsLocked?() != true else { return false }
        guard let running = shared.withLock({ $0.dictation != nil && $0.enrolment == nil ? Self.turnRunning($0) : nil }) else { return false }
        let grammar = deps.router.grammar
        guard !(running && grammar.isStop(text, whileRunning: true)), !isForShownNumbers(text) else { return false }
        let isCalled = DictationPhrases.isRequest(text)
        let isOrder = DictationPhrases.isOrder(isCalled ? OnlySkyName.dropped(from: text) : text) || grammar.isStop(text, whileRunning: running)
            || OpenMicFilter().isStopListening(text)
        if isCalled, !isOrder {
            // A request shows where requests do.
            shared.withLock { if $0.dictation != nil { emit(.dictation("")) } }
            return false
        }
        let now = timing.now()
        let closes = shared.withLock { state -> Bool in
            guard state.openMic.generation == generation, state.openMic.status == .on, !state.stopped, state.openMic.speaking == 0,
                  state.pushToTalkHold == nil, !state.openMic.isOwnVoice(text, now: now), state.dictation != nil else { return false }
            var tracked = state.openMic.partial.flatMap { $0.id == partial.segmentID ? $0 : nil }
                ?? PartialSegment(id: partial.segmentID, text: text, wordsSince: now)
            if tracked.text != text {
                tracked.text = text
                tracked.wordsSince = now
                tracked.closeAsked = nil
            }
            // «OnlySky» heard, then not: its line leaves the bar and the task goes on.
            clearPartialOnBar(&state)
            noteSpeechHold(segment: tracked.id, addressed: false, now: now, in: &state)
            let closes = (isOrder || tracked.stoppedTurn) && (partial.isStable || partial.coversSpeech) && tracked.closeAsked == nil
            if closes { tracked.closeAsked = .certain }
            state.openMic.partial = tracked
            state.dictation?.lastHeardAt = now
            // Whose voice it is, is known only once the sentence is over.
            if !tracked.stoppedTurn, !state.onlyOwner { emit(.dictation(Self.dictationTail(text))) }
            return closes
        }
        if closes { listenerCalls.enqueue { await listener.closeSegmentEarly(partial.segmentID, confidence: .certain) } }
        return true
    }

    private static func dictationTail(_ text: String) -> String {
        text.count > 140 ? "…" + text.suffix(139) : text
    }
}

extension Session.Shared {
    mutating func nextDictatedDraft() -> Int {
        dictatedDrafts += 1
        return dictatedDrafts
    }
}

extension Session {
    /// «Inizia a dettare» while a task runs: said as such, and no instruction for it, because the words after it go to no model.
    func startsDictationLater(_ text: String) -> Bool {
        guard DictationPhrases.opening(text) != nil else { return false }
        emit(.aside(Messages.dictationLater, done: true))
        say(Messages.dictationLater)
        return true
    }
}
