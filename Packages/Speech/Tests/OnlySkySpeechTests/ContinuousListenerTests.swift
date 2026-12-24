import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkySpeech

/// Synthetic audio through a fake microphone and a fake VAD: no device, no model, nothing on disk.
/// Levels: 0.9 = speech (probability 0.9), 0.01 = room silence. Audio is frame-aligned (4096 samples).
@Suite("VADContinuousListener (fake capture, fake VAD)")
struct ContinuousListenerTests {
    static let frame = 4_096
    static let preRoll = 6_400  // 400 ms at 16 kHz
    static let padding = 4_800  // 300 ms of trailing pause kept after the last voiced frame

    func makeListener(
        _ capture: FakeAudioCapture,
        vad: FakeFrameVAD = FakeFrameVAD(),
        modelOnDisk: Bool = true,
        configuration: VADContinuousListener.Configuration = .default
    ) -> VADContinuousListener {
        VADContinuousListener(capture: capture, vad: vad, isModelCached: { modelOnDisk }, configuration: configuration)
    }

    /// Feeds `samples` and waits until the listener has consumed all of them.
    func feed(_ samples: [Float], to capture: FakeAudioCapture, _ listener: VADContinuousListener) async -> Bool {
        let target = listener.consumedSamples + samples.count
        capture.feed(samples)
        return await eventually { listener.consumedSamples == target }
    }

    // MARK: - Segmentation

    @Test("silence produces no segment")
    func silenceOnly() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()

        #expect(await feed(frames(12, 0.01), to: capture, listener))
        await listener.stop()

        #expect(await collect(stream).isEmpty)
    }

    @Test("speech then a pause: one 16 kHz segment, emitted at the pause, with 400 ms of pre-roll")
    func oneSentence() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(3, 0.9) + frames(5, 0.01), to: capture, listener))
        #expect(await eventually { collector.segments.count == 1 })  // before stop(): emitted on the pause

        let segment = try #require(collector.segments.first)
        #expect(segment.sampleRate == 16_000)
        #expect(segment.samples.count == Self.preRoll + 3 * Self.frame + Self.padding)
        #expect(segment.samples.prefix(Self.preRoll).allSatisfy { $0 == 0.01 })
        #expect(segment.samples.dropFirst(Self.preRoll).prefix(3 * Self.frame).allSatisfy { $0 == 0.9 })
        #expect(segment.samples.suffix(Self.padding).allSatisfy { $0 == 0.01 })
        #expect(abs(segment.duration - Double(segment.samples.count) / 16_000) < 1e-9)
        await listener.stop()
    }

    @Test("a 768 ms pause ends a sentence, a 512 ms one does not; the pause length is injectable")
    func pauseLength() async throws {
        let audio = frames(2, 0.01) + frames(2, 0.9) + frames(2, 0.01) + frames(2, 0.9) + frames(5, 0.01)

        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()
        #expect(await feed(audio, to: capture, listener))  // 2 frames = 512 ms < 750 ms
        await listener.stop()
        #expect(await collect(stream).count == 1)

        let longer = frames(2, 0.01) + frames(2, 0.9) + frames(3, 0.01) + frames(2, 0.9) + frames(5, 0.01)
        let capture3 = FakeAudioCapture()
        let listener3 = makeListener(capture3)
        let stream3 = listener3.segments
        try await listener3.start()
        #expect(await feed(longer, to: capture3, listener3))  // 3 frames = 768 ms ≥ 750 ms
        await listener3.stop()
        #expect(await collect(stream3).count == 2)

        var shortPause = VADContinuousListener.Configuration.default
        shortPause.pauseDuration = 0.5
        let capture2 = FakeAudioCapture()
        let listener2 = makeListener(capture2, configuration: shortPause)
        let stream2 = listener2.segments
        try await listener2.start()
        #expect(await feed(audio, to: capture2, listener2))  // 512 ms ≥ 500 ms
        await listener2.stop()
        #expect(await collect(stream2).count == 2)
    }

    @Test("two sentences make two segments; the second's pre-roll comes from the pause between them")
    func twoSentences() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()

        let audio = frames(2, 0.01) + frames(3, 0.9) + frames(5, 0.02) + frames(4, 0.9) + frames(5, 0.01)
        #expect(await feed(audio, to: capture, listener))
        await listener.stop()

        let segments = await collect(stream)
        #expect(segments.map(\.samples.count) == [
            Self.preRoll + 3 * Self.frame + Self.padding,
            Self.preRoll + 4 * Self.frame + Self.padding,
        ])
        #expect(segments.last?.samples.prefix(Self.preRoll).allSatisfy { $0 == 0.02 } == true)
    }

    @Test("speech again right after an early close: the sentence before is not heard twice")
    func preRollAfterEarlyClose() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        let id = try #require(listener.openSegmentID)
        await listener.closeSegmentEarly(id)
        // One silent frame closes it (256 ms); the next sentence starts at once.
        #expect(await feed(frames(1, 0.02), to: capture, listener))
        #expect(listener.openSegmentID == nil)
        #expect(await feed(frames(3, 0.86) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        let segments = await collect(stream)
        #expect(segments.count == 2)
        #expect(segments.last?.samples.contains(0.9) == false)
        #expect(segments.last?.samples.count == Self.frame + 3 * Self.frame + Self.padding)
    }

    @Test("25 s of speech is cut at exactly 20 s; the rest follows as its own segment")
    func cutAtTwentySeconds() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()

        let speechFrames = 98  // 401 408 samples ≈ 25.1 s
        #expect(await feed(frames(2, 0.01) + frames(speechFrames, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()

        let segments = await collect(stream)
        #expect(segments.count == 2)
        #expect(segments.first?.samples.count == 320_000)
        #expect(segments.first?.duration == 20)
        #expect(segments.map(\.samples.count).reduce(0, +) == Self.preRoll + speechFrames * Self.frame + Self.padding)
    }

    @Test("speech shorter than 300 ms is dropped; 512 ms is kept")
    func shortBlipDropped() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(1, 0.9) + frames(5, 0.01), to: capture, listener))  // 256 ms
        #expect(await feed(frames(2, 0.9) + frames(5, 0.01), to: capture, listener))  // 512 ms
        await listener.stop()

        #expect(await collect(stream).map(\.samples.count) == [Self.preRoll + 2 * Self.frame + Self.padding])
    }

    @Test("hysteresis: speech starts at 0.85 and continues down to 0.70")
    func hysteresis() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let stream = listener.segments
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(3, 0.75) + frames(5, 0.01), to: capture, listener))  // never starts
        #expect(await feed(frames(1, 0.9) + frames(2, 0.75) + frames(5, 0.01), to: capture, listener))  // 3 voiced
        await listener.stop()

        #expect(await collect(stream).map(\.samples.count) == [Self.preRoll + 3 * Self.frame + Self.padding])
    }

    // MARK: - Mute

    @Test("muted audio is dropped together with the segment in progress; unmuting starts clean")
    func mute() async throws {
        let capture = FakeAudioCapture()
        let vad = FakeFrameVAD()
        let listener = makeListener(capture, vad: vad)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(2, 0.9), to: capture, listener))  // sentence in progress
        let resetsBefore = vad.resets
        await listener.setMuted(true)
        #expect(listener.isMuted)
        #expect(await feed(frames(6, 0.9), to: capture, listener))  // OnlySky talking: never reaches the VAD
        #expect(vad.framesSeen == 4)
        await listener.setMuted(false)
        #expect(await feed(frames(6, 0.02), to: capture, listener))
        #expect(collector.segments.isEmpty)  // the interrupted sentence is gone
        #expect(vad.resets > resetsBefore)  // the model's recurrent state was reset

        #expect(await feed(frames(3, 0.9) + frames(5, 0.01), to: capture, listener))
        #expect(await eventually { collector.segments.count == 1 })
        #expect(collector.segments.first?.samples.prefix(Self.preRoll).allSatisfy { $0 == 0.02 } == true)
        #expect(capture.isCapturing)  // muting never released the microphone
        await listener.stop()
    }

    // MARK: - Lifecycle

    @Test("stop ends the stream, discards speech in progress and releases the capture")
    func stopReleases() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(listener.isListening)
        #expect(capture.isCapturing)

        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        await listener.stop()

        #expect(await eventually { collector.isFinished })
        #expect(collector.segments.isEmpty)
        #expect(capture.stopCount == 1)
        #expect(!capture.isCapturing)
        #expect(!listener.isListening)
    }

    @Test("after stop, start again listens on a fresh segments stream")
    func restart() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let first = listener.segments
        try await listener.start()
        await listener.stop()
        #expect(await collect(first).isEmpty)

        let second = listener.segments
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        #expect(await collect(second).count == 1)
        #expect(capture.startCount == 2)
    }

    @Test("start without the VAD model throws a readable error and downloads or loads nothing")
    func startWithoutModel() async throws {
        let capture = FakeAudioCapture()
        let vad = FakeFrameVAD(prepared: false)
        let missing = makeListener(capture, vad: vad, modelOnDisk: false)

        await #expect(throws: ContinuousListeningError.modelNotDownloaded) { try await missing.start() }
        #expect(ContinuousListeningError.modelNotDownloaded.localizedDescription
            .contains("modello per l'ascolto continuo non scaricato"))

        let notLoaded = makeListener(capture, vad: vad, modelOnDisk: true)
        await #expect(throws: ContinuousListeningError.modelNotReady) { try await notLoaded.start() }

        #expect(vad.prepareCount == 0)
        #expect(capture.startCount == 0)
        #expect(!missing.isListening)
    }

    @Test("prepare() is the explicit path that loads the VAD model; start works afterwards")
    func prepareThenStart() async throws {
        let capture = FakeAudioCapture()
        let vad = FakeFrameVAD(prepared: false)
        let listener = makeListener(capture, vad: vad, modelOnDisk: false)
        #expect(!listener.isPrepared)

        try await listener.prepare()
        #expect(vad.prepareCount == 1)
        #expect(listener.isPrepared)
        try await listener.start()
        #expect(capture.isCapturing)
        await listener.stop()
    }

    @Test("a capture that cannot start propagates its error and leaves the listener stopped")
    func captureStartFailure() async throws {
        let capture = FakeAudioCapture()
        capture.failNextStart()
        let listener = makeListener(capture)

        await #expect(throws: FakeAudioCapture.StartFailure.self) { try await listener.start() }
        #expect(!listener.isListening)
        try await listener.start()  // a later start can succeed
        #expect(listener.isListening)
        await listener.stop()
    }

    @Test("if the capture ends on its own, the listener stops and ends the stream without restarting it")
    func captureEndsUnexpectedly() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()

        capture.endUnexpectedly()

        #expect(await eventually { collector.isFinished })
        #expect(!listener.isListening)
        #expect(capture.startCount == 1)  // no automatic restart: it could steal the microphone
        #expect(capture.stopCount == 0)
    }

    // MARK: - Push-to-talk coordination

    @Test("a push-to-talk hold releases the microphone; releasing it resumes with a clean state")
    func pushToTalkHold() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(2, 0.9), to: capture, listener))  // sentence in progress

        await listener.setPushToTalkActive(true)
        #expect(capture.stopCount == 1)
        #expect(!capture.isCapturing)  // free for push-to-talk
        #expect(listener.isListening)  // still switched on

        await listener.setPushToTalkActive(false)
        #expect(capture.startCount == 2)
        #expect(capture.isCapturing)
        #expect(await feed(frames(6, 0.01), to: capture, listener))
        #expect(collector.segments.isEmpty)  // the interrupted sentence was not completed later

        #expect(await feed(frames(3, 0.9) + frames(5, 0.01), to: capture, listener))
        #expect(await eventually { collector.segments.count == 1 })
        #expect(!collector.isFinished)
        await listener.stop()
        #expect(capture.stopCount == 2)
    }

    @Test("start during a push-to-talk hold takes the microphone only when the hold ends")
    func startDuringPushToTalk() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)

        await listener.setPushToTalkActive(true)
        try await listener.start()
        #expect(listener.isListening)
        #expect(capture.startCount == 0)

        await listener.setPushToTalkActive(false)
        #expect(capture.startCount == 1)
        await listener.stop()
    }

    @Test("stop during a push-to-talk hold does not stop the capture push-to-talk owns")
    func stopDuringPushToTalk() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()
        await listener.setPushToTalkActive(true)
        _ = try capture.start()  // push-to-talk now owns the (shared) capture

        await listener.stop()
        #expect(capture.isCapturing)
        #expect(capture.stopCount == 1)  // only the release at the start of the hold
        #expect(await eventually { collector.isFinished })

        await listener.setPushToTalkActive(false)
        #expect(capture.startCount == 2)  // stopped: the end of the hold does not restart it
    }

    // MARK: - Model and format

    @Test("SpeechSegment.duration is samples / sampleRate")
    func segmentDuration() {
        #expect(SpeechSegment(samples: [Float](repeating: 0, count: 8_000), sampleRate: 16_000).duration == 0.5)
        #expect(SpeechSegment(samples: [], sampleRate: 16_000).duration == 0)
    }

    @Test("the Silero model lives in FluidAudio's silero-vad folder")
    func sileroLocation() {
        #expect(SileroVAD.modelDirectory.path.hasSuffix("FluidAudio/Models/silero-vad"))
    }

    @Test("ParakeetTranscriber.prepare also prepares the VAD model; a VAD failure does not fail push-to-talk")
    func transcriberPreparesVAD() async throws {
        let loads = CallCounter()
        let transcriber = ParakeetTranscriber(engine: FakeRecognitionEngine(), alsoPrepare: { loads.increment() })
        try await transcriber.prepare()
        #expect(loads.count == 1)

        let failing = ParakeetTranscriber(engine: FakeRecognitionEngine(), alsoPrepare: { throw LoadFailure() })
        try await failing.prepare()
        #expect(failing.isPrepared)
    }
}
