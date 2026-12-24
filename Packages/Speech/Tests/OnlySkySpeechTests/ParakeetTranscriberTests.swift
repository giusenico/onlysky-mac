import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

@Suite("ParakeetTranscriber (fake engine)")
struct ParakeetTranscriberTests {
    @Test("input shorter than 0.3 s returns an empty final transcript without calling the model")
    func shortInputSkipsModel() async throws {
        let engine = FakeRecognitionEngine()
        let transcriber = ParakeetTranscriber(engine: engine)

        let empty = try await transcriber.transcribe(samples: [])
        let short = try await transcriber.transcribe(samples: [Float](repeating: 0.1, count: 4_799))

        #expect(empty == Transcript(text: "", language: nil, isFinal: true))
        #expect(short == Transcript(text: "", language: nil, isFinal: true))
        #expect(engine.calls.isEmpty)
    }

    @Test("0.3 s or more goes to the model and comes back final, language nil when not reported")
    func normalInputUsesModel() async throws {
        let engine = FakeRecognitionEngine(text: "apri safari")
        let transcriber = ParakeetTranscriber(engine: engine)

        let transcript = try await transcriber.transcribe(samples: [Float](repeating: 0.1, count: 4_800))

        #expect(transcript == Transcript(text: "apri safari", language: nil, isFinal: true))
        #expect(engine.calls.map(\.count) == [4_800])
    }

    @Test("decodes run one at a time; a cancelled decode never reaches the model, or stops if running")
    func decodesSerializedAndCancellable() async throws {
        let gate = Gate()
        let engine = FakeRecognitionEngine(gate: gate)
        let transcriber = ParakeetTranscriber(engine: engine)
        let audio = [Float](repeating: 0.1, count: 16_000)

        let partial = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { engine.calls.count == 1 })
        let queuedEnded = Mutex(false)
        let queued = Task {
            defer { queuedEnded.withLock { $0 = true } }
            return try await transcriber.transcribe(samples: audio)
        }
        let final = Task { try await transcriber.transcribe(samples: audio) }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(engine.calls.count == 1)  // the others wait their turn

        queued.cancel()  // gave up while waiting: leaves at once, never decoded
        let left = await eventually { queuedEnded.withLock { $0 } }
        #expect(left)
        partial.cancel()  // gave up while running: stops at the next check
        gate.open()
        await #expect(throws: CancellationError.self) { try await partial.value }
        if left {  // awaited only once ended, so a regression fails instead of hanging
            await #expect(throws: CancellationError.self) { try await queued.value }
        }
        #expect(try await final.value.text == "apri safari")
        #expect(engine.calls.count == 2)
        #expect(engine.maxInFlight == 1)
    }

    @Test("cancelling a decode reaches the model through the real FluidParakeetEngine wrapper")
    func cancellationReachesTheModel() async throws {
        let decoder = FakeParakeetDecoder()
        let transcriber = ParakeetTranscriber(engine: FluidParakeetEngine(load: { decoder }))
        try await transcriber.prepare()

        let decode = Task { try await transcriber.transcribe(samples: [Float](repeating: 0.1, count: 16_000)) }
        #expect(await eventually { decoder.calls == 1 })
        decode.cancel()
        decoder.gate.open()
        await #expect(throws: CancellationError.self) { try await decode.value }
        #expect(decoder.sawCancellation)
        #expect(decoder.hints == ["it"])
    }

    @Test("a final jumps the partials not yet started and cancels the partial running")
    func finalBeforePartials() async throws {
        let gate = Gate()
        let engine = FakeRecognitionEngine(gate: gate)
        let transcriber = ParakeetTranscriber(engine: engine)
        func audio(_ seconds: Double) -> [Float] { [Float](repeating: 0.1, count: Int(seconds * 16_000)) }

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
        #expect(engine.calls.map(\.count) == [16_000, 19_200, 17_600])  // partial (cancelled), final, partial
        #expect(engine.maxInFlight == 1)
    }

    @Test("prepare forwards to the engine and isPrepared reflects it")
    func prepareForwards() async throws {
        let engine = FakeRecognitionEngine()
        let transcriber = ParakeetTranscriber(engine: engine)
        #expect(!transcriber.isPrepared)
        try await transcriber.prepare()
        #expect(engine.prepareCount == 1)
        #expect(transcriber.isPrepared)
    }

    @Test("before prepare(), transcribe throws notPrepared and never invokes the model load")
    func unpreparedNeverLoads() async throws {
        let loads = CallCounter()
        let engine = FluidParakeetEngine(load: {
            loads.increment()
            throw LoadFailure()
        })
        let transcriber = ParakeetTranscriber(engine: engine)

        await #expect(throws: SpeechModelError.notPrepared) {
            _ = try await transcriber.transcribe(samples: silence(seconds: 0.5))
        }
        #expect(loads.count == 0)
        #expect(!transcriber.isPrepared)
    }

    @Test("only prepare() invokes the model load; after a failed prepare, transcribe still does not load")
    func onlyPrepareLoads() async throws {
        let loads = CallCounter()
        let transcriber = ParakeetTranscriber(engine: FluidParakeetEngine(load: {
            loads.increment()
            throw LoadFailure()
        }))

        await #expect(throws: LoadFailure.self) { try await transcriber.prepare() }
        #expect(loads.count == 1)
        await #expect(throws: SpeechModelError.notPrepared) {
            _ = try await transcriber.transcribe(samples: silence(seconds: 0.5))
        }
        #expect(loads.count == 1)
    }

    @Test("the model cache location is FluidAudio's Parakeet v3 folder")
    func cacheLocation() {
        let path = ParakeetTranscriber.modelDirectory.path
        #expect(path.hasSuffix("FluidAudio/Models/parakeet-tdt-0.6b-v3"))
    }
}
