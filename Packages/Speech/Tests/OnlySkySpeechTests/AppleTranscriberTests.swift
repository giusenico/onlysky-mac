import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

@Suite("AppleTranscriber (fake engine)")
struct AppleTranscriberTests {
    private func audio(_ seconds: Double) -> [Float] { [Float](repeating: 0.1, count: Int(seconds * 16_000)) }

    @Test("before prepare(), transcribe throws notPrepared and never reaches the recogniser")
    func unpreparedNeverRecognizes() async throws {
        let engine = FakeAppleSpeechEngine()
        let transcriber = AppleTranscriber(engine: engine)

        await #expect(throws: SpeechModelError.notPrepared) { try await transcriber.transcribe(samples: audio(0.5)) }
        #expect(engine.calls.isEmpty)
        #expect(!transcriber.isPrepared)
    }

    @Test("prepare() warms the recogniser up once, for the chosen locale; repeated and concurrent calls share it")
    func prepareWarmsUpOnce() async throws {
        let engine = FakeAppleSpeechEngine()
        let transcriber = AppleTranscriber(locale: Locale(identifier: "it-IT"), engine: engine)

        async let first: Void = transcriber.prepare()
        async let second: Void = transcriber.prepare()
        _ = try await (first, second)
        try await transcriber.prepare()

        #expect(transcriber.isPrepared)
        #expect(engine.calls.count == 1)
        #expect(engine.calls.first?.locale == "it-IT")
        #expect(engine.calls.first?.samples.allSatisfy { $0 == 0 } == true)  // silence, never the owner's voice
    }

    @Test("a locale that is not installed fails prepare() without touching the recogniser; prepare() can be retried")
    func notInstalled() async throws {
        let engine = FakeAppleSpeechEngine(installed: false)
        let transcriber = AppleTranscriber(locale: Locale(identifier: "it-IT"), engine: engine)

        await #expect(throws: AppleTranscriberError.localeNotInstalled("it-IT")) { try await transcriber.prepare() }
        #expect(engine.calls.isEmpty)
        #expect(!transcriber.isPrepared)
        await #expect(throws: SpeechModelError.notPrepared) { try await transcriber.transcribe(samples: audio(0.5)) }

        engine.setInstalled(true)
        try await transcriber.prepare()
        #expect(transcriber.isPrepared)
    }

    @Test("a warm-up that fails leaves the transcriber unprepared, so the app can stay with the other engine")
    func warmUpFailure() async throws {
        let engine = FakeAppleSpeechEngine(failure: LoadFailure())
        let transcriber = AppleTranscriber(engine: engine)
        await #expect(throws: LoadFailure.self) { try await transcriber.prepare() }
        #expect(!transcriber.isPrepared)
    }

    @Test("prepare() also loads the VAD model; a VAD failure does not fail it")
    func auxiliaryModel() async throws {
        let loads = CallCounter()
        let transcriber = AppleTranscriber(engine: FakeAppleSpeechEngine(), alsoPrepare: { loads.increment() })
        try await transcriber.prepare()
        #expect(loads.count == 1)

        let failing = AppleTranscriber(engine: FakeAppleSpeechEngine(), alsoPrepare: { throw LoadFailure() })
        try await failing.prepare()
        #expect(failing.isPrepared)
    }

    @Test("input shorter than 0.3 s returns an empty final transcript without the recogniser")
    func shortInput() async throws {
        let (engine, transcriber) = try await prepared()
        let short = try await transcriber.transcribe(samples: [Float](repeating: 0.1, count: 4_799))
        #expect(short == Transcript(text: "", language: nil, isFinal: true))
        #expect(engine.calls.isEmpty)
    }

    @Test("the text comes back trimmed and final; the language is not claimed, because it is never detected")
    func result() async throws {
        let (engine, transcriber) = try await prepared(text: " Chiudi pure \n")
        let checked = try await transcriber.transcribeChecked(samples: audio(0.3))

        #expect(checked.transcript == Transcript(text: "Chiudi pure", language: nil, isFinal: true))
        #expect(checked.originalText == "Chiudi pure")
        #expect(!checked.scriptMismatch)
        #expect(transcriber.expectedLanguages == ["it"])
        #expect(engine.calls.map(\.samples.count) == [4_800])
    }

    @Test("contextual strings are read again at every decode and never exceed the framework's 100")
    func contextualStrings() async throws {
        let names = Mutex(["Claude"])
        let engine = FakeAppleSpeechEngine()
        let transcriber = AppleTranscriber(engine: engine, contextualStrings: { names.withLock { $0 } })
        try await transcriber.prepare()

        _ = try await transcriber.transcribe(samples: audio(0.5))
        names.withLock { $0 = (0..<150).map { "App \($0)" } }
        _ = try await transcriber.transcribe(samples: audio(0.5))

        #expect(engine.calls.dropFirst().map(\.contextualStrings.count) == [1, 100])
        #expect(engine.calls.dropFirst().first?.contextualStrings == ["Claude"])
        #expect(engine.calls.last?.contextualStrings.first == "App 0")
    }

    @Test("a final jumps the partials not yet started and cancels the partial running")
    func finalBeforePartials() async throws {
        let gate = Gate()
        let (engine, transcriber) = try await prepared(gate: gate)

        let running = Task { try await transcriber.transcribePartialChecked(samples: audio(1.0)) }
        #expect(await eventually { engine.calls.count == 1 })
        let waiting = Task { try await transcriber.transcribePartialChecked(samples: audio(1.1)) }
        try? await Task.sleep(for: .milliseconds(10))
        let final = Task { try await transcriber.transcribeChecked(samples: audio(1.2)) }
        try? await Task.sleep(for: .milliseconds(10))
        gate.open()

        await #expect(throws: CancellationError.self) { try await running.value }
        #expect(try await final.value.transcript.text == "apri safari")
        #expect(try await waiting.value.transcript.text == "apri safari")
        #expect(engine.calls.map(\.samples.count) == [16_000, 19_200, 17_600])  // partial (cancelled), final, partial
        #expect(engine.maxInFlight == 1)
    }

    @Test("the listener decodes its partials in the low lane")
    func listenerUsesTheLowLane() {
        let transcriber: any SpeechTranscribing = AppleTranscriber(engine: FakeAppleSpeechEngine())
        #expect(transcriber is any PartialTranscribing)
        #expect(transcriber is any SpeechPreparing)
    }

    @Test("samples become 16-bit integers: full scale kept, anything beyond it clipped, never wrapped")
    func sampleConversion() {
        #expect(SystemAppleSpeechEngine.pcm16([0, 0.5, 1, -1, 1.7, -3]) == [0, 16_383, 32_767, -32_767, 32_767, -32_767])
        #expect(SystemAppleSpeechEngine.pcm16([.nan]) == [0])
    }

    /// A prepared transcriber whose engine has forgotten the warm-up call.
    private func prepared(
        text: String = "apri safari", gate: Gate? = nil
    ) async throws -> (FakeAppleSpeechEngine, AppleTranscriber) {
        let engine = FakeAppleSpeechEngine(text: text)
        let transcriber = AppleTranscriber(engine: engine)
        try await transcriber.prepare()
        engine.reset(gate: gate)
        return (engine, transcriber)
    }
}

/// Fake macOS recogniser: records every call and returns a fixed text. With a gate, every call blocks until
/// it opens, then throws `CancellationError` if its task was cancelled meanwhile.
final class FakeAppleSpeechEngine: AppleSpeechEngine, Sendable {
    struct Call: Sendable {
        let samples: [Float]
        let locale: String
        let contextualStrings: [String]
    }

    private struct State {
        var installed: Bool
        var gate: Gate?
        var calls: [Call] = []
        var inFlight = 0
        var maxInFlight = 0
    }

    private let state: Mutex<State>
    private let text: String
    private let failure: (any Error)?

    init(text: String = "apri safari", installed: Bool = true, failure: (any Error)? = nil) {
        self.text = text
        self.failure = failure
        state = Mutex(State(installed: installed))
    }

    var calls: [Call] { state.withLock { $0.calls } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    func setInstalled(_ installed: Bool) { state.withLock { $0.installed = installed } }

    func reset(gate: Gate?) {
        state.withLock {
            $0.calls = []
            $0.gate = gate
        }
    }

    func isInstalled(_ locale: Locale) async -> Bool { state.withLock { $0.installed } }

    func recognize(_ samples: [Float], locale: Locale, contextualStrings: [String]) async throws -> String {
        let gate = state.withLock { state -> Gate? in
            state.calls.append(
                Call(samples: samples, locale: locale.identifier(.bcp47), contextualStrings: contextualStrings))
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
            return state.gate
        }
        defer { state.withLock { $0.inFlight -= 1 } }
        if let gate {
            await gate.wait()
            try Task.checkCancellation()
        }
        if let failure { throw failure }
        return text
    }
}
