import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

/// Partial transcripts and early close for continuous listening. Fake microphone, fake VAD (a frame's
/// probability is its loudest sample), fake transcribers, synthetic audio: no device, no model.
@Suite("Start while speaking: partials and early close")
struct StartWhileSpeakingTests {
    static let frame = 4_096
    static let chunk = 640
    static let preRoll = 6_400

    func makeListener(
        _ capture: FakeAudioCapture, partials transcriber: (any SpeechTranscribing)? = nil,
        configuration: VADContinuousListener.Configuration = .default
    ) -> VADContinuousListener {
        VADContinuousListener(
            capture: capture, vad: FakeFrameVAD(), isModelCached: { true }, configuration: configuration,
            partialTranscriber: transcriber)
    }

    /// Feeds `samples` in 40 ms chunks, waiting after each until it is consumed and no partial decode is
    /// running: a deterministic stand-in for real time with a decoder faster than speech.
    func feedPaced(_ samples: [Float], to capture: FakeAudioCapture, _ listener: VADContinuousListener) async -> Bool {
        var start = 0
        while start < samples.count {
            let end = min(start + Self.chunk, samples.count)
            let target = listener.consumedSamples + (end - start)
            capture.feed(Array(samples[start..<end]))
            guard await eventually({ listener.consumedSamples == target && !listener.isPartialDecoding }) else {
                return false
            }
            start = end
        }
        return true
    }

    /// Feeds without pacing and waits for consumption only.
    func feed(_ samples: [Float], to capture: FakeAudioCapture, _ listener: VADContinuousListener) async -> Bool {
        let target = listener.consumedSamples + samples.count
        capture.feed(samples)
        return await eventually { listener.consumedSamples == target }
    }

    // MARK: - Partials

    @Test("off by default: no decode at all, the partials stream stays empty, segments unchanged")
    func offByDefault() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let partials = listener.partials
        let segments = listener.segments
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(6, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        #expect(await collect(partials).isEmpty)
        #expect(await collect(segments).count == 1)
    }

    @Test("first partial once the voiced span reaches the 300 ms minimum (2 frames = 512 ms), then one per 360 ms")
    func cadence() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()

        #expect(await feedPaced(frames(2, 0.01) + frames(12, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        let received = await partials.drained()

        let lengths = transcriber.snapshot.calls.map(\.count)
        let first = try #require(lengths.first)
        // Two 256 ms speech frames (the minimum voiced span, rounded up to frames), on the chunk completing
        // the second: 512–551 ms of speech.
        #expect((8_192..<8_832).contains(first - Self.preRoll))
        let steps = zip(lengths.dropFirst(), lengths).map { $0 - $1 }
        #expect(steps.count > 1)
        #expect(steps.dropLast().allSatisfy { $0 == 5_760 })  // 350 ms rounded up to whole 40 ms chunks = 360 ms
        #expect(lengths.last == Self.preRoll + 13 * Self.frame)  // the first silent frame, whatever the interval
        #expect(transcriber.snapshot.maxInFlight == 1)

        #expect(received.count == lengths.count)
        #expect(Set(received.map(\.segmentID)).count == 1)
        #expect(received.map(\.audioMs) == lengths.map { $0 / 16 })
        #expect(received.allSatisfy { !$0.text.isEmpty && !$0.isStable })  // the fake's text grows with audio
    }

    @Test("decode calls per second of continuous speech (measured on the synthetic path)")
    func decodeRate() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        try await listener.start()
        let speechFrames = 40  // 10.24 s
        #expect(await feedPaced(frames(2, 0.01) + frames(speechFrames, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()

        // Speech-relative audio of each decode. In the 768 ms pause: one that fell due before the first silent
        // frame had ended, then that frame, then nothing more.
        let speech = speechFrames * Self.frame
        let decoded = transcriber.snapshot.calls.map { $0.count - Self.preRoll }
        let duringSpeech = decoded.filter { $0 <= speech }.count
        #expect(duringSpeech == 27)  // 10.24 s of speech: ≈ 2.6 decodes per second
        #expect(decoded.count - duringSpeech == 2)  // the pause
        #expect(decoded.last == speech + Self.frame)
        #expect(transcriber.snapshot.maxInFlight == 1)
    }

    @Test("setPartialTranscriber turns partials on and off while listening")
    func runtimeSwitch() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber()
        let listener = makeListener(capture)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()

        #expect(await feedPaced(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        #expect(transcriber.snapshot.calls.isEmpty)
        listener.setPartialTranscriber(transcriber)
        #expect(await feedPaced(frames(2, 0.9), to: capture, listener))
        #expect(!transcriber.snapshot.calls.isEmpty)
        #expect(await eventually { !partials.items.isEmpty })

        listener.setPartialTranscriber(nil)
        let calls = transcriber.snapshot.calls.count
        let emitted = partials.items.count
        #expect(await feedPaced(frames(4, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        #expect(transcriber.snapshot.calls.count == calls)
        #expect(await partials.drained().count == emitted)
    }

    @Test("turning partials off drops the decode in flight")
    func switchOffDropsInFlight() async throws {
        let capture = FakeAudioCapture()
        let gate = Gate()
        let listener = makeListener(capture, partials: FakeTranscriber(gate: gate))
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        #expect(await eventually { listener.isPartialDecoding })
        listener.setPartialTranscriber(nil)
        gate.open()
        #expect(await eventually { !listener.isPartialDecoding })
        await listener.stop()
        #expect(await partials.drained().isEmpty)
    }

    @Test("conformers written before partials keep compiling: no partials, no ids, early close does nothing")
    func protocolDefaults() async {
        final class Minimal: ContinuousListening {
            var segments: AsyncStream<SpeechSegment> { AsyncStream { $0.finish() } }
            func start() async throws {}
            func stop() async {}
            func setMuted(_ muted: Bool) async {}
        }
        let listener: any ContinuousListening = Minimal()
        #expect(listener.openSegmentID == nil)
        await listener.closeSegmentEarly(1)
        #expect(await collect(listener.partials).isEmpty)
    }

    @Test("isStable is true when the text repeats the previous partial of the same segment")
    func stability() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: FakeTranscriber(text: { _ in "apri firefox" }))
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(6, 0.9) + frames(5, 0.01), to: capture, listener))
        #expect(await feedPaced(frames(6, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()

        let received = await partials.drained()
        let ids = received.map(\.segmentID)
        #expect(Set(ids).count == 2)
        for id in Set(ids) {
            let ofSegment = received.filter { $0.segmentID == id }
            #expect(ofSegment.first?.isStable == false)
            #expect(ofSegment.dropFirst().allSatisfy { $0.isStable })
            #expect(ofSegment.count >= 2)
        }
    }

    @Test("never two decodes at once; a partial in flight when the segment closes is dropped and does not hold the final")
    func inFlightAtClose() async throws {
        let capture = FakeAudioCapture()
        let gate = Gate()
        let transcriber = FakeTranscriber(gate: gate)
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(8, 0.9), to: capture, listener))
        #expect(await eventually { transcriber.snapshot.calls.count == 1 })
        #expect(listener.isPartialDecoding)
        #expect(await feed(frames(5, 0.01), to: capture, listener))  // the pause closes the segment
        #expect(await eventually { segments.segments.count == 1 })  // delivered while the decode is still stuck
        #expect(transcriber.snapshot.calls.count == 1)
        #expect(listener.openSegmentID == nil)

        gate.open()
        #expect(await eventually { !listener.isPartialDecoding })
        await listener.stop()
        #expect(await partials.drained().isEmpty)  // the late result belonged to a closed segment
        #expect(transcriber.snapshot.maxInFlight == 1)
    }

    @Test("partials use the transcriber's language hint and script guard: a Cyrillic partial is not emitted")
    func scriptGuard() async throws {
        let cyrillic = FakeRecognitionEngine(text: "Апри Файфокс.")
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: ParakeetTranscriber(engine: cyrillic))
        let partials = listener.partials
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(6, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        #expect(await collect(partials).isEmpty)
        #expect(!cyrillic.calls.isEmpty)
        #expect(cyrillic.hints.allSatisfy { $0 == "it" })

        let latin = FakeRecognitionEngine(text: "Apri Firefox")
        let capture2 = FakeAudioCapture()
        let listener2 = makeListener(capture2, partials: ParakeetTranscriber(engine: latin))
        let partials2 = listener2.partials
        try await listener2.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(6, 0.9) + frames(5, 0.01), to: capture2, listener2))
        await listener2.stop()
        #expect(await collect(partials2).first?.text == "Apri Firefox")
    }

    @Test("no partials while muted or during push-to-talk; muting drops the open segment id")
    func mutedAndPushToTalk() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        let partials = listener.partials
        try await listener.start()

        #expect(await feedPaced(frames(2, 0.01) + frames(1, 0.9), to: capture, listener))
        #expect(listener.openSegmentID != nil)
        await listener.setMuted(true)
        #expect(listener.openSegmentID == nil)
        #expect(await feedPaced(frames(8, 0.9), to: capture, listener))
        await listener.setMuted(false)

        await listener.setPushToTalkActive(true)
        capture.feed(frames(8, 0.9))  // nobody is listening: the capture was released
        await listener.setPushToTalkActive(false)
        await listener.stop()

        #expect(transcriber.snapshot.calls.isEmpty)
        #expect(await collect(partials).isEmpty)
    }

    @Test("the audio of the final segment is the same with partials on and off")
    func finalsUnchanged() async throws {
        let audio = frames(2, 0.01) + frames(7, 0.9) + frames(3, 0.01) + frames(4, 0.9) + frames(5, 0.01)

        let offCapture = FakeAudioCapture()
        let off = makeListener(offCapture)
        let offSegments = off.segments
        try await off.start()
        #expect(await feedPaced(audio, to: offCapture, off))
        await off.stop()

        let onCapture = FakeAudioCapture()
        let on = makeListener(onCapture, partials: FakeTranscriber())
        let onSegments = on.segments
        try await on.start()
        #expect(await feedPaced(audio, to: onCapture, on))
        await on.stop()

        let expected = await collect(offSegments)
        let segments = await collect(onSegments)
        #expect(!expected.isEmpty)
        #expect(segments.map { SpeechSegment(samples: $0.samples, sampleRate: $0.sampleRate, closingSilence: $0.closingSilence) } == expected)
        #expect(segments.allSatisfy { $0.transcript != nil })  // the one thing partials add
    }

    @Test("the partials stream ends with stop and a new session has a new one")
    func partialsLifecycle() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: FakeTranscriber())
        let first = SegmentPartialCollector(listener.partials)
        try await listener.start()
        await listener.stop()
        #expect(await eventually { first.isFinished })

        let second = listener.partials
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(4, 0.9) + frames(5, 0.01), to: capture, listener))
        await listener.stop()
        #expect(await !collect(second).isEmpty)
    }

    // MARK: - Early close

    @Test("closeSegmentEarly ends the segment after one silent frame instead of four")
    func earlyClose() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        let id = try #require(listener.openSegmentID)
        await listener.closeSegmentEarly(id)
        #expect(await feed(frames(1, 0.01), to: capture, listener))

        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.samples.count == Self.preRoll + 3 * Self.frame + Self.frame)
        #expect(listener.openSegmentID == nil)
        await listener.stop()
    }

    @Test("speech that continues after the request keeps the segment open; nothing is lost")
    func speechContinues() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        let id = try #require(listener.openSegmentID)
        await listener.closeSegmentEarly(id)
        #expect(await feed(frames(2, 0.9) + frames(2, 0.01), to: capture, listener))
        #expect(segments.segments.isEmpty)  // the request was withdrawn by the new speech
        #expect(listener.openSegmentID == id)
        #expect(await feed(frames(3, 0.01), to: capture, listener))  // the normal pause closes it

        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.samples.count == Self.preRoll + 5 * Self.frame + 4_800)
        await listener.stop()
    }

    @Test("the frame already being heard when the request arrives does not withdraw it")
    func frameInProgress() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        let speech = frames(2, 0.01) + frames(4, 0.9)
        let split = 2 * Self.frame + 3 * Self.frame + Self.chunk  // one chunk into the 4th speech frame
        #expect(await feed(Array(speech[..<split]), to: capture, listener))
        await listener.closeSegmentEarly(try #require(listener.openSegmentID))
        #expect(await feed(Array(speech[split...]) + frames(1, 0.01), to: capture, listener))

        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.samples.count == Self.preRoll + 4 * Self.frame + Self.frame)
        await listener.stop()
    }

    @Test("if the confirmation silence already passed, the segment closes on the next chunk")
    func alreadySilent() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(3, 0.9) + frames(1, 0.01), to: capture, listener))
        #expect(segments.segments.isEmpty)
        await listener.closeSegmentEarly(try #require(listener.openSegmentID))
        #expect(await feed([Float](repeating: 0.01, count: Self.chunk), to: capture, listener))

        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.samples.count == Self.preRoll + 3 * Self.frame + Self.frame)
        await listener.stop()
    }

    @Test("after an early close new audio starts a new segment normally; wrong or stale ids are ignored")
    func afterEarlyClose() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        let first = try #require(listener.openSegmentID)
        await listener.closeSegmentEarly(first + 100)  // wrong id: ignored
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(segments.segments.isEmpty)
        await listener.closeSegmentEarly(first)
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })

        #expect(await feed(frames(3, 0.9), to: capture, listener))
        let second = try #require(listener.openSegmentID)
        #expect(second != first)
        await listener.closeSegmentEarly(first)  // stale id: ignored
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(segments.segments.count == 1)
        #expect(await feed(frames(3, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 2 })
        #expect(segments.segments.last?.samples.prefix(Self.preRoll).allSatisfy { $0 == 0.01 } == true)
        await listener.stop()
    }

    @Test("an early close still drops speech shorter than the minimum")
    func earlyCloseKeepsMinimum() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = listener.segments
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(1, 0.9), to: capture, listener))
        await listener.closeSegmentEarly(try #require(listener.openSegmentID))
        #expect(await feed(frames(2, 0.01), to: capture, listener))
        await listener.stop()
        #expect(await collect(segments).isEmpty)
    }
}

extension StartWhileSpeakingTests {
    // MARK: - Segments that end without a final

    /// The partials of one segment end with exactly one discarded notice, after everything else for it.
    func expectSingleNotice(_ items: [SpeechPartial], for id: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        let ofSegment = items.filter { $0.segmentID == id }
        #expect(ofSegment.filter(\.discarded).count == 1, sourceLocation: sourceLocation)
        guard let notice = ofSegment.last, ofSegment.count >= 2 else {
            Issue.record("expected partials and a notice for segment \(id)", sourceLocation: sourceLocation)
            return
        }
        #expect(notice.discarded, sourceLocation: sourceLocation)
        #expect(notice.text == "" && notice.isStable, sourceLocation: sourceLocation)
        #expect(notice.audioMs == ofSegment[ofSegment.count - 2].audioMs, sourceLocation: sourceLocation)
    }

    @Test("a blip under the minimum voiced span costs no decode and shows nothing (pause or early close)")
    func blipCostsNothing() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber(text: { _ in "Stop." })
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = listener.segments
        try await listener.start()
        // One 256 ms speech frame (under 300 ms), then the full pause: 1.28 s of audio, still no decode.
        #expect(await feedPaced(frames(2, 0.01) + frames(1, 0.9) + frames(5, 0.01), to: capture, listener))
        // Again, ended by an early close after one silent frame.
        #expect(await feedPaced(frames(1, 0.9) + frames(1, 0.01), to: capture, listener))
        await listener.closeSegmentEarly(try #require(listener.openSegmentID))
        #expect(await feedPaced([Float](repeating: 0.01, count: Self.chunk), to: capture, listener))
        #expect(listener.openSegmentID == nil)
        await listener.stop()

        #expect(transcriber.snapshot.calls.isEmpty)
        #expect(await partials.drained().isEmpty)
        #expect(await collect(segments).isEmpty)
    }

    @Test("the first partial waits for the minimum voiced span, not just 400 ms of audio")
    func firstPartialWaitsForVoicedSpan() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        // Speech, then 2 silent frames: 768 ms of audio but a 256 ms voiced span.
        #expect(await feedPaced(frames(2, 0.01) + frames(1, 0.9) + frames(2, 0.01), to: capture, listener))
        #expect(transcriber.snapshot.calls.isEmpty)
        // A second speech frame: the voiced span (first to last speech frame) is now 1.024 s.
        #expect(await feedPaced(frames(1, 0.9), to: capture, listener))
        #expect(transcriber.snapshot.calls.count == 1)
        #expect(transcriber.snapshot.calls.first?.count == Self.preRoll + 4 * Self.frame)
        #expect(await feedPaced(frames(4, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        await listener.stop()
        let items = await partials.drained()
        #expect(!items.isEmpty)
        #expect(!items.contains { $0.discarded })  // kept: it has its final
    }

    @Test("no notice for a segment that showed no partial, even when it is dropped")
    func noNoticeWithoutPartial() async throws {
        let capture = FakeAudioCapture()
        // With the default cadence even a dropped blip shows partials during its pause, so here they come late.
        let listener = makeListener(capture, partials: FakeTranscriber(), configuration: .init(firstPartialAfter: 5))
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        // Dropped before any partial was due: a blip, then a sentence cut short by muting.
        #expect(await feedPaced(frames(2, 0.01) + frames(1, 0.9) + frames(4, 0.01), to: capture, listener))
        #expect(await feedPaced(frames(1, 0.9), to: capture, listener))
        await listener.setMuted(true)
        await listener.stop()
        #expect(await partials.drained().isEmpty)
    }

    @Test("segments delivered as finals never get a notice: normal pause, early close, length cut")
    func finalsNeverGetNotice() async throws {
        let capture = FakeAudioCapture()
        // A 3 s cut: only the 12-frame sentence is split (and both halves are delivered).
        let listener = makeListener(
            capture, partials: FakeTranscriber(), configuration: .init(maximumSegment: 3))
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feedPaced(frames(2, 0.01) + frames(6, 0.9) + frames(5, 0.01), to: capture, listener))
        #expect(await feedPaced(frames(6, 0.9), to: capture, listener))
        await listener.closeSegmentEarly(try #require(listener.openSegmentID))
        #expect(await feedPaced(frames(1, 0.01), to: capture, listener))
        #expect(await feedPaced(frames(3, 0.01) + frames(12, 0.9) + frames(5, 0.01), to: capture, listener))  // cut at 3 s
        await listener.stop()

        let items = await partials.drained()
        #expect(segments.segments.count == 4)
        #expect(Set(items.map(\.segmentID)).count == 4)  // every one of them showed partials
        #expect(!items.contains { $0.discarded })
    }

    @Test("muted, push-to-talk, stop, capture lost: a segment with partials ends with one notice")
    func endedByTheListener() async throws {
        enum End: CaseIterable { case muted, pushToTalk, stopped, captureLost }
        for end in End.allCases {
            let capture = FakeAudioCapture()
            let listener = makeListener(capture, partials: FakeTranscriber())
            let partials = SegmentPartialCollector(listener.partials)
            let segments = listener.segments
            try await listener.start()
            #expect(await feedPaced(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
            let id = try #require(listener.openSegmentID)
            #expect(await eventually { !partials.items.isEmpty })

            switch end {
            case .muted: await listener.setMuted(true)
            case .pushToTalk: await listener.setPushToTalkActive(true)
            case .stopped: await listener.stop()
            case .captureLost: capture.endUnexpectedly()
            }
            #expect(await eventually { partials.items.last?.discarded == true }, "\(end)")
            if end == .pushToTalk { await listener.setPushToTalkActive(false) }
            await listener.stop()
            let items = await partials.drained()
            expectSingleNotice(items, for: id)
            #expect(items.allSatisfy { $0.segmentID == id }, "\(end)")
            #expect(await collect(segments).isEmpty, "\(end)")
        }
    }

    @Test("a decode still running when its segment is discarded never arrives after the notice")
    func lateResultAfterNotice() async throws {
        let capture = FakeAudioCapture()
        let gate = Gate()
        let transcriber = HoldingTranscriber(holdFromCall: 2, gate: gate)
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(2, 0.9), to: capture, listener))  // first partial
        let id = try #require(listener.openSegmentID)
        #expect(await feed(frames(2, 0.9), to: capture, listener))  // second decode starts and waits
        #expect(await eventually { transcriber.calls == 2 })
        await listener.setMuted(true)  // the segment is discarded while that decode runs
        #expect(listener.openSegmentID == nil)
        #expect(await eventually { partials.items.last?.discarded == true })
        gate.open()
        #expect(await eventually { !listener.isPartialDecoding })
        await listener.stop()
        let items = await partials.drained()
        #expect(items.count == 2)  // the first partial and the notice
        expectSingleNotice(items, for: id)
    }

    @Test("partials switched off after showing some: a discarded segment still gets its notice")
    func noticeAfterSwitchingOff() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: FakeTranscriber(text: { _ in "Giù." }))
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(2, 0.9), to: capture, listener))
        let id = try #require(listener.openSegmentID)
        #expect(await eventually { !partials.items.isEmpty })
        listener.setPartialTranscriber(nil)
        #expect(await feed(frames(1, 0.9), to: capture, listener))
        await listener.setMuted(true)
        await listener.stop()
        expectSingleNotice(await partials.drained(), for: id)
    }

    // MARK: - Partials yield to finals

    @Test("a partial waiting behind a busy transcriber is never decoded once its segment has closed")
    func queuedPartialDroppedAtClose() async throws {
        let gate = Gate()
        let engine = FakeRecognitionEngine(gate: gate)
        let parakeet = ParakeetTranscriber(engine: engine)
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: parakeet)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()

        let busy = Task { try await parakeet.transcribe(samples: [Float](repeating: 0.1, count: 16_000)) }
        #expect(await eventually { engine.calls.count == 1 })
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        #expect(listener.isPartialDecoding)  // waiting for the transcriber
        #expect(await feed(frames(4, 0.01), to: capture, listener))  // the pause closes the segment
        #expect(await eventually { !listener.isPartialDecoding })  // dropped from the queue at once
        gate.open()
        _ = try await busy.value
        await listener.stop()
        #expect(engine.calls.count == 1)  // only the busy decode reached the model
        #expect(await partials.drained().isEmpty)
    }
}

extension StartWhileSpeakingTests {
    @Test("a final requested while a listener partial is decoding cancels that partial and goes first")
    func finalPreemptsListenerPartial() async throws {
        let gate = Gate()
        let engine = FakeRecognitionEngine(gate: gate)
        let parakeet = ParakeetTranscriber(engine: engine)
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: parakeet)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()

        #expect(await feed(frames(2, 0.01) + frames(2, 0.9), to: capture, listener))
        #expect(await eventually { engine.calls.count == 1 })  // the partial is in the model
        let final = Task { try await parakeet.transcribe(samples: [Float](repeating: 0.1, count: 16_000)) }
        try? await Task.sleep(for: .milliseconds(10))
        gate.open()
        #expect(try await final.value.text == "apri safari")
        #expect(await eventually { !listener.isPartialDecoding })
        await listener.stop()
        #expect(engine.calls.map(\.count).last == 16_000)  // the partial, then the final; nothing after
        #expect(engine.calls.count == 2)
        #expect(await partials.drained().isEmpty)  // the partial was cancelled, not emitted
    }
}

/// Returns "w…" text at once for its first calls; from call `holdFromCall` on, waits for the gate.
final class HoldingTranscriber: SpeechTranscribing, Sendable {
    private let count = Mutex(0)
    private let holdFromCall: Int
    private let gate: Gate

    init(holdFromCall: Int, gate: Gate) {
        self.holdFromCall = holdFromCall
        self.gate = gate
    }

    var calls: Int { count.withLock { $0 } }

    func prepare() async throws {}

    func transcribe(samples: [Float]) async throws -> Transcript {
        let call = count.withLock { value -> Int in
            value += 1
            return value
        }
        if call >= holdFromCall { await gate.wait() }
        return Transcript(text: "w\(call)", language: "it", isFinal: true)
    }
}

/// Reads a partials stream in the background.
final class SegmentPartialCollector: Sendable {
    private final class Store: Sendable {
        let state = Mutex((items: [SpeechPartial](), finished: false))
    }

    private let store: Store
    private let task: Task<Void, Never>

    init(_ stream: AsyncStream<SpeechPartial>) {
        let store = Store()
        self.store = store
        task = Task {
            for await item in stream { store.state.withLock { $0.items.append(item) } }
            store.state.withLock { $0.finished = true }
        }
    }

    var items: [SpeechPartial] { store.state.withLock { $0.items } }
    var isFinished: Bool { store.state.withLock { $0.finished } }

    /// Everything the stream delivered, once it has finished (`stop()`) and been read to the end.
    func drained() async -> [SpeechPartial] {
        await task.value
        return items
    }
}
