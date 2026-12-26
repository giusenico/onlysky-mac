import FluidAudio
import Foundation
import OnlySkyContract
import Synchronization

/// Speech-to-text with Parakeet TDT 0.6B v3 (multilingual, Italian and English included), on-device via
/// FluidAudio and Core ML.
///
/// Models: only `prepare()` downloads them (first run, about 480 MB) and loads them, once. They are cached in
/// FluidAudio's default folder, `~/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3`
/// (`ParakeetTranscriber.modelDirectory`). `transcribe` never loads anything: until `prepare()` has
/// succeeded it throws `SpeechModelError.notPrepared` at once.
///
/// Input is 16 kHz mono Float32. Input shorter than 0.3 s returns an empty transcript without running the
/// model (Parakeet rejects it). Parakeet does not report the spoken language, so `language` is `nil`.
/// Decodes run one at a time (FluidAudio's `AsrManager` actor is reentrant across its Core ML awaits), in two
/// lanes: finals (`transcribe`, `transcribeChecked`) before partial transcripts (`transcribePartialChecked`,
/// used by `VADContinuousListener`). A final jumps every partial not yet started and cancels the partial
/// running. Cancelling a caller cancels its decode: one still waiting never reaches the model; one running
/// reaches FluidAudio's cancellation checks (before the preprocessor, before the encoder, and on every step
/// of the TDT decoder loop), so it stops within the Core ML prediction in progress (preprocessor or
/// encoder), which cannot be interrupted.
///
/// Wrong script: Parakeet v3 can write a short Italian clip in Cyrillic («Апри Файфокс.»). Two defences, both
/// driven by `expectedLanguages` (default `["it", "en"]`):
/// 1. When the expected languages share one script, FluidAudio's decoder hint (`language:` on
///    `AsrManager.transcribe`) keeps the decoder in that script.
/// 2. `ScriptGuard` checks the output anyway. If it is still predominantly in a foreign script,
///    `transcribe` returns the Latin transliteration, and `transcribeChecked` also returns the original
///    and the flag.
public final class ParakeetTranscriber: SpeechTranscribing, SpeechPreparing, SpeechRestarting, ScriptCheckedTranscribing {
    /// 0.3 s at 16 kHz: FluidAudio's `ASRConstants.minimumAudioDurationSeconds`.
    static let minimumSamples = ASRConstants.minimumRequiredSamples(forSampleRate: ASRConstants.sampleRate)

    /// Where FluidAudio caches the Parakeet v3 Core ML bundles.
    public static var modelDirectory: URL { AsrModels.defaultCacheDirectory(for: .v3) }

    /// `true` if the Parakeet v3 bundles are already on disk (checks files only; loads nothing).
    public static var isModelCached: Bool { AsrModels.modelsExist(at: modelDirectory, version: .v3) }

    /// The owner's languages: Italian and English.
    public static let defaultExpectedLanguages = ["it", "en"]

    /// ISO 639-1 codes of the languages the owner speaks; they drive the decoder hint and `ScriptGuard`.
    public let expectedLanguages: [String]

    private struct Restart {
        var engine: SpeechRecognitionEngine
        var underWay: Task<Void, any Error>?
    }

    private let current: Mutex<Restart>
    private var engine: SpeechRecognitionEngine { current.withLock { $0.engine } }
    /// Another engine, for `restart()`; nil if its model is not on disk.
    private let freshEngine: @Sendable () -> (any SpeechRecognitionEngine)?
    private let decodes = ReplaceableLanes()
    /// Running or waiting (tests).
    var decodesUnderWay: Int { decodes.count }
    /// FluidAudio `Language` raw value passed to the decoder, or `nil` (expected languages span scripts).
    private let decoderHint: String?
    /// Also run by `prepare()`: loads the continuous listener's Silero VAD model if it is on disk.
    private let alsoPrepare: (@Sendable () async throws -> Void)?

    /// - Parameter expectedLanguages: ISO 639-1 codes ("it", "en"; "it-IT" is accepted too).
    public convenience init(expectedLanguages: [String] = ParakeetTranscriber.defaultExpectedLanguages) {
        self.init(
            engine: FluidParakeetEngine(), expectedLanguages: expectedLanguages,
            alsoPrepare: { _ = try await FluidSileroEngine.sharedModel.loadIfCached() },
            freshEngine: { Self.isModelCached ? FluidParakeetEngine(load: FluidParakeetEngine.loadFromDisk) : nil })
    }

    init(
        engine: SpeechRecognitionEngine, expectedLanguages: [String] = ParakeetTranscriber.defaultExpectedLanguages,
        alsoPrepare: (@Sendable () async throws -> Void)? = nil,
        freshEngine: @escaping @Sendable () -> (any SpeechRecognitionEngine)? = { nil }
    ) {
        current = Mutex(Restart(engine: engine))
        self.freshEngine = freshEngine
        self.expectedLanguages = expectedLanguages
        decoderHint = ScriptGuard.decoderLanguageHint(for: expectedLanguages)
        self.alsoPrepare = alsoPrepare
    }

    /// `true` once the Parakeet model is loaded (push-to-talk can transcribe).
    public var isPrepared: Bool { engine.isPrepared }

    /// Downloads (first run) and loads the v3 model once. Idempotent; concurrent calls share one load.
    ///
    /// If the Silero VAD model used by `VADContinuousListener` is already on disk, the same call loads it
    /// too, in parallel; it never downloads it (no network request for it at all). The first download is
    /// left to `VADContinuousListener.prepare()`, on the owner's explicit request. A VAD load failure is
    /// logged and does not fail `prepare()`, so push-to-talk never depends on it.
    public func prepare() async throws {
        async let auxiliary: Void = prepareAuxiliaryModels()
        try await engine.prepare()
        await auxiliary
    }

    public func restart() async throws {
        let restart = current.withLock { current in
            if let underWay = current.underWay { return underWay }
            let task = Task { try await self.replaceEngine() }
            current.underWay = task
            return task
        }
        try await restart.value
    }

    private func replaceEngine() async throws {
        defer { current.withLock { $0.underWay = nil } }
        guard isPrepared, let fresh = freshEngine() else { throw SpeechModelError.notPrepared }
        try await fresh.prepare()
        current.withLock { $0.engine = fresh }
        decodes.replace()
        speechLog.info("Parakeet loaded again from disk")
    }

    private func prepareAuxiliaryModels() async {
        guard let alsoPrepare else { return }
        do {
            try await alsoPrepare()
        } catch {
            speechLog.error(
                "VAD model preparation failed (\(String(reflecting: type(of: error)), privacy: .public)): \(String(describing: error), privacy: .private)")
        }
    }

    /// The checked transcript's text: Latin even if the model wrote the expected languages in another script.
    public func transcribe(samples: [Float]) async throws -> Transcript {
        try await transcribeChecked(samples: samples).transcript
    }

    public func transcribeChecked(samples: [Float]) async throws -> CheckedTranscript {
        try await decode(samples, priority: .high)
    }

    /// A partial transcript: the same decode, hint and check as `transcribeChecked`, in the low lane. It
    /// waits behind every final and is cancelled by a final that arrives while it runs.
    func transcribePartialChecked(samples: [Float]) async throws -> CheckedTranscript {
        try await decode(samples, priority: .low)
    }

    private func decode(_ samples: [Float], priority: PrioritySerialQueue.Priority) async throws -> CheckedTranscript {
        guard samples.count >= Self.minimumSamples else {
            return CheckedTranscript(
                transcript: Transcript(text: "", language: nil, isFinal: true), originalText: "", scriptMismatch: false)
        }
        let recognized = try await decodes.run(priority) { [self] in
            // Asked for when its turn comes: one taken before might be the hung one that was replaced meanwhile, in the lanes of the new one.
            try await engine.transcribe(samples, languageHint: decoderHint)
        }
        var checked = ScriptGuard.check(
            Transcript(text: recognized.text, language: recognized.language, isFinal: true),
            expectedLanguages: expectedLanguages)
        checked.confidence = recognized.confidence
        if checked.scriptMismatch {
            speechLog.info("Transcript decoded in an unexpected script; returned transliterated to Latin")
        }
        return checked
    }
}

/// Transcribers whose partial transcripts yield to finals (see `ParakeetTranscriber`).
protocol PartialTranscribing: ScriptCheckedTranscribing {
    func transcribePartialChecked(samples: [Float]) async throws -> CheckedTranscript
    /// The same decode, plus whether its text can stand for a final one. The default says yes: right whenever
    /// partials and finals differ only in their lane.
    func transcribePartial(samples: [Float]) async throws -> PartialTranscript
}

struct PartialTranscript: Sendable, Equatable {
    let checked: CheckedTranscript
    /// Why a final decode of the same samples might give another text, for the log: nothing of what was said. nil: it would not.
    var doubt: String?
    var matchesFinal: Bool { doubt == nil }
}

extension PartialTranscribing {
    func transcribePartial(samples: [Float]) async throws -> PartialTranscript {
        PartialTranscript(checked: try await transcribePartialChecked(samples: samples))
    }
}

extension ParakeetTranscriber: PartialTranscribing {}

// MARK: - Engine seam

struct RecognizedSpeech: Sendable, Equatable {
    var text: String
    var language: String? = nil
    /// From 0 to 1; `nil` if the engine does not say.
    var confidence: Double? = nil
}

/// The model behind `ParakeetTranscriber`; faked in tests.
protocol SpeechRecognitionEngine: Sendable {
    var isPrepared: Bool { get }
    func prepare() async throws
    /// 16 kHz mono, at least 0.3 s. `languageHint`: a FluidAudio `Language` raw value restricting the
    /// decoder's script, or `nil`. Throws `SpeechModelError.notPrepared` before `prepare()`; never loads.
    func transcribe(_ samples: [Float], languageHint: String?) async throws -> RecognizedSpeech
}

/// The one FluidAudio call `FluidParakeetEngine` makes: `AsrManager` in the app, a fake in tests (so the
/// engine's own wrapping, cancellation included, is tested without the model).
protocol ParakeetDecoding: Sendable {
    /// `languageHint`: a FluidAudio `Language` raw value, or `nil`.
    func decode(_ samples: [Float], languageHint: String?) async throws -> RecognizedSpeech
}

extension AsrManager: ParakeetDecoding {
    func decode(_ samples: [Float], languageHint: String?) async throws -> RecognizedSpeech {
        // FluidAudio's script filter (`Shared/TokenLanguageFilter.swift`, applied by the v3 TDT decoder).
        let language = languageHint.flatMap(Language.init(rawValue:))
        // A fresh decoder state per call: each call is a whole, independent utterance.
        var decoderState = try TdtDecoderState(decoderLayers: decoderLayerCount)
        let result = try await transcribe(samples, decoderState: &decoderState, language: language)
        return RecognizedSpeech(text: result.text, confidence: Double(result.confidence))
    }
}

/// FluidAudio `AsrManager` with the Parakeet TDT v3 models.
final class FluidParakeetEngine: SpeechRecognitionEngine {
    private let loader: OnceLoader<any ParakeetDecoding>
    /// One call at a time even without `ParakeetTranscriber` (which already serializes); it runs the call
    /// in the caller's task, so cancellation reaches FluidAudio.
    private let queue = PrioritySerialQueue()

    typealias Load = @Sendable () async throws -> any ParakeetDecoding

    /// Downloads (first run) and loads Parakeet v3. Runs only from `prepare()`.
    static let defaultLoad: Load = load(folder: ParakeetTranscriber.modelDirectory)

    /// The model in `folder` if it is there and loads, with no request at all; else FluidAudio's own way, which downloads what is missing or
    /// wrong. That way alone would check the copies of before `ModelSource` against the network, and not start without one.
    static func load(folder: URL) -> Load {
        {
            if AsrModels.modelsExist(at: folder, version: .v3) {
                do {
                    return try await loadFromDisk(folder)
                } catch {
                    speechLog.error("Parakeet on disk does not load (\(String(reflecting: type(of: error)), privacy: .public)): downloading what is wrong")
                }
            }
            ModelSource.pin()
            let models = try await AsrModels.downloadAndLoad(to: folder, version: .v3)
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            return manager
        }
    }

    /// The same model from disk alone: whatever is missing or broken there is an error, never a download.
    static let loadFromDisk: Load = { try await loadFromDisk(ParakeetTranscriber.modelDirectory) }

    private static func loadFromDisk(_ folder: URL) async throws -> any ParakeetDecoding {
        ModelSource.pin()
        let manager = AsrManager(config: .default)
        try await manager.loadModels(try AsrModels.loadLocal(from: folder, version: .v3))
        return manager
    }

    init(load: @escaping Load = FluidParakeetEngine.defaultLoad) {
        loader = OnceLoader(load)
    }

    var isPrepared: Bool { loader.loadedValue != nil }

    func prepare() async throws {
        _ = try await loader.value()
    }

    func transcribe(_ samples: [Float], languageHint: String?) async throws -> RecognizedSpeech {
        guard let decoder = loader.loadedValue else { throw SpeechModelError.notPrepared }
        return try await queue.run(.high) { try await decoder.decode(samples, languageHint: languageHint) }
    }
}
