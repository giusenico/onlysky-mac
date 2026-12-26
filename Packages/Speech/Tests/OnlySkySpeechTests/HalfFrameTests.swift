import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

/// The second row of VAD frames, half a frame after the first: a silence is seen sooner, and a sentence is cut no more often by a
/// pause in the middle of it. Same fakes as the rest of the suite: a frame's probability is its loudest sample.
@Suite("Two rows of VAD frames, half a frame apart")
struct HalfFrameTests {
    private static let frame = 4_096
    private static let half = 2_048
    private static let chunk = 640
    private static let preRoll = 6_400

    private struct Rig {
        let capture: FakeAudioCapture
        let listener: VADContinuousListener
        let segments: SegmentCollector
        let transcriber: FakeTranscriber
    }

    private func rig(
        between: (any VoiceActivityEngine)? = FakeFrameVAD(), partials: Bool = false, maximumSegment: TimeInterval = 20
    ) async throws -> Rig {
        let capture = FakeAudioCapture()
        let transcriber = FakeTranscriber(text: { "s\($0.count)" })
        let listener = VADContinuousListener(
            capture: capture, vad: FakeFrameVAD(), between: between, isModelCached: { true },
            configuration: .init(maximumSegment: maximumSegment), partialTranscriber: partials ? transcriber : nil)
        try await listener.start()
        return Rig(capture: capture, listener: listener, segments: SegmentCollector(listener.segments), transcriber: transcriber)
    }

    private func level(_ level: Float, _ count: Int) -> [Float] { [Float](repeating: level, count: count) }

    private func feed(_ samples: [Float], to rig: Rig) async -> Bool {
        let target = rig.listener.consumedSamples + samples.count
        rig.capture.feed(samples)
        return await eventually { rig.listener.consumedSamples == target && !rig.listener.isPartialDecoding }
    }

    /// Feeds silence in 32 ms steps until the sentence closes; how much of it that took, in samples.
    private func silenceToClose(_ rig: Rig) async -> Int? {
        for step in 1...40 {
            guard await feed(level(0.01, 512), to: rig) else { return nil }
            if rig.listener.openSegmentID == nil { return step * 512 }
        }
        return nil
    }

    @Test("speech that ends in the middle of a frame: the full pause ends half a frame sooner; at the end of one, as before")
    func fullPause() async throws {
        for (speech, one, two) in [
            // The frame it ends in counts as speech: 128 ms of the silence are lost, then 768 ms.
            (5 * Self.frame + Self.half, Self.half + 3 * Self.frame, 3 * Self.frame),
            (5 * Self.frame, 3 * Self.frame, 3 * Self.frame),
        ] {
            for (between, expected) in [(nil, one), (FakeFrameVAD(), two)] as [(FakeFrameVAD?, Int)] {
                let rig = try await rig(between: between)
                #expect(await feed(level(0.9, speech), to: rig))
                #expect(await silenceToClose(rig) == expected)
                #expect(await eventually { rig.segments.segments.count == 1 })
                #expect(rig.segments.segments.first?.closingSilence == Double(3 * Self.frame) / 16_000)
                await rig.listener.stop()
            }
        }
    }

    @Test("wherever the sentence ends, never later than with one row; what is delivered is the same")
    func neverLater() async throws {
        for extra in stride(from: 0, to: Self.frame, by: 512) {
            var closings: [Int] = []
            var delivered: [[Float]] = []
            for between in [nil, FakeFrameVAD()] {
                let rig = try await rig(between: between)
                #expect(await feed(level(0.01, Self.frame) + level(0.9, 3 * Self.frame + extra), to: rig))
                closings.append(try #require(await silenceToClose(rig)))
                #expect(await eventually { rig.segments.segments.count == 1 })
                delivered.append(try #require(rig.segments.segments.first).samples)
                await rig.listener.stop()
            }
            #expect(closings[1] <= closings[0])
            #expect(closings[0] - closings[1] == (extra > 0 && extra <= Self.half ? Self.half : 0))
            #expect(delivered[0] == delivered[1])
        }
    }

    @Test("a certain early close waits for one and a half frames of silence: a pause of 300 ms never cuts, wherever it falls")
    func certainAndShortPauses() async throws {
        for offset in stride(from: 0, to: Self.frame, by: 512) {
            let rig = try await rig()
            #expect(await feed(level(0.9, 3 * Self.frame + offset), to: rig))
            let id = try #require(rig.listener.openSegmentID)
            await rig.listener.closeSegmentEarly(id, confidence: .certain)
            #expect(await feed(level(0.01, 4_800), to: rig))
            #expect(rig.listener.openSegmentID == id)
            #expect(await feed(level(0.9, 2 * Self.frame), to: rig))
            #expect(rig.listener.openSegmentID == id)
            #expect(rig.segments.segments.isEmpty)
            await rig.listener.stop()
        }
    }

    @Test("a certain close takes 384 ms, a likely one 512")
    func earlyCloses() async throws {
        for (confidence, silence) in [(EarlyCloseConfidence.certain, Self.frame + Self.half), (.likely, 2 * Self.frame)] {
            for speech in [3 * Self.frame, 3 * Self.frame + Self.half] {
                let rig = try await rig()
                #expect(await feed(level(0.9, speech), to: rig))
                await rig.listener.closeSegmentEarly(try #require(rig.listener.openSegmentID), confidence: confidence)
                #expect(await silenceToClose(rig) == silence)
                #expect(await eventually { rig.segments.segments.count == 1 })
                await rig.listener.stop()
            }
        }
    }

    @Test("the first silence is read as soon as either row sees it, once, with a whole frame of silence and nothing not yet judged")
    func firstLook() async throws {
        let rig = try await rig(partials: true)
        #expect(await feed(level(0.9, 3 * Self.frame + Self.half), to: rig))
        // The last chunk goes on past the frame of silence.
        #expect(await feed(level(0.01, Self.frame + 300), to: rig))
        let calls = rig.transcriber.snapshot.calls
        #expect(calls.last?.count == 4 * Self.frame + Self.half)
        #expect(await feed(level(0.01, Self.half), to: rig))
        #expect(rig.transcriber.snapshot.calls.count == calls.count)
        // Its text is the sentence's.
        #expect(await silenceToClose(rig) != nil)
        #expect(await eventually { rig.segments.segments.count == 1 })
        #expect(rig.segments.segments.first?.transcript == "s\(4 * Self.frame + Self.half)")
        await rig.listener.stop()
    }

    @Test("speech heard again by the second row holds an early close the first alone would have made")
    func resumedSpeech() async throws {
        let rig = try await rig()
        #expect(await feed(level(0.9, 3 * Self.frame) + level(0.01, 2 * Self.frame) + level(0.9, Self.half), to: rig))
        let id = try #require(rig.listener.openSegmentID)
        // 512 ms had passed when it was asked, but the owner is speaking again.
        await rig.listener.closeSegmentEarly(id, confidence: .likely)
        #expect(await feed(level(0.9, Self.half + 2 * Self.frame), to: rig))
        #expect(rig.listener.openSegmentID == id)
        #expect(rig.segments.segments.isEmpty)
        await rig.listener.stop()
    }

    @Test("between sentences the second row rests; the first word wakes it, afresh, and whoever asked is told once for each sentence")
    func rests() async throws {
        let (between, told) = (FakeFrameVAD(), CallCounter())
        let rig = try await rig(between: between)
        rig.listener.tellSpeech { told.increment() }
        #expect(await feed(level(0.01, 40 * Self.frame), to: rig))
        #expect(between.framesSeen == 0 && told.count == 0)
        let resets = between.resets
        for sentence in 1...2 {
            #expect(await feed(level(0.9, 3 * Self.frame), to: rig))
            #expect(between.resets == resets + sentence && told.count == sentence)
            #expect(await silenceToClose(rig) == 3 * Self.frame)
            let seen = between.framesSeen
            #expect(seen > 0)
            #expect(await feed(level(0.01, 40 * Self.frame), to: rig))
            #expect(between.framesSeen == seen)
        }
        await rig.listener.stop()
    }

    @Test("a second row that fails leaves things as with one; the sentence after starts as before; muting starts both again")
    func failingAndReset() async throws {
        let broken = FailingVAD()
        let rig = try await rig(between: broken)
        #expect(await feed(level(0.9, 3 * Self.frame + Self.half), to: rig))
        #expect(await silenceToClose(rig) == Self.half + 3 * Self.frame)
        await rig.listener.stop()

        let between = FakeFrameVAD()
        let second = try await self.rig(between: between)
        #expect(await feed(level(0.9, 3 * Self.frame + Self.half) + level(0.01, 3 * Self.frame) + level(0.9, 3 * Self.frame), to: second))
        #expect(await silenceToClose(second) != nil)
        #expect(await eventually { second.segments.segments.count == 2 })
        // The second sentence begins with its own pre-roll, and only silence in it.
        #expect(second.segments.segments.last?.samples.prefix(Self.preRoll).allSatisfy { $0 == 0.01 } == true)
        let resets = between.resets
        await second.listener.setMuted(true)
        await second.listener.setMuted(false)
        #expect(await feed(level(0.01, Self.chunk), to: second))
        #expect(between.resets == resets + 1)
        await second.listener.stop()
    }
}

private final class FailingVAD: VoiceActivityEngine, Sendable {
    var isPrepared: Bool { true }
    func prepare() async throws {}
    func probability(ofFrame frame: [Float]) async throws -> Float { throw SpeechModelError.notPrepared }
    func reset() async {}
}
