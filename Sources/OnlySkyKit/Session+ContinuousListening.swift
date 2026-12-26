// OnlySkyKit — continuous listening: no wake word. The owner switches it on and OnlySky keeps listening
// until it is switched off; every sentence heard is a candidate command.
//
// Each sentence (`SpeechSegment`) is transcribed locally, in order, one at a time; more than
// `openMicBacklog` waiting drops the oldest. Then:
// - OnlySky's own voice (what it said in the last `selfEchoWindowMs`) is dropped; the microphone is also
//   muted while it speaks and `listeningUnmuteDelayMs` after.
// - A stop-listening phrase («smetti di ascoltare») switches listening off, and OnlySky says so.
// - While a turn runs (thinking, acting, awaiting confirmation), in this order:
//   1. a stop word goes down today's stop path (cancelling a confirmation is a denial);
//   2. «aspetta», «un attimo» alone (`OpenMicFilter.isPauseRequest`) pause the turn like an owner stop, with a
//      written reply; while an approval panel is up they are dropped (the turn already waits);
//   3. Core's filter judges it with `turnRunning`: `.command` takes the task's place when it drops it for a new
//      request («lascia stare, apri Spotify»: `replaceTurn`), is answered beside the task when it only wants words
//      (`Session+Talk`), and is otherwise queued as an instruction for the task (`Session+Conversation`);
//      `.likelyCommand` the same, only if the addressee judge (told the running task) says it is for OnlySky, and
//      only as words if it says `talk` (a sentence that counts only for the conversation window may not use every call
//      of the judge: `isForTask`); `.unsure` and every ignore are dropped. Words that drop the task for a new
//      request, or whose beginning already stopped it, are lost only on a clear no (`heardAfterItsStop`).
//   Nothing spoken ever approves a confirmation: that takes the owner's own click. A correction withdraws it.
//   With only a background task running, only stop words act (they stop it).
// - A plain yes or no to «Vuoi che guardi lo schermo?» is taken as that (`Session+Talk`).
// - Otherwise Core's `OpenMicFilter` decides, in context (OnlySky's own question, the conversation window after
//   a reply): `.command` runs; `.ignore` is shown on the HUD only; `.likelyCommand` and `.unsure` run at once
//   when the instant grammar or a label on screen takes them locally, else the addressee judge decides (at
//   most `addresseeJudgeCallsPerMinute` calls a minute, shared with speech while a turn runs). For
//   `.likelyCommand` only a clear «not for the assistant» drops it; for `.unsure` only a clear «for the
//   assistant» runs it, and while people are talking to each other the same goes for both
//   (`Session+PeopleTalking`). `talk` is answered in words only, never by the planner or an action (`Session+Talk`), and so
//   is a `.likelyCommand` that only wants words when there is no verdict on it.
//
// Whose voice it is (`Session+Speaker`) comes right after the stop words: when only the owner may command, anybody else's sentence
// ends there; then the words that switch that on and off; then all of the above.
//
// Privacy: an ignored sentence is never journaled, logged, remembered or written anywhere. Only a doubtful
// one (`.likelyCommand`, `.unsure`) leaves the Mac, to the addressee judge, and only when no local path
// takes it. A sentence that runs is journaled as an utterance, like a typed or push-to-talk one.
// Push-to-talk keeps working meanwhile: the listener hands the microphone over (`Session+Voice`).
// Start while speaking (partials of the open sentence, `SharedSettings.quickReaction`): `Session+QuickReaction`.
//
// The owner's wish and the microphone are two things: a capture that ends on its own, or never starts, does not switch listening off.
// It is taken back, soon at first, then every `listeningSlowRetryMs` and as soon as the Mac wakes, is unlocked or changes input device;
// the owner is told once that it is lost and once that it is back. Only the owner, the kill switch, `stop()` and a missing permission
// end that.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech

/// `Session.setContinuousListening(true)` could not even ask the listener: the session has none, or the
/// voice (the transcriber every sentence goes through) is not ready. `message` is readable.
public struct ContinuousListeningUnavailable: Error, Equatable, LocalizedError {
    public let message: String

    public var errorDescription: String? { message }
}

/// `Session.setContinuousListening(true)` found no microphone: the switch is on all the same, and the session takes the microphone as soon
/// as it can (its status stays `.starting` until then).
public struct ContinuousListeningWaiting: Error, Equatable, LocalizedError {
    public init() {}

    public var errorDescription: String? { Messages.listeningLost }
}

extension Session {
    /// True while continuous listening is on (status `.on`).
    public var isContinuousListening: Bool {
        continuousListeningStatus == .on
    }

    /// The last status sent as `SessionEvent.continuousListening`.
    public var continuousListeningStatus: ContinuousListeningStatus {
        shared.withLock { $0.openMic.saysItIsComingBack ? .starting : $0.openMic.status }
    }

    /// On: the listener takes the microphone and every sentence it hears becomes a candidate command.
    /// Throws a readable error (and the status becomes `.failed`) when it cannot start: no listener, the
    /// voice not ready, the listening model not on disk (nothing is downloaded here: see
    /// `LiveComposition.prepareContinuousListening()`), no permission for the microphone. No microphone there: it throws
    /// `ContinuousListeningWaiting` and keeps trying until it is switched off. Off: the microphone is
    /// fully released when this returns. Switching on twice, or off when off, does nothing; after `stop()`
    /// nothing happens.
    public func setContinuousListening(_ on: Bool) async throws {
        if on {
            // The owner wants it on: learning a voice does not switch it off again.
            shared.withLock {
                $0.enrolment?.startedListening = false
                $0.board?.startedListening = false
                $0.dictation?.startedListening = false
            }
            try await startContinuousListening(byOwner: true)
        } else {
            // Nothing is heard any more: a dictation says that it is over.
            shared.withLock { _ = endDictation(.said, in: &$0) }
            await turnOffContinuousListening(reason: nil)?.value
        }
    }

    // MARK: - On and off

    /// `byOwner`: with no microphone there it is waited for. Else (a voice to learn, the board, a dictation) it just did not start.
    func startContinuousListening(byOwner: Bool = false) async throws {
        guard let listener = deps.continuousListener else {
            throw failToStart(Messages.listeningUnavailable)
        }
        switch shared.withLock({ $0.voice }) {
        case .ready: break
        case .preparing: throw failToStart(Messages.listeningVoicePreparing)
        case .unavailable(let message): throw failToStart(Messages.listeningVoiceUnavailable(message))
        }
        guard let generation = shared.withLock({ state -> Int? in
            guard !state.stopped, !state.openMic.isActive else { return nil }
            _ = state.openMic.reset(to: .starting)
            emit(.continuousListening(.starting))
            return state.openMic.generation
        }) else { return }
        // A release still queued from the last listening session (switched off a moment ago) runs first,
        // so it cannot stop this one.
        await listenerCalls.enqueue {}.value
        // This listening session's streams: read before `start()`, so an end right after it is seen.
        let segments = listener.segments
        let readsPartials = configurePartials(listener)
        let partials = listener.partials
        (listener as? SilenceTelling)?.tellSilence { [weak self] in self?.microphoneIsSilent(generation: generation) }
        do {
            try await listener.start()
        } catch {
            if byOwner, case PlatformError.audioUnavailable = error, waitForMicrophone(generation: generation) { throw ContinuousListeningWaiting() }
            let message = Messages.listeningNotStarted(error)
            let run = shared.withLock { state -> VoiceEnrolment? in
                guard state.openMic.generation == generation else { return nil }
                // A speech that began meanwhile muted it.
                if state.openMic.speaking > 0 { listenerCalls.enqueue { await listener.setMuted(false) } }
                _ = state.openMic.reset(to: .failed(message))
                emit(.continuousListening(.failed(message)))
                endDrawing(why: message, in: &state)
                return takeEnrolment(&state)
            }
            run?.finish(.failed(Messages.enrolmentFailed(error)))
            throw error
        }
        let started = shared.withLock { state -> Bool in
            guard state.openMic.generation == generation, state.openMic.status == .starting, !state.stopped else {
                return false
            }
            state.openMic.status = .on
            state.openMic.receiver = keepListening(to: segments, generation: generation)
            if readsPartials { state.openMic.partialReceiver = readPartials(partials, generation: generation) }
            state.openMic.startedAt = timing.now()
            state.openMic.watch = watchScreen(generation: generation)
            emit(.continuousListening(.on))
            state.enrolment?.markListening()
            return true
        }
        // Switched off (or the session stopped) while starting: the microphone goes back at once.
        if !started { await listenerCalls.enqueue { await listener.stop() }.value }
    }

    /// The status becomes `.failed(message)` (unless the session is stopped); returns the error to throw.
    private func failToStart(_ message: String) -> ContinuousListeningUnavailable {
        shared.withLock { state in
            guard !state.stopped, !state.openMic.isActive else { return }
            _ = state.openMic.reset(to: .failed(message))
            emit(.continuousListening(.failed(message)))
        }
        return ContinuousListeningUnavailable(message: message)
    }

    /// Off (`setContinuousListening(false)`, `stop()`, double Escape, a stop-listening phrase): the status
    /// becomes `.off`, `reason` is shown on the HUD, and the listener releases the microphone (the returned
    /// task). A `.failed` status just becomes `.off`. Nil when there was nothing to switch off.
    @discardableResult
    func turnOffContinuousListening(reason: String?) -> Task<Void, Never>? {
        guard let listener = deps.continuousListener else { return nil }
        shared.withLock { takeEnrolment(&$0) }?.finish(.failed(Messages.enrolmentMicrophoneOff))
        let taken = shared.withLock { state -> (receiver: Task<Void, Never>?, muted: Bool)? in
            switch state.openMic.status {
            case .off:
                return nil
            case .failed:
                _ = state.openMic.reset(to: .off)
                emit(.continuousListening(.off))
                return nil
            case .starting, .on:
                let muted = state.openMic.speaking > 0
                // A sentence forming on the bar ends with the microphone.
                clearPartialOnBar(&state)
                releaseSpeechHold(segment: nil, in: &state)
                endDrawing(why: nil, in: &state)
                endDictation(.stopped, in: &state)
                let receiver = state.openMic.reset(to: .off)
                // Listening off ends the conversation window too.
                state.conversationUntil = nil
                state.actedUntil = nil
                emit(.continuousListening(.off))
                if let reason { emit(.skipped(reason)) }
                return (receiver, muted)
            }
        }
        guard let (receiver, muted) = taken else { return nil }
        receiver?.cancel()
        tellOfUnheardSounds()
        return giveBackMicrophone(listener, muted: muted)
    }

    /// The microphone is given back. `muted`: a speech in progress muted it, and the next listening session starts unmuted.
    @discardableResult
    private func giveBackMicrophone(_ listener: any ContinuousListening, muted: Bool) -> Task<Void, Never> {
        listenerCalls.enqueue {
            await listener.stop()
            if muted { await listener.setMuted(false) }
        }
    }

    private func readPartials(_ partials: AsyncStream<SpeechPartial>, generation: Int) -> Task<Void, Never> {
        Task { [weak self] in
            for await partial in partials {
                self?.heardPartial(partial, generation: generation)
            }
        }
    }

    /// Said once in a listening session: the owner may have muted it on purpose. It is not lost, and listening goes on.
    private func microphoneIsSilent(generation: Int) {
        shared.withLock { state in
            guard state.openMic.generation == generation, state.openMic.status == .on, !state.openMic.saidItIsSilent else { return }
            state.openMic.saidItIsSilent = true
            emit(.voiceNotice(Messages.microphoneSilent))
        }
    }

    // MARK: - The microphone lost and taken back

    /// Switched on by the owner with no microphone there: on its way, and the owner is told. False if it was switched off meanwhile.
    private func waitForMicrophone(generation: Int) -> Bool {
        let waits = shared.withLock { state -> Bool in
            guard state.openMic.generation == generation, state.openMic.status == .starting, !state.stopped else { return false }
            state.openMic.status = .on
            // `.starting` was sent.
            state.openMic.saysItIsComingBack = true
            return true
        }
        guard waits, losesMicrophone(generation: generation) else { return false }
        shared.withLock { state in
            guard state.openMic.generation == generation else { return }
            state.openMic.receiver = keepListening(to: AsyncStream { $0.finish() }, generation: generation)
        }
        return true
    }

    /// Reads one capture's sentences. When it ends on its own (the audio device changed: headphones, sleep; or the microphone is gone) the
    /// microphone is taken back: after each of `listeningRetryMs`, then every `listeningSlowRetryMs`, and at once when something says that
    /// it may be back. A session let go meanwhile is not held by that.
    private func keepListening(to segments: AsyncStream<SpeechSegment>, generation: Int) -> Task<Void, Never> {
        Task { [weak self, timing, mayBeBack = deps.microphoneMayBeBack] in
            for await segment in segments {
                self?.heard(segment, generation: generation)
            }
            self?.captureEnded(generation: generation)
            var hints = mayBeBack?()
            while let wait = self?.nextTry(generation: generation) {
                let hinted = await wait.isOver(hints: hints, timing: timing)
                // From before the try: what changes during it is not missed.
                hints = mayBeBack?()
                guard await self?.tryAgain(generation: generation, hinted: hinted) == true else { return }
            }
        }
    }

    /// The wait before a try.
    private enum MicrophoneWait {
        case quick(Int), slow(Int, SessionWait)

        /// True when it was cut short: the microphone may be back.
        func isOver(hints: AsyncStream<Void>?, timing: SessionTiming) async -> Bool {
            await awaitUnlessCancelled(fallback: false, racing: {
                guard let hints else { return nil }
                for await _ in hints { return true }
                return nil
            }) {
                switch self {
                case .quick(let ms): await timing.sleep(ms)
                case .slow(let ms, let wait): _ = await wait.passed(Double(ms) / 1_000)
                }
                return false
            }
        }
    }

    private func captureEnded(generation: Int) {
        let now = timing.now()
        shared.withLock { state in
            guard state.openMic.generation == generation, state.openMic.status == .on else { return }
            // What was being said when it ended has no final.
            dropOpenPartial(&state)
            state.openMic.partialReceiver?.cancel()
            state.openMic.partialReceiver = nil
            defer { state.openMic.startedAt = nil }
            guard let startedAt = state.openMic.startedAt else { return }
            if now.timeIntervalSince(startedAt) > Self.steadyListeningSeconds {
                // It worked for a while: a new trouble, not the same one.
                state.openMic.retries = 0
                state.openMic.isUnsteady = false
            } else if state.openMic.retries > 0 {
                state.openMic.isUnsteady = true
                saysItIsComingBack(&state)
            }
        }
    }

    /// The owner sees that nothing is heard meanwhile.
    private func saysItIsComingBack(_ state: inout Shared) {
        guard !state.openMic.saysItIsComingBack else { return }
        state.openMic.saysItIsComingBack = true
        emit(.continuousListening(.starting))
    }

    /// Nil: nobody wants it back.
    private func nextTry(generation: Int) -> MicrophoneWait? {
        guard isListening(generation) else { return nil }
        let quick = shared.withLock { state -> Int? in
            guard timing.listeningRetryMs.indices.contains(state.openMic.retries) else { return nil }
            defer { state.openMic.retries += 1 }
            return timing.listeningRetryMs[state.openMic.retries]
        }
        if let quick { return .quick(quick) }
        guard losesMicrophone(generation: generation) else { return nil }
        let wait = SessionWait(timing: timing, polls: 4)
        shared.withLock { $0.openMic.triesAgainSince = wait.began }
        return .slow(timing.listeningSlowRetryMs, wait)
    }

    /// One try. False when there is nothing more to do: it was taken back, or must not be.
    private func tryAgain(generation: Int, hinted: Bool) async -> Bool {
        guard isListening(generation), let listener = deps.continuousListener else { return false }
        if hinted {
            shared.withLock { if $0.openMic.generation == generation, $0.openMic.isLost { $0.openMic.retries = 0 } }
            // A device that has just changed, or woken, needs a moment.
            await timing.sleep(timing.listeningRetryMs.first ?? 0)
        }
        do {
            if try await takeMicrophoneBack(listener, generation: generation) { return false }
        } catch PlatformError.permissionMissing(let kind) {
            endListening(because: Messages.listeningEnded(PlatformError.permissionMissing(kind)), generation: generation)
            return false
        } catch {}
        // It takes longer than a moment.
        shared.withLock { if $0.openMic.generation == generation, $0.openMic.status == .on { saysItIsComingBack(&$0) } }
        return true
    }

    /// The quick tries are over: the owner is told, once, and what needs ears ends. False when it is not tried any more: switched off, or
    /// it was on only to learn a voice or to draw.
    private func losesMicrophone(generation: Int) -> Bool {
        let wanted = shared.withLock { state -> Bool? in
            guard state.openMic.generation == generation, state.openMic.status == .on, !state.stopped else { return nil }
            guard !state.openMic.isLost else { return true }
            return state.enrolment?.startedListening != true && state.board?.startedListening != true && state.dictation?.startedListening != true
        }
        guard let wanted else { return false }
        guard wanted else {
            endListening(because: Messages.listeningEnded, generation: generation)
            return false
        }
        let (run, wasDictating) = shared.withLock { state -> (VoiceEnrolment?, Bool) in
            guard state.openMic.generation == generation, state.openMic.status == .on, !state.openMic.isLost else { return (nil, false) }
            let wasDictating = state.dictation != nil
            state.openMic.isLost = true
            clearPartialOnBar(&state)
            releaseSpeechHold(segment: nil, in: &state)
            endDrawing(why: Messages.listeningLost, in: &state)
            endDictation(.noMicrophone, in: &state)
            state.openMic.watch?.stop()
            state.openMic.watch = nil
            saysItIsComingBack(&state)
            if !wasDictating { emit(.voiceNotice(Messages.listeningLost)) }
            return (takeEnrolment(&state), wasDictating)
        }
        if wasDictating { sayDictationEnded(.noMicrophone) }
        run?.finish(.failed(Messages.enrolmentMicrophoneOff))
        return true
    }

    /// Off for good, with the reason.
    private func endListening(because reason: String, generation: Int) {
        let ended = shared.withLock { state -> (muted: Bool, wasDictating: Bool)? in
            guard state.openMic.generation == generation, state.openMic.status == .on else { return nil }
            let ended = (state.openMic.speaking > 0, state.dictation != nil)
            clearPartialOnBar(&state)
            releaseSpeechHold(segment: nil, in: &state)
            endDrawing(why: reason, in: &state)
            endDictation(.noMicrophone, in: &state)
            _ = state.openMic.reset(to: .failed(reason))
            emit(.continuousListening(.failed(reason)))
            return ended
        }
        guard let (muted, wasDictating) = ended else { return }
        if wasDictating { sayDictationEnded(.noMicrophone) }
        tellOfUnheardSounds()
        shared.withLock { takeEnrolment(&$0) }?.finish(.failed(Messages.enrolmentMicrophoneOff))
        if let listener = deps.continuousListener { giveBackMicrophone(listener, muted: muted) }
    }

    /// A capture that lasted this long was a good one. Longer than one with no sound in it is given (`VADContinuousListener`).
    private static let steadyListeningSeconds: TimeInterval = 6

    /// The same listening session on a new capture. In turn with the other calls to the listener: once it is switched off nothing starts
    /// it, and a switch-off that comes during the start stops it afterwards.
    private func takeMicrophoneBack(_ listener: any ContinuousListening, generation: Int) async throws -> Bool {
        let result = LockedState<Result<Bool, Error>>(.success(false))
        await listenerCalls.enqueue { [self] in
            guard isListening(generation) else { return }
            let segments = listener.segments
            let readsPartials = configurePartials(listener)
            let partials = listener.partials
            do { try await listener.start() } catch {
                result.withLock { $0 = .failure(error) }
                return
            }
            shared.withLock { state in
                guard state.openMic.generation == generation, state.openMic.status == .on else { return }
                state.openMic.startedAt = timing.now()
                state.openMic.captures += 1
                if state.openMic.isLost || state.openMic.isUnsteady {
                    checkMicrophone(capture: state.openMic.captures)
                } else {
                    microphoneIsBack(&state)
                }
                if state.openMic.watch == nil { state.openMic.watch = watchScreen(generation: generation) }
                state.openMic.receiver = keepListening(to: segments, generation: generation)
                if readsPartials { state.openMic.partialReceiver = readPartials(partials, generation: generation) }
            }
            result.withLock { $0 = .success(true) }
        }.value
        return try result.withLock { $0 }.get()
    }

    /// After a loss a new capture is said to be back only once it has lasted (`steadyListeningSeconds`), or a sentence came from it (`heard`).
    private func checkMicrophone(capture: Int) {
        let pollMs = timing.watchdogPollMs
        Task { [weak self] in
            while self?.isWaitingToSayItIsBack(capture: capture) == true { try? await Task.sleep(for: .milliseconds(pollMs)) }
        }
    }

    /// False once there is nothing more to wait for; it is said here when the time has come.
    private func isWaitingToSayItIsBack(capture: Int) -> Bool {
        let now = timing.now()
        return shared.withLock { state in
            guard state.openMic.captures == capture, state.openMic.status == .on, state.openMic.saysItIsComingBack,
                  let startedAt = state.openMic.startedAt else { return false }
            guard now.timeIntervalSince(startedAt) >= Self.steadyListeningSeconds else { return true }
            microphoneIsBack(&state)
            return false
        }
    }

    private func microphoneIsBack(_ state: inout Shared) {
        if state.openMic.isLost || state.openMic.isUnsteady { state.openMic.retries = 0 }
        if state.openMic.saysItIsComingBack { emit(.continuousListening(.on)) }
        if state.openMic.isLost { emit(.voiceNotice(Messages.listeningBack)) }
        state.openMic.saysItIsComingBack = false
        state.openMic.isLost = false
        state.openMic.isUnsteady = false
    }

    // MARK: - Speech out

    /// Speaks `text` without waiting (callers emit `.spoke` themselves) when `deps.spokenReplies`; otherwise
    /// does nothing at all: the reply is only written. While listening the microphone is muted first and
    /// unmuted `listeningUnmuteDelayMs` after the last speech ends; what was said counts as OnlySky's own voice
    /// for `selfEchoWindowMs` after it ends, listening or not. `evenIfWritten`: the owner has asked to be told of it (`Session+Alerts`).
    func say(_ text: String, evenIfWritten: Bool = false) {
        guard deps.spokenReplies || evenIfWritten else { return }
        voice(text)
    }

    /// The same whatever the setting. `isWanted` is asked right before it is said (`Session+ReadAloud`).
    @discardableResult
    func voice(_ text: String, isWanted: @escaping @Sendable () -> Bool = { true }) -> Task<Void, Never> {
        let speaker = deps.speaker
        let timing = self.timing
        let window = Double(timing.selfEchoWindowMs) / 1_000
        let now = timing.now()
        let mute = shared.withLock { state -> OwnSoundMute? in
            state.openMic.noteSpoken(text, now: now, window: window)
            state.alerts.voices += 1
            return muteForOwnSound(&state)
        }
        return Task { [weak self] in
            await mute?.done.value
            if isWanted() { await speaker.speak(text) }
            guard let self else { return }
            self.shared.withLock { state in
                state.openMic.extendSpoken(text, now: timing.now(), window: window)
                state.alerts.voices -= 1
            }
            await endMute(mute)
        }
    }

    /// Under the lock: words are being said to the Mac, or a dictation goes on and the next ones may come at any moment. What OnlySky would say of its
    /// own accord is only written: muted for it, the microphone would lose them.
    func isListenedTo(_ state: Shared, isHearing: Bool) -> Bool {
        state.dictation != nil || isHearing || state.openMic.partial != nil || state.capture != nil
    }

    /// Under the lock: from here to `endMute` the open microphone hears neither words nor sounds, for OnlySky is about to be heard. The sentence
    /// being heard is discarded. Nil: it is off.
    func muteForOwnSound(_ state: inout Shared) -> OwnSoundMute? {
        guard let listener = deps.continuousListener, state.openMic.isActive else { return nil }
        dropOpenPartial(&state)
        state.openMic.speaking += 1
        return OwnSoundMute(generation: state.openMic.generation, done: listenerCalls.enqueue { await listener.setMuted(true) })
    }

    /// The sound is over, its echo in a moment.
    func endMute(_ mute: OwnSoundMute?) async {
        guard let mute, let listener = deps.continuousListener else { return }
        await timing.sleep(timing.listeningUnmuteDelayMs)
        shared.withLock { state in
            // Switched off meanwhile: turning off already unmuted it.
            guard state.openMic.generation == mute.generation else { return }
            state.openMic.speaking = max(0, state.openMic.speaking - 1)
            guard state.openMic.speaking == 0 else { return }
            listenerCalls.enqueue { await listener.setMuted(false) }
        }
    }

    /// Interrupts OnlySky's voice (barge-in, stop, cancel). With written replies nothing is spoken but an alert and a text the owner asked to
    /// hear, so without one the speaker is not called.
    func stopSpeech() {
        let (reading, isHeard) = shared.withLock { state in
            defer { state.reading = nil }
            return (state.reading?.task, state.alerts.voices > 0)
        }
        reading?.cancel()
        guard deps.spokenReplies || reading != nil || isHeard else { return }
        deps.speaker.stop()
    }

    /// `spoke` plus the voice, outside any turn.
    func announce(_ text: String) {
        emit(.spoke(text))
        say(text)
    }

    // MARK: - Sentences in

    private func heard(_ segment: SpeechSegment, generation: Int) {
        var item = HeardSegment(segment: segment, speechEnd: .now, heardAt: timing.now())
        // Of a text that is being dictated no sentence is dropped.
        let limit = isDictating ? timing.dictationBacklog : timing.openMicBacklog
        // The listener delivered this sentence: its partials are the ones whose segment is no longer open.
        let open = deps.continuousListener?.openSegmentID
        let startProcessor = shared.withLock { state -> Bool in
            guard state.openMic.generation == generation, state.openMic.status == .on else { return false }
            if state.openMic.saysItIsComingBack { microphoneIsBack(&state) }
            item.enrolment = state.enrolment.map { ($0, $0.isReady) }
            if let partial = state.openMic.partial, partial.id != open {
                item.partial = partial
                state.openMic.partial = nil
            }
            // A sentence dropped from a full backlog never reaches `process`: its forming line goes now.
            let overflow = state.openMic.backlog.count + 1 - max(1, limit)
            for dropped in state.openMic.backlog.prefix(max(0, overflow)) {
                guard let id = dropped.partial?.id else { continue }
                releaseSpeechHold(segment: id, in: &state)
                boardSentenceIsOver(id, in: &state)
            }
            if overflow > 0, state.openMic.backlog.prefix(overflow).contains(where: { $0.partial?.shown == true }),
               item.partial?.shown != true, state.openMic.partial?.shown != true {
                clearPartialOnBar(&state)
            }
            return state.openMic.enqueue(item, limit: limit)
        }
        guard startProcessor else { return }
        Task { [weak self] in await self?.processSegments(generation: generation) }
    }

    /// One at a time, in order, until none is waiting (or listening went off).
    private func processSegments(generation: Int) async {
        while let item = shared.withLock({ state -> HeardSegment? in
            guard state.openMic.generation == generation else { return nil }
            return state.openMic.next()
        }) {
            await process(item, generation: generation)
        }
    }

    func isListening(_ generation: Int) -> Bool {
        shared.withLock { Self.isListening($0, generation) }
    }

    static func isListening(_ state: Shared, _ generation: Int) -> Bool {
        state.openMic.generation == generation && state.openMic.status == .on && !state.stopped
    }

    /// A turn is running or about to (push-to-talk included): speech is for the running task.
    static func turnRunning(_ state: Shared) -> Bool {
        (state.turn.map { !$0.isFinished } ?? false) || state.pending != nil || state.capture != nil
            || state.pushToTalkHold != nil || state.openMic.dispatched > 0
    }

    /// One sentence; one that showed a partial ends on the bar with its turn's `.heard`, or `.partial("")`.
    private func process(_ item: HeardSegment, generation: Int) async {
        let before = shared.withLock { $0.openMic.dispatchCount }
        if let (run, isReady) = item.enrolment {
            await learn(from: item, for: run, counts: isReady, generation: generation)
        } else {
            let speaker = identifySpeaker(of: item, generation: generation)
            await processSentence(item, speaker: speaker, generation: generation)
            if let speaker { settle(speaker) }
        }
        // Accepted or dropped: the running task goes on.
        if let heard = item.partial {
            shared.withLock { state in
                releaseSpeechHold(segment: heard.id, in: &state)
                boardSentenceIsOver(heard.id, in: &state)
            }
        }
        guard item.partial?.shown == true else { return }
        shared.withLock { state in
            // A newer sentence forming on the bar is that one's to end.
            guard state.openMic.partial?.shown != true else { return }
            if state.openMic.dispatchCount != before {
                // Its turn's `.heard` replaces the forming line.
                state.openMic.barText = nil
            } else {
                clearPartialOnBar(&state)
            }
        }
    }

    private func processSentence(_ item: HeardSegment, speaker: SentenceSpeaker?, generation: Int) async {
        var text = item.segment.transcript?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Read already, all of it, while its silence was waited for: not a second time.
        if text.isEmpty {
            // Nothing readable was heard: nothing to show or keep.
            guard let read = await read(item.segment, generation: generation) else {
                holdPausedTask()
                return
            }
            text = read
        } else {
            recogniserWorks(generation: generation)
        }
        let heardAt = timing.now()
        speaker?.textRead(at: heardAt)
        guard !text.isEmpty, isListening(generation), !shared.withLock({ $0.openMic.isOwnVoice(text, now: heardAt) }) else { return }
        if let speaker { noteWords(of: speaker) }
        noteWordOverNumbers()
        // In a dictation «aspetta» is text: it keeps the paused task waiting all the same.
        if isWaitForPausedTask(text), !isDictating { return }
        // To something that rings, by whoever says it, on a locked Mac too (`Session+Ring`).
        if await quietsRing(text, by: speaker, afterItsStop: item.partial?.stoppedAt != nil) { return }
        if await snoozesRing(text, by: speaker, generation: generation) { return }
        let filter = OpenMicFilter()
        var note = Self.listeningNote(item.partial, final: text, speaker: speaker) ?? ListeningNote()
        note.peopleTalking = peopleTalking(now: heardAt)
        if item.segment.closingSilence > 0 { note.closingSilenceMs = Int((item.segment.closingSilence * 1_000).rounded()) }
        var recorder = TurnRecorder(utterance: text, startedAt: item.heardAt, speechEnd: item.speechEnd)
        recorder.mark(.speechEnd, at: item.speechEnd)
        recorder.mark(.transcript)
        // In a call «disattiva il microfono» is about the call's, whoever it is said to, and one behind the app in front counts.
        let isForCall = filter.isStopListening(text) && CallPhrases.isOrder(text) ? await isForCall(text) : false
        guard isListening(generation) else { return }
        let stopsListening = filter.isStopListening(text) && !isForCall
        // Its partial already stopped the running turn: only what follows the stop word starts anything.
        if let ownerActs = item.partial?.stoppedAt, !stopsListening {
            // Of a locked Mac only that stop counts, as below.
            if deps.screenIsLocked?() == true {
                ignore(text, Messages.ignoredLocked, wasForIt: false)
                return
            }
            await heardAfterItsStop(text, recorder: recorder, generation: generation, ownerActs: ownerActs, speaker: speaker)
            return
        }
        // Stop words are anybody's; everything else may be the owner's alone.
        let (runsNow, writesOrDraws) = shared.withLock { state in
            let runs = Self.turnRunning(state)
            return (runs, !runs && (state.dictation != nil || state.board?.isDrawing == true))
        }
        // With no task to stop, a stop word is for the dictation or the drawing, and needs no turn.
        if writesOrDraws, let stop = [text, Self.bareWords(text)].first(where: { deps.router.grammar.isStop($0, whileRunning: false) }) {
            if let line = stopWhatGoesOn(stop, turnStopped: false, heard: true) { announce(line) }
            return
        }
        if !runsNow, stopsMemoryQuestion(text) { return }
        if !deps.router.grammar.isStop(text, whileRunning: runsNow) {
            // With OnlySky's name in front the grammar does not take it for a stop («OnlySky, fermati»).
            let bare = Self.bareWords(text)
            if deps.router.grammar.isStop(bare, whileRunning: runsNow) {
                dispatch(bare, recorder: recorder.saying(bare), ownerActs: nil, startedWhileRunning: runsNow, listening: note)
                return
            }
            if runsNow, !stopsListening, let stop = stopAmongWords(text) {
                dispatch(stop, recorder: recorder.saying(stop), ownerActs: nil, startedWhileRunning: true, listening: note)
                return
            }
            guard await mayCommand(speaker, generation: generation) else {
                // «Lascia stare, apri Spotify»: the stop in it is obeyed all the same.
                if runsNow, let stop = stopWord(inFrontOf: text) {
                    dispatch(stop, recorder: recorder.saying(stop), ownerActs: nil, startedWhileRunning: true, listening: note)
                }
                return
            }
        }
        // In a dictation it is for nobody else, and it would be written.
        if isForCall, isDictating {
            announce(Messages.callIsBehind)
            return
        }
        // «Smettila di ascoltare» / «Stop ascolto»: the microphone goes off, even when the sentence's first partial
        // («Smettila.», «Stop.») already stopped the running turn as a stop word.
        if stopsListening {
            closeHelp()
            ownerIsHeard()
            turnOffContinuousListening(reason: nil)
            announce(Messages.listeningOffBySpeech)
            return
        }
        // Whoever is near a locked Mac is not known to be its owner. A stop is obeyed all the same (the task may still be running).
        if deps.screenIsLocked?() == true {
            let runs = shared.withLock { Self.turnRunning($0) || !$0.background.isEmpty }
            if runs, deps.router.grammar.isStop(text, whileRunning: runsNow) {
                dispatch(text, recorder: recorder, ownerActs: nil, startedWhileRunning: runsNow, listening: note)
            } else {
                ignore(text, Messages.ignoredLocked, wasForIt: false)
            }
            return
        }
        // While a dictation goes on, what is said is its text (`Session+DictationMode`), but a stop is for the task that runs: one word may be over
        // before any partial of it.
        let stopsTask = runsNow && deps.router.grammar.isStop(text, whileRunning: true)
        if !stopsTask, await dictationTakes(text) { return ownerIsHeard() }
        if followsCutDictation(text) { return ignore(text, Messages.ignoredAfterDictation, wasForIt: false) }
        if Conversation.saysName(text) { endPeopleTalking() }

        let now = timing.now()
        var context = openMicContext(now: now)
        // A stop or anything else the owner does before the sentence is a turn drops it (`submit`), never a stop word.
        let (background, ownerActs) = shared.withLock { (!$0.background.isEmpty, $0.instructions.ownerActs) }
        let running = context.turnRunning
        // «Ascolta solo me», «ascolta tutti»: never a turn, an instruction for the running one or a label to click.
        if let mode = speakerMode(text) {
            if running || background, let stop = stopWord(inFrontOf: text) {
                dispatch(stop, recorder: recorder.saying(stop), ownerActs: nil, startedWhileRunning: running, listening: note)
            }
            ownerIsHeard()
            await switchBySpeech(to: mode, text, speaker: speaker, generation: generation)
            return
        }
        if await takesNumbersBySpeech(
            text, item: item, recorder: recorder, note: note, running: running, speaker: speaker, generation: generation
        ) { return ownerIsHeard() }
        if await takesOwnWordsBySpeech(text, context: context, speaker: speaker, generation: generation) { return }
        // «Lascia stare, ricorda che…» in one breath, with no partial that stopped the task first.
        if let own = ownWordsAfterDrop(text) {
            if running || background, let stop = stopWord(inFrontOf: text) {
                dispatch(stop, recorder: recorder.saying(stop), ownerActs: nil, startedWhileRunning: running, listening: note)
                if await takesOwnWords(own, of: speaker, generation: generation) { return }
            } else if await takesOwnWordsBySpeech(own, context: context, speaker: speaker, generation: generation) {
                return
            }
        }
        // While the live board draws, what is said is for the diagram (`Session+Board`).
        if boardTakes(text, segment: item.partial?.id, running: running) { return ownerIsHeard() }
        // While a turn runs «annulla» stops it too. With only a background task, which works out of sight, the always-stop words stop it,
        // «annulla» would be Undo and is dropped (unless it is for a folder task that has ended), and the rest is heard as with nothing running.
        // So does one right after an alert has done something: it is about that (`takeStopped`).
        if running || background || shared.withLock({ hasJustActed($0, now: now) }), deps.router.grammar.isStop(text, whileRunning: running) {
            dispatch(text, recorder: recorder, ownerActs: nil, startedWhileRunning: running, listening: note)
            return
        }
        if running {
            await heardWhileRunning(text, context: context, recorder: recorder, generation: generation, speaker: speaker)
            return
        }
        if background, !canUndoFolderWork, deps.router.grammar.isStop(text, whileRunning: true) {
            ignore(text, Messages.ignoredWhileRunning)
            return
        }
        // «Aprilo», right after a background task ended: with nobody else talking it can only be about what the task wrote.
        if let wanted = taskResult(text), wanted.request.task != nil || !peopleTalking(now: now) {
            dispatch(text, recorder: recorder, ownerActs: ownerActs, listening: note)
            return
        }
        // «Sì» or «no» to OnlySky's offer to look at the screen: only that, and only looking comes of it.
        switch shared.withLock({ offerAnswer(text, $0, now: now) }) {
        case .look(let sentence):
            dispatch(sentence, recorder: recorder, ownerActs: ownerActs, admission: .look, listening: note)
            return
        case .declined:
            dispatch(text, recorder: recorder, ownerActs: ownerActs, admission: .declined, listening: note)
            return
        case nil:
            break
        }
        // «Ancora», right after a step of OnlySky's.
        if repeats(text, now: now) != nil {
            dispatch(text, recorder: recorder, ownerActs: ownerActs, listening: note)
            return
        }
        if ownerMatters(text, context: context), await speaker?.verdict(timing: timing) == .owner {
            guard admissible(text, generation: generation) else { return }
            // Known only now, the voice may also say that people are talking.
            context = openMicContext(now: timing.now())
            context.ownerSpeaking = true
        }
        guard isListening(generation) else { return }
        var verdict = filter.judge(text, context: context)
        // The next step of what was just done, said by the owner. In any other voice, or when it is no clear order, nothing changes.
        if verdict != .command, let next = afterActing(context, now: now), ownerMatters(text, context: next), await speaker?.verdict(timing: timing) == .owner {
            guard admissible(text, generation: generation) else { return }
            if afterActing(openMicContext(now: timing.now()), now: timing.now()) != nil { verdict = .command }
        }
        if verdict != .command, isNextOrder(text, now: now) { verdict = .command }
        if isForCall { verdict = .likelyCommand }
        // «Sì» to «Vuoi che aggiunga un titolo?», said by a reply.
        if let answer = replyAnswer(text, verdict: verdict, now: now) {
            let prepared = answer == .request ? await preparedScreen(for: text, early: item.partial?.early) : nil
            guard admissible(text, generation: generation) else { return }
            dispatch(text, recorder: recorder, ownerActs: ownerActs, admission: answer, listening: note, prepared: prepared)
            return
        }
        switch verdict {
        case .command:
            let prepared = await preparedScreen(for: text, early: item.partial?.early)
            guard admissible(text, generation: generation) else { return }
            dispatch(text, recorder: recorder, ownerActs: ownerActs, listening: note, prepared: prepared)
        case .ignore(let reason):
            if reason == .notARequest { notePeopleTalking(after: text, by: speaker) }
            ignore(text, Messages.ignored(reason), wasForIt: false)
        case .likelyCommand, .unsure:
            await admitDoubtful(
                text, recorder: recorder, generation: generation, ownerActs: ownerActs, likely: verdict == .likelyCommand,
                inConversation: context.inConversation, listening: note, early: item.partial?.early
            )
        }
    }

    /// What was made ready while `text` was being said, or else is made ready now from the latest look.
    private func preparedScreen(for text: String, early: EarlyReading?) async -> PreparedScreen? {
        if let ready = await early?.prepared(for: text) { return ready }
        return await readyLook().flatMap { prepareScreen(for: text, look: $0) }
    }

    /// The owner's own voice would make `text` a command here, and nothing else does: only then it is waited for (80 ms at most).
    func ownerMatters(_ text: String, context: OpenMicContext) -> Bool {
        guard context.inConversation else { return false }
        var owner = context
        owner.ownerSpeaking = true
        let filter = OpenMicFilter()
        return filter.judge(text, context: context) != .command && filter.judge(text, context: owner) == .command
    }

    // MARK: - While a turn runs

    /// A sentence heard while a turn runs that is not a stop word: a pause, an instruction, or dropped.
    private func heardWhileRunning(
        _ text: String, context: OpenMicContext, recorder: TurnRecorder, generation: Int, speaker: SentenceSpeaker?
    ) async {
        // The turn it is for, and the queue's epoch: a stop, a takeover or a new command while it is judged drops it.
        let ticket = instructionTicket()
        if changesSteadyScroll(text) { return }
        // Guide mode: «fatto» while OnlySky waits for the owner's step is that step done (`TurnRun+Guidance`).
        if answersGuidedWait(text) { return }
        if startsDictationLater(text) { return }
        let filter = OpenMicFilter()
        // «Invia pure», with the button to click in front: neither a click nor something more to do, which would ask again.
        if isConfirmationPending, filter.onlyApproves(text) {
            ignore(text, Messages.ignoredDuringConfirmation)
            return
        }
        if filter.isPauseRequest(text) {
            if isConfirmationPending {
                ignore(text, Messages.ignoredDuringConfirmation)
            } else if !pauseRunningTurn() {
                ignore(text, Messages.ignoredWhileRunning)
            }
            return
        }
        // Never `awaitingAnswer` while a turn runs: an approval alone stays an approval, dropped.
        let running = OpenMicContext(awaitingAnswer: false, inConversation: context.inConversation, turnRunning: true)
        switch filter.judge(text, context: running) {
        case .command:
            acceptWhileRunning(text, recorder: recorder, ticket: ticket, speaker: speaker)
        case .likelyCommand:
            await judgeInstruction(
                text, recorder: recorder, generation: generation, ticket: ticket,
                byConversation: !Self.isForTask(text), inConversation: context.inConversation, speaker: speaker
            )
        case .unsure:
            ignore(text, Messages.ignoredNotSure, wasForIt: false)
        case .ignore(let reason):
            if reason == .notARequest { notePeopleTalking(after: text, by: speaker) }
            ignore(text, Messages.ignored(reason), wasForIt: false)
        }
    }

    /// Certainly said to OnlySky while a task runs: a new request that drops the task takes its place at once, what
    /// only wants words is answered beside the task, the rest is an instruction for it.
    private func acceptWhileRunning(_ text: String, recorder: TurnRecorder, ticket: InstructionTicket, speaker: SentenceSpeaker?) {
        if let request = OpenMicFilter().replacement(in: text) {
            switch replaceTurn(with: request, recorder: recorder, ticket: ticket, speaker: speaker) {
            case .started: break
            case .notYet: offerInstruction(text, ticket: ticket)
            case .turnOver: ignore(text, Messages.ignoredTurnOver)
            }
        } else if let order = boardOrder(text) {
            followBeside(order, text)
        } else if takesSound(text, recorder: recorder) {
            return
        } else if takesTalkRoute(text, whileRunning: true) {
            talkBeside(text, admission: .request, recorder: recorder, ticket: ticket, speaker: speaker)
        } else {
            offerInstruction(text, ticket: ticket)
        }
    }

    /// Words beside the running task; if it ended normally meanwhile, a turn of their own.
    private func talkBeside(
        _ text: String, admission: Admission, recorder: TurnRecorder, ticket: InstructionTicket, speaker: SentenceSpeaker?
    ) {
        switch startTalkBeside(text, admission: admission, recorder: recorder, ticket: ticket, speaker: speaker) {
        case .started: break
        case .nothingRuns:
            let note = speaker.map { ListeningNote(speaker: $0) }
            dispatch(text, recorder: recorder, ownerActs: ticket.ownerActs, admission: admission, listening: note)
        case .turnOver: ignore(text, Messages.ignoredTurnOver)
        }
    }

    /// Said while a task runs, it would count even with no conversation open: only then it holds the task's next action
    /// (`SpeechHold`) and may use every call of the addressee judge. The rest may be voices in the room.
    static func isForTask(_ text: String) -> Bool {
        switch OpenMicFilter().judge(text, context: OpenMicContext(turnRunning: true)) {
        case .command, .likelyCommand: true
        case .ignore, .unsure: false
        }
    }

    /// `.likelyCommand` while a turn runs: an instruction (or a reply beside the task) only on a clear «for the
    /// assistant», only words on «talk»; «not for the assistant» drops it. With no verdict (`WhileRunningVerdict`: it was asked and
    /// said nothing) it is taken as at rest, when it would count with no conversation open, nobody else is talking and no approval panel
    /// is up: as talk, if it only wants words. Words that drop the task for a new request need not even that: a task the owner
    /// wants gone never goes on for a doubt. `byConversation`: it counts only for the conversation window (`isForTask`).
    private func judgeInstruction(
        _ text: String, recorder: TurnRecorder, generation: Int, ticket: InstructionTicket, byConversation: Bool,
        inConversation: Bool, speaker: SentenceSpeaker?
    ) async {
        let answer = await verdictWhileRunning(text, byConversation: byConversation, speaker: speaker)
        guard isListening(generation) else { return }
        switch answer.verdict {
        case .forAssistant:
            acceptWhileRunning(text, recorder: recorder, ticket: ticket, speaker: speaker)
        case .unknown where OpenMicFilter().replacement(in: text) != nil:
            acceptWhileRunning(text, recorder: recorder, ticket: ticket, speaker: speaker)
        case .conversation where boardOrder(text) != nil || isPlainOrder(text):
            acceptWhileRunning(text, recorder: recorder, ticket: ticket, speaker: speaker)
        case .conversation where deps.conversationResponder != nil:
            talkBeside(text, admission: inConversation ? .talkOrLook : .talk, recorder: recorder, ticket: ticket, speaker: speaker)
        case .unknown where answer.unasked == nil && !byConversation && !isConfirmationPending && !peopleTalking(now: timing.now()):
            if deps.conversationResponder != nil, Conversation.wantsOnlyWords(text) {
                talkBeside(text, admission: .talk, recorder: recorder, ticket: ticket, speaker: speaker)
            } else {
                offerInstruction(text, ticket: ticket)
            }
        case .conversation, .notForAssistant, .unknown:
            ignore(text, answer.unasked ?? Messages.ignoredNotSure, wasForIt: answer.unasked != nil, code: Self.code(answer.verdict))
        }
    }

    /// The judge calls it talk, but by its own words it is an order, with no conversation open and nobody else talking: «gioca tu a carte al posto mio». What wants words, or an answer, stays talk.
    private func isPlainOrder(_ text: String) -> Bool {
        guard !peopleTalking(now: timing.now()), !Conversation.wantsOnlyWords(text), !Conversation.asksForAnswer(text) else { return false }
        switch OpenMicFilter().judge(text, context: OpenMicContext()) {
        case .command, .likelyCommand: return true
        case .ignore, .unsure: return false
        }
    }

    /// For the journal, of a sentence that the judge was asked about and that was dropped; nil: the reason's own word.
    private static func code(_ verdict: AddresseeVerdict) -> String? {
        switch verdict {
        case .notForAssistant, .conversation: Messages.judgedNoCode
        case .unknown: Messages.unjudgedCode
        case .forAssistant: nil
        }
    }

    /// The final of a sentence whose first words stopped the running turn as a stop word: nothing more to do, unless a
    /// new request follows them («Lascia stare, apri Spotify»). The task is already gone for these words, so the request
    /// is not lost for a doubt: what the instant grammar takes runs at once, the rest unless the judge clearly says that
    /// it is not for OnlySky, or only talk. The switch of who may command keeps its own rules. What follows the stop word
    /// may be the owner's alone, like any other sentence.
    private func heardAfterItsStop(
        _ text: String, recorder: TurnRecorder, generation: Int, ownerActs: Int, speaker: SentenceSpeaker?
    ) async {
        // Its first word stopped the turn alone.
        let bare = Self.bareWords(text)
        if deps.router.grammar.stopsEverything(bare), let line = stopWhatGoesOn(bare, turnStopped: true, heard: true) {
            announce(line)
            return
        }
        // «Ferma il compito delle ricette»: those behind go on, but the one it names. ("Stop the task" was all said to the turn.)
        if !deps.router.grammar.isStop(text, whileRunning: true), isAboutRunningTasks(text), stopsBackgroundTasks(text) { return }
        let filter = OpenMicFilter()
        let (mode, request) = (speakerMode(text), filter.replacement(in: text))
        if mode != nil || request != nil {
            guard await mayCommand(speaker, generation: generation) else { return }
        }
        if Conversation.saysName(text) { endPeopleTalking() }
        if let mode {
            await switchBySpeech(to: mode, text, speaker: speaker, generation: generation)
            return
        }
        // «Annulla… l'avviso»: said with a pause, its first word has stopped the task, and the whole is still about the alert.
        if isSurelyOfAlerts(text), await takesOwnWords(text, of: speaker, generation: generation) { return }
        // «Ferma… la musica»: likewise. The task is stopped, for the stop waited for no more words.
        if request == nil, isAboutSound(text) {
            if await mayCommand(speaker, generation: generation) { _ = takesSound(text, recorder: recorder) }
            return
        }
        guard let request else { return }
        if isAboutItself(request), await takesOwnWords(request, of: speaker, generation: generation) { return }
        // What is to be dictated goes to no judge.
        let instant = if case .instant = deps.router.route(request, snapshot: nil) { true } else { DictationPhrases.opening(request) != nil }
        if !instant {
            switch filter.judge(text, context: OpenMicContext(turnRunning: true)) {
            case .command: break
            case .likelyCommand:
                let verdict = await verdictWhileRunning(text, speaker: speaker).verdict
                guard isListening(generation) else { return }
                guard verdict == .forAssistant || verdict == .unknown else {
                    ignore(text, Messages.ignoredNotSure, wasForIt: false)
                    return
                }
            case .unsure, .ignore:
                ignore(text, Messages.ignoredNotSure, wasForIt: false)
                return
            }
        }
        if !startAfterItsStop(request, recorder: recorder, ownerActs: ownerActs, speaker: speaker) { ignore(text, Messages.ignoredTurnOver) }
    }

    /// What the addressee judge says of a sentence said while a task runs. `.unknown` also at the monthly cap, and when
    /// it could not be asked: with no judge, or for the rate guard (`unasked`: the reason to show if that drops it).
    struct WhileRunningVerdict {
        var verdict: AddresseeVerdict
        var unasked: String?
    }

    func verdictWhileRunning(_ text: String, byConversation: Bool = false, speaker: SentenceSpeaker?) async -> WhileRunningVerdict {
        guard let judge = deps.addresseeJudge else { return WhileRunningVerdict(verdict: .unknown) }
        // The judge is told whose voice it was, if that is known in time.
        _ = await speaker?.verdict(timing: timing)
        let now = timing.now()
        let limit = timing.addresseeJudgeCallsPerMinute
        let share = byConversation ? timing.doubtfulJudgeCallsPerMinute : nil
        guard shared.withLock({ $0.openMic.takeJudgeCall(now: now, limit: limit, doubtfulLimit: share) }) else {
            return WhileRunningVerdict(verdict: .unknown, unasked: Messages.ignoredRateLimited)
        }
        guard monthlyRefusal() == nil else { return WhileRunningVerdict(verdict: .unknown) }
        let told = peopleTalking(now: now)
        let verdict = await judge.judge(
            transcript: text, recentTurns: instructionContext(now: now), peopleTalking: told, speaker: speaker?.fact
        ).verdict
        if verdict == .notForAssistant, !told { notePeopleTalking(after: text, by: speaker) }
        if let warning = recordMonthlySpend() { announce(warning) }
        return WhileRunningVerdict(verdict: verdict)
    }

    /// Queued only while `ticket` holds (C1: a stop, a takeover, the kill switch, a new command or the turn's own
    /// end meanwhile drops it, it never starts the task again).
    func offerInstruction(_ text: String, ticket: InstructionTicket) {
        switch queueInstruction(text, ticket: ticket) {
        case .accepted: break
        case .full: ignore(text, Messages.ignoredQueueFull)
        case .turnOver: ignore(text, Messages.ignoredTurnOver)
        }
    }

    // MARK: - Doubtful sentences

    /// `.likelyCommand` / `.unsure`: a local path runs it; otherwise the addressee judge decides.
    /// `likely`: only a clear «not for the assistant» drops it (unknown, no judge, a refused judge run it, as talk
    /// when it only wants words); else only a clear «for the assistant» runs it. Over the rate guard both are dropped. While
    /// people are talking to each other a likely one needs that clear word too (`Session+PeopleTalking`).
    /// `inConversation`: as the filter was told. `early`: what was already asked at the sentence's first silence (`Session+HeadStart`).
    private func admitDoubtful(
        _ text: String, recorder: TurnRecorder, generation: Int, ownerActs: Int, likely: Bool, inConversation: Bool,
        listening: ListeningNote? = nil, early: EarlyReading? = nil
    ) async {
        let seen: ScreenLook?
        switch await localPath(text, inConversation: inConversation) {
        case .local(let prefetched):
            guard admissible(text, generation: generation) else { return }
            dispatch(text, recorder: recorder, ownerActs: ownerActs, prefetched: prefetched, listening: listening)
            return
        case .none(let look):
            seen = look
        }
        guard isListening(generation) else { return }
        // Whose voice it was may say that people are talking, and the judge is told: waited for, never long.
        if let speaker = listening?.speaker {
            _ = await speaker.verdict(timing: timing)
            guard admissible(text, generation: generation) else { return }
        }
        // Nobody could say whom it was for: what only wants words is talk, so it can never act.
        let unjudged: Admission = Conversation.wantsOnlyWords(text) ? .talk : .request
        let now = timing.now()
        let peopleTalking = peopleTalking(now: now)
        let runsUnjudged = likely && !peopleTalking
        guard let judge = deps.addresseeJudge else {
            if runsUnjudged {
                dispatch(text, recorder: recorder, ownerActs: ownerActs, admission: unjudged, standing: .unsure, listening: listening)
            } else {
                ignore(text, Messages.ignoredNotSure, wasForIt: false)
            }
            return
        }
        let speaker = listening?.speaker?.fact
        var listening = listening ?? ListeningNote()
        var prepared: PreparedScreen?
        let consultation: Consultation
        if let known = await early?.consultation(for: text, peopleTalking: peopleTalking, speaker: speaker) {
            consultation = known
            listening.judgedEarly = true
            if likely { prepared = await early?.prepared(for: text) }
        } else {
            let (limit, share) = (timing.addresseeJudgeCallsPerMinute, likely ? nil : timing.doubtfulJudgeCallsPerMinute)
            guard shared.withLock({ $0.openMic.takeJudgeCall(now: now, limit: limit, doubtfulLimit: share) }) else {
                ignore(text, Messages.ignoredRateLimited)
                return
            }
            // The likely answer is yes: the screen is made ready meanwhile, the planner asked, and both go with the sentence if it is no.
            if likely, monthlyRefusal() == nil {
                prepared = await early?.prepared(for: text)
                if prepared == nil, let seen { prepared = prepareScreen(for: text, look: seen, asksPlanner: !peopleTalking) }
            }
            consultation = await consult(judge, about: text, peopleTalking: peopleTalking, speaker: speaker, askedAt: now)
        }
        let (verdict, spent) = (consultation.verdict, consultation.spentUSD)
        listening.judgeMs = consultation.judgeMs
        if verdict == .notForAssistant, !peopleTalking, isListening(generation) { notePeopleTalking(after: text, by: listening.speaker) }
        guard admissible(text, generation: generation) else { return }
        switch verdict {
        case .forAssistant,
             .conversation where isPlainOrder(text):
            dispatch(text, recorder: recorder, ownerActs: ownerActs, priorSpendUSD: spent, listening: listening, prepared: prepared)
        case .unknown where runsUnjudged:
            dispatch(
                text, recorder: recorder, ownerActs: ownerActs, priorSpendUSD: spent, admission: unjudged, standing: .unsure,
                listening: listening, prepared: prepared
            )
        case .conversation where deps.conversationResponder != nil:
            // Only talk: its turn answers in words and can do nothing else (`Admission.talk`), but look when the owner is
            // already talking with OnlySky, or asks about what is on the screen («come ti sembra questa pagina?») with nobody else talking.
            let looks = inConversation || (!peopleTalking && Conversation.asksAboutTheScreen(text))
            dispatch(
                text, recorder: recorder, ownerActs: ownerActs, priorSpendUSD: spent, admission: looks ? .talkOrLook : .talk, listening: listening
            )
        case .notForAssistant, .unknown, .conversation:
            ignore(text, Messages.ignoredNotSure, wasForIt: false, code: Self.code(verdict))
        }
    }

    enum LocalPath: Sendable {
        /// No: with what was looked at to find out (nil: unreadable, or an excluded app's).
        case none(ScreenLook?)
        /// The instant grammar takes it (no snapshot needed), or a label on the screen read here.
        case local(prefetched: Result<UISnapshot, Error>?)
    }

    /// Whether the instant grammar or a label on the frontmost app's screen takes `text` with no model.
    /// An excluded app's labels are never matched. With no conversation open an instant command must be plain
    /// (`InstantGrammar.isPlainCommand`): «adesso apri WhatsApp» may be said to somebody else. Neither a web search nor
    /// «cancella tutto» ever skips the judge: «cerca lavoro online». `looksAgain`: the latest look (`ScreenWatch`) will not do. Without
    /// `matches` it only looks.
    func localPath(_ text: String, inConversation: Bool, looksAgain: Bool = false, matches: Bool = true) async -> LocalPath {
        let isAskedOfPeople = OpenMicFilter().isAskedOfPeople(text)
        if matches, case .instant(let actions) = deps.router.route(text, snapshot: nil),
           inConversation && !InstantGrammar.deletesAll(actions) && !isAskedOfPeople || deps.router.grammar.isPlainCommand(text) {
            return .local(prefetched: nil)
        }
        var look = looksAgain ? nil : await readyLook()
        if look == nil {
            let readAt = timing.now()
            look = (try? await deps.ui.snapshot(maxElements: timing.maxElements)).map { ScreenLook(table: $0, readAt: readAt) }
        }
        guard let look, !CaptureGuard.isExcluded(look.table.bundleID, by: neverLookedAt) else { return .none(nil) }
        if matches, !isAskedOfPeople, case .element = deps.router.route(text, snapshot: look.table) { return .local(prefetched: .success(look.table)) }
        return .none(look)
    }

    /// The app of a call is in front now, and `text` is about its microphone or camera. Or a call goes on behind another app: who says it may
    /// believe to be muted there, and is told (`route(for:)`).
    private func isForCall(_ text: String) async -> Bool {
        if deps.seemsInCall?() == true, deps.screenIsLocked?() != true { return true }
        guard let table = try? await deps.ui.snapshot(maxElements: timing.maxElements), !CaptureGuard.isExcluded(table.bundleID, by: neverLookedAt) else { return false }
        return CallPhrases.isForCall(text, on: table)
    }

    /// After an await: still listening, and no turn started meanwhile (then the sentence is ignored).
    private func admissible(_ text: String, generation: Int) -> Bool {
        guard isListening(generation) else { return false }
        let busy = shared.withLock { Self.turnRunning($0) }
        if busy { ignore(text, Messages.ignoredWhileRunning) }
        return !busy
    }

    /// Runs `text` as a turn, like a push-to-talk utterance (journaled, remembered, follow-up routing). `ownerActs`: as it
    /// was when the sentence began to be judged; when the owner did something since, it is dropped instead (nil: a stop
    /// word, which always runs).
    func dispatch(
        _ text: String, recorder: TurnRecorder, ownerActs: Int?, prefetched: Result<UISnapshot, Error>? = nil,
        startedWhileRunning: Bool = false, priorSpendUSD: Double = 0, admission: Admission = .request,
        standing: Standing = .heard, listening: ListeningNote? = nil, prepared: PreparedScreen? = nil
    ) {
        shared.withLock { state in
            state.openMic.dispatched += 1
            state.openMic.dispatchCount += 1
            // Said to OnlySky: a remark before it was no conversation.
            if standing != .unsure { state.openMic.remarkAt = nil }
        }
        Task { [weak self] in
            guard let self else { return }
            let ran = await self.submit(
                utterance: text, recorder: recorder, prefetched: prefetched,
                startedWhileRunning: startedWhileRunning, token: nil, priorSpendUSD: priorSpendUSD, admission: admission,
                standing: standing, listening: listening, ownerActs: ownerActs, prepared: prepared
            )
            if !ran { self.dropDispatched(text) }
            self.endDispatch()
        }
    }

    /// A dispatched sentence that is no turn after all: said as such, and its line leaves the bar (no `.heard` will take
    /// its place), unless a newer one is forming there.
    private func dropDispatched(_ text: String) {
        ignore(text, Messages.ignoredOvertaken)
        shared.withLock { if $0.openMic.partial?.shown != true { emit(.partial("")) } }
    }

    /// For the HUD only: never journaled, remembered, logged or sent anywhere, but how many there were, by reason. `wasForIt` false: the sentence being processed was
    /// not for OnlySky, or nobody could say that it was; its name in it says otherwise.
    /// `code`: what the journal counts it as, when it says more than the reason.
    func ignore(_ text: String, _ reason: String, wasForIt: Bool = true, code: String? = nil) {
        if !wasForIt, !Conversation.saysName(text) { noteNotForIt() }
        let code = Messages.says(reason, Messages.ignoredNotSure) ? code ?? Messages.ignoredCode(reason) : Messages.ignoredCode(reason)
        let now = timing.now()
        shared.withLock { state in
            state.openMic.letGo[code, default: 0] += 1
            // The owner thinking aloud is alone.
            if state.openMic.current?.speaker.fact != .owner { state.openMic.letGoAt = now }
        }
        emit(.ignoredSpeech(Messages.ignoredSpeech(text, reason)))
    }
}

/// A sentence from the listener, with when it was heard (the end of speech for the turn's clocks).
struct HeardSegment: Sendable {
    let segment: SpeechSegment
    let speechEnd: ContinuousClock.Instant
    let heardAt: Date
    /// Its partials, when quick reaction showed or acted on them (`Session+QuickReaction`).
    var partial: PartialSegment?
    /// Heard while the owner's voice was being learned: for that alone; `isReady`: it counts for it.
    var enrolment: (run: VoiceEnrolment, isReady: Bool)?
}

private extension TurnRecorder {
    /// The same sentence, of which only `words` are a turn.
    func saying(_ words: String) -> TurnRecorder {
        var recorder = self
        recorder.record.utterance = words
        return recorder
    }
}
