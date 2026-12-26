// OnlySkyKit — push-to-talk: voice preparation, talk key down/up, barge-in, the pending utterance.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkySpeech

extension Session {
    /// Prepares the transcriber in the background (the first run downloads the model). Until it succeeds
    /// the talk key only reports `.voice(.preparing)`; on failure `.voice(.unavailable)` and text input
    /// keeps working.
    func prepareVoice() {
        let transcriber = deps.transcriber
        if let preparing = transcriber as? SpeechPreparing, preparing.isPrepared {
            setVoice(.ready)
            return
        }
        setVoice(.preparing)
        Task { [weak self] in
            do {
                try await transcriber.prepare()
                self?.setVoice(.ready)
            } catch {
                self?.setVoice(.unavailable(Messages.voiceUnavailable(error)))
            }
        }
    }

    func setVoice(_ status: VoiceStatus) {
        shared.withLock { $0.voice = status }
        emit(.voice(status))
    }

    /// Talk key down: barge-in on a running turn (and drop an utterance still being transcribed), then
    /// microphone + rolling transcription + read-ahead. Whether something was running is decided here, when
    /// the utterance starts. With a continuous listener (it may share the microphone) the listener hands the
    /// microphone over first, and gets it back when the capture stops (`releasePushToTalkHold`).
    func beginListening() {
        let (voice, listening) = shared.withLock { ($0.voice, $0.capture != nil || $0.pushToTalkHold != nil) }
        guard voice == .ready else {
            emit(.voice(voice))
            return
        }
        guard !listening else { return }
        let (turn, wasRunning) = shared.withLock { state -> (TurnControl?, Bool) in
            let running = (state.turn.map { !$0.isFinished } ?? false) || state.pending != nil
            state.pending = nil
            // Whatever comes of it, the owner means to say something: a paused task waits for their word (`Session+HandsPause`).
            state.handsPause?.isLeft = true
            // A guided run waiting for the owner's step is not barged in on: «fatto» by push-to-talk is that step
            // (`submit`), any other utterance replaces the guide when it is submitted.
            if let run = state.guidedRun, run.turn === state.turn, !run.turn.isFinished, run.waiter.isWaiting {
                return (nil, true)
            }
            // A barge-in: what was said for the turn it stops is not passed on.
            if running { state.instructions.discardAll() }
            return (state.turn, running)
        }
        turn?.cancel(reason: Messages.bargeIn)
        stopSpeech()
        guard let sharing = deps.continuousListener as? MicrophoneSharing else {
            startCapture(startedWhileRunning: wasRunning, hold: nil)
            return
        }
        let hold = PushToTalkHold()
        guard shared.withLock({ state -> Bool in
            guard !state.stopped, state.capture == nil, state.pushToTalkHold == nil else { return false }
            state.pushToTalkHold = hold
            // The listener drops the sentence it was hearing; push-to-talk shows its own partials.
            dropOpenPartial(&state)
            return true
        }) else { return }
        takeMicrophone(for: hold, from: sharing, startedWhileRunning: wasRunning)
    }

    /// The capture starts inside the ordered call, so a release asked meanwhile (talk key already up)
    /// runs only after it: the listener never takes the microphone back under a starting capture.
    func takeMicrophone(for hold: PushToTalkHold, from sharing: any MicrophoneSharing, startedWhileRunning: Bool) {
        listenerCalls.enqueue { [weak self] in
            // Let go before this call was even asked for: the release is already behind it, and nobody would give the microphone back.
            guard let self, shared.withLock({ $0.pushToTalkHold === hold }) else { return }
            await sharing.setPushToTalkActive(true)
            startCapture(startedWhileRunning: startedWhileRunning, hold: hold)
        }
    }

    /// Starts the push-to-talk capture; with `hold`, only while that hold is still the current one.
    private func startCapture(startedWhileRunning: Bool, hold: PushToTalkHold?) {
        if let hold, !shared.withLock({ $0.pushToTalkHold === hold && !$0.stopped }) { return }
        let capture: VoiceCapture
        do {
            capture = try VoiceCapture(
                audio: deps.audio, transcriber: deps.transcriber, reader: deps.ui,
                maxElements: timing.maxElements, startedWhileRunning: startedWhileRunning
            ) { [weak self] text in
                self?.emit(.partial(text))
            }
        } catch {
            emit(.failed(Messages.microphoneUnavailable(error)))
            releasePushToTalkHold()
            settleIdle()
            return
        }
        let installed = shared.withLock { state -> Bool in
            guard state.capture == nil, !state.stopped else { return false }
            if let hold, state.pushToTalkHold !== hold { return false }
            state.capture = capture
            transition(&state, to: .listening)
            return true
        }
        if installed {
            prewarmIfUseful(after: capture)
        } else {
            capture.abort()
            if hold != nil { releasePushToTalkHold() }
        }
    }

    /// The push-to-talk capture stopped (or never started): the continuous listener may take the
    /// microphone back. Ordered after the hand-over, so it never runs before the capture it releases.
    func releasePushToTalkHold() {
        guard let sharing = deps.continuousListener as? MicrophoneSharing else { return }
        let (held, late) = shared.withLock { state -> (Bool, VoiceCapture?) in
            guard state.pushToTalkHold != nil else { return (false, nil) }
            defer { (state.pushToTalkHold, state.capture) = (nil, nil) }
            return (true, state.capture)
        }
        guard held else { return }
        // It started between the caller's look for one and here: the key is up already, and nobody else would switch that microphone off.
        late?.discard()
        listenerCalls.enqueue { await sharing.setPushToTalkActive(false) }
    }

    /// Talk key down: the HTTPS connection to the API is opened while the user speaks, when a
    /// model request may follow: a key is present (`deps.prewarm`), the monthly cap is not reached, and the
    /// frontmost app (the read-ahead snapshot; unreadable → no) is not excluded. At most once every 30 s.
    /// `ClaudeClient.prewarm()` sends a bare HEAD: no key, no body, nothing of the user.
    private func prewarmIfUseful(after capture: VoiceCapture) {
        openConnection { try? await capture.prefetchedSnapshot().get().bundleID }
    }

    /// The same for the open microphone, once in a sentence that looks addressed, while it is being spoken. The app in front is
    /// asked of the window server: a table read here would push out one a pending confirmation still needs.
    func openConnectionWhileSpeaking() {
        guard let locator = deps.frontWindow else { return }
        openConnection { await locator.frontWindow()?.bundleID }
    }

    private func openConnection(appInFront: @escaping @Sendable () async -> String?) {
        guard let prewarm = deps.prewarm, monthlyRefusal() == nil else { return }
        let excluded = deps.gate.policy.offLimitsBundleIDs
        let interval = TimeInterval(timing.prewarmIntervalMs) / 1_000
        let now = timing.now
        Task { [weak self] in
            guard let app = await appInFront(), !app.isEmpty, let self else { return }
            guard !CaptureGuard.isExcluded(app, by: excluded), self.monthlyRefusal() == nil else { return }
            let due = self.shared.withLock { state -> Bool in
                let time = now()
                if let last = state.lastPrewarmAt, time.timeIntervalSince(last) < interval { return false }
                state.lastPrewarmAt = time
                return true
            }
            if due { await prewarm() }
        }
    }

    /// Talk key up: the microphone stops now; the utterance becomes pending while it is transcribed, then
    /// runs as a turn unless something dropped it. This is the end of speech for the turn's clocks.
    func endListening() {
        let token = PendingUtterance()
        guard let capture = shared.withLock({ state -> VoiceCapture? in
            guard let capture = state.capture else { return nil }
            state.capture = nil
            state.pending = token
            transition(&state, to: .thinking)
            return capture
        }) else {
            // Released before the microphone was handed over: nothing was recorded.
            if shared.withLock({ $0.pushToTalkHold != nil }) {
                releasePushToTalkHold()
                settleIdle()
            }
            return
        }
        // Said to OnlySky, for certain (not at talk-down: that may turn out to be typing).
        endPeopleTalking()
        // Stopped synchronously: a talk key pressed again right away must not lose its own microphone.
        capture.stopRecording()
        releasePushToTalkHold()
        let speechEnd = ContinuousClock.now
        let startedAt = timing.now()
        Task { [weak self] in
            guard let self else { return }
            let transcript: Transcript
            switch await reading(of: capture.seconds, { try await capture.finish() }) {
            case .words(let heard): transcript = heard
            case .failed(let error):
                // A cancelled transcription is not a failure of the model: dropped silently.
                if dropPending(token), !(error is CancellationError) { emit(.failed(Messages.transcriptionFailed(error))) }
                settleAfterTalk()
                return
            case .tooLong:
                capture.giveUp()
                restartRecogniser()
                if dropPending(token) { emit(.failed(Messages.recogniserFailing)) }
                settleAfterTalk()
                return
            }
            let text = transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                if dropPending(token) { emit(.skipped(Messages.nothingHeard)) }
                settleAfterTalk()
                return
            }
            // «Ascolta solo me» with the talk key: whoever holds it is the owner. No turn; the key itself stopped what ran.
            if let mode = speakerMode(text) {
                if dropPending(token) { switchByOwner(to: mode) }
                settleAfterTalk()
                return
            }
            let own = ownWordsAfterDrop(text) ?? text
            if isAboutItself(own) {
                if dropPending(token) { takesOwnWords(own) }
                settleAfterTalk()
                return
            }
            var recorder = TurnRecorder(utterance: text, startedAt: startedAt, speechEnd: speechEnd)
            recorder.mark(.speechEnd, at: speechEnd)
            recorder.mark(.transcript)
            switch pickNumbered(text) {
            case .none: break
            case .refused:
                _ = dropPending(token)
                settleAfterTalk()
                return
            case .order(let order):
                await submit(
                    utterance: text, recorder: recorder, prefetched: nil, startedWhileRunning: capture.startedWhileRunning, token: token,
                    admission: .numbered(order)
                )
                return
            }
            let snapshot = await capture.prefetchedSnapshot()
            await submit(
                utterance: text, recorder: recorder, prefetched: snapshot,
                startedWhileRunning: capture.startedWhileRunning, token: token
            )
        }
    }

    /// The hold turned out to be typing, not talking: a non-modifier key went down while the talk key was
    /// held (a right-Option chord such as @, # or [ on the Italian layout). The capture is dropped silently:
    /// microphone off, the audio thrown away without a final decode, no transcript, no turn, no message, no
    /// sound, and the session goes back to rest (voice stays ready). What talk-down already did stays done:
    /// a running turn it barged in on is cancelled and a pending utterance it dropped is gone (there is no
    /// way to resume either safely). A `talkUp` for this hold, if one still arrives, finds no capture and is
    /// ignored; the next `talkDown` starts a new capture as usual.
    func cancelListening() {
        guard let capture = shared.withLock({ state -> VoiceCapture? in
            defer { state.capture = nil }
            return state.capture
        }) else {
            if shared.withLock({ $0.pushToTalkHold != nil }) {
                releasePushToTalkHold()
                settleIdle()
            }
            return
        }
        capture.discard()
        releasePushToTalkHold()
        settleAfterTalk()
    }

    /// A talk-key hold ended with no turn (nothing heard, typing, a failed or cancelled transcription, «fatto»
    /// during a guided wait): back to rest, or, when a guided run it did not barge in on still runs, back to that
    /// run's state (it looks at the screen and waits).
    func settleAfterTalk() {
        shared.withLock { state in
            guard state.capture == nil, state.pending == nil, let run = state.guidedRun, run.turn === state.turn,
                  !run.turn.isFinished, !run.turn.isCancelled else { return }
            transition(&state, to: .thinking)
        }
        settleIdle()
    }

    /// Clears the pending utterance if it is still `token`; false if something already dropped it.
    private func dropPending(_ token: PendingUtterance) -> Bool {
        shared.withLock { state -> Bool in
            guard state.pending === token else { return false }
            state.pending = nil
            return true
        }
    }
}
