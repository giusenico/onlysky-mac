// The sounds that can be waited for: heard in the listener's own audio, only while it listens, never in what OnlySky says, and never on
// the strength of one look.
import Foundation
import SoundAnalysis
import Synchronization
import Testing
@testable import OnlySkySpeech

/// Every chunk is one look: 0.7 in it is a clap, 0.5 a doorbell.
private final class FakeClassifier: SoundClassifying {
    private let report: Report
    private let windows: [SoundTarget.Window]
    private var time = 0.0

    init(windows: [SoundTarget.Window], report: @escaping Report) throws {
        self.windows = windows
        self.report = report
    }

    func analyze(_ samples: [Float]) {
        for window in windows {
            let confidences: [String: Double] = samples.contains(0.7) ? ["slap_smack": 0.6] : samples.contains(0.5) ? ["door_bell": 0.9] : ["speech": 0.9, "clapping": 0.1]
            report(window, confidences, time)
        }
        time += 0.25
    }
}

private final class Heard: Sendable {
    private let names = Mutex<[String]>([])
    func add(_ name: String) { names.withLock { $0.append(name) } }
    var all: [String] { names.withLock { $0 } }
}

@Suite("Sounds to wait for")
struct SoundSpotterTests {
    private let clap = [Float](repeating: 0.7, count: 640), bell = [Float](repeating: 0.5, count: 640), quiet = [Float](repeating: 0, count: 640)

    private func listener(_ capture: FakeAudioCapture) -> VADContinuousListener {
        VADContinuousListener(capture: capture, vad: FakeFrameVAD(), isModelCached: { true }, configuration: .default)
    }

    private func feed(_ chunks: [[Float]], to capture: FakeAudioCapture, _ listener: VADContinuousListener) async {
        let target = listener.consumedSamples + chunks.reduce(0) { $0 + $1.count }
        for chunk in chunks { capture.feed(chunk) }
        #expect(await eventually { listener.consumedSamples == target })
    }

    private func targets(_ names: String...) -> [SoundTarget] { names.compactMap(SoundTarget.named) }

    @Test("two looks close to each other are a clap, one is not, two far apart are not")
    func twoLooks() async throws {
        let capture = FakeAudioCapture(), listener = listener(capture), heard = Heard()
        #expect(await listener.listen(for: targets("clap", "doorbell"), classifier: FakeClassifier.self) { heard.add($0) })
        try await listener.start()
        await feed([quiet, clap, quiet, quiet, quiet, clap, quiet, quiet, quiet, bell, bell, quiet], to: capture, listener)
        #expect(await eventually { heard.all == ["doorbell"] })
        await feed([clap, clap], to: capture, listener)
        #expect(await eventually { heard.all == ["doorbell", "clap"] })
        await listener.stop()
    }

    @Test("only the sounds asked for, and none once nothing is asked")
    func onlyAsked() async throws {
        let capture = FakeAudioCapture(), listener = listener(capture), heard = Heard()
        _ = await listener.listen(for: targets("doorbell"), classifier: FakeClassifier.self) { heard.add($0) }
        try await listener.start()
        await feed([clap, clap, bell, bell], to: capture, listener)
        #expect(await eventually { heard.all == ["doorbell"] })
        _ = await listener.listen(for: [], classifier: FakeClassifier.self) { heard.add($0) }
        await feed([bell, bell, bell], to: capture, listener)
        await listener.stop()
        #expect(heard.all == ["doorbell"])
    }

    @Test("while OnlySky speaks nothing is heard, and what came before does not join what comes after")
    func muted() async throws {
        let capture = FakeAudioCapture(), listener = listener(capture), heard = Heard()
        _ = await listener.listen(for: targets("clap", "doorbell"), classifier: FakeClassifier.self) { heard.add($0) }
        try await listener.start()
        await feed([clap], to: capture, listener)
        await listener.setMuted(true)
        await feed([clap, clap, bell, bell], to: capture, listener)
        await listener.setMuted(false)
        await feed([clap, quiet, quiet, quiet, bell, bell], to: capture, listener)
        #expect(await eventually { heard.all == ["doorbell"] })
        await listener.stop()
    }

    /// Keeps the loudest it was given.
    private final class Loudest: SoundClassifying {
        static let given = Mutex<Float>(0)
        init(windows: [SoundTarget.Window], report: @escaping Report) throws {}
        func analyze(_ samples: [Float]) {
            let peak = samples.map(abs).max() ?? 0
            Self.given.withLock { $0 = max($0, peak) }
        }
    }

    @Test("OnlySky's own ring: muted for it, the listener gives the classifier none of it, and it is no sentence")
    func ownRing() async throws {
        let capture = FakeAudioCapture(), listener = listener(capture)
        _ = await listener.listen(for: SoundTarget.all, classifier: Loudest.self) { _ in }
        try await listener.start()
        await feed([quiet], to: capture, listener)
        await listener.setMuted(true)
        #expect(listener.openSegmentID == nil)
        // A second of a loud tone, as it comes back from the loudspeakers.
        await feed((0..<25).map { chunk in (0..<640).map { sin(Float(chunk * 640 + $0) * 0.3) * 0.8 } }, to: capture, listener)
        #expect(listener.openSegmentID == nil)
        await listener.setMuted(false)
        await feed([quiet, quiet], to: capture, listener)
        await listener.stop()
        #expect(Loudest.given.withLock { $0 } == 0)
    }

    @Test("A listener that hears only words says so")
    func wordsOnly() async { #expect(await WordsOnly().listen(for: targets("clap"), heard: { _ in }) == false) }

    private struct WordsOnly: ContinuousListening {
        var segments: AsyncStream<SpeechSegment> { AsyncStream { $0.finish() } }
        func start() async throws {}
        func stop() async {}
        func setMuted(_ muted: Bool) async {}
    }

    @Test("macOS knows every sound by these names, and takes these windows")
    func known() throws {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        #expect(Set(SoundTarget.all.flatMap(\.classes)).isSubset(of: request.knownClassifications))
        for window in SoundTarget.Window.allCases {
            request.windowDuration = CMTime(seconds: window.rawValue, preferredTimescale: 16_000)
            #expect(abs(request.windowDuration.seconds - window.rawValue) < 0.02)
        }
    }

    @Test("the Mac's own classifier: a quiet room is none of them, and it looks at every window")
    func quietRoom() throws {
        final class Looks { var all: [(SoundTarget.Window, [String: Double])] = [] }
        let looks = Looks()
        let classifier = try AppleSoundClassifier(windows: SoundTarget.Window.allCases) { window, confidences, _ in looks.all.append((window, confidences)) }
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<100 { classifier.analyze((0..<640).map { _ in Float.random(in: -0.002...0.002, using: &generator) }) }
        #expect(Set(looks.all.map(\.0)) == Set(SoundTarget.Window.allCases))
        for (window, confidences) in looks.all {
            for target in SoundTarget.all where target.window == window { #expect(target.classes.allSatisfy { confidences[$0, default: 0] < target.confidence }) }
        }
    }
}
