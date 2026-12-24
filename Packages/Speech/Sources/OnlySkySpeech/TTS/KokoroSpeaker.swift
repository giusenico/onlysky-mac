import FluidAudio
import Foundation
import OnlySkyContract
import Synchronization

/// Text-to-speech with Kokoro-82M (FluidAudio's ANE pipeline) for English and the macOS system voice for
/// Italian.
///
/// FluidAudio 0.18.7 ships Kokoro text frontends for English, Spanish, French, Mandarin and Japanese only:
/// the `if_sara` / `im_nicola` voice packs exist, but with no Italian frontend they would read Italian text
/// with English phonemes. So each utterance goes through `SpeechLanguage.detect`: English is synthesized
/// by Kokoro (voice `af_heart` by default) and streamed to the speakers chunk by chunk; Italian is spoken
/// by `SystemSpeaker` with an `it-IT` voice. If Kokoro fails before producing audio, the system voice
/// says the text instead.
///
/// Models: `prepare()` downloads (first run) and loads Kokoro once. FluidAudio caches the Core ML chain in
/// `~/.cache/fluidaudio/Models/kokoro-82m-coreml/ANE` and its English G2P assets in
/// `~/.cache/fluidaudio/Models/kokoro`. Until `prepare()` has completed, English is spoken by the system
/// voice too: `speak` never loads models.
///
/// `speak` returns when playback ends or `stop()` is called, and never later than the audio's duration plus
/// `playbackMargin` (2 s) after synthesis ends, even if the output device changes mid-utterance and the
/// player's callbacks are lost. `stop()` interrupts at once. A newer `speak`
/// interrupts the one in progress, which returns before the new one starts. Nothing is written to disk.
public final class KokoroSpeaker: SpeechSynthesizing, SpeechPreparing {
    /// The voice pack that ships pre-converted with FluidAudio's English Kokoro bundle.
    public static let defaultEnglishVoice = KokoroAneConstants.defaultVoice

    private let engine: KokoroEngine
    private let player: PCMPlaying
    private let fallback: InterruptibleSpeaker
    private let current = Mutex<Utterance?>(nil)
    private let sleep: Sleeper

    typealias Sleeper = @Sendable (Duration) async throws -> Void

    /// Extra time allowed beyond the scheduled audio's duration before playback is declared stuck.
    static let playbackMargin: Duration = .seconds(2)

    /// - Parameters:
    ///   - englishVoice: a Kokoro v1.0 English voice id (see `KokoroAneConstants.englishVoices`).
    ///   - speed: speaking rate, 1.0 = natural.
    public convenience init(englishVoice: String = KokoroSpeaker.defaultEnglishVoice, speed: Float = 1.0) {
        self.init(
            engine: FluidKokoroEngine(voice: englishVoice, speed: speed),
            player: AVPCMPlayer(),
            fallback: SystemSpeaker())
    }

    init(
        engine: KokoroEngine, player: PCMPlaying, fallback: InterruptibleSpeaker,
        sleep: @escaping Sleeper = { try await Task.sleep(for: $0) }
    ) {
        self.engine = engine
        self.player = player
        self.fallback = fallback
        self.sleep = sleep
    }

    public var isPrepared: Bool { engine.isPrepared }

    /// Downloads (first run) and loads Kokoro once. Idempotent; concurrent calls share one load.
    public func prepare() async throws {
        try await engine.prepare()
    }

    public func speak(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let utterance = Utterance()
        let previous = current.withLock { current -> Utterance? in
            let previous = current
            current = utterance
            return previous
        }
        if let previous {
            interrupt(previous)
            await previous.finished.wait()
        }
        defer {
            current.withLock { if $0 === utterance { $0 = nil } }
            utterance.finished.fire()
        }
        guard !utterance.isCancelled else { return }  // stop() arrived while waiting for the previous one

        if SpeechLanguage.detect(text) == .english, engine.isPrepared {
            if await speakWithKokoro(text, utterance) { return }
        }
        // Italian, Kokoro not prepared, or Kokoro failed before any audio. The check and the start are
        // atomic with respect to stop(), so a stop can never be lost in between.
        guard let spoken = utterance.startIfActive({ fallback.start(text) }) else { return }
        await spoken.wait()
    }

    public func stop() {
        current.withLock { $0 }?.cancel()
        player.stop()
        fallback.stop()
    }

    private func interrupt(_ utterance: Utterance) {
        guard !utterance.finished.isFired else { return }
        utterance.cancel()
        player.stop()
        fallback.stop()
    }

    /// Streams Kokoro chunks to the player as they are synthesized and waits for playback to end.
    /// Returns `false` only if Kokoro produced no audio and the utterance was not stopped.
    private func speakWithKokoro(_ text: String, _ utterance: Utterance) async -> Bool {
        let engine = self.engine
        let player = self.player
        let synthesis = Task { () -> Int in
            var scheduledSamples = 0
            var scheduledAny = false
            do {
                for try await samples in engine.synthesize(text) {
                    guard utterance.beginChunk() else { break }
                    do {
                        try player.schedule(samples, sampleRate: engine.sampleRate) { utterance.chunkPlayed() }
                        scheduledSamples += samples.count
                        scheduledAny = true
                    } catch {
                        utterance.chunkPlayed()
                        speechLog.error(
                            "Kokoro chunk could not be scheduled (\(String(reflecting: type(of: error)), privacy: .public)): \(String(describing: error), privacy: .private)")
                        break
                    }
                    // stop() may have run between beginChunk() and schedule(). Speaks are serialized, so
                    // stopping again can only drop this utterance's audio.
                    if utterance.isCancelled { player.stop() }
                }
            } catch {
                // What was scheduled still plays; with nothing scheduled the caller falls back to the system
                // voice. The description may quote the text, so it stays private.
                speechLog.error(
                    "Kokoro synthesis failed (\(String(reflecting: type(of: error)), privacy: .public)): \(String(describing: error), privacy: .private)")
            }
            utterance.synthesisEnded()
            return scheduledAny ? max(scheduledSamples, 1) : 0
        }
        utterance.attach(synthesis)
        let scheduledSamples = await synthesis.value
        await waitForPlayback(utterance, scheduledSamples: scheduledSamples)
        return scheduledSamples > 0 || utterance.isCancelled
    }

    /// Waits for `playbackDone`, but no longer than the scheduled audio's duration plus `playbackMargin`.
    /// "Played" callbacks may never arrive (for example after an output-device change); on expiry the player
    /// is stopped, which flushes them, and `speak` returns.
    private func waitForPlayback(_ utterance: Utterance, scheduledSamples: Int) async {
        guard !utterance.playbackDone.isFired else { return }
        let limit = Self.playbackLimit(samples: scheduledSamples, sampleRate: engine.sampleRate)
        let player = self.player
        let sleep = self.sleep
        let watchdog = PlaybackWatchdog()
        let timer = Task {
            do { try await sleep(limit) } catch { return }
            guard !Task.isCancelled, watchdog.claimExpiry() else { return }
            speechLog.error(
                "Kokoro playback not finished \(limit.components.seconds, privacy: .public) s after scheduling; stopping the player")
            player.stop()
            utterance.playbackDone.fire()
            watchdog.expiryFinished()
        }
        await utterance.playbackDone.wait()
        timer.cancel()
        await watchdog.disarm()
    }

    /// Duration of `samples` at `sampleRate` (rounded up to the millisecond) plus `playbackMargin`.
    static func playbackLimit(samples: Int, sampleRate: Double) -> Duration {
        let milliseconds = (Double(samples) / sampleRate * 1_000).rounded(.up)
        return .milliseconds(Int(milliseconds)) + playbackMargin
    }
}

/// Makes a playback-deadline expiry and normal completion mutually exclusive, so an expiry that fires just
/// as playback ends can never stop the *next* utterance's audio: `speak` does not return while an expiry is
/// still stopping the player.
final class PlaybackWatchdog: Sendable {
    private enum Phase { case armed, expiring, disarmed }
    private let phase = Mutex(Phase.armed)
    private let expired = OneShotSignal()

    /// `true` if the deadline wins (the watchdog must stop the player, then call `expiryFinished()`).
    func claimExpiry() -> Bool {
        phase.withLock { phase in
            guard case .armed = phase else { return false }
            phase = .expiring
            return true
        }
    }

    func expiryFinished() { expired.fire() }

    /// Disarms the deadline; if an expiry is already under way, waits for it to finish.
    func disarm() async {
        let expiring = phase.withLock { phase -> Bool in
            switch phase {
            case .armed:
                phase = .disarmed
                return false
            case .expiring:
                return true
            case .disarmed:
                return false
            }
        }
        if expiring { await expired.wait() }
    }
}

/// Bookkeeping for one `speak` call.
final class Utterance: Sendable {
    private struct State {
        var cancelled = false
        var scheduled = 0
        var played = 0
        var synthesisEnded = false
        var synthesis: Task<Int, Never>?
    }

    private let state = Mutex(State())
    /// Fires when every scheduled chunk has played after synthesis ended, or on cancel.
    let playbackDone = OneShotSignal()
    /// Fires when the owning `speak` call returns.
    let finished = OneShotSignal()

    var isCancelled: Bool { state.withLock { $0.cancelled } }

    func cancel() {
        let synthesis = state.withLock { state -> Task<Int, Never>? in
            state.cancelled = true
            return state.synthesis
        }
        synthesis?.cancel()
        playbackDone.fire()
    }

    func attach(_ synthesis: Task<Int, Never>) {
        let cancelled = state.withLock { state -> Bool in
            state.synthesis = synthesis
            return state.cancelled
        }
        if cancelled { synthesis.cancel() }
    }

    /// Counts a chunk about to be scheduled; `false` if the utterance was cancelled.
    func beginChunk() -> Bool {
        state.withLock { state in
            guard !state.cancelled else { return false }
            state.scheduled += 1
            return true
        }
    }

    func chunkPlayed() {
        let done = state.withLock { state -> Bool in
            state.played += 1
            return state.synthesisEnded && state.played >= state.scheduled
        }
        if done { playbackDone.fire() }
    }

    func synthesisEnded() {
        let done = state.withLock { state -> Bool in
            state.synthesisEnded = true
            return state.played >= state.scheduled
        }
        if done { playbackDone.fire() }
    }

    /// Runs `start` unless cancelled, atomically with respect to `cancel()`.
    func startIfActive(_ start: () -> OneShotSignal) -> OneShotSignal? {
        state.withLock { state in state.cancelled ? nil : start() }
    }
}

// MARK: - Engine seam

/// The model behind `KokoroSpeaker`; faked in tests.
protocol KokoroEngine: Sendable {
    var sampleRate: Double { get }
    var isPrepared: Bool { get }
    func prepare() async throws
    /// English text → mono Float32 chunks at `sampleRate`, each delivered as soon as it is synthesized.
    func synthesize(_ text: String) -> AsyncThrowingStream<[Float], Error>
}

/// FluidAudio `KokoroAneManager`, English variant, default (legacy) runtime.
final class FluidKokoroEngine: KokoroEngine {
    let sampleRate = Double(KokoroAneConstants.sampleRate)
    private let voice: String
    private let speed: Float
    private let loader: OnceLoader<KokoroAneManager>

    init(voice: String, speed: Float) {
        self.voice = voice
        self.speed = speed
        loader = OnceLoader {
            ModelSource.pin()
            let manager = KokoroAneManager(variant: .english, defaultVoice: voice)
            try await manager.initialize()
            return manager
        }
    }

    var isPrepared: Bool { loader.loadedValue != nil }

    func prepare() async throws {
        _ = try await loader.value()
    }

    func synthesize(_ text: String) -> AsyncThrowingStream<[Float], Error> {
        guard let manager = loader.loadedValue else {
            return AsyncThrowingStream { $0.finish(throwing: SpeechModelError.notPrepared) }
        }
        let source = manager.synthesizeStreaming(text: text, voice: voice, speed: speed)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await chunk in source { continuation.yield(chunk.samples) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
