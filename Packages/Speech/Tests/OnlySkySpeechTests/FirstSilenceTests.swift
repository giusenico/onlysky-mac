import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

// The look at the first silence of a segment, the transcript it saves, and the two degrees of early close.
// Same fakes as the rest of the suite. Here the "text" of a decode is how much speech its audio holds, in
// whole VAD frames: "s5" was read from five speech frames.

@Sendable private func spoken(_ samples: [Float]) -> String { "s\(samples.count { $0 == 0.9 } / 4_096)" }

extension StartWhileSpeakingTests {
    /// Five speech frames: long enough for three partials, and the next one of the usual rhythm would come
    /// after the first silent frame has ended.
    static let sentence = frames(2, 0.01) + frames(5, 0.9)
    static let sentenceSamples = preRoll + 5 * frame

    // MARK: - The first silence

    @Test("the first silent frame is read at once, whatever the interval; the rest of the silence is not")
    func firstSilenceIsReadOnce() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber(text: spoken)
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feedPaced(Self.sentence, to: capture, listener))
        #expect(transcriber.snapshot.calls.count == 3)
        #expect(await feedPaced(frames(1, 0.01), to: capture, listener))
        let calls = transcriber.snapshot.calls
        try #require(calls.count == 4)
        #expect(calls[3].count == Self.sentenceSamples + Self.frame)
        #expect(calls[3].count - calls[2].count < 5_600)  // sooner than the 350 ms interval
        #expect(await feedPaced(frames(2, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(transcriber.snapshot.calls.count == 4)
        await listener.stop()

        let items = await partials.drained()
        #expect(items.map(\.text) == ["s2", "s3", "s4", "s5"])
        #expect(items.map(\.coversSpeech) == [false, false, false, true])
        #expect(items.last?.isStable == false)  // `isStable` keeps its meaning: these words are new
    }

    @Test("the silent partial is stable too when it repeats the one before")
    func silentAndStable() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: FakeTranscriber(text: { _ in "apri firefox" }))
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        await listener.stop()
        let last = await partials.drained().last { !$0.discarded }
        #expect(last?.isStable == true)
        #expect(last?.coversSpeech == true)
    }

    @Test("speech that resumes starts the usual rhythm again, and its own silence is read again")
    func everySilenceIsReadOnce() async throws {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber(text: spoken)
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        let afterFirst = transcriber.snapshot.calls.count
        #expect(await feedPaced(frames(1, 0.01), to: capture, listener))
        #expect(transcriber.snapshot.calls.count == afterFirst)
        #expect(await feedPaced(frames(5, 0.9), to: capture, listener))
        let resumed = transcriber.snapshot.calls.dropFirst(afterFirst - 1).map(\.count)
        #expect(resumed.count >= 3)
        #expect(zip(resumed.dropFirst(2), resumed.dropFirst()).allSatisfy { $0 - $1 == 5_760 })
        #expect(await feedPaced(frames(3, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        await listener.stop()

        let items = await partials.drained()
        #expect(items.filter(\.coversSpeech).map(\.text) == ["s5", "s10"])
        #expect(items.last?.coversSpeech == true)
        #expect(segments.segments.map(\.transcript) == ["s10"])
    }

    @Test("audio not yet judged by the VAD is left out: it may be the next words")
    func unjudgedAudioIsLeftOut() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        let segments = SegmentCollector(listener.segments)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(4, 0.9), to: capture, listener))
        transcriber.hold()
        #expect(await feed(frames(1, 0.01), to: capture, listener))  // the usual rhythm comes first
        #expect(await eventually { transcriber.calls.count == 3 })
        #expect(await feed([Float](repeating: 0.9, count: 5 * Self.chunk), to: capture, listener))  // 200 ms of new speech
        transcriber.release()
        #expect(await eventually { transcriber.calls.count == 4 })
        transcriber.release()
        #expect(await eventually { partials.items.last?.coversSpeech == true })
        #expect(transcriber.calls.last?.count == Self.preRoll + 5 * Self.frame)

        // Closed at once: the new speech belongs to the next segment, and so do its words.
        await listener.closeSegmentEarly(try #require(listener.openSegmentID), confidence: .certain)
        #expect(await feed([0.9], to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.transcript == "s4")
        #expect(segments.segments.first?.samples == transcriber.calls.last)
        await listener.stop()
    }

    @Test("a decode running when the silence begins ends first; the silent one follows at once, with the audio of that moment")
    func silentDecodeWaitsForTheSlot() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        transcriber.hold()
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()

        #expect(await feed(Self.sentence + frames(2, 0.01), to: capture, listener))
        #expect(await eventually { transcriber.calls.count == 1 })
        transcriber.release()
        #expect(await eventually { transcriber.calls.count == 2 })  // no audio came meanwhile: nothing waits for a chunk
        #expect(transcriber.calls.last?.count == Self.sentenceSamples + 2 * Self.frame)
        #expect(await eventually { partials.items.count == 1 })
        #expect(partials.items.first?.coversSpeech == false)
        transcriber.release()
        #expect(await eventually { partials.items.count == 2 })
        #expect(partials.items.last?.coversSpeech == true)

        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.transcript == "s5")
        #expect(transcriber.calls.count == 2)
        #expect(transcriber.maxInFlight == 1)
        await listener.stop()
    }

    @Test("the slot becomes free while the VAD judges the next silent frame: the silence is still read once")
    func slotFreedDuringAFrame() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        let vad = StepVAD()
        let listener = VADContinuousListener(
            capture: capture, vad: vad, isModelCached: { true }, configuration: .default, partialTranscriber: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(4, 0.9), to: capture, listener))
        transcriber.hold()
        #expect(await feed(frames(1, 0.01), to: capture, listener))  // the usual rhythm has the slot, the look waits
        #expect(await eventually { transcriber.calls.count == 3 })
        vad.hold()
        capture.feed(frames(1, 0.01))
        #expect(await eventually { vad.isWaiting })
        transcriber.release()
        #expect(await eventually { transcriber.calls.count == 4 })
        let total = 8 * Self.frame
        vad.release()
        #expect(await eventually { listener.consumedSamples == total })
        transcriber.release()
        #expect(await eventually { partials.items.last?.coversSpeech == true })
        #expect(!listener.isPartialDecoding)
        #expect(transcriber.calls.count == 4)
        await listener.stop()
    }

    @Test("speech that resumes before the slot is free: the silent decode is given up, the usual rhythm goes on")
    func speechResumesBeforeTheSlotIsFree() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        transcriber.hold()
        let listener = makeListener(capture, partials: transcriber)
        try await listener.start()
        #expect(await feed(Self.sentence + frames(1, 0.01) + frames(1, 0.9), to: capture, listener))
        #expect(await eventually { transcriber.calls.count == 1 })
        transcriber.release()
        #expect(await eventually { !listener.isPartialDecoding })
        #expect(transcriber.calls.count == 1)
        #expect(await feed([Float](repeating: 0.9, count: Self.chunk), to: capture, listener))
        #expect(await eventually { transcriber.calls.count == 2 })
        #expect(transcriber.calls.last?.count == Self.sentenceSamples + 2 * Self.frame + Self.chunk)
        await listener.stop()
    }

    @Test("speech that resumes while the silent decode runs: its text is shown, but does not cover the speech")
    func speechResumesDuringTheSilentDecode() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feedPaced(Self.sentence, to: capture, listener))
        transcriber.hold()
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(await eventually { transcriber.calls.count == 4 })
        #expect(await feed(frames(1, 0.9), to: capture, listener))
        transcriber.release()
        #expect(await eventually { partials.items.count == 4 })
        #expect(partials.items.last?.text == "s5")
        #expect(partials.items.last?.coversSpeech == false)

        // The next decode never answers: the segment ends with a last partial that misses its last words.
        #expect(await feed(frames(3, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.transcript == nil)
        await listener.stop()
    }

    @Test("a decode left over from the segment before does not keep the next one's silence from being read")
    func leftoverDecode() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        transcriber.hold()
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(Self.sentence + frames(3, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(await feed(frames(3, 0.9) + frames(1, 0.01), to: capture, listener))
        #expect(transcriber.calls.count == 1)  // the first segment's, deaf to its cancellation
        transcriber.release()
        #expect(await eventually { transcriber.calls.count == 2 })
        transcriber.release()
        #expect(await eventually { !partials.items.isEmpty })
        #expect(partials.items.map(\.text) == ["s3"])
        #expect(partials.items.map(\.coversSpeech) == [true])
        #expect(segments.segments.first?.transcript == nil)
        await listener.stop()
    }

    @Test("partials switched on during the silence: it is read then")
    func switchedOnInTheSilence() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let partials = SegmentPartialCollector(listener.partials)
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        listener.setPartialTranscriber(FakeTranscriber(text: spoken))
        #expect(await feedPaced([Float](repeating: 0.01, count: 2 * Self.chunk), to: capture, listener))
        #expect(await eventually { !partials.items.isEmpty })
        #expect(partials.items.map(\.coversSpeech) == [true])
        await listener.stop()
    }

    @Test("a new epoch forgets the silence that was read and the decode that was waiting", arguments: ["mute", "push-to-talk", "restart"])
    func newEpoch(_ how: String) async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        var segments = SegmentCollector(listener.segments)
        func interrupt() async throws {
            switch how {
            case "mute":
                await listener.setMuted(true)
                await listener.setMuted(false)
            case "push-to-talk":
                await listener.setPushToTalkActive(true)
                await listener.setPushToTalkActive(false)
            default:
                await listener.stop()
                segments = SegmentCollector(listener.segments)
                try await listener.start()
            }
        }
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        #expect(transcriber.calls.count == 4)
        try await interrupt()
        #expect(await feedPaced(frames(3, 0.01), to: capture, listener))
        #expect(segments.segments.isEmpty)

        // The same sentence again, as many speech frames into the new epoch: read again.
        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        #expect(transcriber.calls.count == 8)
        #expect(await feedPaced(frames(2, 0.01), to: capture, listener))
        let collected = segments
        #expect(await eventually { collected.segments.count == 1 })
        #expect(collected.segments.first?.transcript == "s5")

        // A silent decode still waiting for the slot is never made.
        transcriber.hold()
        #expect(await feed(Self.sentence + frames(1, 0.01), to: capture, listener))
        #expect(await eventually { transcriber.calls.count == 9 })
        try await interrupt()
        transcriber.release()
        #expect(await eventually { !listener.isPartialDecoding })
        #expect(transcriber.calls.count == 9)
        await listener.stop()
    }

    // MARK: - The transcript of a segment

    @Test("a segment carries the text of the partial that read all of it: after the full pause and after an early close",
        arguments: [nil, EarlyCloseConfidence.certain, .likely])
    func transcriptIsKept(closing confidence: EarlyCloseConfidence?) async throws {
        let engine = FakeRecognitionEngine(text: "Apri Firefox.")
        let parakeet = ParakeetTranscriber(engine: engine)
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, partials: parakeet)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        if let confidence { await listener.closeSegmentEarly(try #require(listener.openSegmentID), confidence: confidence) }
        #expect(await feedPaced(frames(2, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        let segment = try #require(segments.segments.first)
        #expect(segment.transcript == "Apri Firefox.")
        #expect(try await parakeet.transcribe(samples: segment.samples).text == segment.transcript)
        #expect(Set(engine.hints) == ["it"])
        await listener.stop()
    }

    @Test("no transcript without partials, nor when the last look failed, heard nothing or came in another script")
    func noTranscript() async throws {
        let failing = StepTranscriber()
        let cases: [(any SpeechTranscribing)?] = [
            nil,
            failing,
            FakeTranscriber(text: { $0.last == 0.01 ? " " : "apri" }),
            ParakeetTranscriber(engine: FakeRecognitionEngine(text: "Апри Файфокс.")),
        ]
        for (index, transcriber) in cases.enumerated() {
            let capture = FakeAudioCapture()
            let listener = makeListener(capture, partials: transcriber)
            let segments = SegmentCollector(listener.segments)
            try await listener.start()
            #expect(await feedPaced(Self.sentence, to: capture, listener))
            failing.fail()
            #expect(await feedPaced(frames(3, 0.01), to: capture, listener))
            #expect(await eventually { segments.segments.count == 1 })
            #expect(segments.segments.first?.transcript == nil, "case \(index)")
            await listener.stop()
        }
    }

    @Test("speech after the text was read: no transcript, even if no later partial came")
    func speechAfterTheTranscript() async throws {
        let capture = FakeAudioCapture()
        let transcriber = StepTranscriber()
        let listener = makeListener(capture, partials: transcriber)
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(1, 0.01), to: capture, listener))
        #expect(await eventually { partials.items.last?.coversSpeech == true })
        transcriber.hold()
        #expect(await feed(frames(1, 0.9) + frames(3, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.transcript == nil)
        await listener.stop()
    }

    @Test("no transcript for a segment cut at the maximum length, nor for the one that continues it")
    func noTranscriptAcrossACut() async throws {
        // Cut in the second silent frame, after all the speech was read.
        let capture = FakeAudioCapture()
        let listener = makeListener(
            capture, partials: FakeTranscriber(text: spoken), configuration: .init(maximumSegment: 1.95))
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(3, 0.01), to: capture, listener))
        await listener.stop()
        #expect(await partials.drained().last { !$0.discarded }?.coversSpeech == true)
        #expect(segments.segments.map(\.samples.count) == [31_200])
        #expect(segments.segments.map(\.transcript) == [nil])

        // Cut in the middle of the speech.
        let capture2 = FakeAudioCapture()
        let listener2 = makeListener(
            capture2, partials: FakeTranscriber(text: spoken), configuration: .init(maximumSegment: 3))
        let partials2 = SegmentPartialCollector(listener2.partials)
        let segments2 = SegmentCollector(listener2.segments)
        try await listener2.start()
        #expect(await feedPaced(frames(2, 0.01) + frames(14, 0.9) + frames(3, 0.01), to: capture2, listener2))
        #expect(await eventually { segments2.segments.count == 2 })
        await listener2.stop()
        #expect(await partials2.drained().last?.coversSpeech == true)
        #expect(segments2.segments.map(\.transcript) == [nil, nil])
    }

    @Test("two engines: a text only one of them gave is shown but is no transcript", arguments: [true, false])
    func oneEngineIsNoTranscript(appleIsLate: Bool) async throws {
        let sleeper = ManualSleeper()
        if appleIsLate { sleeper.gate.open() }
        let blended = BlendedTranscriber(
            parakeet: ScriptedTranscriber("Avvialo?"), apple: ScriptedTranscriber("Avvialo", held: appleIsLate),
            knownNames: { [] }, sleep: { try await sleeper.sleep($0) })
        let capture = FakeAudioCapture()
        // No partial before the silence, so that one decode is all there is to follow.
        let listener = makeListener(capture, partials: blended, configuration: .init(firstPartialAfter: 60))
        let partials = SegmentPartialCollector(listener.partials)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feedPaced(Self.sentence + frames(3, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        await listener.stop()
        #expect(await partials.drained().map(\.coversSpeech) == [true])
        #expect(segments.segments.first?.transcript == (appleIsLate ? nil : "Avvialo?"))
    }

    @Test("SpeechSegment: no transcript by default, and it counts for equality")
    func segmentTranscript() {
        #expect(SpeechSegment(samples: [0.1]).transcript == nil)
        #expect(SpeechSegment(samples: [0.1], transcript: "apri") != SpeechSegment(samples: [0.1]))
    }

    // MARK: - Two degrees of early close

    /// Listens to three speech frames, asks to close as `requests` say, then hears silent frames one by one:
    /// how many it took for the segment to end.
    private func silentFramesToClose(
        _ requests: [EarlyCloseConfidence], configuration: VADContinuousListener.Configuration = .default
    ) async throws -> Int {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture, configuration: configuration)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        let id = try #require(listener.openSegmentID)
        for request in requests { await listener.closeSegmentEarly(id, confidence: request) }
        var count = 0
        while listener.openSegmentID == id, count < 10 {
            #expect(await feed(frames(1, 0.01), to: capture, listener))
            count += 1
        }
        await listener.stop()
        #expect(await eventually { segments.isFinished })
        #expect(segments.segments.count == 1)
        return count
    }

    @Test("certain closes after one silent frame, likely after two, nothing asked after three; certain wins in any order")
    func degreesOfEarlyClose() async throws {
        #expect(VADContinuousListener.Configuration.default.likelyCloseSilence == 0.5)
        #expect(try await silentFramesToClose([]) == 3)
        #expect(try await silentFramesToClose([.likely]) == 2)
        #expect(try await silentFramesToClose([.certain]) == 1)
        #expect(try await silentFramesToClose([.likely, .certain]) == 1)
        #expect(try await silentFramesToClose([.certain, .likely]) == 1)
        #expect(try await silentFramesToClose([.likely], configuration: .init(likelyCloseSilence: 0.2)) == 1)
    }

    @Test("a likely close becomes certain during the silence itself, and a certain one is not weakened there")
    func upgradedInTheSilence() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        await listener.closeSegmentEarly(try #require(listener.openSegmentID), confidence: .likely)
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        let id = try #require(listener.openSegmentID)  // one silent frame is not enough for a likely one
        await listener.closeSegmentEarly(id, confidence: .certain)
        #expect(await feed([0.01], to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })

        #expect(await feed([Float](repeating: 0.01, count: Self.frame - 1), to: capture, listener))  // whole frames again
        #expect(await feed(frames(3, 0.9), to: capture, listener))
        let next = try #require(listener.openSegmentID)
        await listener.closeSegmentEarly(next, confidence: .certain)
        #expect(await feed([Float](repeating: 0.01, count: Self.chunk), to: capture, listener))  // taken by the listener
        await listener.closeSegmentEarly(next, confidence: .likely)
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(await eventually { segments.segments.count == 2 })
        await listener.stop()
    }

    @Test("speech after a likely request withdraws it; asked again after two silent frames it closes at once")
    func likelyIsWithdrawn() async throws {
        let capture = FakeAudioCapture()
        let listener = makeListener(capture)
        let segments = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9), to: capture, listener))
        let id = try #require(listener.openSegmentID)
        await listener.closeSegmentEarly(id, confidence: .likely)
        #expect(await feed(frames(1, 0.01) + frames(1, 0.9) + frames(2, 0.01), to: capture, listener))
        #expect(listener.openSegmentID == id)
        #expect(segments.segments.isEmpty)
        await listener.closeSegmentEarly(id + 1, confidence: .likely)  // wrong id: ignored
        #expect(await feed([0.01], to: capture, listener))
        #expect(listener.openSegmentID == id)
        await listener.closeSegmentEarly(id, confidence: .likely)
        #expect(await feed([0.01], to: capture, listener))
        #expect(await eventually { segments.segments.count == 1 })
        #expect(segments.segments.first?.samples.count == Self.preRoll + 5 * Self.frame + 4_800)
        await listener.stop()
    }

    @Test("a conformer that only knows one early close gets both degrees there")
    func confidenceDefault() async {
        final class OneDegree: ContinuousListening {
            let asked = Mutex<[Int]>([])
            var segments: AsyncStream<SpeechSegment> { AsyncStream { $0.finish() } }
            func start() async throws {}
            func stop() async {}
            func setMuted(_ muted: Bool) async {}
            func closeSegmentEarly(_ segmentID: Int) async { asked.withLock { $0.append(segmentID) } }
        }
        let listener = OneDegree()
        let existential: any ContinuousListening = listener
        await existential.closeSegmentEarly(1, confidence: .likely)
        await existential.closeSegmentEarly(2, confidence: .certain)
        #expect(listener.asked.withLock { $0 } == [1, 2])
    }

    // MARK: - All of it at once

    @Test("whatever the timing, a transcript has all the speech of its segment and no more", arguments: 0..<24)
    func transcriptsNeverMissSpeech(seed: Int) async throws {
        var random = SplitMix(seed: UInt64(seed))
        let capture = FakeAudioCapture()
        // The exact number of speech samples in the audio, after a delay of its own.
        let transcriber = UnsteadyTranscriber(seed: UInt64(seed))
        let listener = makeListener(capture, partials: transcriber)
        let segments = SegmentCollector(listener.segments)
        let partials = listener.partials
        let app = Task { () -> [SpeechPartial] in
            var items: [SpeechPartial] = []
            for await partial in partials {
                items.append(partial)
                guard partial.coversSpeech, partial.audioMs % 3 != 0 else { continue }
                await listener.closeSegmentEarly(partial.segmentID, confidence: partial.audioMs % 2 == 0 ? .certain : .likely)
            }
            return items
        }
        try await listener.start()
        var fed = 0
        for piece in 0..<24 {
            let speech = piece.isMultiple(of: 2)
            let count = Int.random(in: speech ? 4_000...16_000 : 1_000...24_000, using: &random)
            let samples = [Float](repeating: speech ? 0.9 : 0.01, count: count)
            for start in stride(from: 0, to: count, by: Self.chunk) {
                capture.feed(Array(samples[start..<min(start + Self.chunk, count)]))
                // A few chunks pass during each decode, as with a real microphone.
                if Bool.random(using: &random) { try await Task.sleep(for: .microseconds(300)) }
            }
            fed += count
            if Int.random(in: 0..<12, using: &random) == 0 {
                await listener.setMuted(true)
                await listener.setMuted(false)
            }
        }
        capture.feed(frames(4, 0.01))
        fed += 4 * Self.frame
        let total = fed
        #expect(await eventually { listener.consumedSamples == total })
        // One sentence at leisure, so that every run has a transcript to check, however slow the machine.
        #expect(await feedPaced(Self.sentence + frames(3, 0.01), to: capture, listener))
        await listener.stop()

        #expect(await eventually { segments.isFinished })
        let read = segments.segments.filter { $0.transcript != nil }
        #expect(!read.isEmpty)
        for segment in read { #expect(segment.transcript == UnsteadyTranscriber.text(segment.samples)) }
        let items = await app.value
        for (_, ofSegment) in Dictionary(grouping: items.filter(\.coversSpeech), by: \.segmentID) {
            #expect(Set(ofSegment.map(\.text)).count == ofSegment.count)  // one look per silence
        }
        #expect(transcriber.maxInFlight <= 1)
    }
}

/// Each decode answers at once until `hold()`; from then on each one waits for its own `release()`, deaf to
/// cancellation.
final class StepTranscriber: SpeechTranscribing, Sendable {
    private struct State {
        var calls: [[Float]] = []
        var waiting: [OneShotSignal] = []
        var isHolding = false
        var isFailing = false
        var inFlight = 0
        var maxInFlight = 0
    }

    private let state = Mutex(State())

    var calls: [[Float]] { state.withLock { $0.calls } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    func hold() { state.withLock { $0.isHolding = true } }
    func fail() { state.withLock { $0.isFailing = true } }

    /// Lets the oldest decode waiting go on.
    func release() {
        state.withLock { $0.waiting.isEmpty ? nil : $0.waiting.removeFirst() }?.fire()
    }

    func prepare() async throws {}

    func transcribe(samples: [Float]) async throws -> Transcript {
        let signal = state.withLock { state -> OneShotSignal? in
            state.calls.append(samples)
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
            guard state.isHolding else { return nil }
            let signal = OneShotSignal()
            state.waiting.append(signal)
            return signal
        }
        await signal?.wait()
        let fails = state.withLock { state -> Bool in
            state.inFlight -= 1
            return state.isFailing
        }
        if fails { throw LoadFailure() }
        return Transcript(text: spoken(samples), language: "it", isFinal: true)
    }
}

/// `FakeFrameVAD` that, between `hold()` and `release()`, keeps the frame it is judging.
final class StepVAD: VoiceActivityEngine, Sendable {
    private let state = Mutex((isHolding: false, waiting: OneShotSignal?.none))

    var isPrepared: Bool { true }
    var isWaiting: Bool { state.withLock { $0.waiting != nil } }

    func hold() { state.withLock { $0.isHolding = true } }
    func release() {
        state.withLock { state -> OneShotSignal? in
            state.isHolding = false
            defer { state.waiting = nil }
            return state.waiting
        }?.fire()
    }

    func prepare() async throws {}
    func reset() async {}

    func probability(ofFrame frame: [Float]) async throws -> Float {
        let signal = state.withLock { state -> OneShotSignal? in
            guard state.isHolding else { return nil }
            let signal = OneShotSignal()
            state.waiting = signal
            return signal
        }
        await signal?.wait()
        return frame.map(abs).max() ?? 0
    }
}

/// Counts the speech samples it is given, after a random delay of up to 1.5 ms.
final class UnsteadyTranscriber: SpeechTranscribing, Sendable {
    private let state: Mutex<(random: SplitMix, inFlight: Int, maxInFlight: Int)>

    init(seed: UInt64) { state = Mutex((SplitMix(seed: seed ^ 0xA5A5), 0, 0)) }

    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    static func text(_ samples: [Float]) -> String { "\(samples.count { $0 == 0.9 })" }

    func prepare() async throws {}

    func transcribe(samples: [Float]) async throws -> Transcript {
        let delay = state.withLock { state -> Int in
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
            return Int.random(in: 0...1_500, using: &state.random)
        }
        defer { state.withLock { $0.inFlight -= 1 } }
        try await Task.sleep(for: .microseconds(delay))
        return Transcript(text: Self.text(samples), language: "it", isFinal: true)
    }
}
