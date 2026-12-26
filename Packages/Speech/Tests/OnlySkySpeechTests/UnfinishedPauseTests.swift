import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkySpeech

/// A sentence that cannot be over is waited for longer (`ContinuousListening.expectMore`). Same fakes as the rest of the suite: a
/// frame's probability is its loudest sample.
@Suite("The pause after a sentence that is plainly not over")
struct UnfinishedPauseTests {
    private static let frame = 4_096

    private func start() async throws -> (FakeAudioCapture, VADContinuousListener, SegmentCollector) {
        let capture = FakeAudioCapture()
        let listener = VADContinuousListener(
            capture: capture, vad: FakeFrameVAD(), between: FakeFrameVAD(), isModelCached: { true }, configuration: .default)
        try await listener.start()
        return (capture, listener, SegmentCollector(listener.segments))
    }

    private func feed(_ level: Float, _ count: Int, to rig: (capture: FakeAudioCapture, listener: VADContinuousListener, segments: SegmentCollector)) async -> Bool {
        let target = rig.listener.consumedSamples + count
        rig.capture.feed([Float](repeating: level, count: count))
        return await eventually { rig.listener.consumedSamples == target }
    }

    /// Feeds silence in 32 ms steps until the sentence closes; how much of it that took, in ms.
    private func silenceToClose(_ rig: (FakeAudioCapture, VADContinuousListener, SegmentCollector)) async -> Int? {
        for step in 1...80 {
            guard await feed(0.01, 512, to: rig) else { return nil }
            if rig.1.openSegmentID == nil { return step * 32 }
        }
        return nil
    }

    @Test("it lasts 1.6 s, in half frames; words that come within it are the same sentence, and after them the pause is the usual one")
    func longer() async throws {
        let rig = try await start()
        #expect(await feed(0.9, 3 * Self.frame, to: rig))
        let id = try #require(rig.1.openSegmentID)
        #expect(await feed(0.01, Self.frame, to: rig))
        await rig.1.expectMore(in: id)
        // 1.5 s of silence in all.
        #expect(await feed(0.01, 24_000 - Self.frame, to: rig))
        #expect(rig.1.openSegmentID == id)
        #expect(await feed(0.9, 2 * Self.frame, to: rig))
        #expect(rig.1.openSegmentID == id)
        #expect(await silenceToClose(rig).map { (736...896).contains($0) } == true)
        #expect(await eventually { rig.2.segments.count == 1 })
        await rig.1.stop()

        let alone = try await start()
        #expect(await feed(0.9, 3 * Self.frame, to: alone))
        let only = try #require(alone.1.openSegmentID)
        #expect(await feed(0.01, Self.frame, to: alone))
        await alone.1.expectMore(in: only)
        #expect(await silenceToClose(alone) == 1_664 - 256)
        #expect(await eventually { alone.2.segments.first?.closingSilence == 1.664 })
        await alone.1.stop()
    }

    @Test("an early close asked for closes when it would have, before or after; another sentence's request counts for nothing")
    func earlyCloseWins() async throws {
        for closesFirst in [true, false] {
            let rig = try await start()
            #expect(await feed(0.9, 3 * Self.frame, to: rig))
            let id = try #require(rig.1.openSegmentID)
            #expect(await feed(0.01, Self.frame, to: rig))
            if closesFirst { await rig.1.closeSegmentEarly(id, confidence: .likely) }
            await rig.1.expectMore(in: id)
            if !closesFirst { await rig.1.closeSegmentEarly(id, confidence: .likely) }
            #expect(await silenceToClose(rig) == 512 - 256)
            await rig.1.stop()
        }
        let rig = try await start()
        #expect(await feed(0.9, 3 * Self.frame, to: rig))
        #expect(await feed(0.01, Self.frame, to: rig))
        await rig.1.expectMore(in: try #require(rig.1.openSegmentID) + 1)
        #expect(await silenceToClose(rig) == 768 - 256)
        await rig.1.stop()
    }

    @Test("asked for while the voice goes on again, it is for words already gone: the next silence is the usual one")
    func tooLate() async throws {
        let rig = try await start()
        #expect(await feed(0.9, 3 * Self.frame, to: rig))
        await rig.1.expectMore(in: try #require(rig.1.openSegmentID))
        #expect(await silenceToClose(rig) == 768)
        await rig.1.stop()
    }
}
