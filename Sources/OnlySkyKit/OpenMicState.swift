// OnlySkyKit — the bookkeeping of continuous listening (`Session+ContinuousListening`): its status, the
// sentences waiting to be transcribed, what OnlySky said lately (so it never takes its own voice for a
// command), the addressee judge's rate guard, and the ordered calls to the listener.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkySpeech

/// A continuous listener that can hand the microphone to push-to-talk and take it back
/// (`VADContinuousListener`). Both features may share one microphone, so only one captures at a time.
protocol MicrophoneSharing: Sendable {
    /// `true` before push-to-talk starts its capture, `false` after it stopped it.
    func setPushToTalkActive(_ active: Bool) async
}

/// A continuous listener that tells a microphone giving nothing at all from a quiet room.
protocol SilenceTelling: Sendable {
    /// `told`: a capture has given only zeros since it started. It goes on.
    func tellSilence(_ told: @escaping @Sendable () -> Void)
}

/// A continuous listener that says when somebody starts speaking, before there is a word of it.
protocol SpeechTelling: Sendable {
    func tellSpeech(_ told: @escaping @Sendable () -> Void)
}

extension VADContinuousListener: MicrophoneSharing, SilenceTelling, SpeechTelling {}

/// The identity of one push-to-talk hold that took the microphone from the continuous listener.
final class PushToTalkHold: Sendable {}

/// Async calls run one at a time, in the order `enqueue` was called (each waits for the previous one).
final class SerialCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Task<Void, Never>?

    @discardableResult
    func enqueue(_ operation: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        lock.lock()
        defer { lock.unlock() }
        let previous = last
        let task = Task {
            await previous?.value
            await operation()
        }
        last = task
        return task
    }
}

/// The microphone is muted for something that OnlySky says or sounds (`Session.muteForOwnSound`).
struct OwnSoundMute: Sendable {
    /// The listening session it was muted in.
    let generation: Int
    /// It hears nothing any more.
    let done: Task<Void, Never>
}

/// The sentence the open microphone is dealing with.
struct CurrentSentence: Sendable {
    let speaker: SentenceSpeaker
    /// It was said to OnlySky, or nothing says that it was not.
    var wasForIt = true
    /// It has words, and they are not OnlySky's own voice: it is one of `OpenMicState.voices`.
    var hasText = false
    /// Its voice, known before that.
    var heard: HeardVoice?
}

struct OpenMicState {
    var status: ContinuousListeningStatus = .off
    /// Bumped by every switch on and off: work started for an older value is dropped.
    var generation = 0
    /// Reads the listener's segments.
    var receiver: Task<Void, Never>?
    /// Segments waiting for the transcriber, oldest first.
    var backlog: [HeardSegment] = []
    /// A segment is being transcribed and judged.
    var processing = false
    /// Utterances heard by the open microphone whose turn has not finished yet (registered or not).
    var dispatched = 0
    /// What OnlySky said, normalized, until when it counts as its own voice.
    var spoken: [(text: String, until: Date)] = []
    /// Speeches in progress while listening: the microphone is muted until the last one ends.
    var speaking = 0
    /// When the addressee judge was asked, within the last minute, and whether for a sentence that counted only for the
    /// conversation window while a task ran.
    var judgeCalls: [(at: Date, isDoubtful: Bool)] = []
    /// Start while speaking (`Session+QuickReaction`): the open sentence as its partials show it, until its final
    /// arrives. Kept in memory only: never journaled, logged or stored.
    var partial: PartialSegment?
    /// Reads the listener's partials (quick reaction on).
    var partialReceiver: Task<Void, Never>?
    /// What the bar shows of a sentence forming (the last `.partial(text)` sent); nil when nothing.
    var barText: String?
    /// When something was last heard that was not for OnlySky (`Session+PeopleTalking`): the date alone, never the words.
    var peopleTalkingAt: Date?
    /// The same for one sentence that may have been the owner thinking aloud; nil again once something was said to OnlySky.
    var remarkAt: Date?
    /// When a sentence was last let go, for any reason, in a voice that is not known to be the owner's: somebody is in the room (`Session.isOverheard`).
    var letGoAt: Date?
    /// How many sentences were let go since the last turn was written down, by reason: numbers alone, for the journal.
    var letGo: [String: Int] = [:]
    /// Sentences dispatched as turns since listening started: tells `process` whether a sentence became one.
    var dispatchCount = 0
    /// When the capture that is on started, and how many times in a row it was taken back since one lasted (`Session.segmentsEnded`).
    var startedAt: Date?
    var retries = 0
    /// The owner was told that the microphone is being taken back (`.starting`).
    var saysItIsComingBack = false
    /// The sentence being processed, when it can be told whose voice it is (`Session+Speaker`).
    var current: CurrentSentence?
    /// The voices of the last minute.
    var voices = RecentVoices()
    /// Drops the prints that are getting a minute old, while there are any.
    var voicePruner: Task<Void, Never>?
    /// Keeps the latest look at the screen while listening is on (`ScreenWatch`).
    var watch: ScreenWatch?
    /// When a planner's first request was sent ahead of its turn, within the last minute (`PreparedScreen`).
    var aheadCalls: [Date] = []

    /// The quick tries were not enough and the owner was told: tried now and then until it is back (`Session.keepListening`).
    var isLost = false
    /// When the latest wait of `listeningSlowRetryMs` began.
    var triesAgainSince: Date?
    /// It was taken back and ended again at once: the next capture has to last a moment before listening is said to be on.
    var isUnsteady = false
    /// Counts the captures of all listening sessions: which one a check is about.
    var captures = 0
    /// Sentences in a row the recogniser gave no answer for, and whether the owner was told since it last worked (`Session+Recogniser`).
    var unreadSentences = 0
    var saidItCannotRead = false
    /// The owner was told that the microphone gives no sound (`Messages.microphoneSilent`).
    var saidItIsSilent = false
    /// The microphone may be open: starting or on.
    var isActive: Bool {
        status == .starting || status == .on
    }

    /// Clears everything of the listening session that just ended.
    /// The partials' reader is cancelled here; the caller clears the bar first (`Session.clearPartialOnBar`).
    mutating func reset(to status: ContinuousListeningStatus) -> Task<Void, Never>? {
        self.status = status
        generation += 1
        backlog = []
        processing = false
        speaking = 0
        partial = nil
        barText = nil
        peopleTalkingAt = nil
        remarkAt = nil
        letGoAt = nil
        letGo = [:]
        startedAt = nil
        retries = 0
        saysItIsComingBack = false
        isLost = false
        triesAgainSince = nil
        isUnsteady = false
        unreadSentences = 0
        saidItCannotRead = false
        saidItIsSilent = false
        current = nil
        voices.clear()
        voicePruner?.cancel()
        voicePruner = nil
        watch?.stop()
        watch = nil
        partialReceiver?.cancel()
        partialReceiver = nil
        defer { receiver = nil }
        return receiver
    }

    /// Queues `segment`; beyond `limit` waiting segments the oldest is dropped. True if a processor must
    /// be started (none is running).
    mutating func enqueue(_ segment: HeardSegment, limit: Int) -> Bool {
        backlog.append(segment)
        if backlog.count > max(1, limit) { backlog.removeFirst(backlog.count - max(1, limit)) }
        guard !processing else { return false }
        processing = true
        return true
    }

    /// The next segment to process; nil (and the processor ends) when none is waiting.
    mutating func next() -> HeardSegment? {
        guard !backlog.isEmpty else {
            processing = false
            return nil
        }
        return backlog.removeFirst()
    }

    // MARK: - Own voice

    /// Remembers `text` as OnlySky's own voice for `window` seconds after `now`.
    mutating func noteSpoken(_ text: String, now: Date, window: TimeInterval) {
        let normalized = TextNormalizer.normalize(text)
        guard !normalized.isEmpty else { return }
        spoken.removeAll { $0.until < now }
        spoken.append((normalized, now.addingTimeInterval(window)))
    }

    /// The speech that just ended keeps counting as OnlySky's voice for `window` seconds from `now`.
    mutating func extendSpoken(_ text: String, now: Date, window: TimeInterval) {
        let normalized = TextNormalizer.normalize(text)
        for index in spoken.indices where spoken[index].text == normalized {
            spoken[index].until = max(spoken[index].until, now.addingTimeInterval(window))
        }
    }

    /// `transcript` is what OnlySky itself said lately: the same words, or a piece of them (two words at
    /// least, so a lone «sì» is not taken for an echo of a longer sentence), or they contain the whole line.
    func isOwnVoice(_ transcript: String, now: Date) -> Bool {
        let heard = TextNormalizer.normalize(transcript)
        guard !heard.isEmpty else { return false }
        let words = heard.split(separator: " ").count
        return spoken.contains { said in
            guard said.until >= now else { return false }
            if heard == said.text || heard.contains(said.text) { return true }
            return words >= 2 && said.text.contains(heard)
        }
    }

    // MARK: - Rate guard

    /// Takes one addressee-judge call if fewer than `limit` were made in the last minute; with `doubtfulLimit` (a
    /// sentence that is no likely order), also only if fewer than that were for such sentences.
    mutating func takeJudgeCall(now: Date, limit: Int, doubtfulLimit: Int? = nil) -> Bool {
        judgeCalls.removeAll { now.timeIntervalSince($0.at) >= 60 }
        guard judgeCalls.count < limit, judgeCalls.count(where: \.isDoubtful) < doubtfulLimit ?? .max else { return false }
        judgeCalls.append((now, doubtfulLimit != nil))
        return true
    }

    /// Takes one planner request ahead of its turn if fewer than `limit` were sent in the last minute.
    mutating func takeAheadCall(now: Date, limit: Int) -> Bool {
        aheadCalls.removeAll { now.timeIntervalSince($0) >= 60 }
        guard aheadCalls.count < limit else { return false }
        aheadCalls.append(now)
        return true
    }
}

extension TurnMemory {
    /// The latest turn (talk aside) ended with a question for the owner at most `seconds` ago.
    func askedWithin(_ seconds: TimeInterval, now: Date) -> Bool {
        guard let last = latestTask(now: now), case .asked = last.ending else { return false }
        return now.timeIntervalSince(last.endedAt) <= seconds
    }
}
