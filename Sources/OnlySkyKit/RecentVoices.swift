// OnlySkyKit — the voices of the last minute: whose voice said one sentence (`SentenceSpeaker`), and what two
// sentences in a row say about it (`RecentVoices`).
//
// In memory only: a voice that is not the owner's is kept as a print for at most a minute, at most eight of them, to compare the
// next ones with; all goes when listening goes off. The owner's sentences are kept as a date. Never the words of any.
import Foundation
import OnlySkyModels
import OnlySkySpeech

/// Whose voice said one finished sentence, worked out beside its transcription. The answer counts for the sentence only when it
/// comes in time (`verdict(timing:)`); a late one is «not sure» for good.
final class SentenceSpeaker: Sendable, Equatable {
    private struct State {
        var verdict: SpeakerVerdict?
        /// What the answer was made of, for the journal; nil when it could not be told.
        var similarity: Float?
        var speechSeconds: Double?
        /// When the sentence's text was there; the wait counts from then.
        var textAt: Date?
        /// The sentence went on without it.
        var isLate = false
        var known: AsyncStream<Void>.Continuation?
    }

    /// Its place among the sentences of this session (`RecentVoices`).
    let id: Int
    let heardAt: Date
    /// The listening session it was heard in (`OpenMicState.generation`).
    let generation: Int
    /// How long after the text the answer still counts, and in any case after the sentence was heard: its text may be there at once.
    let limitMs: Int
    let sinceHeardMs: Int
    private let state = LockedState(State())

    init(id: Int, heardAt: Date, generation: Int, limitMs: Int, sinceHeardMs: Int = 0) {
        self.id = id
        self.heardAt = heardAt
        self.generation = generation
        self.limitMs = limitMs
        self.sinceHeardMs = sinceHeardMs
    }

    static func == (one: SentenceSpeaker, other: SentenceSpeaker) -> Bool { one === other }

    /// The voice was compared at `now`.
    func resolve(_ heard: HeardVoice, at now: Date) {
        resolve(heard.verdict, similarity: heard.similarity, speechSeconds: heard.speechSeconds, at: now)
    }

    /// The same, or that it could not be told: `verdict` alone.
    func resolve(_ verdict: SpeakerVerdict, similarity: Float? = nil, speechSeconds: Double? = nil, at now: Date) {
        let known = state.withLock { state -> AsyncStream<Void>.Continuation? in
            state.verdict = verdict
            (state.similarity, state.speechSeconds) = (similarity, speechSeconds)
            if let textAt = state.textAt, left(textAt: textAt, now: now) < 0 { state.isLate = true }
            defer { state.known = nil }
            return state.known
        }
        known?.finish()
    }

    private func left(textAt: Date, now: Date) -> Int {
        max(limitMs - Self.milliseconds(from: textAt, to: now), sinceHeardMs - Self.milliseconds(from: heardAt, to: now))
    }

    /// The sentence was transcribed at `now`.
    func textRead(at now: Date) {
        state.withLock { $0.textAt = now }
    }

    /// Whose voice it was has been worked out, in time or late.
    var isKnown: Bool { state.withLock { $0.verdict != nil } }

    /// The answer so far, without waiting: «not sure» when there is none, or when it came late.
    var verdict: SpeakerVerdict {
        state.withLock { $0.isLate ? nil : $0.verdict } ?? .unsure(leansToOwner: false)
    }

    /// The answer, waited for at most until `limitMs` after the text; from then on it is «not sure».
    func verdict(timing: SessionTiming) async -> SpeakerVerdict {
        let now = timing.now()
        let (left, known) = state.withLock { state -> (Int, AsyncStream<Void>?) in
            guard state.verdict == nil, !state.isLate else { return (0, nil) }
            let left = left(textAt: state.textAt ?? now, now: now)
            guard left > 0 else {
                state.isLate = true
                return (0, nil)
            }
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
            state.known = continuation
            return (left, stream)
        }
        guard let known else { return verdict }
        let timer = Task { [state] in
            await timing.sleep(left)
            state.withLock { state -> AsyncStream<Void>.Continuation? in
                if state.verdict == nil { state.isLate = true }
                defer { state.known = nil }
                return state.known
            }?.finish()
        }
        for await _ in known {}
        timer.cancel()
        return verdict
    }

    /// For the addressee judge.
    var fact: SpeakerFact {
        switch verdict {
        case .owner: .owner
        case .other: .someoneElse
        case .unsure: .unsure
        }
    }

    /// For the journal: the label.
    var label: String {
        switch verdict {
        case .owner: "owner"
        case .other: "other"
        case .unsure: "unsure"
        }
    }

    /// For the journal, beside the label: the numbers behind it, as far as they are known by now, and whether the answer was not
    /// there in time (still missing when the turn is written down counts too).
    var measure: (score: Double?, seconds: Double?, isLate: Bool) {
        state.withLock { state in
            (
                state.similarity.flatMap { Self.rounded(Double($0), to: 100) }, state.speechSeconds.flatMap { Self.rounded($0, to: 10) },
                state.isLate || state.verdict == nil
            )
        }
    }

    /// Nil when it is no number: JSON has none for it.
    private static func rounded(_ value: Double, to parts: Double) -> Double? {
        value.isFinite ? (value * parts).rounded() / parts : nil
    }

    private static func milliseconds(from start: Date, to end: Date) -> Int {
        Int((end.timeIntervalSince(start) * 1_000).rounded())
    }
}

/// The last minute of the open microphone, by voice (`OpenMicState.voices`).
struct RecentVoices: Sendable {
    enum Voice: Sendable {
        case owner
        case other(Voiceprint, speechSeconds: Double)

        /// Surely not the same: the owner and someone else, or two prints that say so. Never when it cannot be told.
        func isSurelyNot(_ other: Voice) -> Bool {
            switch (self, other) {
            case (.owner, .owner): false
            case (.owner, .other), (.other, .owner): true
            case (.other(let one, let seconds), .other(let another, let otherSeconds)):
                one.isSameVoice(as: another, speechSeconds: min(seconds, otherSeconds)) == false
            }
        }
    }

    struct Sentence: Sendable {
        let id: Int
        let at: Date
        /// Only a voice that is surely the owner's or surely not.
        var voice: Voice?
        /// Whether it was for OnlySky; nil while it is being decided.
        var wasForIt: Bool?
    }

    /// At most this many prints of other voices, for this long.
    static let printsKept = 8
    static let secondsKept: TimeInterval = 60

    private(set) var sentences: [Sentence] = []
    /// When the last sentence surely in the owner's voice was said.
    private(set) var ownerAt: Date?
    private var nextID = 0
    /// Sentences before this one no longer say that people are talking (`forgetConversation`).
    private var firstThatCounts = 0

    var holdsPrints: Bool { sentences.contains { if case .other = $0.voice { true } else { false } } }

    /// The number of a sentence just heard.
    mutating func nextSentence() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    /// Sentence `id` was said by somebody in the room (not by OnlySky itself), and has words.
    mutating func begin(_ id: Int, at: Date) {
        sentences.append(Sentence(id: id, at: at))
        prune(now: at)
    }

    /// Whose voice it was; nothing for a sentence that `begin` did not take, or that is over a minute old at `now`.
    mutating func heard(_ id: Int, _ heard: HeardVoice, now: Date) {
        guard let index = sentences.firstIndex(where: { $0.id == id }) else { return }
        switch heard.verdict {
        case .owner:
            sentences[index].voice = .owner
            ownerAt = max(ownerAt ?? sentences[index].at, sentences[index].at)
        case .other:
            sentences[index].voice = .other(heard.print, speechSeconds: heard.speechSeconds)
        case .unsure:
            break
        }
        prune(now: now)
    }

    /// Listening went off: nothing is kept, and a print still being worked out finds nothing to be kept with.
    mutating func clear() {
        sentences = []
        ownerAt = nil
    }

    /// What became of it.
    mutating func settle(_ id: Int, wasForIt: Bool) {
        guard let index = sentences.firstIndex(where: { $0.id == id }) else { return }
        sentences[index].wasForIt = wasForIt
    }

    /// The owner spoke to OnlySky: what was said before no longer counts as a conversation.
    mutating func forgetConversation() {
        firstThatCounts = sentences.first { $0.wasForIt == nil }?.id ?? nextID
    }

    /// Drops what is over a minute old at `now`, and the oldest prints beyond `printsKept`.
    mutating func prune(now: Date) {
        sentences.removeAll { now.timeIntervalSince($0.at) >= Self.secondsKept }
        let prints = sentences.filter { if case .other = $0.voice { true } else { false } }.map(\.id)
        for id in prints.dropLast(Self.printsKept) { sentences.removeAll { $0.id == id } }
    }

    /// Sentence `id` and another one less than `seconds` away were surely said by two voices, and at least one of them was not for
    /// OnlySky: people are talking to each other. When the later of the two was said; nil otherwise.
    func conversation(with id: Int, within seconds: TimeInterval) -> Date? {
        guard let sentence = sentences.first(where: { $0.id == id }), let voice = sentence.voice, id >= firstThatCounts else { return nil }
        return sentences.filter { other in
            other.id != id && other.id >= firstThatCounts && abs(other.at.timeIntervalSince(sentence.at)) <= seconds
                && (sentence.wasForIt == false || other.wasForIt == false) && other.voice.map(voice.isSurelyNot) == true
        }.map { max($0.at, sentence.at) }.max()
    }

    /// A sentence at `date` came at most `seconds` after one surely in the owner's voice.
    func followsOwner(_ date: Date, within seconds: TimeInterval) -> Bool {
        guard let ownerAt else { return false }
        return (0...seconds).contains(date.timeIntervalSince(ownerAt))
    }
}
