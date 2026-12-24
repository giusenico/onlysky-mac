import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkySpeech

/// "Never download silently": the voice preparation loads the VAD model only from disk; only the explicit
/// `VADContinuousListener.prepare()` may download it. Fake disk and loaders: no network, no model.
@Suite("Silero model: load from disk vs explicit download")
struct LocalFirstModelTests {
    @Test("loadIfCached with nothing on disk requests nothing and returns nil")
    func notCachedLoadsNothing() async throws {
        let disk = FakeModelDisk(cached: false)
        let model = disk.makeModel()
        #expect(try await model.loadIfCached() == nil)
        #expect(disk.downloads == 0)
        #expect(disk.cacheLoads == 0)
        #expect(model.loadedValue == nil)
    }

    @Test("loadIfCached with the model on disk loads it from disk, never downloads")
    func cachedLoadsFromDisk() async throws {
        let disk = FakeModelDisk(cached: true)
        let model = disk.makeModel()
        #expect(try await model.loadIfCached() != nil)
        #expect(try await model.loadIfCached() != nil)  // once per process
        #expect(disk.cacheLoads == 1)
        #expect(disk.downloads == 0)
    }

    @Test("prepare downloads only when the model is missing; otherwise it loads from disk")
    func explicitPrepare() async throws {
        let missing = FakeModelDisk(cached: false)
        _ = try await missing.makeModel().prepare()
        #expect(missing.downloads == 1)
        #expect(missing.isCached)

        let present = FakeModelDisk(cached: true)
        _ = try await present.makeModel().prepare()
        #expect(present.downloads == 0)
        #expect(present.cacheLoads == 1)
    }

    @Test("the three owner states: Parakeet cached + Silero absent, explicit switch click, next launch")
    func ownerStates() async throws {
        let disk = FakeModelDisk(cached: false)

        // 1. Launch with Parakeet cached and Silero absent: no request at all, push-to-talk works,
        //    continuous listening says the model is not downloaded.
        let firstLaunch = disk.makeModel()
        let transcriber = ParakeetTranscriber(
            engine: FakeRecognitionEngine(), alsoPrepare: { _ = try await firstLaunch.loadIfCached() })
        try await transcriber.prepare()
        #expect(transcriber.isPrepared)
        #expect(disk.downloads == 0)
        #expect(disk.cacheLoads == 0)
        let listener = VADContinuousListener(
            capture: FakeAudioCapture(), vad: ModelBackedFakeVAD(model: firstLaunch),
            isModelCached: { disk.isCached }, configuration: .default)
        await #expect(throws: ContinuousListeningError.modelNotDownloaded) { try await listener.start() }

        // 2. The owner's explicit click on the switch: the listener's prepare() downloads and loads.
        try await listener.prepare()
        #expect(disk.downloads == 1)
        #expect(disk.isCached)
        #expect(listener.isPrepared)
        try await listener.start()
        #expect(listener.isListening)
        await listener.stop()

        // 3. Next launch: the voice preparation loads it from disk; nothing is downloaded again.
        let nextLaunch = disk.makeModel()
        let transcriber2 = ParakeetTranscriber(
            engine: FakeRecognitionEngine(), alsoPrepare: { _ = try await nextLaunch.loadIfCached() })
        try await transcriber2.prepare()
        #expect(disk.cacheLoads == 1)
        #expect(disk.downloads == 1)
        let listener2 = VADContinuousListener(
            capture: FakeAudioCapture(), vad: ModelBackedFakeVAD(model: nextLaunch),
            isModelCached: { disk.isCached }, configuration: .default)
        try await listener2.start()  // already loaded by the voice preparation
        await listener2.stop()

        // ...or by the listener's own prepare() if it runs first: still from disk.
        let otherLaunch = disk.makeModel()
        let listener3 = VADContinuousListener(
            capture: FakeAudioCapture(), vad: ModelBackedFakeVAD(model: otherLaunch),
            isModelCached: { disk.isCached }, configuration: .default)
        try await listener3.prepare()
        #expect(disk.downloads == 1)
        #expect(disk.cacheLoads == 2)
    }

    @Test("a failed load can be retried")
    func retryAfterFailure() async throws {
        let attempts = CallCounter()
        let model = LocalFirstModel<Int>(
            isCached: { true },
            loadFromCache: {
                attempts.increment()
                if attempts.count == 1 { throw LoadFailure() }
                return 7
            },
            download: { Issue.record("must not download"); return 0 })
        await #expect(throws: LoadFailure.self) { _ = try await model.loadIfCached() }
        #expect(try await model.loadIfCached() == 7)
    }

    @Test("the download prompt text names the size and the source")
    func downloadDescription() {
        let text = VADContinuousListener.modelDownloadDescription
        #expect(text.contains("circa 1 MB"))
        #expect(text.contains("FluidInference/silero-vad-coreml"))
    }
}
