import Foundation
import OnlySkyContract
import Synchronization

/// Always-on listening: microphone → Silero VAD (256 ms frames) → `SpeechSegmenter` → one `SpeechSegment` per
/// sentence on `segments`. No wake word: while started, every sentence is delivered.
///
/// **Audio format.** It reads the `AudioCapturing` it is given (the app's `MicrophoneCapture`: 16 kHz mono
/// Float32, 40 ms chunks) and delivers segments in that same format, which is what
/// `SpeechTranscribing.transcribe(samples:)` takes.
///
/// **Segments.** With the default `Configuration`, a segment starts 200 ms before the first speech frame
/// and ends 300 ms after the last one. It is emitted once the speaker has paused for 750 ms; because frames
/// are 256 ms, that pause is counted in whole frames (3 frames = 768 ms). Speech shorter than 300 ms is
/// dropped (in practice a single 256 ms frame). Segments are cut at 20 s.
///
/// **Two rows of frames.** A silence can be seen only from the first frame that is all silent, up to half a second after the last
/// word. A second row of frames, half a frame after the first and with its own state of the model, sees it 64 ms sooner on average:
/// silences are counted from whichever row sees them first (`SpeechSegmenter.feedBetween`).
///
/// **Model.** Uses the Silero model shared with `SileroVAD`. `start()` never downloads or loads it: it
/// throws `ContinuousListeningError` until the model is loaded. `ParakeetTranscriber.prepare()` (the app's
/// voice preparation) loads it only if it is already on disk. The first download happens only through
/// `prepare()` here, on the owner's explicit request (`modelDownloadDescription` is the text for that
/// prompt).
///
/// **Microphone ownership (push-to-talk).** Only one feature captures at a time. While a push-to-talk hold
/// is active (`setPushToTalkActive(true)`, awaited *before* push-to-talk starts its capture), the listener
/// releases the microphone and discards any sentence in progress. After the hold ends
/// (`setPushToTalkActive(false)`, *after* push-to-talk has stopped its capture), it takes the microphone
/// back with a clean state. This works whether both features share one `MicrophoneCapture` or use two. If
/// the capture stream ends on its own (input device changed, or another owner started a shared capture),
/// the listener stops and finishes `segments` rather than restarting, which could steal the microphone.
///
/// **Never deaf in silence.** It ends in the same way, releasing the microphone, when its own capture is alive but delivers no audio for
/// `quietLooks` looks (about 2.5 s; `quietLooksAtFirst`, about 5 s, before the first sound: Bluetooth starts slowly), and when the VAD
/// fails for `failedFramesLimit` frames in a row (about 2 s; its model is then loaded again from disk). The app decides whether to start
/// again. While muted audio still comes; during a push-to-talk hold there is no capture to watch.
///
/// **Start while speaking.** Opt-in partial transcripts (`setPartialTranscriber(_:)`, off by default):
/// while a segment is open, its audio so far is decoded and the text arrives on `partials`. The first
/// partial comes once the segment is long enough to be kept (`Configuration.minimumSpeech`) and after
/// `Configuration.firstPartialAfter` of speech (with the defaults: two speech frames, 512–551 ms), then at
/// most one per
/// `Configuration.partialInterval` of audio, with never two decodes at once. A decode still running when its
/// segment ends is cancelled and its result dropped; it never holds back or alters the segment. With
/// `closeSegmentEarly(_:confidence:)` the app can end a segment it already understands after
/// `Configuration.earlyCloseSilence` or `likelyCloseSilence` instead of the full pause.
///
/// **The first silence.** The first silent frame after speech is read at once, whatever the interval (right
/// after the decode running, if there is one): that partial has all the words (`SpeechPartial.coversSpeech`),
/// and nothing more is decoded until speech resumes. If none does, its text goes out with the segment
/// (`SpeechSegment.transcript`), which then needs no transcription of its own.
///
/// Privacy: audio stays in memory. It is never logged, written to disk or sent anywhere by this type. The
/// log records only events and durations. Partial text exists only in the values emitted;
/// it is never logged or kept beyond the last one (compared for `isStable`, and handed to its segment).
public final class VADContinuousListener: ContinuousListening, SpeechPreparing {
    public struct Configuration: Sendable, Equatable {
        /// Silence that ends a sentence. Counted in 256 ms frames, rounded up.
        public var pauseDuration: TimeInterval
        /// The same after `expectMore(in:)`: a sentence that is plainly not over («apri la…») is waited for this long.
        public var unfinishedPause: TimeInterval
        /// Audio kept from before the first speech frame, so the first syllable is not clipped.
        public var preRoll: TimeInterval
        /// Sentences whose voiced span is shorter than this are dropped (coughs, clicks).
        public var minimumSpeech: TimeInterval
        /// A sentence is cut and emitted at this length; the rest follows as its own segment.
        public var maximumSegment: TimeInterval
        /// Audio kept after the last speech frame; the rest of the pause is not sent.
        public var trailingPadding: TimeInterval
        /// Probability at which a frame starts counting as speech (FluidAudio's Silero default: 0.85).
        public var speechThreshold: Float
        /// Once speaking, frames stay speech down to this probability (Silero-style hysteresis).
        public var silenceThreshold: Float
        /// Speech heard before the first partial transcript of a segment (only with partials on). The segment
        /// must also be long enough to be kept (`minimumSpeech`, counted in 256 ms frames): with the defaults
        /// that comes later, so the first partial arrives after two speech frames, 512–551 ms of speech. The
        /// first silence of a segment long enough does not wait for this.
        public var firstPartialAfter: TimeInterval
        /// Least audio between two partial decodes of a segment; checked on every 40 ms chunk, so in
        /// practice 360 ms. Not between the last one and the look at a silence, which comes at once.
        public var partialInterval: TimeInterval
        /// Silence that confirms `closeSegmentEarly(_:)`, a `.certain` one. Counted in 256 ms frames, rounded up: the
        /// default is one frame. With two rows of frames half a frame more is asked, 384 ms: one silent frame of either would come
        /// twice as often in a short pause in the middle of a sentence. A sentence whose words were all read before its silence
        /// closes some 60 ms later for it; one read at its first silence does not.
        public var earlyCloseSilence: TimeInterval
        /// Silence that confirms `closeSegmentEarly(_:confidence:)` with `.likely`. Counted in 256 ms frames,
        /// rounded up: the default is two frames (512 ms), one less than the full pause.
        public var likelyCloseSilence: TimeInterval

        public init(
            pauseDuration: TimeInterval = 0.75,
            unfinishedPause: TimeInterval = 1.6,
            preRoll: TimeInterval = 0.4,
            minimumSpeech: TimeInterval = 0.3,
            maximumSegment: TimeInterval = 20,
            trailingPadding: TimeInterval = 0.3,
            speechThreshold: Float = 0.85,
            silenceThreshold: Float = 0.70,
            firstPartialAfter: TimeInterval = 0.4,
            partialInterval: TimeInterval = 0.35,
            earlyCloseSilence: TimeInterval = 0.25,
            likelyCloseSilence: TimeInterval = 0.5
        ) {
            self.pauseDuration = pauseDuration
            self.unfinishedPause = unfinishedPause
            self.preRoll = preRoll
            self.minimumSpeech = minimumSpeech
            self.maximumSegment = maximumSegment
            self.trailingPadding = trailingPadding
            self.speechThreshold = speechThreshold
            self.silenceThreshold = silenceThreshold
            self.firstPartialAfter = firstPartialAfter
            self.partialInterval = partialInterval
            self.earlyCloseSilence = earlyCloseSilence
            self.likelyCloseSilence = likelyCloseSilence
        }

        public static let `default` = Configuration()
    }

    /// Sample rate of the input and of every segment.
    public static let sampleRate: Double = 16_000
    /// VAD frame (and hop): 4096 samples = 256 ms, fixed by FluidAudio's Silero model.
    public static let frameSamples = SileroVAD.frameSamples

    private struct Control {
        var started = false
        var muted = false
        var pushToTalkActive = false
        /// The listener currently owns a running capture.
        var captureActive = false
        /// Bumped whenever the listener starts or releases a capture: a pump whose stream ends with an
        /// older generation was released on purpose.
        var captureGeneration = 0
        /// Bumped by start, mute, unmute, push-to-talk and stop. The pump starts clean when it sees a new
        /// value, and a segment is delivered only if the epoch it was built in is still current.
        var epoch = 0
        var pump: Task<Void, Never>?
        var outputs: Outputs
        var consumedSamples = 0
        /// Chunks this capture delivered, counted as the pump takes them, and whether it is at work on one.
        var chunksTaken = 0
        var isProcessing = false
        /// This capture has given something other than zeros.
        var hasSound = false
        var tellSilence: (@Sendable () -> Void)?
        var tellSpeech: (@Sendable () -> Void)?
        /// Published by the pump after every chunk, cleared at once by every epoch change.
        var openSegmentID: Int?
        /// Speech frames of this epoch, published with `openSegmentID`: a text read when they were as many
        /// misses no speech.
        var speechFrames = 0
        /// Ids are never reused, across epochs and captures.
        var nextSegmentID = 1
        /// The app's latest `closeSegmentEarly` of each confidence, at the stream position where it was made;
        /// taken by the pump at its next chunk.
        var earlyClose: (segmentID: Int, positions: [EarlyCloseConfidence: Int])?
        /// The segment `expectMore(in:)` was last called for; taken by the pump at its next chunk.
        var expectsMore: Int?
        var partialTranscriber: (any SpeechTranscribing)?
        /// The one partial decode allowed at a time. It stays here until its task ends, even when cancelled.
        var partialDecode: PartialDecode?
        /// The segment last decoded and the length (samples, from its first speech frame) at which its next
        /// partial is due.
        var nextPartial: (segmentID: Int, atSpeechSamples: Int)?
        /// The look at the current silence, until the decode running gives it the slot.
        var waitingLook: PartialAudio?
        /// `speechFrames` before the last silence looked at: each one is looked at once.
        var lookedAfter: Int?
        /// The last partial emitted, for `isStable` and the segment's transcript, until its segment ends: with a
        /// final, or without one (then a discarded notice goes out, see `noticeDiscarded`).
        var lastPartial: LastPartial?
        var sounds: SoundSpotter?
    }

    /// What a partial is decoded from.
    private struct PartialAudio {
        let segmentID: Int
        let samples: [Float]
        /// Length of `samples` from the first speech frame on.
        let speechSamples: Int
        /// Speech frames heard so far; all of them are in `samples`.
        let speechFrames: Int
        /// The look at a silence: `samples` ends in at least one whole silent frame.
        let isSilent: Bool

        var ms: Int { samples.count * 1_000 / Int(VADContinuousListener.sampleRate) }
    }

    struct LastPartial {
        let segmentID: Int
        let text: String
        let audioMs: Int
        /// The speech frames after which the silence came that `text` was read in; `nil` when there was still speech.
        let silentAfter: Int?
        /// Why a final transcription might say something else (`PartialTranscript.doubt`).
        let doubt: String?
    }

    private struct PartialDecode {
        let segmentID: Int
        let task: Task<Void, Never>
        var cancelled = false
    }

    /// The streams of one session.
    private struct Outputs {
        let segments: AsyncStream<SpeechSegment>
        let segmentSink: AsyncStream<SpeechSegment>.Continuation
        let partials: AsyncStream<SpeechPartial>
        let partialSink: AsyncStream<SpeechPartial>.Continuation

        init() {
            (segments, segmentSink) = AsyncStream<SpeechSegment>.makeStream(bufferingPolicy: .unbounded)
            // Only recent partials matter to a slow reader.
            (partials, partialSink) = AsyncStream<SpeechPartial>.makeStream(bufferingPolicy: .bufferingNewest(64))
        }

        func finish() {
            segmentSink.finish()
            partialSink.finish()
        }
    }

    /// Owned by the pump task only.
    private struct Processing {
        var epoch = -1
        /// Stream position of the first sample this epoch processed: with no gap inside an epoch,
        /// `segmenter.fedSamples + pending.count` is the stream position minus this.
        var streamOffset = 0
        var pending: [Float] = []
        /// The second half of the last frame, until the second row's frame that begins with it is judged.
        var lastHalf: [Float] = []
        var segmenter: SpeechSegmenter
        /// Frames the VAD has failed on in a row.
        var failedFrames = 0
    }

    private let capture: any AudioCapturing
    private let vad: VoiceActivityEngine
    /// Judges the second row of frames; nil: one row.
    private let between: VoiceActivityEngine?
    private let isModelCached: @Sendable () -> Bool
    private let parameters: SpeechSegmenter.Parameters
    /// The wait between two looks at a capture (the test's own clock in tests).
    private let pause: @Sendable (Duration) async -> Void
    private let firstPartialSamples: Int
    private let partialIntervalSamples: Int
    private let control: Mutex<Control>
    /// Serializes start, stop and push-to-talk changes. AVFoundation calls are never made under the lock.
    private let operations = AsyncSerialQueue()

    /// - Parameters:
    ///   - capture: the microphone (the app's `MicrophoneCapture`, possibly the same instance push-to-talk
    ///     uses, see the type's documentation).
    ///   - configuration: segmentation parameters; the defaults match the owner's requirements.
    ///   - partialTranscriber: turns partial transcripts on (see `setPartialTranscriber(_:)`); `nil`, the
    ///     default, leaves them off.
    public convenience init(
        capture: any AudioCapturing, configuration: Configuration = .default,
        partialTranscriber: (any SpeechTranscribing)? = nil
    ) {
        self.init(
            capture: capture, vad: FluidSileroEngine(), between: FluidSileroEngine(), isModelCached: { SileroVAD.isModelCached },
            configuration: configuration, partialTranscriber: partialTranscriber)
    }

    init(
        capture: any AudioCapturing, vad: VoiceActivityEngine, between: VoiceActivityEngine? = nil,
        isModelCached: @escaping @Sendable () -> Bool,
        configuration: Configuration, partialTranscriber: (any SpeechTranscribing)? = nil,
        pause: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0, tolerance: $0 / 4) }
    ) {
        self.pause = pause
        self.capture = capture
        self.vad = vad
        self.between = between
        self.isModelCached = isModelCached
        parameters = Self.parameters(for: configuration, twoRows: between != nil)
        firstPartialSamples = Self.samples(configuration.firstPartialAfter)
        partialIntervalSamples = max(1, Self.samples(configuration.partialInterval))
        control = Mutex(Control(outputs: Outputs(), partialTranscriber: partialTranscriber))
    }

    deinit {
        let (owned, pump, outputs, decode) = control.withLock {
            ($0.captureActive, $0.pump, $0.outputs, $0.partialDecode?.task)
        }
        pump?.cancel()
        decode?.cancel()
        if owned { capture.stop() }
        outputs.finish()
    }

    // MARK: - ContinuousListening

    public var segments: AsyncStream<SpeechSegment> { control.withLock { $0.outputs.segments } }

    /// Partial transcripts of the current session (empty unless a partial transcriber is set). One
    /// consumer; finished by `stop()`, like `segments`. Holds the 64 most recent partials if not read.
    public var partials: AsyncStream<SpeechPartial> { control.withLock { $0.outputs.partials } }

    public var openSegmentID: Int? { control.withLock { $0.openSegmentID } }

    /// Turns partial transcripts on with `transcriber` (the same `ParakeetTranscriber` used for finals, so
    /// partials get its language hint and script check: a partial that fails the check is not emitted), or
    /// off with `nil`. Turning them off drops a partial being decoded.
    public func setPartialTranscriber(_ transcriber: (any SpeechTranscribing)?) {
        let stale = control.withLock { control -> Task<Void, Never>? in
            control.partialTranscriber = transcriber
            guard transcriber == nil else { return nil }
            return Self.cancelPartialDecode(&control)
        }
        stale?.cancel()
    }

    /// `told`: a capture has given nothing but zeros since it started, which a quiet room never does: the microphone is muted by its own
    /// switch, or the Mac is closed. Once for each capture, which goes on. Replaces what was asked before.
    public func tellSilence(_ told: @escaping @Sendable () -> Void) {
        control.withLock { $0.tellSilence = told }
    }

    /// `told`: a sentence has just opened (`openSegmentID`). Replaces what was asked before.
    public func tellSpeech(_ told: @escaping @Sendable () -> Void) {
        control.withLock { $0.tellSpeech = told }
    }

    public func listen(for sounds: [SoundTarget], heard: @escaping @Sendable (String) -> Void) async -> Bool {
        await listen(for: sounds, classifier: AppleSoundClassifier.self, heard: heard)
    }

    func listen(for sounds: [SoundTarget], classifier: any SoundClassifying.Type, heard: @escaping @Sendable (String) -> Void) async -> Bool {
        let spotter = sounds.isEmpty ? nil : SoundSpotter(sounds, classifier: classifier, heard: heard)
        control.withLock { $0.sounds = spotter }
        return true
    }

    /// `closeSegmentEarly(_:confidence:)` with `.certain`.
    public func closeSegmentEarly(_ segmentID: Int) async {
        await closeSegmentEarly(segmentID, confidence: .certain)
    }

    /// Ends the open segment `segmentID` once `Configuration.earlyCloseSilence` (`.certain`) or
    /// `likelyCloseSilence` (`.likely`) passes without speech, instead of the full pause; at once (on the next
    /// 40 ms chunk) if that much silence has already passed. A certain request and a likely one do not replace
    /// each other: whichever is confirmed first closes. Speech that starts after a request withdraws it and
    /// the segment stays open; the app may ask again. Ignored if `segmentID` is not `openSegmentID`. The
    /// segment is cut exactly as at a normal pause (padding, minimum length) and arrives on `segments`; audio
    /// after it starts a new segment normally.
    public func closeSegmentEarly(_ segmentID: Int, confidence: EarlyCloseConfidence) async {
        control.withLock { control in
            guard control.started, !control.muted, control.openSegmentID == segmentID else { return }
            if control.earlyClose?.segmentID != segmentID { control.earlyClose = (segmentID, [:]) }
            control.earlyClose?.positions[confidence] = control.consumedSamples
        }
        speechLog.debug("Early close requested")
    }

    /// The silence the open segment `segmentID` ends in now closes it after `Configuration.unfinishedPause` instead of the full pause, from
    /// the next 40 ms chunk on and until speech comes. Ignored if `segmentID` is not `openSegmentID`.
    public func expectMore(in segmentID: Int) async {
        control.withLock { control in
            if control.started, !control.muted, control.openSegmentID == segmentID { control.expectsMore = segmentID }
        }
    }

    /// `true` from a successful `start()` until `stop()`, or until the capture ends on its own. Stays `true`
    /// during a push-to-talk hold and while muted.
    public var isListening: Bool { control.withLock { $0.started } }

    public var isMuted: Bool { control.withLock { $0.muted } }

    /// Takes the microphone (unless a push-to-talk hold is active: then when it ends) and starts listening.
    /// Throws `ContinuousListeningError` if the VAD model is not loaded, without downloading or loading
    /// it, and rethrows the capture's error (for example a missing microphone permission).
    public func start() async throws {
        try await operations.run { [self] in
            let (started, holding) = control.withLock { ($0.started, $0.pushToTalkActive) }
            guard !started else { return }
            guard vad.isPrepared else {
                throw isModelCached() ? ContinuousListeningError.modelNotReady : .modelNotDownloaded
            }
            let decode = control.withLock { control -> Task<Void, Never>? in
                control.started = true
                return Self.newEpoch(&control)
            }
            decode?.cancel()
            guard !holding else {
                speechLog.info("Continuous listening on; the microphone is taken when push-to-talk ends")
                return
            }
            do {
                try beginCapture()
            } catch {
                control.withLock { $0.started = false }
                throw error
            }
            speechLog.info("Continuous listening started")
        }
    }

    /// Releases the microphone (the system's recording indicator goes off) and finishes `segments`; a
    /// sentence in progress is discarded. Does not touch a capture owned by push-to-talk.
    public func stop() async {
        _ = try? await operations.run { [self] in
            let taken = control.withLock {
                control -> (owned: Bool, pump: Task<Void, Never>?, outputs: Outputs, decode: Task<Void, Never>?)? in
                guard control.started else { return nil }
                control.started = false
                let decode = Self.newEpoch(&control)
                let owned = control.captureActive
                control.captureActive = false
                control.captureGeneration += 1
                let pump = control.pump
                control.pump = nil
                return (owned, pump, Self.replaceOutputs(&control), decode)
            }
            guard let (owned, pump, outputs, decode) = taken else { return }
            decode?.cancel()
            if owned { capture.stop() }
            pump?.cancel()
            await pump?.value
            outputs.finish()
            speechLog.info("Continuous listening stopped")
        }
    }

    public func setMuted(_ muted: Bool) async {
        let decode = control.withLock { control -> Task<Void, Never>? in
            guard control.muted != muted else { return nil }
            control.muted = muted
            return Self.newEpoch(&control)
        }
        decode?.cancel()
    }

    // MARK: - Push-to-talk coordination

    /// `true` when a push-to-talk hold begins: the listener releases the microphone and drops the sentence
    /// in progress. Await it before push-to-talk starts capturing. `false` when the hold ends, after
    /// push-to-talk has stopped capturing: if still started, the listener takes the microphone back with a
    /// clean state. If it cannot (microphone gone), it stops and finishes `segments`.
    public func setPushToTalkActive(_ active: Bool) async {
        _ = try? await operations.run { [self] in
            if active {
                let taken = control.withLock {
                    control -> (owned: Bool, pump: Task<Void, Never>?, decode: Task<Void, Never>?)? in
                    guard !control.pushToTalkActive else { return nil }
                    control.pushToTalkActive = true
                    let decode = Self.newEpoch(&control)
                    let owned = control.captureActive
                    control.captureActive = false
                    control.captureGeneration += 1
                    let pump = control.pump
                    control.pump = nil
                    return (owned, pump, decode)
                }
                guard let (owned, pump, decode) = taken else { return }
                decode?.cancel()
                if owned { capture.stop() }
                pump?.cancel()
                await pump?.value
            } else {
                let resume = control.withLock { control -> Bool in
                    guard control.pushToTalkActive else { return false }
                    control.pushToTalkActive = false
                    _ = Self.newEpoch(&control)  // nothing to cancel: the hold already did
                    return control.started && !control.captureActive
                }
                guard resume else { return }
                do {
                    try beginCapture()
                } catch {
                    speechLog.error(
                        "Continuous listening could not take the microphone back (\(String(reflecting: type(of: error)), privacy: .public)); stopped")
                    endSession()
                }
            }
        }
    }

    // MARK: - SpeechPreparing

    /// `true` once the Silero model is loaded (shared with `SileroVAD` and `ParakeetTranscriber.prepare()`).
    public var isPrepared: Bool { vad.isPrepared }

    /// The explicit path: loads the Silero model from disk, or first downloads it if it is missing (see
    /// `modelDownloadDescription`). The only call that may download it; call it from the owner's explicit
    /// action (the first switch-on). Never called by `start()`.
    public func prepare() async throws {
        try await vad.prepare()
    }

    /// For the app's download prompt: what `prepare()` fetches the first time, its size and its source.
    public static var modelDownloadDescription: String {
        tr(
            "Modello per l'ascolto continuo (Silero VAD v6.2.1): circa 1 MB da Hugging Face "
                + "(FluidInference/silero-vad-coreml), scaricato una sola volta e poi caricato dal disco.",
            "Model for continuous listening (Silero VAD v6.2.1): about 1 MB from Hugging Face "
                + "(FluidInference/silero-vad-coreml), downloaded once and then loaded from disk.")
    }

    // MARK: - Internals

    /// Samples read from the capture so far (muted ones included). For tests.
    var consumedSamples: Int { control.withLock { $0.consumedSamples } }

    /// A partial decode is running (possibly cancelled, not yet returned). For tests.
    var isPartialDecoding: Bool { control.withLock { $0.partialDecode != nil } }

    /// Starts the capture and its pump. Runs on `operations`.
    private func beginCapture() throws {
        let stream = try capture.start()
        let generation = control.withLock { control -> Int in
            control.captureGeneration += 1
            control.captureActive = true
            control.chunksTaken = 0
            control.isProcessing = false
            control.hasSound = false
            return control.captureGeneration
        }
        let parameters = self.parameters
        let pump = Task { [weak self] in
            var processing = Processing(segmenter: SpeechSegmenter(parameters))
            for await chunk in stream {
                guard let self else { return }
                await self.process(chunk, &processing)
                if processing.failedFrames >= Self.failedFramesLimit {
                    self.release(generation, because: "the VAD keeps failing", reloadingVAD: true)
                    return
                }
            }
            self?.captureEnded(generation: generation)
        }
        control.withLock { $0.pump = pump }
        watch(generation)
    }

    /// Looks at a capture every half second; this many looks in a row without a new chunk end it. Looks, not time: a Mac that slept has not
    /// been listening.
    static let quietLooks = 5
    /// The same before its first chunk.
    static let quietLooksAtFirst = 10
    /// A capture that has given only zeros for this many looks (30 s) is told of.
    static let silentLooks = 60
    static let failedFramesLimit = 8
    private static let lookInterval = Duration.milliseconds(500)

    /// Ends a capture that is alive but delivers nothing: its stream never finishes by itself. One that delivers only zeros goes on: the
    /// microphone's own switch may be off, and a new capture would be just as silent.
    private func watch(_ generation: Int) {
        Task { [weak self, pause] in
            var quiet = 0
            var before = 0
            var silent = 0
            while true {
                await pause(Self.lookInterval)
                guard let self, let (taken, isProcessing) = progress(of: generation) else { return }
                silent += 1
                if silent == Self.silentLooks { control.withLock { $0.hasSound || taken == 0 ? nil : $0.tellSilence }?() }
                quiet = taken == before && !isProcessing ? quiet + 1 : 0
                before = taken
                guard quiet >= (taken == 0 ? Self.quietLooksAtFirst : Self.quietLooks) else { continue }
                return release(generation, because: "no audio from the microphone")
            }
        }
    }

    /// Nil once the capture was released.
    private func progress(of generation: Int) -> (taken: Int, isProcessing: Bool)? {
        control.withLock { control in
            guard control.captureActive, control.captureGeneration == generation else { return nil }
            return (control.chunksTaken, control.isProcessing)
        }
    }

    /// Lets the microphone go and ends the session, as if the capture had ended on its own.
    private func release(_ generation: Int, because reason: String, reloadingVAD: Bool = false) {
        Task { [weak self] in
            _ = try? await self?.operations.run { [weak self] in
                // Before the session is seen to end: a start asked then waits for this.
                guard let self, progress(of: generation) != nil else { return }
                speechLog.error("Capture released: \(reason, privacy: .public)")
                if reloadingVAD { await vad.reload() }
                captureEnded(generation: generation) { self.capture.stop() }
            }
        }
    }

    private func process(_ chunk: [Float], _ processing: inout Processing) async {
        defer {
            control.withLock {
                $0.consumedSamples += chunk.count
                $0.isProcessing = false
            }
        }
        let (epoch, muted, position, nextID, request, unfinished, decoding, sounds) = control.withLock { control in
            control.chunksTaken += 1
            if !control.hasSound { control.hasSound = chunk.contains { $0 != 0 } }
            control.isProcessing = true
            let (request, unfinished) = (control.earlyClose, control.expectsMore)
            (control.earlyClose, control.expectsMore) = (nil, nil)
            // A decode is started by this pump or by the end of another one, so a slot free now is still free
            // when this chunk is published.
            let decoding = PartialSlot(
                isOn: control.partialTranscriber != nil, isFree: control.partialDecode == nil,
                nextPartial: control.nextPartial, lookedAfter: control.lookedAfter)
            return (control.epoch, control.muted, control.consumedSamples, control.nextSegmentID, request, unfinished, decoding, control.sounds)
        }
        if epoch != processing.epoch {
            processing = Processing(
                epoch: epoch, streamOffset: position,
                segmenter: SpeechSegmenter(parameters, nextSegmentID: nextID))
            await vad.reset()
            sounds?.reset()
            await between?.reset()
        }
        guard !muted else { return }
        sounds?.hear(chunk)
        var completed: [SpeechSegmenter.Ended] = []
        if let unfinished { processing.segmenter.expectMore(in: unfinished) }
        if let request {
            for (confidence, position) in request.positions {
                if let ended = processing.segmenter.requestEarlyClose(
                    of: request.segmentID, confidence: confidence, at: position - processing.streamOffset)
                {
                    completed.append(ended)
                }
            }
        }
        processing.pending.append(contentsOf: chunk)
        while true {
            if let ended = await judgeBetween(&processing) { completed.append(ended) }
            guard processing.pending.count >= Self.frameSamples else { break }
            let frame = Array(processing.pending.prefix(Self.frameSamples))
            processing.pending.removeFirst(Self.frameSamples)
            if between != nil { processing.lastHalf = Array(frame.suffix(Self.halfFrame)) }
            let probability: Float
            do {
                probability = try await vad.probability(ofFrame: frame)
                processing.failedFrames = 0
            } catch {
                // Treated as silence, for a while (`failedFramesLimit`). Only the first in a row is logged.
                processing.failedFrames += 1
                if processing.failedFrames == 1 {
                    speechLog.error(
                        "VAD frame failed (\(String(reflecting: type(of: error)), privacy: .public)); treated as silence")
                }
                probability = 0
            }
            let wasOpen = processing.segmenter.openSegmentID != nil
            completed += processing.segmenter.feed(frame, probability: probability)
            if !wasOpen, processing.segmenter.openSegmentID != nil { await between?.reset() }
        }
        publish(completed, partial: duePartial(decoding, processing), processing)
    }

    private static let halfFrame = frameSamples / 2

    /// The second row's frame that ends in the middle of the audio not framed yet, once that much is there. One it fails on is not
    /// judged: the first row goes on alone. Between sentences there is no silence to see sooner: that row rests, and starts afresh with
    /// the next one.
    private func judgeBetween(_ processing: inout Processing) async -> SpeechSegmenter.Ended? {
        guard let between, processing.segmenter.openSegmentID != nil, !processing.lastHalf.isEmpty,
            processing.pending.count >= Self.halfFrame
        else { return nil }
        let ahead = Array(processing.pending.prefix(Self.halfFrame))
        let frame = processing.lastHalf + ahead
        processing.lastHalf = []
        guard let probability = try? await between.probability(ofFrame: frame) else { return nil }
        return processing.segmenter.feedBetween(ahead: ahead, probability: probability)
    }

    /// The partial decodes as they stood when a chunk arrived.
    private struct PartialSlot {
        let isOn: Bool
        let isFree: Bool
        let nextPartial: (segmentID: Int, atSpeechSamples: Int)?
        let lookedAfter: Int?
    }

    /// What to decode next, if anything is due: the first silence not yet looked at, even while a decode runs
    /// (it then waits for the slot); during speech, the audio so far once the interval has passed. Never before
    /// the segment is long enough to be kept: a blip that will be dropped costs no decode and shows nothing.
    private func duePartial(_ slot: PartialSlot, _ processing: Processing) -> PartialAudio? {
        guard slot.isOn, let id = processing.segmenter.openSegmentID, processing.segmenter.openIsLongEnough else {
            return nil
        }
        let speechFrames = processing.segmenter.speechFrames
        if processing.segmenter.isPausing {
            guard slot.lookedAfter != speechFrames else { return nil }
            // Without the audio not yet judged (under 40 ms when a silence begins): it may be the first of the
            // next words, which this segment will not have if it closes now.
            return PartialAudio(
                segmentID: id, samples: processing.segmenter.openSamplesJudged,
                speechSamples: processing.segmenter.openSpeechSamples, speechFrames: speechFrames, isSilent: true)
        }
        let speech = processing.segmenter.openSpeechSamples + processing.pending.count
        let due = slot.nextPartial.flatMap { $0.segmentID == id ? $0.atSpeechSamples : nil } ?? firstPartialSamples
        guard slot.isFree, speech >= due else { return nil }
        return PartialAudio(
            segmentID: id, samples: processing.segmenter.openSamples + processing.pending, speechSamples: speech,
            speechFrames: speechFrames, isSilent: false)
    }

    /// One step under the lock, so the app never sees a partial for a segment already delivered: delivers
    /// the kept segments (with their transcript, if the last partial read all of it), sends the discarded notice
    /// for a segment with partials that ended without one, publishes the open segment, cancels a decode whose
    /// segment has ended, and starts the due partial decode if partials are on and no decode is running.
    private func publish(_ completed: [SpeechSegmenter.Ended], partial: PartialAudio?, _ processing: Processing) {
        let epoch = processing.epoch
        let openID = processing.segmenter.openSegmentID
        let nextID = processing.segmenter.nextSegmentID
        var readings: [String] = []
        let (delivered, stale, tellSpeech) = control.withLock { control -> ([SpeechSegment], Task<Void, Never>?, (@Sendable () -> Void)?) in
            control.nextSegmentID = max(control.nextSegmentID, nextID)
            let current = control.started && !control.muted && control.epoch == epoch
            guard current else { return ([], nil, nil) }
            let opens = openID != nil && openID != control.openSegmentID
            var delivered: [SpeechSegment] = []
            // A segment with partials is long enough to be kept, so it is never dropped here; the notice
            // below is a safety net. In practice notices come from `newEpoch` (mute, push-to-talk, stop,
            // capture lost).
            for ended in completed {
                guard let audio = ended.segment else { continue }
                let unread = Self.unread(ended, lastPartial: control.lastPartial)
                readings.append(unread ?? "read")
                let segment = SpeechSegment(
                    samples: audio.samples, sampleRate: audio.sampleRate,
                    transcript: unread == nil ? control.lastPartial?.text : nil, closingSilence: audio.closingSilence)
                control.outputs.segmentSink.yield(segment)
                delivered.append(segment)
                if control.lastPartial?.segmentID == ended.id { control.lastPartial = nil }  // it has its final
            }
            control.openSegmentID = openID
            control.speechFrames = processing.segmenter.speechFrames
            // Partials were shown for a segment that ended without a final (dropped as too short).
            if control.lastPartial?.segmentID != openID { Self.noticeDiscarded(&control) }
            var stale: Task<Void, Never>?
            if control.partialDecode?.segmentID != openID { stale = Self.cancelPartialDecode(&control) }
            control.waitingLook = nil
            // The look may have begun since this chunk arrived, when the decode before it ended.
            if let partial, !(partial.isSilent && control.lookedAfter == partial.speechFrames),
                let transcriber = control.partialTranscriber, !control.pushToTalkActive
            {
                if control.partialDecode == nil {
                    startPartial(partial, with: transcriber, &control)
                } else {
                    control.waitingLook = partial
                }
            }
            return (delivered, stale, opens ? control.tellSpeech : nil)
        }
        tellSpeech?()
        stale?.cancel()
        // Kept in the system's log, to be counted: how often a sentence is decoded once more after it has ended, and why.
        for reading in readings { speechLog.notice("First silence: \(reading, privacy: .public)") }
        for segment in delivered {
            speechLog.debug("Speech segment delivered: \(segment.duration, format: .fixed(precision: 2), privacy: .public) s")
        }
    }

    /// Why the last partial's text does not stand for the segment that just ended; `nil` when it does: it has every word of it and is
    /// what a final transcription would say. Not for a segment cut at the maximum length, nor for the rest of it.
    static func unread(_ ended: SpeechSegmenter.Ended, lastPartial: LastPartial?) -> String? {
        guard ended.isWhole else { return "cut" }
        guard let lastPartial, lastPartial.segmentID == ended.id, lastPartial.silentAfter == ended.speechFrames else { return "no text yet" }
        return lastPartial.doubt
    }

    /// Takes the free slot, under the lock. The task cannot reach `finishPartial`, which takes it too, before
    /// the caller releases it.
    private func startPartial(_ audio: PartialAudio, with transcriber: any SpeechTranscribing, _ control: inout Control) {
        let epoch = control.epoch
        let task = Task { [weak self] in
            let read = await Self.decodePartial(audio.samples, with: transcriber)
            self?.finishPartial(read, of: audio, epoch: epoch)
        }
        control.partialDecode = PartialDecode(segmentID: audio.segmentID, task: task)
        control.nextPartial = (audio.segmentID, audio.speechSamples + partialIntervalSamples)
        if audio.isSilent { control.lookedAfter = audio.speechFrames }
    }

    /// Text for a partial, or `nil` when there is none to show: empty, cancelled, failed, or in a script
    /// the owner does not speak (only `ScriptCheckedTranscribing` transcribers can tell). A
    /// `ParakeetTranscriber` decodes it in its low lane, behind any final.
    private static func decodePartial(
        _ samples: [Float], with transcriber: any SpeechTranscribing
    ) async -> (text: String, doubt: String?)? {
        do {
            let text: String
            var doubt: String?
            if let yielding = transcriber as? any PartialTranscribing {
                let result = try await yielding.transcribePartial(samples: samples)
                guard !result.checked.scriptMismatch else { return nil }
                text = result.checked.transcript.text
                doubt = result.doubt
            } else if let checked = transcriber as? any ScriptCheckedTranscribing {
                let result = try await checked.transcribeChecked(samples: samples)
                guard !result.scriptMismatch else { return nil }
                text = result.transcript.text
            } else {
                text = try await transcriber.transcribe(samples: samples).text
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : (text, doubt)
        } catch is CancellationError {
            return nil
        } catch {
            speechLog.debug("Partial transcript failed (\(String(reflecting: type(of: error)), privacy: .public))")
            return nil
        }
    }

    /// The decode returned: emits the partial if its segment is still the open one, and gives the slot to the
    /// look that was waiting for it.
    private func finishPartial(_ read: (text: String, doubt: String?)?, of audio: PartialAudio, epoch: Int) {
        control.withLock { control in
            control.partialDecode = nil
            if let read, control.epoch == epoch { Self.emit(read, of: audio, &control) }
            // Set at the last chunk and cleared by every new epoch: its segment is still open and still silent.
            if let look = control.waitingLook, let transcriber = control.partialTranscriber {
                control.waitingLook = nil
                startPartial(look, with: transcriber, &control)
            }
        }
    }

    private static func emit(_ read: (text: String, doubt: String?), of audio: PartialAudio, _ control: inout Control) {
        guard control.started, !control.muted, !control.pushToTalkActive, control.openSegmentID == audio.segmentID,
            control.partialTranscriber != nil
        else { return }
        let previous = control.lastPartial
        control.lastPartial = LastPartial(
            segmentID: audio.segmentID, text: read.text, audioMs: audio.ms,
            silentAfter: audio.isSilent ? audio.speechFrames : nil, doubt: read.doubt)
        control.outputs.partialSink.yield(
            SpeechPartial(
                segmentID: audio.segmentID, text: read.text, audioMs: audio.ms,
                isStable: previous?.segmentID == audio.segmentID && previous?.text == read.text,
                coversSpeech: audio.isSilent && audio.speechFrames == control.speechFrames))
    }

    /// Marks the running decode cancelled (it keeps its slot until it returns) and hands back its task, to
    /// be cancelled outside the lock.
    private static func cancelPartialDecode(_ control: inout Control) -> Task<Void, Never>? {
        guard var decode = control.partialDecode, !decode.cancelled else { return nil }
        decode.cancelled = true
        control.partialDecode = decode
        return decode.task
    }

    /// A clean state: no open segment (its discarded notice sent if it showed partials), no early-close
    /// request, no silence looked at or waiting to be, the running decode (returned) cancelled.
    private static func newEpoch(_ control: inout Control) -> Task<Void, Never>? {
        control.epoch += 1
        control.openSegmentID = nil
        (control.earlyClose, control.expectsMore) = (nil, nil)
        control.speechFrames = 0
        control.nextPartial = nil
        control.waitingLook = nil
        control.lookedAfter = nil
        noticeDiscarded(&control)
        return cancelPartialDecode(&control)
    }

    /// The segment of the last partial ended without a final: one closing notice on the current session's
    /// `partials` (before a `stop()` finishes it), then nothing more for that id.
    private static func noticeDiscarded(_ control: inout Control) {
        guard let last = control.lastPartial else { return }
        control.lastPartial = nil
        control.outputs.partialSink.yield(
            SpeechPartial(segmentID: last.segmentID, text: "", audioMs: last.audioMs, isStable: true, discarded: true))
    }

    /// The pump's stream ended. If the listener did not release it on purpose, listening stops. `releasing`: what lets the microphone go,
    /// when it is the listener that ends it.
    private func captureEnded(generation: Int, releasing: () -> Void = {}) {
        let taken = control.withLock { control -> (Outputs, Task<Void, Never>?)? in
            guard control.captureActive, control.captureGeneration == generation else { return nil }
            control.captureActive = false
            control.started = false
            let decode = Self.newEpoch(&control)
            control.pump = nil
            return (Self.replaceOutputs(&control), decode)
        }
        guard let (outputs, decode) = taken else { return }
        decode?.cancel()
        releasing()
        speechLog.error("Microphone stream ended on its own; continuous listening stopped")
        outputs.finish()
    }

    /// Stops listening without touching the capture (not owned). Runs on `operations`.
    private func endSession() {
        let taken = control.withLock { control -> (Outputs, Task<Void, Never>?)? in
            guard control.started else { return nil }
            control.started = false
            let decode = Self.newEpoch(&control)
            return (Self.replaceOutputs(&control), decode)
        }
        guard let (outputs, decode) = taken else { return }
        decode?.cancel()
        outputs.finish()
    }

    /// Installs the next session's streams and returns the current ones, to be finished.
    private static func replaceOutputs(_ control: inout Control) -> Outputs {
        let old = control.outputs
        control.outputs = Outputs()
        return old
    }

    private static func samples(_ seconds: TimeInterval) -> Int { max(0, Int((seconds * sampleRate).rounded())) }

    static func parameters(for configuration: Configuration, twoRows: Bool = false) -> SpeechSegmenter.Parameters {
        return SpeechSegmenter.Parameters(
            sampleRate: sampleRate,
            frameSamples: frameSamples,
            preRollSamples: samples(configuration.preRoll),
            pauseMs: max(0, Int((configuration.pauseDuration * 1_000).rounded())),
            unfinishedPauseMs: max(0, Int((configuration.unfinishedPause * 1_000).rounded())),
            minimumSpeechSamples: samples(configuration.minimumSpeech),
            maximumSegmentSamples: max(frameSamples, samples(configuration.maximumSegment)),
            trailingPaddingSamples: samples(configuration.trailingPadding),
            speechThreshold: configuration.speechThreshold,
            silenceThreshold: min(configuration.silenceThreshold, configuration.speechThreshold),
            earlyCloseSilenceSamples: samples(configuration.earlyCloseSilence) + (twoRows ? halfFrame : 0),
            likelyCloseSilenceSamples: samples(configuration.likelyCloseSilence))
    }
}
