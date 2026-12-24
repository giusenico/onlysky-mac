import Foundation
import Synchronization
import Testing
@testable import OnlySkySpeech

@Suite("SpeakerRecognizer (fake engine)")
struct SpeakerRecognizerTests {
    @Test("the print of a sentence comes from the engine, given the sentence as it is")
    func voiceprint() async throws {
        let engine = FakeSpeakerEngine()
        let audio = tone(seconds: 2)
        let print = try await SpeakerRecognizer(engine: engine).voiceprint(of: audio)
        #expect(print == FakeVoices.print(voice: 0))
        #expect(engine.snapshot.decodes == [audio])
    }

    @Test("no model: nothing is loaded, downloaded or decoded, and every call says so at once")
    func absent() async throws {
        let engine = FakeSpeakerEngine(cached: false, prepared: false)
        let recognizer = SpeakerRecognizer(engine: engine)
        #expect(!recognizer.isPrepared)
        await #expect(throws: SpeechModelError.notPrepared) { _ = try await recognizer.voiceprint(of: tone(seconds: 2)) }
        await #expect(throws: SpeakerRecognizerError.modelNotDownloaded) { try await recognizer.prepare() }
        let state = engine.snapshot
        #expect(state.loads == 0 && state.downloads == 0 && state.decodes.isEmpty)
    }

    @Test("prepare loads what is on disk, never downloads, and does it once")
    func prepare() async throws {
        let engine = FakeSpeakerEngine(prepared: false)
        let recognizer = SpeakerRecognizer(engine: engine)
        try await recognizer.prepare()
        try await recognizer.prepare()
        #expect(recognizer.isPrepared)
        #expect(engine.snapshot.loads == 1 && engine.snapshot.downloads == 0)
    }

    @Test("a model on disk that does not load: prepare fails without downloading")
    func prepareDamaged() async throws {
        let engine = FakeSpeakerEngine(prepared: false, failingLoads: 1)
        await #expect(throws: LoadFailure.self) { try await SpeakerRecognizer(engine: engine).prepare() }
        #expect(engine.snapshot.downloads == 0)
    }

    @Test("downloadModel downloads, loads, and reports progress up to 1")
    func download() async throws {
        let engine = FakeSpeakerEngine(cached: false, prepared: false)
        let recognizer = SpeakerRecognizer(engine: engine)
        let seen = Mutex([Double]())
        try await recognizer.downloadModel { value in seen.withLock { $0.append(value) } }
        #expect(recognizer.isPrepared)
        #expect(engine.snapshot.downloads == 1)
        #expect(seen.withLock { $0 } == [0.5, 1])
    }

    @Test("downloadModel with the model on disk only loads it; if it does not load, downloads it again")
    func downloadWhenCached() async throws {
        let good = FakeSpeakerEngine(prepared: false)
        try await SpeakerRecognizer(engine: good).downloadModel()
        #expect(good.snapshot.downloads == 0 && good.isPrepared)
        let damaged = FakeSpeakerEngine(prepared: false, failingLoads: 1)
        try await SpeakerRecognizer(engine: damaged).downloadModel()
        #expect(damaged.snapshot.downloads == 1 && damaged.isPrepared)
    }

    @Test("two clicks download once")
    func twoClicks() async throws {
        let gate = Gate()
        let engine = FakeSpeakerEngine(cached: false, prepared: false, downloadGate: gate)
        let recognizer = SpeakerRecognizer(engine: engine)
        async let first: Void = recognizer.downloadModel()
        async let second: Void = recognizer.downloadModel()
        #expect(await eventually { engine.snapshot.downloads == 1 })
        gate.open()
        _ = try await (first, second)
        #expect(engine.snapshot.downloads == 1)
    }

    @Test("a cancelled download stops, loads nothing, and can be asked for again")
    func cancelledDownload() async throws {
        let gate = Gate()
        let engine = FakeSpeakerEngine(cached: false, prepared: false, downloadGate: gate)
        let recognizer = SpeakerRecognizer(engine: engine)
        let download = Task { try await recognizer.downloadModel() }
        #expect(await eventually { engine.snapshot.downloads == 1 })
        download.cancel()
        gate.open()
        await #expect(throws: CancellationError.self) { try await download.value }
        #expect(engine.snapshot.loads == 0)
        try await recognizer.downloadModel()
        #expect(recognizer.isPrepared)
    }

    @Test("one decode at a time")
    func serial() async throws {
        let engine = FakeSpeakerEngine()
        let recognizer = SpeakerRecognizer(engine: engine)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<12 { group.addTask { _ = try await recognizer.voiceprint(of: tone(seconds: 1)) } }
            try await group.waitForAll()
        }
        #expect(engine.snapshot.decodes.count == 12)
        #expect(engine.snapshot.maxInFlight == 1)
    }

    @Test("cancelling while a decode runs frees the caller at once; the next decode waits for the old one to end")
    func cancelRunning() async throws {
        let gate = Gate()
        let engine = FakeSpeakerEngine(gate: gate)
        let recognizer = SpeakerRecognizer(engine: engine)
        let first = Task { try await recognizer.voiceprint(of: tone(seconds: 1)) }
        #expect(await eventually { engine.snapshot.decodes.count == 1 })
        first.cancel()
        await #expect(throws: CancellationError.self) { _ = try await first.value }
        #expect(engine.snapshot.ended == 0)  // the prediction itself cannot be interrupted

        let second = Task { try await recognizer.voiceprint(of: tone(seconds: 2)) }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(engine.snapshot.decodes.count == 1)
        gate.open()
        #expect(try await second.value == FakeVoices.print(voice: 0))
        #expect(engine.snapshot.maxInFlight == 1)
    }

    @Test("a decode cancelled while waiting, or before it starts, never reaches the model")
    func cancelWaiting() async throws {
        let gate = Gate()
        let engine = FakeSpeakerEngine(gate: gate)
        let recognizer = SpeakerRecognizer(engine: engine)
        let first = Task { try await recognizer.voiceprint(of: tone(seconds: 1)) }
        #expect(await eventually { engine.snapshot.decodes.count == 1 })
        let waiting = Task { try await recognizer.voiceprint(of: tone(seconds: 2)) }
        try? await Task.sleep(for: .milliseconds(20))
        waiting.cancel()
        await #expect(throws: CancellationError.self) { _ = try await waiting.value }
        let late = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await recognizer.voiceprint(of: tone(seconds: 3))
        }
        await #expect(throws: CancellationError.self) { _ = try await late.value }
        gate.open()
        _ = try await first.value
        _ = try await recognizer.voiceprint(of: tone(seconds: 1))
        #expect(engine.snapshot.decodes.map(\.count) == [16_000, 16_000])
    }

    @Test("an enrolment sentence is decoded as heard, then as it would sound in each learned place, one at a time")
    func enrolmentSentence() async throws {
        let engine = FakeSpeakerEngine { samples in FakeVoices.numbers(voice: 0, likeness: 0.9, variant: samples[1] == 0 ? 0 : 1) }
        let speech = SpokenAudio(samples: tone(seconds: 2))
        let sentence = try await SpeakerRecognizer(engine: engine).enrolmentSentence(of: speech)
        #expect(sentence.seconds == speech.seconds && sentence.level == speech.level)
        #expect(sentence.elsewhere.count == Surroundings.learned.count)
        let expected = [speech.samples] + Surroundings.learned.map { $0.applied(to: speech.samples, voiceLevel: speech.level) }
        #expect(engine.snapshot.decodes == expected)
        #expect(engine.snapshot.maxInFlight == 1)
    }

    @Test("a long enrolment sentence is cut before the places are made; without the model nothing is made at all")
    func enrolmentLimits() async throws {
        let engine = FakeSpeakerEngine()
        _ = try await SpeakerRecognizer(engine: engine).enrolmentSentence(of: SpokenAudio(samples: tone(seconds: 12)))
        #expect(engine.snapshot.decodes.map(\.count) == [Int](repeating: SpeakerRecognizer.maximumSamples, count: 1 + Surroundings.learned.count))
        let absent = FakeSpeakerEngine(cached: false, prepared: false)
        await #expect(throws: SpeechModelError.notPrepared) {
            _ = try await SpeakerRecognizer(engine: absent).enrolmentSentence(of: SpokenAudio(samples: tone(seconds: 2)))
        }
        #expect(absent.snapshot.decodes.isEmpty)
    }

    @Test("cancelling an enrolment sentence frees the caller at once and makes no more places")
    func cancelEnrolment() async throws {
        let gate = Gate()
        let engine = FakeSpeakerEngine(gate: gate)
        let recognizer = SpeakerRecognizer(engine: engine)
        let task = Task { try await recognizer.enrolmentSentence(of: SpokenAudio(samples: tone(seconds: 2))) }
        #expect(await eventually { engine.snapshot.decodes.count == 1 })
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        gate.open()
        _ = try await recognizer.voiceprint(of: tone(seconds: 1))
        #expect(engine.snapshot.decodes.count == 2)
    }

    @Test("too little audio is refused before the model; a long sentence is cut to what the voice needs")
    func lengths() async throws {
        let engine = FakeSpeakerEngine()
        let recognizer = SpeakerRecognizer(engine: engine)
        await #expect(throws: SpeakerRecognizerError.tooLittleSpeech) { _ = try await recognizer.voiceprint(of: tone(seconds: 0.3)) }
        await #expect(throws: SpeakerRecognizerError.tooLittleSpeech) { _ = try await recognizer.voiceprint(of: []) }
        #expect(engine.snapshot.decodes.isEmpty)
        _ = try await recognizer.voiceprint(of: tone(seconds: 0.4))
        _ = try await recognizer.voiceprint(of: tone(seconds: 20))
        #expect(engine.snapshot.decodes.map(\.count) == [6_400, SpeakerRecognizer.maximumSamples])
    }

    @Test("numbers that are no voice are an error that shows none of them", arguments: [[Float.nan, 0.777], [], [0, 0]] as [[Float]])
    func unusableNumbers(numbers: [Float]) async {
        let recognizer = SpeakerRecognizer(engine: FakeSpeakerEngine { _ in numbers })
        do {
            _ = try await recognizer.voiceprint(of: tone(seconds: 1))
            Issue.record("a print came out")
        } catch {
            #expect(error as? SpeakerRecognizerError == .noVoiceFound)
            #expect(!"\(error)\(String(reflecting: error))\(error.localizedDescription)".contains("0.777"))
        }
    }

    @Test("a failed decode does not block the next one")
    func failureThenNext() async throws {
        let calls = CallCounter()
        let recognizer = SpeakerRecognizer(engine: FakeSpeakerEngine { _ in
            calls.increment()
            if calls.count == 1 { throw LoadFailure() }
            return FakeVoices.numbers(voice: 3)
        })
        await #expect(throws: LoadFailure.self) { _ = try await recognizer.voiceprint(of: tone(seconds: 1)) }
        #expect(try await recognizer.voiceprint(of: tone(seconds: 1)) == FakeVoices.print(voice: 3))
    }

    @Test("the download prompt says size and source; the errors are in Italian")
    func texts() {
        #expect(SpeakerRecognizer.modelDownloadDescription.contains("29 MB"))
        #expect(SpeakerRecognizer.modelDownloadDescription.contains("Hugging Face"))
        #expect(SpeakerRecognizerError.modelNotDownloaded.errorDescription == "modello per riconoscere chi parla non scaricato")
    }
}

@Suite("FluidCampPlusEngine (no model)")
struct FluidCampPlusEngineTests {
    private struct FixedEmbedding: VoiceEmbedding {
        func embedding(of samples: [Float]) async throws -> [Float] { [Float(samples.count)] }
    }

    @Test("not loaded: throws and never starts a load; loaded once: the numbers of the model")
    func loading() async throws {
        let loads = CallCounter()
        let engine = FluidCampPlusEngine(isCached: { true }, load: { loads.increment(); return FixedEmbedding() }, download: { _ in })
        await #expect(throws: SpeechModelError.notPrepared) { _ = try await engine.embedding(of: [1]) }
        #expect(loads.count == 0 && !engine.isPrepared)
        try await engine.load()
        try await engine.load()
        #expect(loads.count == 1 && engine.isPrepared)
        #expect(try await engine.embedding(of: [1, 2]) == [2])
    }

    @Test("a model folder counts as complete only with every part of both bundles")
    func completeness() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("onlysky-campplus-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!FluidCampPlusEngine.isComplete(folder))
        let parts = FluidCampPlusEngine.requiredFiles.map { folder.appendingPathComponent($0) }
        #expect(parts.count == 6)
        for part in parts {
            #expect(!FluidCampPlusEngine.isComplete(folder))
            try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: part)
        }
        #expect(FluidCampPlusEngine.isComplete(folder))
    }

    @Test("an engine on a given folder can never download")
    func folderEngineNeverDownloads() async {
        let engine = FluidCampPlusEngine(folder: URL(fileURLWithPath: "/nonexistent/onlysky"))
        #expect(!engine.isModelCached)
        await #expect(throws: SpeakerRecognizerError.modelNotDownloaded) { try await engine.download { _ in } }
    }

    @Test("the model's place is FluidAudio's own cache folder")
    func place() {
        #expect(SpeakerRecognizer.modelDirectory.path.hasSuffix("Application Support/FluidAudio/Models/campplus"))
    }
}
