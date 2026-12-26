// OnlySkyKit — who is speaking, for the open microphone only: typed words and the talk key are the owner's.
//
// With no `SessionDependencies.speakerIdentifier`, no voice learned or its model not loaded, nobody's voice is looked at and
// everything is as it was. Otherwise whose voice said a finished sentence is worked out beside its transcription, and counts for
// that sentence only if it is there `speakerWaitMs` after the text, or `speakerSinceHeardMs` after its end (`SentenceSpeaker`).
//
// While everybody may command (the default) it refuses nobody and delays no command: it tells a conversation between people
// (`RecentVoices`) and the addressee judge who spoke, and in a conversation with OnlySky a clear order surely in the owner's voice
// needs no judge (`OpenMicContext.ownerSpeaking`).
//
// Only the owner (`setOnlyOwner`): checked right after the stop words, which anybody may say, and before everything else. Someone
// else is refused; so is a doubtful voice, unless it leans to the owner and comes within `ownerHeardMs` of a sentence surely
// theirs. A refused sentence is not sent, journaled, logged, remembered nor repeated on the bar; it counts as people talking.
// It never goes off by itself: with the voice or its model gone, or failing, nobody can be told from anybody else and no sentence is
// taken, which the bar says. The owner is not locked out: the talk key, typed words, the stop words and the switch by hand always work.
// An approval panel is no part of this: no voice answers it.
//
// The switch by voice (`InstantGrammar.speakerMode`) takes the voice surely the owner's, and words that are for OnlySky.
//
// Privacy: no print, audio or word of a refused sentence reaches an event, the journal or a log. The journal has the label and the
// numbers behind it (how like the learned voice, how much speech, late or not), of the sentences that are journaled anyway.
import Foundation
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

/// This session cannot tell voices apart. `message` is readable.
public struct VoiceRecognitionUnavailable: Error, Equatable, LocalizedError {
    public let message: String

    public var errorDescription: String? { message }
}

extension Session {
    /// What there is to recognise the owner's voice with, and whether only that voice may command.
    public var voiceState: OwnerVoiceState { shared.withLock { voiceState($0) } }

    /// By hand (menu, Settings). Off always works. On needs a voice learned and its model on disk: false, and the bar says what
    /// is missing. `restoring`: put back as it was before a launch or a settings change, whatever is missing: the bar says so.
    @discardableResult
    public func setOnlyOwner(_ on: Bool, restoring: Bool = false) -> Bool {
        changeOnlyOwner(to: on, restoring: restoring)
    }

    /// Downloads the model that tells voices apart. Only on the owner's explicit click.
    public func downloadVoiceModel(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard let identifier = deps.speakerIdentifier else { throw VoiceRecognitionUnavailable(message: Messages.speakerUnavailable) }
        try await identifier.downloadModel(progress: progress)
        tellVoiceState()
    }

    /// Deletes the owner's voice; everybody may command from here on.
    public func forgetVoice() throws {
        guard let identifier = deps.speakerIdentifier else { return }
        try identifier.forgetVoice()
        shared.withLock { state in
            if state.onlyOwner {
                state.onlyOwner = false
                state.onlyOwnerChanges += 1
                emit(.voiceNotice(Messages.onlyOwnerForgotten))
            }
            state.openMic.voices.clear()
            state.openMic.current?.heard = nil
        }
        tellVoiceState()
    }

    // MARK: - State

    private func voiceState(_ state: Shared) -> OwnerVoiceState {
        OwnerVoiceState(
            isModelOnDisk: deps.speakerIdentifier?.isModelOnDisk ?? false, isVoiceLearned: deps.speakerIdentifier?.isVoiceLearned ?? false,
            onlyOwner: state.onlyOwner
        )
    }

    /// `.voiceState` when it is not what the app was last told (`always`: even so).
    func tellVoiceState(always: Bool = false) {
        shared.withLock { state in
            let now = voiceState(state)
            guard always || state.toldVoiceState != now else { return }
            state.toldVoiceState = now
            emit(.voiceState(now))
        }
    }

    /// Why only the owner cannot be listened to; nil when it can.
    private var missingForOnlyOwner: String? {
        guard let identifier = deps.speakerIdentifier else { return Messages.speakerUnavailable }
        guard identifier.isVoiceLearned else { return Messages.learnVoiceFirst }
        return identifier.isReady || identifier.isModelOnDisk ? nil : Messages.voiceModelFirst
    }

    /// `since`: `onlyOwnerChanges` when a switch said by voice began to be judged; if it was changed meanwhile, that stays.
    private func changeOnlyOwner(to on: Bool, restoring: Bool = false, since: Int? = nil) -> Bool {
        if on, let missing = missingForOnlyOwner {
            emit(.voiceNotice(restoring ? Messages.onlyOwnerGone : missing))
            guard restoring else { return false }
        }
        let changed = shared.withLock { state -> Bool? in
            guard since == nil || since == state.onlyOwnerChanges else { return nil }
            defer { state.onlyOwner = on }
            state.onlyOwnerChanges += 1
            state.speakerFailures = 0
            return state.onlyOwner != on
        }
        guard let changed else { return false }
        if changed { tellVoiceState() }
        if on { prepareSpeaker() }
        return true
    }

    /// «Solo io» with nothing to recognise the owner by.
    private func tellNobodyIsHeard() {
        guard shared.withLock({ $0.onlyOwner }) else { return }
        emit(.voiceNotice(Messages.onlyOwnerGone))
        tellVoiceState()
    }

    /// Loads the model in the background, when there is a voice to recognise. One that does not load is tried again at the next sentence.
    func prepareSpeaker() {
        guard let identifier = deps.speakerIdentifier, identifier.isVoiceLearned, identifier.isModelOnDisk, !identifier.isReady,
              shared.withLock({ state -> Bool in
                  defer { state.preparingSpeaker = true }
                  return !state.preparingSpeaker && !state.stopped
              }) else { return }
        Task { [weak self] in
            let loaded = (try? await identifier.prepare()) != nil
            self?.shared.withLock { $0.preparingSpeaker = false }
            if !loaded { self?.tellNobodyIsHeard() }
        }
    }

    // MARK: - Whose voice a sentence is

    /// Starts working out whose voice said `item`, beside its transcription. Nil when it cannot be told: everything goes as it did
    /// before voices were recognised.
    func identifySpeaker(of item: HeardSegment, generation: Int) -> SentenceSpeaker? {
        guard let identifier = deps.speakerIdentifier, identifier.isVoiceLearned, identifier.isReady else { return nil }
        let speaker = shared.withLock { state -> SentenceSpeaker? in
            guard state.openMic.generation == generation, state.openMic.status == .on else { return nil }
            let speaker = SentenceSpeaker(
                id: state.openMic.voices.nextSentence(), heardAt: item.heardAt, generation: generation, limitMs: timing.speakerWaitMs,
                sinceHeardMs: timing.speakerSinceHeardMs
            )
            state.openMic.current = CurrentSentence(speaker: speaker)
            return speaker
        }
        guard let speaker else { return nil }
        let (segment, timing) = (item.segment, timing)
        Task { [weak self] in
            do {
                let heard = try await identifier.identify(segment)
                self?.takeVoice(heard, of: speaker)
                speaker.resolve(heard, at: timing.now())
            } catch {
                self?.noteFailure(error, of: speaker)
                speaker.resolve(.unsure(leansToOwner: false), at: timing.now())
            }
        }
        return speaker
    }

    /// The voice of `speaker`'s sentence, also when it comes too late for the sentence itself: it counts for the ones around it.
    private func takeVoice(_ heard: HeardVoice, of speaker: SentenceSpeaker) {
        let now = timing.now()
        shared.withLock { state in
            guard state.openMic.generation == speaker.generation, state.openMic.status == .on else { return }
            state.speakerFailures = 0
            if state.openMic.current?.speaker == speaker, state.openMic.current?.hasText == false {
                state.openMic.current?.heard = heard
            } else {
                keep(heard, of: speaker.id, now: now, in: &state)
            }
        }
    }

    private func noteFailure(_ error: any Error, of speaker: SentenceSpeaker) {
        let cannotTell = switch error as? SpeakerRecognizerError {
        case .tooLittleSpeech, .noVoiceFound: true
        default: false
        }
        let failures = shared.withLock { state -> Int in
            guard state.openMic.generation == speaker.generation else { return 0 }
            state.speakerFailures = cannotTell ? 0 : state.speakerFailures + 1
            return state.speakerFailures
        }
        if failures == 3 { tellNobodyIsHeard() }
    }

    /// The sentence was somebody's in the room, and has words.
    func noteWords(of speaker: SentenceSpeaker) {
        let now = timing.now()
        shared.withLock { state in
            guard state.openMic.current?.speaker == speaker else { return }
            state.openMic.current?.hasText = true
            state.openMic.voices.begin(speaker.id, at: speaker.heardAt)
            guard let heard = state.openMic.current?.heard else { return }
            state.openMic.current?.heard = nil
            keep(heard, of: speaker.id, now: now, in: &state)
        }
    }

    /// `speaker`'s sentence is done with: what became of it says whether people are talking.
    func settle(_ speaker: SentenceSpeaker) {
        shared.withLock { state in
            guard let current = state.openMic.current, current.speaker == speaker else { return }
            state.openMic.current = nil
            state.openMic.voices.settle(speaker.id, wasForIt: current.wasForIt)
            noteConversation(with: speaker.id, in: &state)
        }
    }

    private func keep(_ heard: HeardVoice, of id: Int, now: Date, in state: inout Shared) {
        state.openMic.voices.heard(id, heard, now: now)
        noteConversation(with: id, in: &state)
        guard state.openMic.voicePruner == nil, state.openMic.voices.holdsPrints else { return }
        let (poll, generation) = (timing.voicePrunePollMs, state.openMic.generation)
        state.openMic.voicePruner = Task { [weak self] in
            repeat { try? await Task.sleep(for: .milliseconds(poll)) } while self?.pruneVoices(generation: generation) == true
        }
    }

    /// Two voices, and not both of them spoke to OnlySky: people are talking (`Session+PeopleTalking`).
    private func noteConversation(with id: Int, in state: inout Shared) {
        guard let at = state.openMic.voices.conversation(with: id, within: Double(timing.peopleTalkingMs) / 1_000) else { return }
        state.openMic.peopleTalkingAt = max(state.openMic.peopleTalkingAt ?? at, at)
    }

    /// Drops the prints that would be a minute old at the next look. False when none is left.
    private func pruneVoices(generation: Int) -> Bool {
        let next = timing.now().addingTimeInterval(Double(timing.voicePrunePollMs) / 1_000)
        return shared.withLock { state in
            guard state.openMic.generation == generation else { return false }
            state.openMic.voices.prune(now: next)
            if state.openMic.voices.holdsPrints { return true }
            state.openMic.voicePruner = nil
            return false
        }
    }

    // MARK: - Only the owner

    /// Whether the sentence of `speaker` may start anything. False: refused, and said on the bar without its words.
    func mayCommand(_ speaker: SentenceSpeaker?, generation: Int) async -> Bool {
        guard shared.withLock({ $0.onlyOwner }) else { return true }
        guard missingForOnlyOwner == nil else {
            tellNobodyIsHeard()
            return false
        }
        guard let speaker else {
            // Heard before the model was loaded: nobody can be told yet.
            prepareSpeaker()
            emit(.voiceNotice(Messages.refusedVoiceLoading))
            return false
        }
        let verdict = await speaker.verdict(timing: timing)
        guard isListening(generation) else { return false }
        let refusal = shared.withLock { state -> String? in
            // Switched off meanwhile, by hand or by itself.
            guard state.onlyOwner else { return nil }
            switch verdict {
            case .owner: return nil
            case .other: return Messages.refusedOtherVoice
            case .unsure(let leansToOwner): return leansToOwner && followsOwner(speaker, state) ? nil : Messages.refusedUnsureVoice
            }
        }
        guard let refusal else { return true }
        noteNotForIt()
        notePeopleTalking()
        emit(.voiceNotice(refusal))
        return false
    }

    /// It comes shortly after a sentence surely the owner's.
    func followsOwner(_ speaker: SentenceSpeaker) -> Bool { shared.withLock { followsOwner(speaker, $0) } }

    private func followsOwner(_ speaker: SentenceSpeaker, _ state: Shared) -> Bool {
        state.openMic.voices.followsOwner(speaker.heardAt, within: Double(timing.ownerHeardMs) / 1_000)
    }

    /// The sentence being processed was not for OnlySky.
    func noteNotForIt() {
        shared.withLock { $0.openMic.current?.wasForIt = false }
    }

    // MARK: - The switch in words

    /// What `text` asks about who may command; nil without a recogniser, for then the words are like any others.
    func speakerMode(_ text: String) -> SpeakerMode? {
        deps.speakerIdentifier == nil ? nil : deps.router.grammar.speakerMode(text)
    }

    /// The stop word in front of the switch («basta, ascolta solo me») or of a new request («lascia stare, apri Spotify»). Nil
    /// when it is a part of what is asked («smettila di ascoltare gli altri»).
    func stopWord(inFrontOf text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1 else { return nil }
        let mode = speakerMode(text)
        guard mode != nil || OpenMicFilter().replacement(in: text) != nil else { return nil }
        for count in stride(from: words.count - 1, to: 0, by: -1) {
            let front = Self.bareWords(words.prefix(count).joined(separator: " "))
            guard deps.router.grammar.isStop(front, whileRunning: true) else { continue }
            if let mode {
                var rest = words.dropFirst(count)
                if let first = rest.first, ["e", "ed", "and"].contains(first.lowercased()) { rest = rest.dropFirst() }
                guard speakerMode(rest.joined(separator: " ")) == mode else { continue }
            }
            return front
        }
        return nil
    }

    /// «Si ottiene così. Fermati!»: the stop said to a running task while somebody else, or a video, is talking, so that both are one sentence of
    /// the microphone. Only as a sentence of its own at either end; not where it opens a new request, which has its own way.
    func stopAmongWords(_ text: String) -> String? {
        let sentences = text.split(whereSeparator: { ".!?…".contains($0) }).map { Self.bareWords(String($0)) }.filter { !$0.isEmpty }
        guard sentences.count > 1, speakerMode(text) == nil, OpenMicFilter().replacement(in: text) == nil else { return nil }
        return [sentences[sentences.count - 1], sentences[0]].first { deps.router.grammar.isStop($0, whileRunning: true) }
    }

    /// `text` without OnlySky's name in front and the punctuation around it.
    static func bareWords(_ text: String) -> String {
        Conversation.withoutName(text).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// Typed, or said with the talk key: the owner's, at once.
    func switchByOwner(to mode: SpeakerMode) {
        let on = mode == .onlyOwner
        closeHelp()
        if changeOnlyOwner(to: on) { emit(.voiceNotice(on ? Messages.onlyOwnerOn : Messages.onlyOwnerOff)) }
    }

    /// Said to the open microphone. Only the voice that is surely the owner's switches it, and only with words that are for
    /// OnlySky: its name, a conversation with it while people are not talking, or the addressee judge. With no answer from the
    /// judge only the stricter way is taken. Another voice is told how to do it by hand, but only where the owner's would have
    /// switched: people talking to each other hear nothing about it.
    func switchBySpeech(to mode: SpeakerMode, _ text: String, speaker: SentenceSpeaker?, generation: Int) async {
        let changes = shared.withLock { $0.onlyOwnerChanges }
        let voice = await speaker?.verdict(timing: timing)
        let now = timing.now()
        var answer = AddresseeVerdict.forAssistant
        if !Conversation.saysName(text), !openMicContext(now: now).inConversation || peopleTalking(now: now) {
            answer = await verdictWhileRunning(text, speaker: speaker).verdict
        }
        guard isListening(generation), shared.withLock({ $0.onlyOwnerChanges == changes }) else { return }
        let on = mode == .onlyOwner
        let switches = switch answer {
        case .forAssistant, .conversation: true
        case .unknown: on
        case .notForAssistant: false
        }
        guard switches else {
            if answer == .unknown, voice == .owner {
                emit(.voiceNotice(Messages.speakerModeByHand))
            } else {
                ignore(text, Messages.ignoredNotSure, wasForIt: false)
            }
            return
        }
        closeHelp()
        if voice == .owner {
            if changeOnlyOwner(to: on, since: changes) { emit(.voiceNotice(on ? Messages.onlyOwnerOn : Messages.onlyOwnerOff)) }
        } else if voice != nil {
            emit(.voiceNotice(Messages.speakerModeNotSure))
        } else if on {
            // No voice to compare with, or its model is not loaded yet.
            prepareSpeaker()
            emit(.voiceNotice(missingForOnlyOwner ?? Messages.refusedVoiceLoading))
        } else {
            // Everybody is listened to already: only the owner can be on only with a voice to compare with.
            emit(.voiceNotice(Messages.onlyOwnerOff))
        }
    }
}
