// OnlySkyKit — learning the owner's voice, through the open microphone's own path: the same microphone, the same
// sentences, the same distance as every day.
//
// While it goes on (`Shared.enrolment`) every finished sentence is for the voice alone: read on this Mac only to find a stop word,
// which stops what runs as ever and ends the learning, then turned into numbers and thrown away. No command, no judge, no journal,
// nothing on the bar; the partials only stop. The app gets events, never audio nor numbers. The voice is saved once complete, in
// place of the one before; ended any other way, nothing changes. The microphone is given back as it was: off if it was off, and
// otherwise with the sentence under way discarded, so that no command comes of it.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkySpeech

/// One time the owner's voice is learned. It ends once.
final class VoiceEnrolment: Sendable {
    private struct State {
        var continuation: AsyncStream<VoiceEnrolmentEvent>.Continuation?
        var learned = OwnerVoiceEnrolment()
        var isPrepared = false
        var isReady = false
        var startedListening = false
    }

    private let state: LockedState<State>

    init(_ continuation: AsyncStream<VoiceEnrolmentEvent>.Continuation, startedListening: Bool) {
        state = LockedState(State(continuation: continuation, startedListening: startedListening))
    }

    var isRunning: Bool { state.withLock { $0.continuation != nil } }
    /// The sentences count: the model is loaded and the microphone is on.
    var isReady: Bool { state.withLock { $0.isReady } }
    /// The microphone was off before.
    var startedListening: Bool {
        get { state.withLock { $0.startedListening } }
        set { state.withLock { $0.startedListening = newValue } }
    }

    func markPrepared() { state.withLock { $0.isPrepared = true } }

    /// The microphone is on: `.ready`, once, if the model is loaded too.
    func markListening() {
        state.withLock { state in
            guard state.isPrepared, !state.isReady else { return }
            state.isReady = true
            state.continuation?.yield(.ready)
        }
    }

    func send(_ event: VoiceEnrolmentEvent) {
        state.withLock { _ = $0.continuation?.yield(event) }
    }

    /// Adds one sentence, and says what became of it. The voice, when it is complete.
    func add(_ sentence: EnrolmentSentence) -> OwnerVoice? {
        state.withLock { state in
            switch state.learned.add(sentence) {
            case .refused(let refusal):
                state.continuation?.yield(.refused(Messages.enrolmentRefused(refusal)))
                return nil
            case .accepted:
                let count = state.learned.acceptedSentences
                let asked = max(OwnerVoiceEnrolment.sentencesAsked, state.learned.isComplete ? count : count + 1)
                state.continuation?.yield(.accepted(count, of: asked))
                return state.learned.ownerVoice
            }
        }
    }

    /// Ends it, with `event` last if any. False if it had ended.
    @discardableResult
    func finish(_ event: VoiceEnrolmentEvent?) -> Bool {
        let continuation = state.withLock { state in
            defer { state.continuation = nil }
            return state.continuation
        }
        guard let continuation else { return false }
        if let event { continuation.yield(event) }
        continuation.finish()
        return true
    }
}

extension Session {
    /// Learns the owner's voice from the next sentences; the last event ends the stream (`VoiceEnrolmentEvent`). Dropping the
    /// stream or cancelling its reader is `endVoiceEnrolment()`. Begun again, the one before ends.
    public func beginVoiceEnrolment() -> AsyncStream<VoiceEnrolmentEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: VoiceEnrolmentEvent.self)
        guard let identifier = deps.speakerIdentifier, identifier.isReady || identifier.isModelOnDisk else {
            continuation.yield(.failed(deps.speakerIdentifier == nil ? Messages.speakerUnavailable : Messages.voiceModelFirst))
            continuation.finish()
            return stream
        }
        let (run, previous) = shared.withLock { state -> (VoiceEnrolment, VoiceEnrolment?) in
            let run = VoiceEnrolment(continuation, startedListening: state.enrolment?.startedListening ?? false)
            defer { state.enrolment = run }
            return (run, state.enrolment)
        }
        continuation.onTermination = { [weak self, weak run] reason in
            guard case .cancelled = reason, let self, let run else { return }
            endEnrolment(run, nil)
        }
        previous?.finish(.failed(Messages.enrolmentReplaced))
        Task { [weak self] in await self?.prepareEnrolment(run, identifier) }
        return stream
    }

    /// «Annulla», or the window closed: nothing is learned, the voice before stays, the microphone is as it was when this returns.
    public func endVoiceEnrolment() async {
        guard let run = shared.withLock({ $0.enrolment }) else { return }
        await (endEnrolment(run, nil) ?? listenerCalls.enqueue {}).value
    }

    private func prepareEnrolment(_ run: VoiceEnrolment, _ identifier: any SpeakerIdentifying) async {
        do {
            if !identifier.isReady { try await identifier.prepare() }
            run.markPrepared()
            guard run.isRunning else { return }
            if !shared.withLock({ $0.openMic.isActive }) {
                run.startedListening = true
                try await startContinuousListening()
            }
            let stopped = shared.withLock { state -> Bool in
                if state.enrolment === run, state.openMic.status == .on { run.markListening() }
                return state.stopped || state.openMic.isLost
            }
            if stopped { endEnrolment(run, .failed(Messages.enrolmentMicrophoneOff)) }
        } catch {
            endEnrolment(run, .failed(Messages.enrolmentFailed(error)))
        }
    }

    /// Ends `run`, `event` last, and gives the microphone back (the returned task). Nil when it had ended.
    @discardableResult
    func endEnrolment(_ run: VoiceEnrolment, _ event: VoiceEnrolmentEvent?) -> Task<Void, Never>? {
        guard run.finish(event) else { return nil }
        if run.startedListening, shared.withLock({ $0.enrolment === run }) {
            let off = turnOffContinuousListening(reason: nil)
            shared.withLock { if $0.enrolment === run { $0.enrolment = nil } }
            return off
        }
        guard let listener = deps.continuousListener else { return nil }
        return shared.withLock { state in
            guard state.enrolment === run else { return nil }
            guard state.openMic.status == .on, state.openMic.speaking == 0 else {
                state.enrolment = nil
                return nil
            }
            dropOpenPartial(&state)
            return listenerCalls.enqueue { [weak self] in
                // Muting discards the sentence under way; what was already closed is still this run's.
                await listener.setMuted(true)
                await listener.setMuted(false)
                self?.shared.withLock { if $0.enrolment === run { $0.enrolment = nil } }
            }
        }
    }

    /// The microphone goes off, whoever did it: a run ends with it.
    func takeEnrolment(_ state: inout Shared) -> VoiceEnrolment? {
        defer { state.enrolment = nil }
        return state.enrolment
    }

    /// One sentence said while `run` goes on. `counts`: it was ready when the sentence ended.
    func learn(from item: HeardSegment, for run: VoiceEnrolment, counts: Bool, generation: Int) async {
        let text = await read(item.segment, generation: generation) ?? ""
        let now = timing.now()
        guard isListening(generation), !shared.withLock({ $0.openMic.isOwnVoice(text, now: now) }) else { return }
        if OpenMicFilter().isStopListening(text) {
            run.finish(.failed(Messages.enrolmentStopped))
            turnOffContinuousListening(reason: nil)
            announce(Messages.listeningOffBySpeech)
            return
        }
        let grammar = deps.router.grammar
        if item.partial?.stoppedTurn == true || grammar.isStop(text, whileRunning: true) {
            let (running, background) = shared.withLock { (Self.turnRunning($0), !$0.background.isEmpty) }
            if item.partial?.stoppedTurn != true, running || background, grammar.isStop(text, whileRunning: running) {
                let recorder = TurnRecorder(utterance: text, startedAt: item.heardAt, speechEnd: item.speechEnd)
                dispatch(text, recorder: recorder, ownerActs: nil, startedWhileRunning: running)
            }
            endEnrolment(run, .failed(Messages.enrolmentStopped))
            return
        }
        guard counts, run.isRunning, let identifier = deps.speakerIdentifier else { return }
        if let refusal = OwnerVoiceEnrolment.refusal(of: SpokenAudio(item.segment)) {
            run.send(.refused(Messages.enrolmentRefused(refusal)))
            return
        }
        do {
            let sentence = try await identifier.enrolmentSentence(of: item.segment)
            guard run.isRunning, let voice = run.add(sentence) else { return }
            try identifier.saveVoice(voice)
            // The voices heard before were compared with the one before.
            shared.withLock { $0.openMic.voices.clear() }
            tellVoiceState()
            endEnrolment(run, .learned)
        } catch SpeakerRecognizerError.tooLittleSpeech, SpeakerRecognizerError.noVoiceFound {
            run.send(.refused(Messages.enrolmentUnclear))
        } catch {
            endEnrolment(run, .failed(Messages.enrolmentFailed(error)))
        }
    }
}
