@preconcurrency import CoreML
import FluidAudio
import Foundation
import Synchronization

/// Voice activity detection with Silero VAD v6 (Core ML, via FluidAudio).
///
/// Feed 16 kHz mono chunks of any size (for example the microphone's 40 ms blocks). The model consumes
/// fixed frames of `frameSamples` = 4096 samples (256 ms); chunks are buffered internally and every
/// complete frame is run in order, carrying the model's recurrent state across frames. The returned value
/// is the speech probability (0…1) of the most recent complete frame, or of the previous one if this chunk
/// did not complete a frame (0 before the first frame). A new probability therefore arrives every 256 ms.
///
/// Calls are serialized, so frames reach the stateful model in call order. Call `reset()` between
/// utterances. FluidAudio's own speech threshold is `defaultSpeechThreshold` (0.85).
///
/// Models: loaded once per process and shared by every `SileroVAD` and `VADContinuousListener` (each keeps
/// its own recurrent state). Source: Hugging Face `FluidInference/silero-vad-coreml`, bundle
/// `silero-vad-unified-256ms-v6.2.1.mlmodelc`, cached in `~/Library/Application Support/FluidAudio/Models/silero-vad`
/// (`SileroVAD.modelDirectory`). Only an explicit `prepare()` (here or on `VADContinuousListener`) may
/// download it; `ParakeetTranscriber.prepare()` loads it only if it is already on disk. `speechProbability`
/// never loads anything: until the model is loaded, a call that completes a frame throws
/// `SpeechModelError.notPrepared`.
public final class SileroVAD: SpeechPreparing {
    /// Samples per model frame: 4096 = 256 ms at 16 kHz (`VadManager.chunkSize`).
    public static let frameSamples = VadManager.chunkSize

    /// FluidAudio's default probability threshold for "speech".
    public static var defaultSpeechThreshold: Float { VadConfig.default.defaultThreshold }

    /// Where FluidAudio caches the Silero Core ML bundle.
    public static var modelDirectory: URL { MLModelConfigurationUtils.defaultModelsDirectory(for: .vad) }

    /// `true` if the Silero bundle is on disk (checks files only; loads nothing).
    public static var isModelCached: Bool {
        let bundle = modelDirectory.appendingPathComponent(ModelNames.VAD.sileroVadFile, isDirectory: true)
        return FileManager.default.fileExists(atPath: bundle.appendingPathComponent("coremldata.bin").path)
    }

    private struct Pending {
        var buffer: [Float] = []
        var lastProbability: Float = 0
    }

    private let engine: VoiceActivityEngine
    private let queue = AsyncSerialQueue()
    private let pending = Mutex(Pending())

    public convenience init() {
        self.init(engine: FluidSileroEngine())
    }

    init(engine: VoiceActivityEngine) {
        self.engine = engine
    }

    public var isPrepared: Bool { engine.isPrepared }

    public func prepare() async throws {
        try await engine.prepare()
    }

    /// Speech probability of the latest complete 256 ms frame. See the type's documentation.
    public func speechProbability(_ chunk: [Float]) async throws -> Float {
        try await queue.run { [self] in
            let frames = pending.withLock { pending -> [[Float]] in
                pending.buffer.append(contentsOf: chunk)
                var frames: [[Float]] = []
                var start = 0
                while pending.buffer.count - start >= Self.frameSamples {
                    frames.append(Array(pending.buffer[start..<(start + Self.frameSamples)]))
                    start += Self.frameSamples
                }
                pending.buffer.removeFirst(start)
                return frames
            }
            guard !frames.isEmpty else { return pending.withLock { $0.lastProbability } }
            var probability: Float = 0
            for frame in frames {
                probability = try await engine.probability(ofFrame: frame)
            }
            pending.withLock { $0.lastProbability = probability }
            return probability
        }
    }

    /// Drops buffered audio and the model's recurrent state, for a new utterance.
    public func reset() async {
        _ = try? await queue.run { [self] in
            pending.withLock { $0 = Pending() }
            await engine.reset()
        }
    }
}

// MARK: - Engine seam

/// The model behind `SileroVAD`; faked in tests.
protocol VoiceActivityEngine: Sendable {
    var isPrepared: Bool { get }
    func prepare() async throws
    /// Probability for one frame of exactly `SileroVAD.frameSamples` samples. Stateful across calls.
    /// Throws `SpeechModelError.notPrepared` before `prepare()`; never loads.
    func probability(ofFrame frame: [Float]) async throws -> Float
    func reset() async
    /// Loads the model again from disk, never from the network: the one in use keeps failing. If it cannot, that one stays.
    func reload() async
}

extension VoiceActivityEngine {
    func reload() async {}
}

/// FluidAudio `VadManager` (Silero v6.2.1, 256 ms unified model) with its streaming state.
final class FluidSileroEngine: VoiceActivityEngine {
    typealias Load = @Sendable () async throws -> VadManager

    /// The process-wide model. `ParakeetTranscriber.prepare()` uses `loadIfCached()` (disk only, never the
    /// network); `prepare()` here, the explicit path, may download it on first use.
    static let sharedModel = LocalFirstModel<VadManager>(
        isCached: { SileroVAD.isModelCached },
        loadFromCache: { try await FluidSileroEngine.loadFromDisk() },
        download: {
            ModelSource.pin()
            return try await VadManager(config: .default)
        })

    private let model: LocalFirstModel<VadManager>
    private let streamState = Mutex(VadStreamState.initial())

    /// Uses the shared model.
    init() {
        model = Self.sharedModel
    }

    /// Uses its own model from `load` (tests).
    init(load: @escaping Load) {
        model = LocalFirstModel(isCached: { false }, loadFromCache: load, download: load)
    }

    var isPrepared: Bool { model.loadedValue != nil }

    /// Explicit preparation: loads from disk, or downloads first if the model is missing.
    func prepare() async throws {
        _ = try await model.prepare()
    }

    /// FluidAudio's documented download-free path: the compiled bundle straight from the cache folder.
    static func loadFromDisk() async throws -> VadManager {
        ModelSource.pin()
        let bundle = SileroVAD.modelDirectory.appendingPathComponent(ModelNames.VAD.sileroVadFile, isDirectory: true)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = VadConfig.default.computeUnits
        let model = try await MLModel.load(contentsOf: bundle, configuration: configuration)
        return VadManager(config: .default, vadModel: model)
    }

    func probability(ofFrame frame: [Float]) async throws -> Float {
        guard let manager = model.loadedValue else { throw SpeechModelError.notPrepared }
        let state = streamState.withLock { $0 }
        let result = try await manager.processStreamingChunk(frame, state: state)
        streamState.withLock { $0 = result.state }
        return result.probability
    }

    func reset() async {
        streamState.withLock { $0 = VadStreamState.initial() }
    }

    func reload() async {
        do {
            guard try await model.reloadIfCached() else { return }
            speechLog.info("VAD model loaded again")
        } catch {
            speechLog.error("VAD model could not be loaded again (\(String(reflecting: type(of: error)), privacy: .public))")
        }
        await reset()
    }
}
