// Test doubles. Nothing here touches the microphone, the speakers, the network or Core ML.
import Foundation
import OnlySkyContract
import Synchronization
@testable import OnlySkySpeech

/// A latch: `wait()` suspends until `open()` is called; once open, every later `wait()` returns at once.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeNow = state.withLock { state -> Bool in
                if state.isOpen { return true }
                state.waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            let waiters = state.waiters
            state.waiters = []
            return waiters
        }
        for waiter in waiters { waiter.resume() }
    }
}

/// `SpeechTranscribing` fake. By default it returns one word per 0.1 s of audio ("w1 w2 …"), so the text
/// grows with the buffer. With a gate, every call blocks until the gate opens.
final class FakeTranscriber: SpeechTranscribing, Sendable {
    struct State {
        var calls: [[Float]] = []
        var inFlight = 0
        var maxInFlight = 0
        var prepareCount = 0
    }

    private let state = Mutex(State())
    private let gate: Gate?
    private let language: String?
    private let makeText: @Sendable ([Float]) -> String

    init(
        gate: Gate? = nil,
        language: String? = "it",
        text: @escaping @Sendable ([Float]) -> String = FakeTranscriber.oneWordPerTenthOfSecond
    ) {
        self.gate = gate
        self.language = language
        self.makeText = text
    }

    static let oneWordPerTenthOfSecond: @Sendable ([Float]) -> String = { samples in
        let words = samples.count / 1_600
        return (0..<words).map { "w\($0 + 1)" }.joined(separator: " ")
    }

    var snapshot: State { state.withLock { $0 } }

    func prepare() async throws {
        state.withLock { $0.prepareCount += 1 }
    }

    func transcribe(samples: [Float]) async throws -> Transcript {
        state.withLock { state in
            state.calls.append(samples)
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
        }
        if let gate { await gate.wait() }
        state.withLock { $0.inFlight -= 1 }
        // Engines report final transcripts; RollingTranscriber must relabel its partials.
        return Transcript(text: makeText(samples), language: language, isFinal: true)
    }
}

/// `n` samples at 16 kHz.
func silence(seconds: Double) -> [Float] {
    [Float](repeating: 0, count: Int(seconds * 16_000))
}

/// Polls `condition` until it holds or `timeout` elapses.
func eventually(timeout: Duration = .seconds(3), _ condition: @Sendable () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return condition()
}

/// Drains a finished stream.
func collect<T>(_ stream: AsyncStream<T>) async -> [T] {
    var items: [T] = []
    for await item in stream { items.append(item) }
    return items
}

// MARK: - Engine seams (internal protocols of OnlySkySpeech)

/// Fake Parakeet engine: records calls, returns a fixed text.
final class FakeRecognitionEngine: SpeechRecognitionEngine, Sendable {
    private let state = Mutex((prepareCount: 0, calls: [[Float]](), hints: [String?](), inFlight: 0, maxInFlight: 0))
    private let text: String
    private let confidence: Double?
    private let gate: Gate?
    private let prepareGate: Gate?

    /// With a gate, every call blocks until it opens, then (like FluidAudio before its encoder) throws
    /// `CancellationError` if its task was cancelled meanwhile.
    init(text: String = "apri safari", confidence: Double? = nil, gate: Gate? = nil, prepareGate: Gate? = nil) {
        self.text = text
        self.confidence = confidence
        self.gate = gate
        self.prepareGate = prepareGate
    }

    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    var prepareCount: Int { state.withLock { $0.prepareCount } }
    var calls: [[Float]] { state.withLock { $0.calls } }
    /// The decoder script hint of every call (`nil` = none).
    var hints: [String?] { state.withLock { $0.hints } }
    var isPrepared: Bool { prepareCount > 0 }

    func prepare() async throws {
        await prepareGate?.wait()
        state.withLock { $0.prepareCount += 1 }
    }

    func transcribe(_ samples: [Float], languageHint: String?) async throws -> RecognizedSpeech {
        state.withLock {
            $0.calls.append(samples)
            $0.hints.append(languageHint)
            $0.inFlight += 1
            $0.maxInFlight = max($0.maxInFlight, $0.inFlight)
        }
        defer { state.withLock { $0.inFlight -= 1 } }
        if let gate {
            await gate.wait()
            try Task.checkCancellation()
        }
        return RecognizedSpeech(text: text, language: nil, confidence: confidence)
    }
}

/// Stands in for FluidAudio's `AsrManager` behind the real `FluidParakeetEngine`: every call waits for
/// `gate`, then throws `CancellationError` (noting it) if its task was cancelled, like FluidAudio's checks.
final class FakeParakeetDecoder: ParakeetDecoding, Sendable {
    let gate = Gate()
    private let state = Mutex((calls: 0, sawCancellation: false, hints: [String?]()))

    var calls: Int { state.withLock { $0.calls } }
    var sawCancellation: Bool { state.withLock { $0.sawCancellation } }
    var hints: [String?] { state.withLock { $0.hints } }

    func decode(_ samples: [Float], languageHint: String?) async throws -> RecognizedSpeech {
        state.withLock {
            $0.calls += 1
            $0.hints.append(languageHint)
        }
        await gate.wait()
        if Task.isCancelled {
            state.withLock { $0.sawCancellation = true }
            throw CancellationError()
        }
        return RecognizedSpeech(text: "apri safari", confidence: 0.9)
    }
}

/// Fake Silero engine: returns the probabilities in order (then repeats the last), records every frame.
final class FakeVoiceActivityEngine: VoiceActivityEngine, Sendable {
    private let state = Mutex((frames: [[Float]](), resets: 0, prepareCount: 0, inFlight: 0, maxInFlight: 0))
    private let probabilities: [Float]

    init(probabilities: [Float]) { self.probabilities = probabilities }

    var frames: [[Float]] { state.withLock { $0.frames } }
    var resets: Int { state.withLock { $0.resets } }
    var prepareCount: Int { state.withLock { $0.prepareCount } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }
    var isPrepared: Bool { prepareCount > 0 }

    func prepare() async throws { state.withLock { $0.prepareCount += 1 } }

    func probability(ofFrame frame: [Float]) async throws -> Float {
        let index = state.withLock { state -> Int in
            state.frames.append(frame)
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
            return state.frames.count - 1
        }
        await Task.yield()
        state.withLock { $0.inFlight -= 1 }
        return probabilities[min(index, probabilities.count - 1)]
    }

    func reset() async { state.withLock { $0.resets += 1 } }
}

/// Fake Kokoro engine yielding fixed chunks, or failing before the first chunk.
final class FakeKokoroEngine: KokoroEngine, Sendable {
    struct Failure: Error {}
    let sampleRate: Double = 24_000
    private let state = Mutex((prepared: false, texts: [String]()))
    private let chunks: [[Float]]
    private let fails: Bool

    init(prepared: Bool = true, chunks: [[Float]] = [[0.1, 0.2], [0.3]], fails: Bool = false) {
        self.chunks = chunks
        self.fails = fails
        state.withLock { $0.prepared = prepared }
    }

    var isPrepared: Bool { state.withLock { $0.prepared } }
    var texts: [String] { state.withLock { $0.texts } }

    func prepare() async throws { state.withLock { $0.prepared = true } }

    func synthesize(_ text: String) -> AsyncThrowingStream<[Float], Error> {
        state.withLock { $0.texts.append(text) }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [Float].self)
        if fails {
            continuation.finish(throwing: Failure())
        } else {
            for chunk in chunks { continuation.yield(chunk) }
            continuation.finish()
        }
        return stream
    }
}

/// Fake audio output. With `autoComplete`, every buffer "finishes playing" as soon as it is scheduled;
/// otherwise completions are held until `stop()` (like AVAudioPlayerNode, which calls them when stopped).
final class FakePlayer: PCMPlaying, Sendable {
    private struct State {
        var scheduled: [[Float]] = []
        var pending: [@Sendable () -> Void] = []
        var stopCount = 0
    }

    private let state = Mutex(State())
    private let autoComplete: Bool

    init(autoComplete: Bool) { self.autoComplete = autoComplete }

    var scheduled: [[Float]] { state.withLock { $0.scheduled } }
    var stopCount: Int { state.withLock { $0.stopCount } }

    func schedule(_ samples: [Float], sampleRate: Double, onPlayed: @escaping @Sendable () -> Void) throws {
        state.withLock { state in
            state.scheduled.append(samples)
            if !autoComplete { state.pending.append(onPlayed) }
        }
        if autoComplete { onPlayed() }
    }

    func stop() {
        let pending = state.withLock { state -> [@Sendable () -> Void] in
            state.stopCount += 1
            let pending = state.pending
            state.pending = []
            return pending
        }
        for completion in pending { completion() }
    }
}

/// Fake system voice. `start` returns at once; the returned signal fires immediately, or, with
/// `blocksUntilStopped`, only when `stop()` (or a newer `start`) interrupts it.
final class FakeSpeaker: InterruptibleSpeaker, Sendable {
    private let state = Mutex((texts: [String](), stopCount: 0, active: [OneShotSignal]()))
    private let blocksUntilStopped: Bool

    init(blocksUntilStopped: Bool = false) { self.blocksUntilStopped = blocksUntilStopped }

    var texts: [String] { state.withLock { $0.texts } }
    var stopCount: Int { state.withLock { $0.stopCount } }
    var isSpeaking: Bool { state.withLock { !$0.active.isEmpty } }

    func start(_ text: String) -> OneShotSignal {
        let signal = OneShotSignal()
        let interrupted = state.withLock { state -> [OneShotSignal] in
            state.texts.append(text)
            let interrupted = state.active
            state.active = blocksUntilStopped ? [signal] : []
            return interrupted
        }
        for old in interrupted { old.fire() }
        if !blocksUntilStopped { signal.fire() }
        return signal
    }

    func stop() {
        let active = state.withLock { state -> [OneShotSignal] in
            state.stopCount += 1
            let active = state.active
            state.active = []
            return active
        }
        for signal in active { signal.fire() }
    }
}

/// Awaits `task` but fails instead of hanging if it takes longer than `timeout`.
func finishes<T: Sendable>(_ task: Task<T, Never>, within timeout: Duration = .seconds(3)) async -> Bool {
    let done = Mutex(false)
    let waiter = Task {
        _ = await task.value
        done.withLock { $0 = true }
    }
    let finished = await eventually(timeout: timeout) { done.withLock { $0 } }
    waiter.cancel()
    return finished
}

/// Counts calls (for example to a model-loading closure that must never run).
final class CallCounter: Sendable {
    private let value = Mutex(0)
    var count: Int { value.withLock { $0 } }
    func increment() { value.withLock { $0 += 1 } }
}

struct LoadFailure: Error {}

/// Injected sleeper: records every requested duration and returns only when `gate` opens.
final class ManualSleeper: Sendable {
    let gate = Gate()
    private let requests = Mutex<[Duration]>([])

    var requested: [Duration] { requests.withLock { $0 } }

    func sleep(_ duration: Duration) async throws {
        requests.withLock { $0.append(duration) }
        await gate.wait()
    }
}

// MARK: - Continuous listening

/// Fake microphone with `MicrophoneCapture`'s ownership rule: a new `start()` ends the previous stream.
/// Audio is pushed by the test with `feed`; nothing touches a real device.
final class FakeAudioCapture: AudioCapturing, Sendable {
    struct StartFailure: Error {}

    private struct State {
        var continuation: AsyncStream<[Float]>.Continuation?
        var startCount = 0
        var stopCount = 0
        var failNextStart = false
    }

    private let state = Mutex(State())

    var startCount: Int { state.withLock { $0.startCount } }
    var stopCount: Int { state.withLock { $0.stopCount } }
    var isCapturing: Bool { state.withLock { $0.continuation != nil } }

    func failNextStart() { state.withLock { $0.failNextStart = true } }

    func start() throws -> AsyncStream<[Float]> {
        try state.withLock { state in
            if state.failNextStart {
                state.failNextStart = false
                throw StartFailure()
            }
            state.continuation?.finish()
            let (stream, continuation) = AsyncStream<[Float]>.makeStream()
            state.continuation = continuation
            state.startCount += 1
            return stream
        }
    }

    func stop() {
        let continuation = state.withLock { state -> AsyncStream<[Float]>.Continuation? in
            state.stopCount += 1
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }

    /// Delivers `samples` in 40 ms chunks (640 samples), like the microphone.
    func feed(_ samples: [Float], chunk: Int = 640) {
        guard let continuation = state.withLock({ $0.continuation }) else { return }
        var start = 0
        while start < samples.count {
            let end = min(start + chunk, samples.count)
            continuation.yield(Array(samples[start..<end]))
            start = end
        }
    }

    /// The stream ends without `stop()` (input device changed, or another owner took the microphone).
    func endUnexpectedly() {
        let continuation = state.withLock { state -> AsyncStream<[Float]>.Continuation? in
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.finish()
    }
}

/// Fake Silero: a frame's speech probability is its largest absolute sample, so synthetic audio states its
/// own probability (0.9 = clear speech, 0.01 = room silence).
final class FakeFrameVAD: VoiceActivityEngine, Sendable {
    private let state = Mutex((prepared: false, prepareCount: 0, resets: 0, frames: 0))

    init(prepared: Bool = true) { state.withLock { $0.prepared = prepared } }

    var isPrepared: Bool { state.withLock { $0.prepared } }
    var prepareCount: Int { state.withLock { $0.prepareCount } }
    var resets: Int { state.withLock { $0.resets } }
    var framesSeen: Int { state.withLock { $0.frames } }

    func prepare() async throws {
        state.withLock {
            $0.prepareCount += 1
            $0.prepared = true
        }
    }

    func probability(ofFrame frame: [Float]) async throws -> Float {
        state.withLock { $0.frames += 1 }
        return frame.map(abs).max() ?? 0
    }

    func reset() async { state.withLock { $0.resets += 1 } }
}

/// Reads a segment stream in the background so tests can check what arrived before `stop()`.
final class SegmentCollector: Sendable {
    private final class Store: Sendable {
        let state = Mutex((segments: [SpeechSegment](), finished: false))
    }

    private let store: Store
    private let task: Task<Void, Never>

    init(_ stream: AsyncStream<SpeechSegment>) {
        let store = Store()
        self.store = store
        task = Task {
            for await segment in stream { store.state.withLock { $0.segments.append(segment) } }
            store.state.withLock { $0.finished = true }
        }
    }

    var segments: [SpeechSegment] { store.state.withLock { $0.segments } }
    var isFinished: Bool { store.state.withLock { $0.finished } }
}

/// `count` model frames (4096 samples, 256 ms) of a constant `level`.
func frames(_ count: Int, _ level: Float) -> [Float] {
    [Float](repeating: level, count: count * 4_096)
}

/// Fake model disk + loader: records whether a download or a cache load was requested. A download puts
/// the model on disk, like FluidAudio's cache.
final class FakeModelDisk: Sendable {
    private let state = Mutex((cached: false, downloads: 0, cacheLoads: 0, loadsSoFar: 0))

    init(cached: Bool) { state.withLock { $0.cached = cached } }

    var isCached: Bool { state.withLock { $0.cached } }
    var downloads: Int { state.withLock { $0.downloads } }
    var cacheLoads: Int { state.withLock { $0.cacheLoads } }

    /// A fresh "process": a new model object (nothing loaded) over this same disk.
    func makeModel() -> LocalFirstModel<Int> {
        LocalFirstModel(
            isCached: { self.isCached },
            loadFromCache: {
                self.state.withLock { state -> Int in
                    state.cacheLoads += 1
                    state.loadsSoFar += 1
                    return state.loadsSoFar
                }
            },
            download: {
                self.state.withLock { state -> Int in
                    state.downloads += 1
                    state.cached = true
                    state.loadsSoFar += 1
                    return state.loadsSoFar
                }
            })
    }
}

/// A VAD engine whose model comes from a `LocalFirstModel`, like `FluidSileroEngine`: `prepare()` is the
/// explicit path (may download), `isPrepared` means loaded. Frames score like `FakeFrameVAD`.
final class ModelBackedFakeVAD: VoiceActivityEngine, Sendable {
    private let model: LocalFirstModel<Int>

    init(model: LocalFirstModel<Int>) { self.model = model }

    var isPrepared: Bool { model.loadedValue != nil }
    func prepare() async throws { _ = try await model.prepare() }
    func probability(ofFrame frame: [Float]) async throws -> Float { frame.map(abs).max() ?? 0 }
    func reset() async {}
}
