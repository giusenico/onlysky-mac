import Foundation
import OnlySkyContract

/// One spoken sentence cut out of the continuous microphone stream.
///
/// `samples` are mono Float32 at `sampleRate`. `VADContinuousListener` always delivers 16 kHz, which is
/// exactly what `SpeechTranscribing.transcribe(samples:)` takes, so a segment goes to the transcriber as is.
public struct SpeechSegment: Sendable, Equatable {
    public let samples: [Float]
    public let sampleRate: Double
    /// The words of this segment, when they were already read: the text of its last partial, decoded after its
    /// last speech frame, exactly as the final transcription would give it. Use it instead of transcribing
    /// `samples` again. `nil` whenever that is not certain: no partials, a last partial that failed, came too
    /// late or missed some speech, a segment cut at the maximum length or continuing one. Never log it.
    public let transcript: String?
    /// Seconds from the end of the last frame with speech to when the segment was closed: its words ended this long before it was
    /// delivered. 0 for a segment cut at the maximum length while speech went on.
    public let closingSilence: TimeInterval

    public init(samples: [Float], sampleRate: Double = 16_000, transcript: String? = nil, closingSilence: TimeInterval = 0) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.transcript = transcript
        self.closingSilence = closingSilence
    }

    /// Length in seconds: `samples.count / sampleRate`.
    public var duration: TimeInterval {
        sampleRate > 0 ? Double(samples.count) / sampleRate : 0
    }
}

/// Always-on listening without a wake word: while started, every sentence the owner speaks arrives on
/// `segments`, and each one is meant to become a command.
public protocol ContinuousListening: Sendable {
    /// Segments of the current listening session; finished by `stop()`. Each session (one `start()` to its
    /// `stop()`) has its own stream with a single consumer: read this property again after `stop()`.
    var segments: AsyncStream<SpeechSegment> { get }
    /// Takes the microphone and starts listening. Does nothing if already started.
    func start() async throws
    /// Releases the microphone completely and finishes `segments`. Speech in progress is discarded.
    func stop() async
    /// `true` discards all audio and any segment in progress (use while OnlySky itself is speaking, so it
    /// never hears its own voice); `false` resumes with a clean state. The microphone stays open.
    func setMuted(_ muted: Bool) async

    // Start while speaking. Additive: these have defaults below, so existing conformers keep compiling.

    /// What is being said in the open segment, while it is still open (opt-in, see
    /// `VADContinuousListener.setPartialTranscriber(_:)`). Like `segments`: one stream per session,
    /// finished by `stop()`. Partials are a preview only: the `SpeechSegment` on `segments` stays the single
    /// source of truth, and a partial never arrives for a segment that has already been delivered there. A
    /// segment that showed partials ends in exactly one of two ways: its `SpeechSegment` on `segments`, or
    /// one `discarded` notice here (it ended without a final).
    var partials: AsyncStream<SpeechPartial> { get }
    /// The id of the segment being heard right now (`nil` between sentences, while muted, during
    /// push-to-talk). A partial whose `segmentID` is no longer this one is stale: its segment has ended.
    var openSegmentID: Int? { get }
    /// "What I have is already a complete command": the open segment `segmentID` ends after a short
    /// confirmation silence instead of the full pause. If speech continues within that silence the segment
    /// stays open (nothing is lost) and the request lapses. Ignored if `segmentID` is not the open segment.
    func closeSegmentEarly(_ segmentID: Int) async
    /// The same with a degree: `.certain` is `closeSegmentEarly(_:)`, `.likely` waits for a longer silence that
    /// is still shorter than the full pause. Asking for both leaves the shorter wait in force, in any order.
    func closeSegmentEarly(_ segmentID: Int, confidence: EarlyCloseConfidence) async
    /// "What I have cannot be the end of a sentence": the silence going on ends the open segment `segmentID` only once it is longer than
    /// the full pause. Any speech after it makes the pause the usual one again. An early close asked for still closes when it would have.
    func expectMore(in segmentID: Int) async

    /// Listens for `sounds` too, on the same audio and for as long as this listener is started: never while it is muted, so what OnlySky
    /// says is none of them. `heard` gets a sound's name. Replaces what was asked before; none at all ends it. False when this listener
    /// cannot.
    func listen(for sounds: [SoundTarget], heard: @escaping @Sendable (String) -> Void) async -> Bool
}

/// How sure the app is that the open segment is already complete.
public enum EarlyCloseConfidence: Sendable {
    /// Nothing more is expected: the shortest confirmation silence.
    case certain
    /// It looks complete, but more words would not be a surprise: a longer one.
    case likely
}

extension ContinuousListening {
    /// Default for conformers without partials: a stream that is already finished.
    public var partials: AsyncStream<SpeechPartial> { AsyncStream { $0.finish() } }
    /// Default for conformers without segment ids.
    public var openSegmentID: Int? { nil }
    /// Default for conformers without early close: does nothing (the segment ends after the full pause).
    public func closeSegmentEarly(_ segmentID: Int) async {}
    /// Default for conformers with one length of pause: does nothing.
    public func expectMore(in segmentID: Int) async {}
    /// Default for conformers that hear only words.
    public func listen(for sounds: [SoundTarget], heard: @escaping @Sendable (String) -> Void) async -> Bool { false }
    /// Default for conformers with one degree of early close: whatever the confidence, theirs.
    public func closeSegmentEarly(_ segmentID: Int, confidence: EarlyCloseConfidence) async {
        await closeSegmentEarly(segmentID)
    }
}

/// A preview of the segment that is still open: the transcript of the audio heard so far.
public struct SpeechPartial: Sendable, Equatable {
    /// The open segment this text belongs to (see `ContinuousListening.openSegmentID`). Ids grow for the
    /// whole life of the listener and are never reused.
    public let segmentID: Int
    /// The transcript so far; never in a script the owner does not speak. Empty only on the `discarded`
    /// notice.
    public let text: String
    /// Audio decoded for this partial, in milliseconds (the segment's pre-roll included).
    public let audioMs: Int
    /// `true` when `text` is the same as the previous partial of the same segment: the words have stopped
    /// changing.
    public let isStable: Bool
    /// `true` on the one closing notice for a segment that showed partials but ended without a final on
    /// `segments`: discarded by muting, push-to-talk, `stop()` or the loss of the microphone. (Partials
    /// start only once a segment is long enough to be kept, so a segment that showed them is never dropped
    /// as too short.) That notice has `text` "", `isStable` true and `audioMs` = the last partial's; nothing
    /// more ever arrives for that `segmentID`. Clear whatever was shown for it. Never sent for a segment that
    /// showed no partial, nor for one that is delivered on `segments`.
    public let discarded: Bool
    /// `true` when all the speech heard so far is in this text: it was decoded after the last speech frame, and
    /// none has come since. One partial per silence at most, the last one until speech resumes.
    public let coversSpeech: Bool

    public init(
        segmentID: Int, text: String, audioMs: Int, isStable: Bool, discarded: Bool = false, coversSpeech: Bool = false
    ) {
        self.segmentID = segmentID
        self.text = text
        self.audioMs = audioMs
        self.isStable = isStable
        self.discarded = discarded
        self.coversSpeech = coversSpeech
    }
}

/// Why `VADContinuousListener.start()` refused to start.
public enum ContinuousListeningError: Error, Equatable, LocalizedError {
    /// The Silero VAD model is not on disk. `start()` never downloads it: only the explicit
    /// `VADContinuousListener.prepare()` does.
    case modelNotDownloaded
    /// The model is on disk but not loaded yet: the voice preparation has not finished (or call
    /// `VADContinuousListener.prepare()`, which then loads it from disk without downloading).
    case modelNotReady

    /// Short reasons, in the style of the other speech and platform errors (the app adds context).
    public var errorDescription: String? {
        switch self {
        case .modelNotDownloaded: tr("modello per l'ascolto continuo non scaricato", "model for continuous listening not downloaded")
        case .modelNotReady: tr("modello per l'ascolto continuo non ancora pronto", "model for continuous listening not ready yet")
        }
    }
}
