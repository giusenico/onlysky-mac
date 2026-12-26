// A listener that is on and hears nothing: a capture that is alive and delivers no audio, a VAD that fails at every frame. Both end the
// listening session, so that the app takes the microphone back, instead of being silence for ever. Fake microphone, VAD and clock.
import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

/// The clock of the watch over a capture: each pause lasts until the test ends it.
private final class Looks: Sendable {
    private let waiting = Mutex<[CheckedContinuation<Void, Never>]>([])

    func pause(_ duration: Duration) async {
        await withCheckedContinuation { continuation in waiting.withLock { $0.append(continuation) } }
    }

    /// Ends `count` pauses one after the other. False if nobody was watching any more.
    func pass(_ count: Int = 1) async -> Bool {
        for _ in 0..<count {
            guard await eventually(timeout: .milliseconds(300), { waiting.withLock { !$0.isEmpty } }) else { return false }
            waiting.withLock { $0.isEmpty ? nil : $0.removeFirst() }?.resume()
        }
        return true
    }
}

/// `FakeFrameVAD` that can be broken; reloading it repairs it.
private final class BreakableVAD: VoiceActivityEngine, Sendable {
    struct Broken: Error {}
    private let state = Mutex((isBroken: false, reloads: 0))
    let isPrepared = true

    var reloads: Int { state.withLock { $0.reloads } }
    func breakDown() { state.withLock { $0.isBroken = true } }
    func repair() { state.withLock { $0.isBroken = false } }

    func prepare() async throws {}
    func probability(ofFrame frame: [Float]) async throws -> Float {
        if state.withLock({ $0.isBroken }) { throw Broken() }
        return frame.map(abs).max() ?? 0
    }
    func reset() async {}
    func reload() async { state.withLock { $0 = (false, $0.reloads + 1) } }
}

@Suite("A listener that hears nothing ends")
struct DeafListenerTests {
    private func makeListener(_ capture: FakeAudioCapture, vad: VoiceActivityEngine = FakeFrameVAD(), looks: Looks = Looks()) -> VADContinuousListener {
        VADContinuousListener(
            capture: capture, vad: vad, isModelCached: { true }, configuration: .default, pause: { await looks.pause($0) })
    }

    private func feed(_ samples: [Float], to capture: FakeAudioCapture, _ listener: VADContinuousListener) async -> Bool {
        let target = listener.consumedSamples + samples.count
        capture.feed(samples)
        return await eventually { listener.consumedSamples == target }
    }

    /// Looks without a new chunk that end a capture: the first one only sees where it stands.
    private static let quietLooks = VADContinuousListener.quietLooks + 1

    @Test("No audio for a while: the capture is released and the session ends; it can be started again")
    func stalled() async throws {
        let (capture, looks) = (FakeAudioCapture(), Looks())
        let listener = makeListener(capture, looks: looks)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(frames(2, 0.01), to: capture, listener))
        #expect(await looks.pass(Self.quietLooks))
        #expect(await eventually { collector.isFinished })
        #expect(!listener.isListening)
        #expect(!capture.isCapturing)
        #expect(capture.stopCount == 1)

        let again = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9) + frames(4, 0.01), to: capture, listener))
        #expect(await eventually { again.segments.count == 1 })
        await listener.stop()
    }

    @Test("A device that starts slowly has more time for its first sound")
    func slowStart() async throws {
        let (capture, looks) = (FakeAudioCapture(), Looks())
        let listener = makeListener(capture, looks: looks)
        try await listener.start()
        #expect(await looks.pass(Self.quietLooks))
        #expect(await feed(frames(1, 0.01), to: capture, listener))
        #expect(await looks.pass(2))
        #expect(listener.isListening)
        await listener.stop()

        // The clock of the first one is still held.
        let later = Looks()
        let silent = makeListener(capture, looks: later)
        let collector = SegmentCollector(silent.segments)
        try await silent.start()
        #expect(await later.pass(VADContinuousListener.quietLooksAtFirst))
        #expect(await eventually { collector.isFinished })
    }

    @Test("Nothing but zeros for half a minute: told once, and the capture goes on; a quiet room is no such thing", arguments: [Float(0), 0.0001])
    func zeros(level: Float) async throws {
        let (capture, looks, told) = (FakeAudioCapture(), Looks(), CallCounter())
        let listener = makeListener(capture, looks: looks)
        listener.tellSilence { told.increment() }
        try await listener.start()
        for look in 1...(2 * VADContinuousListener.silentLooks) {
            #expect(await feed([Float](repeating: look == 1 ? level : 0, count: 640), to: capture, listener))
            #expect(await looks.pass())
            if look == VADContinuousListener.silentLooks - 1 { #expect(told.count == 0) }
        }
        #expect(await looks.pass())
        #expect(told.count == (level == 0 ? 1 : 0))
        #expect(listener.isListening && capture.startCount == 1)
        // It is unmuted: it hears.
        let collector = SegmentCollector(listener.segments)
        #expect(await feed(frames(3, 0.9) + frames(4, 0), to: capture, listener))
        #expect(await eventually { collector.segments.count == 1 })
        await listener.stop()
    }

    @Test("Headphones that give zeros for their first seconds, or until just before the half minute: nothing is said, then or later", arguments: [6, 59])
    func zerosAtFirst(looksOfZeros: Int) async throws {
        let (capture, looks, told) = (FakeAudioCapture(), Looks(), CallCounter())
        let listener = makeListener(capture, looks: looks)
        listener.tellSilence { told.increment() }
        try await listener.start()
        for look in 1...(2 * VADContinuousListener.silentLooks) {
            // The faintest hiss, once, and zeros again: a gate that closes between the words.
            let level: Float = look == looksOfZeros + 1 ? 0.00001 : 0
            #expect(await feed([Float](repeating: level, count: 640), to: capture, listener))
            #expect(await looks.pass())
        }
        #expect(told.count == 0 && listener.isListening)
        await listener.stop()
    }

    @Test("Audio that comes, muted or not, is a live capture; the owner's pauses are none of its business")
    func alive() async throws {
        let (capture, looks) = (FakeAudioCapture(), Looks())
        let listener = makeListener(capture, looks: looks)
        try await listener.start()
        await listener.setMuted(true)
        for _ in 0..<(3 * Self.quietLooks) {
            #expect(await feed([Float](repeating: 0.01, count: 640), to: capture, listener))
            #expect(await looks.pass())
        }
        await listener.setMuted(false)
        #expect(listener.isListening)
        // Push-to-talk holds the microphone: nothing comes, and nobody watches.
        await listener.setPushToTalkActive(true)
        _ = await looks.pass(Self.quietLooks)
        #expect(listener.isListening)
        await listener.setPushToTalkActive(false)
        #expect(capture.startCount == 2)
        #expect(listener.isListening)
        await listener.stop()
        // Stopped: the watch goes too.
        _ = await looks.pass(2)
        #expect(await looks.pass() == false)
    }

    @Test("A VAD that fails at every frame for two seconds: the session ends and the model is loaded again; now and then is silence")
    func brokenVAD() async throws {
        let (capture, vad) = (FakeAudioCapture(), BreakableVAD())
        let listener = makeListener(capture, vad: vad)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()
        for _ in 0..<3 {
            vad.breakDown()
            #expect(await feed(frames(VADContinuousListener.failedFramesLimit - 1, 0.9), to: capture, listener))
            vad.repair()
            #expect(await feed(frames(1, 0.01), to: capture, listener))
        }
        #expect(listener.isListening && vad.reloads == 0)

        vad.breakDown()
        capture.feed(frames(VADContinuousListener.failedFramesLimit, 0.9))
        #expect(await eventually { collector.isFinished })
        #expect(!capture.isCapturing)

        let again = SegmentCollector(listener.segments)
        try await listener.start()
        #expect(vad.reloads == 1)
        #expect(await feed(frames(2, 0.01) + frames(3, 0.9) + frames(4, 0.01), to: capture, listener))
        #expect(await eventually { again.segments.count == 1 })
        await listener.stop()
    }
}

/// The silence a sentence was closed after: the last word is known only by it.
@Suite("The closing silence")
struct ClosingSilenceTests {
    private func parameters() -> SpeechSegmenter.Parameters { VADContinuousListener.parameters(for: .default) }

    private func ended(_ levels: [Float], closing: EarlyCloseConfidence? = nil) -> [SpeechSegmenter.Ended] {
        var segmenter = SpeechSegmenter(parameters())
        var ended: [SpeechSegmenter.Ended] = []
        for level in levels {
            ended += segmenter.feed(frames(1, level), probability: level)
            if let closing, segmenter.isPausing, let id = segmenter.openSegmentID,
               let early = segmenter.requestEarlyClose(of: id, confidence: closing, at: segmenter.fedSamples) {
                ended.append(early)
            }
        }
        return ended
    }

    @Test("The full pause is three silent frames; an early close one or two")
    func lengths() {
        #expect(ended([0.01, 0.9, 0.9, 0.01, 0.01, 0.01]).map(\.segment?.closingSilence) == [0.768])
        #expect(ended([0.01, 0.9, 0.9, 0.01, 0.01, 0.01], closing: .certain).map(\.segment?.closingSilence) == [0.256])
        #expect(ended([0.01, 0.9, 0.9, 0.01, 0.01, 0.01], closing: .likely).map(\.segment?.closingSilence) == [0.512])
        // A pause inside the sentence is not its end.
        #expect(ended([0.9, 0.9, 0.01, 0.01, 0.9, 0.01, 0.01, 0.01]).map(\.segment?.closingSilence) == [0.768])
    }

    @Test("Cut while somebody is speaking: none")
    func cut() {
        let segments = ended([Float](repeating: 0.9, count: 90)).compactMap(\.segment)
        #expect(!segments.isEmpty && segments.allSatisfy { $0.closingSilence == 0 })
    }

    @Test("It comes with the segment the listener delivers")
    func delivered() async throws {
        let capture = FakeAudioCapture()
        let listener = VADContinuousListener(capture: capture, vad: FakeFrameVAD(), isModelCached: { true }, configuration: .default)
        let collector = SegmentCollector(listener.segments)
        try await listener.start()
        capture.feed(frames(2, 0.01) + frames(3, 0.9) + frames(5, 0.01))
        #expect(await eventually { collector.segments.count == 1 })
        #expect(collector.segments.first?.closingSilence == 0.768)
        await listener.stop()
    }
}
