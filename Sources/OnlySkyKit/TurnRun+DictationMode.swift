// OnlySkyKit — the order to begin or end a dictation (`Session+DictationMode`) as a turn of its own: the screen is read to know where the cursor is, the
// gate says whether what is heard may be written there, and nothing goes to a model. Only the order is journaled, never the words said after it.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

extension TurnRun {
    /// «Inizia a dettare»: begun, with the words to write already said. True also for «fine dettatura» with none going on.
    func takesDictation() async -> Bool {
        guard admission == .request else { return false }
        if DictationPhrases.ends(utterance) {
            noteDictationRoute()
            shownReply = Messages.dictationNotOn
            speak(Messages.dictationNotOn, voiced: false)
            return true
        }
        guard let words = DictationPhrases.opening(utterance) else { return false }
        noteDictationRoute()
        keepOnlyTheOrder(before: words)
        await beginDictation(words)
        return true
    }

    private func noteDictationRoute() {
        recorder.record.route = Session.dictationRouteName
        recorder.mark(.routed)
        noteSpeechToRoute()
        remembersTurn = false
    }

    private func keepOnlyTheOrder(before words: String) {
        guard !words.isEmpty, let start = utterance.range(of: words, options: .backwards)?.lowerBound else { return }
        let order = utterance[..<start].trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        recorder.record.utterance = order
        session.shared.withLock { if $0.turn === control { $0.runningGoal = order } }
    }

    private func beginDictation(_ words: String) async {
        guard mode == .act else { return refuse(Messages.dictationOnlyActs) }
        await loadSnapshot()
        guard !isCancelled else { return }
        guard snapshotIsLive else { return refuse(Messages.snapshotUnavailable(snapshotError ?? CancellationError())) }
        guard !deps.secureInput.isEnabled else { return refuse(Messages.secureInputOn) }
        let field = TargetResolver.focusedElement(in: snapshot)
        // Any text will do: what an app asks about is asked for all of them.
        let sample = Action.type(element: nil, text: "a")
        if let refusal = deps.gate.dictationRefusal(into: field, context: gateContext(for: sample, target: field)) {
            return refuse(Messages.dictationRefused(refusal, app: snapshot.appName))
        }
        switch await evaluateDeterministically(sample, target: field).verdict {
        case .allow: break
        case .deny(let reason), .confirm(let reason): return refuse(Messages.dictationRefused(reason))
        }
        var identity: Int?
        var before = session.shared.withLock { $0.typedEnd }.flatMap { $0.isIn(snapshot) ? String($0.last) : nil }
        if case .field(let now)? = await (deps.ui as? any FocusedFieldReading)?.focusedField(of: snapshot.bundleID, maxCharacters: 0) {
            guard !now.isSecure else { return refuse(Messages.dictationRefused(.password, app: snapshot.appName)) }
            (identity, before) = (now.identity, now.before ?? before)
        }
        var startedListening = false
        switch await session.microphoneForDictation() {
        case .listens: break
        case .started: startedListening = true
        case .missing(let why): return refuse(why)
        }
        guard !isCancelled else {
            if startedListening { session.turnOffContinuousListening(reason: nil) }
            return
        }
        session.beginDictation(in: snapshot, field: field, identity: identity, after: before ?? "", saying: words, startedListening: startedListening)
        // Not aloud: the microphone would not hear meanwhile.
        shownReply = Messages.dictationBegun
        speak(Messages.dictationBegun, voiced: false)
    }

    /// Aloud too: whoever asked may start to dictate without looking.
    private func refuse(_ why: String) {
        fail(why)
        session.say(why)
    }
}

extension Session {
    enum DictationMicrophone {
        case listens, started
        case missing(String)
    }

    func microphoneForDictation() async -> DictationMicrophone {
        let (isActive, isLost) = shared.withLock { ($0.openMic.isActive, $0.openMic.isLost) }
        if isActive { return isLost ? .missing(Messages.listeningLost) : .listens }
        do {
            try await startContinuousListening()
            return .started
        } catch {
            return .missing((error as? ContinuousListeningUnavailable)?.message ?? Messages.listeningNotStarted(error))
        }
    }
}
