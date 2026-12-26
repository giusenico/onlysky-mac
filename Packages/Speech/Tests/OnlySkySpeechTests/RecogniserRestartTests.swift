// A recogniser that hangs or keeps failing is replaced: the decodes in the old one end with an error, the next ones go to the new one.
// Fake engines; the real one is loaded only from disk (`FluidParakeetEngine.loadFromDisk`).
import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

@Suite("The recogniser is replaced")
struct RecogniserRestartTests {
    private let second = silence(seconds: 1)

    /// A Parakeet whose engines are handed out in order: the first is in use, the others come with each restart.
    private func transcriber(_ engines: [FakeRecognitionEngine]) -> (ParakeetTranscriber, Made) {
        let made = Made()
        return (ParakeetTranscriber(engine: engines[0], freshEngine: {
            let index = made.next()
            return index < engines.count ? engines[index] : nil
        }), made)
    }

    /// How many new engines were asked for.
    private final class Made: Sendable {
        private let state = Mutex(0)
        var count: Int { state.withLock { $0 } }
        func next() -> Int {
            state.withLock { count in
                count += 1
                return count
            }
        }
    }

    @Test("Hung and deaf to its cancellation: a restart ends the decode under way and the ones waiting; the next goes to the new engine")
    func hung() async throws {
        let stuck = Gate()
        let (old, new) = (FakeRecognitionEngine(text: "vecchio", gate: stuck), FakeRecognitionEngine(text: "fermati"))
        let (transcriber, _) = transcriber([old, new])
        try await transcriber.prepare()
        let samples = second
        let running = Task { try await transcriber.transcribe(samples: samples) }
        #expect(await eventually { old.calls.count == 1 })
        let waiting = Task { try await transcriber.transcribePartialChecked(samples: samples) }
        #expect(await eventually { transcriber.decodesUnderWay == 2 })

        try await transcriber.restart()
        await #expect(throws: SpeechModelError.replaced) { try await running.value }
        await #expect(throws: SpeechModelError.replaced) { try await waiting.value }
        #expect(try await transcriber.transcribe(samples: samples).text == "fermati")
        #expect(old.calls.count == 1)
        stuck.open()
    }

    @Test("A sentence that comes in while the engine is being replaced never goes to the hung one, which would stop all that follow")
    func meanwhile() async throws {
        let samples = second
        for _ in 0..<300 {
            let stuck = Gate()
            let (old, new) = (FakeRecognitionEngine(text: "vecchio", gate: stuck), FakeRecognitionEngine(text: "fermati"))
            let (transcriber, _) = transcriber([old, new])
            try await transcriber.prepare()
            let running = Task { try await transcriber.transcribe(samples: samples) }
            guard await eventually({ old.calls.count == 1 }) else { break }
            let isOver = Mutex(0)
            for _ in 0..<4 {
                Task {
                    _ = try? await transcriber.transcribe(samples: samples)
                    isOver.withLock { $0 += 1 }
                }
            }
            try await transcriber.restart()
            let answered = await eventually { isOver.withLock { $0 } == 4 }
            stuck.open()
            _ = try? await running.value
            #expect(answered && old.calls.count == 1)
            if !answered { break }
        }
    }

    @Test("No new engine (its model is not on disk), or one that does not load: the one in use stays")
    func cannot() async throws {
        let engine = FakeRecognitionEngine()
        let (alone, _) = transcriber([engine])
        try await alone.prepare()
        await #expect(throws: SpeechModelError.notPrepared) { try await alone.restart() }
        #expect(alone.isPrepared)
        #expect(try await alone.transcribe(samples: second).text == "apri safari")
    }

    @Test("Restarts asked while one is under way are that one")
    func shared() async throws {
        let gate = Gate()
        let (transcriber, made) = transcriber([FakeRecognitionEngine(), FakeRecognitionEngine(prepareGate: gate), FakeRecognitionEngine()])
        try await transcriber.prepare()
        let first = Task { try await transcriber.restart() }
        #expect(await eventually { made.count == 1 })
        async let other: Void = transcriber.restart()
        // The other one is asked while the first waits for its model.
        for _ in 0..<50 { await Task.yield() }
        gate.open()
        try await first.value
        try await other
        #expect(made.count == 1)
        #expect(transcriber.isPrepared)
    }

    @Test("Apple's recogniser is made anew for each decode: a restart leaves only what is under way")
    func apple() async throws {
        let engine = FakeAppleSpeechEngine()
        let transcriber = AppleTranscriber(engine: engine)
        try await transcriber.prepare()
        try await transcriber.restart()
        #expect(transcriber.isPrepared)
        _ = try await transcriber.transcribe(samples: second)
    }

    @Test("Both together: Parakeet's failure is the failure, and what hung in both answers again")
    func blended() async throws {
        let stuck = Gate()
        let (old, new) = (FakeRecognitionEngine(text: "vecchio", gate: stuck), FakeRecognitionEngine(text: "fermati"))
        let (parakeet, _) = transcriber([old, new])
        let apple = AppleTranscriber(engine: FakeAppleSpeechEngine())
        let blended = BlendedTranscriber(parakeet: parakeet, apple: apple, knownNames: { [] })
        try await parakeet.prepare()
        // Apple's is not prepared: every call is Parakeet's alone.
        let samples = second
        let running = Task { try await blended.transcribe(samples: samples) }
        #expect(await eventually { old.calls.count == 1 })
        try await blended.restart()
        await #expect(throws: SpeechModelError.replaced) { try await running.value }
        #expect(try await blended.transcribe(samples: samples).text == "fermati")
        await #expect(throws: SpeechModelError.notPrepared) { try await blended.restart() }
        stuck.open()
    }

    @Test("The model loaded again is the one on disk; with none there it is not asked for")
    func reloadFromDisk() async throws {
        let missing = FakeModelDisk(cached: false)
        #expect(try await missing.makeModel().reloadIfCached() == false)
        #expect(missing.downloads == 0 && missing.cacheLoads == 0)
        let present = FakeModelDisk(cached: true)
        let model = present.makeModel()
        #expect(try await model.prepare() == 1)
        #expect(try await model.reloadIfCached())
        #expect(model.loadedValue == 2)
        #expect(present.downloads == 0)
    }
}
