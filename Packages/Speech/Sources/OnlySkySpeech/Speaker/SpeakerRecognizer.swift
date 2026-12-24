@preconcurrency import CoreML
import FluidAudio
import Foundation
import OnlySkyContract

/// Why `SpeakerRecognizer` gave no voiceprint. Before `prepare()` it is `SpeechModelError.notPrepared`.
public enum SpeakerRecognizerError: Error, Sendable, Equatable, LocalizedError {
    /// The model is not on disk. Only `SpeakerRecognizer.downloadModel(progress:)` fetches it.
    case modelNotDownloaded
    /// Under `SpeakerRecognizer.minimumSamples`: the model does not take it.
    case tooLittleSpeech
    /// The model's answer is no voice (silence, for example).
    case noVoiceFound

    /// Short reasons, as in `ContinuousListeningError` (the app adds context).
    public var errorDescription: String? {
        switch self {
        case .modelNotDownloaded: tr("modello per riconoscere chi parla non scaricato", "model for recognizing who is speaking not downloaded")
        case .tooLittleSpeech: tr("troppo poco parlato per riconoscere la voce", "too little speech to recognize the voice")
        case .noVoiceFound: tr("nessuna voce riconoscibile", "no recognizable voice")
        }
    }
}

/// Turns a sentence into a `Voiceprint` with CAM++ (192 numbers per voice), on-device via FluidAudio and Core ML.
/// Whose voice it is, `OwnerVoice.classify` says.
///
/// Model: Hugging Face `FluidInference/campplus-coreml`, the two `_v2` bundles (about 29 MB), in FluidAudio's
/// folder `~/Library/Application Support/FluidAudio/Models/campplus` (`modelDirectory`). Only
/// `downloadModel(progress:)`, on the owner's explicit request, fetches it (`modelDownloadDescription` is the
/// text for that prompt). `prepare()` loads it from disk. `voiceprint(of:)` does neither: until the model is
/// loaded it throws `SpeechModelError.notPrepared` at once. So a recogniser without its model costs nothing.
///
/// Decodes run one at a time, in order; use one instance. A caller cancelled while waiting never reaches the
/// model; cancelled during its decode, it is freed at once, and the prediction, which Core ML cannot interrupt,
/// ends on its own before the next one starts.
///
/// Privacy: audio and prints stay in memory; neither is ever logged, written or sent by this type.
public final class SpeakerRecognizer: SpeechPreparing {
    /// 0.35 s at 16 kHz: the shortest input the model takes (32 frames of 10 ms).
    static let minimumSamples = 5_600
    /// 10 s: a voice is clear well before, and the time grows with the length.
    static let maximumSamples = 160_000

    /// Where FluidAudio keeps the CAM++ bundles.
    public static var modelDirectory: URL { MLModelConfigurationUtils.defaultModelsDirectory(for: .campPlus) }

    /// `true` if both CAM++ bundles are on disk, whole (checks files only; loads nothing).
    public static var isModelCached: Bool { FluidCampPlusEngine.isComplete(modelDirectory) }

    /// For the app's download prompt: what `downloadModel(progress:)` fetches, its size and its source.
    public static var modelDownloadDescription: String {
        tr(
            "Modello per riconoscere chi parla (CAM++): circa 29 MB da Hugging Face "
                + "(FluidInference/campplus-coreml), scaricato una sola volta e poi caricato dal disco.",
            "Model for recognizing who is speaking (CAM++): about 29 MB from Hugging Face "
                + "(FluidInference/campplus-coreml), downloaded once and then loaded from disk.")
    }

    private let engine: any SpeakerEmbeddingEngine
    private let decodes = PrioritySerialQueue()
    private let downloads = PrioritySerialQueue()

    public convenience init() {
        self.init(engine: FluidCampPlusEngine())
    }

    init(engine: any SpeakerEmbeddingEngine) {
        self.engine = engine
    }

    /// `true` once the model is loaded.
    public var isPrepared: Bool { engine.isPrepared }

    /// Loads the model from disk, once. Never downloads: without the model it throws
    /// `SpeakerRecognizerError.modelNotDownloaded`.
    public func prepare() async throws {
        guard !engine.isPrepared else { return }
        guard engine.isModelCached else { throw SpeakerRecognizerError.modelNotDownloaded }
        try await engine.load()
    }

    /// The only call that downloads; call it from the owner's explicit click. Fetches the model if it is not
    /// on disk (or is there but does not load), then loads it. `progress` goes from 0 to 1, from any thread.
    /// Cancelling the caller stops the download. Two calls at once download once.
    public func downloadModel(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        try await downloads.run(.high) { [self, engine] in
            if (try? await prepare()) == nil {
                try Task.checkCancellation()
                try await engine.download(progress: progress)
                try await engine.load()
            }
        }
        progress(1)
    }

    /// The voice of one sentence. `samples`: its spoken part, 16 kHz mono (`SpokenAudio.samples`); the first
    /// 10 s are used.
    public func voiceprint(of samples: [Float]) async throws -> Voiceprint {
        guard engine.isPrepared else { throw SpeechModelError.notPrepared }
        guard samples.count >= Self.minimumSamples else { throw SpeakerRecognizerError.tooLittleSpeech }
        try Task.checkCancellation()
        let audio = samples.count > Self.maximumSamples ? Array(samples.prefix(Self.maximumSamples)) : samples
        let numbers = try await untilCancelled { [decodes, engine] in
            try await decodes.run(.high) { try await engine.embedding(of: audio) }
        }
        guard let print = Voiceprint(numbers) else { throw SpeakerRecognizerError.noVoiceFound }
        return print
    }

    /// A sentence for `OwnerVoiceEnrolment`: its voice as heard, and as it would be with noise and in rooms added
    /// in memory (`Surroundings.learned`), so that the owner is known there too. One decode for each. Check
    /// `OwnerVoiceEnrolment.refusal(of:)` first, and throw the audio away after.
    public func enrolmentSentence(of speech: SpokenAudio) async throws -> EnrolmentSentence {
        let samples = Array(speech.samples.prefix(Self.maximumSamples))
        let asHeard = try await voiceprint(of: samples)
        var elsewhere: [Voiceprint] = []
        for place in Surroundings.learned {
            elsewhere.append(try await voiceprint(of: place.applied(to: samples, voiceLevel: speech.level)))
        }
        return EnrolmentSentence(asHeard: asHeard, elsewhere: elsewhere, seconds: speech.seconds, level: speech.level)
    }
}

// MARK: - Engine seam

/// The model behind `SpeakerRecognizer`; faked in tests.
protocol SpeakerEmbeddingEngine: Sendable {
    /// The files are on disk, whole.
    var isModelCached: Bool { get }
    var isPrepared: Bool { get }
    /// Loads from disk; must not use the network.
    func load() async throws
    /// Fetches the files anew, whatever is on disk. Loads nothing.
    func download(progress: @escaping @Sendable (Double) -> Void) async throws
    /// 16 kHz mono, `minimumSamples` to `maximumSamples`. Throws `SpeechModelError.notPrepared` before `load()`.
    func embedding(of samples: [Float]) async throws -> [Float]
}

/// The one FluidAudio call `FluidCampPlusEngine` makes: `CampPlusEmbedder` in the app, a fake in tests.
protocol VoiceEmbedding: Sendable {
    func embedding(of samples: [Float]) async throws -> [Float]
}

extension CampPlusEmbedder: VoiceEmbedding {
    func embedding(of samples: [Float]) async throws -> [Float] { try embed(audio: samples) }
}

/// FluidAudio `CampPlusEmbedder` with the CAM++ `_v2` models.
final class FluidCampPlusEngine: SpeakerEmbeddingEngine {
    typealias Load = @Sendable () async throws -> any VoiceEmbedding
    typealias Download = @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> Void

    /// What a bundle cannot load without. FluidAudio's own check looks at the bundles' folders only, which an
    /// interrupted download leaves behind.
    static let requiredFiles = [ModelNames.CampPlus.preprocessorFile, ModelNames.CampPlus.modelFile].flatMap { bundle in
        ["coremldata.bin", "model.mil", "weights/weight.bin"].map { "\(bundle)/\($0)" }
    }

    private let isCached: @Sendable () -> Bool
    private let fetch: Download
    private let loader: OnceLoader<any VoiceEmbedding>

    /// FluidAudio's own folder, the one `CampPlusModels.download` fills.
    convenience init() {
        self.init(
            isCached: { SpeakerRecognizer.isModelCached },
            load: { try await Self.loadFromDisk(SpeakerRecognizer.modelDirectory) },
            download: { progress in
                ModelSource.pin()
                // `force` clears what an interrupted download left: without it FluidAudio takes that for whole.
                _ = try await CampPlusModels.download(force: true) { step in
                    progress(min(1, step.fractionCompleted * 2))  // its second half is for a compilation not done here
                }
            })
    }

    /// A folder that already holds the bundles; can never download (measurements).
    convenience init(folder: URL) {
        self.init(
            isCached: { Self.isComplete(folder) }, load: { try await Self.loadFromDisk(folder) },
            download: { _ in throw SpeakerRecognizerError.modelNotDownloaded })
    }

    init(isCached: @escaping @Sendable () -> Bool, load: @escaping Load, download: @escaping Download) {
        self.isCached = isCached
        fetch = download
        loader = OnceLoader(load)
    }

    static func isComplete(_ folder: URL) -> Bool {
        requiredFiles.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }

    /// Both bundles on the CPU. `CampPlusModels.load(from:)` puts the network on the GPU too, where Core ML plans
    /// it anew for every sentence of another length: 74 ms a sentence instead of 6, for the same print (cosine
    /// 1.000 on 148 clips, M4 Pro). It also leaves the GPU to the others.
    private static func loadFromDisk(_ folder: URL) async throws -> any VoiceEmbedding {
        ModelSource.pin()
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        func load(_ bundle: String) async throws -> MLModel {
            try await MLModel.load(
                contentsOf: folder.appendingPathComponent(bundle, isDirectory: true), configuration: configuration)
        }
        let embedder = CampPlusEmbedder(
            models: CampPlusModels(
                preprocessor: try await load(ModelNames.CampPlus.preprocessorFile),
                model: try await load(ModelNames.CampPlus.modelFile)))
        // The first prediction is slow; the first sentence must not pay for it.
        _ = try await embedder.embed(audio: [Float](repeating: 0, count: 2 * SpeakerRecognizer.minimumSamples))
        return embedder
    }

    var isModelCached: Bool { isCached() }
    var isPrepared: Bool { loader.loadedValue != nil }

    func load() async throws {
        _ = try await loader.value()
    }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await fetch(progress)
    }

    func embedding(of samples: [Float]) async throws -> [Float] {
        guard let model = loader.loadedValue else { throw SpeechModelError.notPrepared }
        return try await model.embedding(of: samples)
    }
}
