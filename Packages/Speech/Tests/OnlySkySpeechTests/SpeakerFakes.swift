// Test doubles for speaker recognition. Nothing here touches the microphone, the network or Core ML.
import Foundation
import Synchronization
@testable import OnlySkySpeech

/// Made-up voices: each `voice` is a direction of its own, and `print(voice:likeness:variant:)` leans away
/// from it into a direction no other print uses, so similarities come out as chosen.
enum FakeVoices {
    static let size = 192

    static func numbers(voice: Int, likeness: Float = 1, variant: Int = 0) -> [Float] {
        var numbers = [Float](repeating: 0, count: size)
        numbers[voice] = likeness
        numbers[20 + voice * 20 + variant] += (1 - likeness * likeness).squareRoot()
        return numbers
    }

    /// A print whose similarity to `voice`'s pure print is `likeness`. Two variants of the same voice are
    /// `likeness²` alike; prints of different voices are 0 alike.
    static func print(voice: Int, likeness: Float = 1, variant: Int = 0) -> Voiceprint {
        Voiceprint(numbers(voice: voice, likeness: likeness, variant: variant))!
    }

    /// The owner's voice (voice 0), learned from five 3 s sentences `likeness²` alike.
    static func owner(likeness: Float = 0.95) -> OwnerVoice {
        var enrolment = OwnerVoiceEnrolment()
        for variant in 0..<5 {
            _ = enrolment.add(sentence(voice: 0, likeness: likeness, variant: variant))
        }
        return enrolment.ownerVoice!
    }

    /// An enrolment sentence whose prints are all the same, as if no place changed the voice.
    static func sentence(
        voice: Int, likeness: Float = 0.95, variant: Int = 0, seconds: Double = 3, level: Float = -23
    ) -> EnrolmentSentence {
        let print = print(voice: voice, likeness: likeness, variant: variant)
        return EnrolmentSentence(asHeard: print, elsewhere: [print, print], seconds: seconds, level: level)
    }

    /// `seconds` of steady "speech" at a normal level.
    static func spoken(seconds: Double, amplitude: Float = 0.1) -> SpokenAudio {
        SpokenAudio(samples: tone(seconds: seconds, amplitude: amplitude))
    }
}

/// A 200 Hz tone at 16 kHz: "voice", for code that only looks at the level.
func tone(seconds: Double, amplitude: Float = 0.1) -> [Float] {
    (0..<Int(seconds * 16_000)).map { amplitude * sin(2 * .pi * 200 * Float($0) / 16_000) }
}

/// Fake CAM++ engine. Records everything; `gate` (if any) holds every decode until it opens, ignoring
/// cancellation like a Core ML prediction does.
final class FakeSpeakerEngine: SpeakerEmbeddingEngine, Sendable {
    struct State {
        var cached: Bool
        var prepared: Bool
        var loads = 0
        var downloads = 0
        var decodes: [[Float]] = []
        var ended = 0
        var inFlight = 0
        var maxInFlight = 0
        var failingLoads = 0
    }

    private let state: Mutex<State>
    private let gate: Gate?
    private let downloadGate: Gate?
    private let result: @Sendable ([Float]) throws -> [Float]

    init(
        cached: Bool = true, prepared: Bool = true, failingLoads: Int = 0, gate: Gate? = nil,
        downloadGate: Gate? = nil,
        result: @escaping @Sendable ([Float]) throws -> [Float] = { _ in FakeVoices.numbers(voice: 0) }
    ) {
        state = Mutex(State(cached: cached, prepared: prepared, failingLoads: failingLoads))
        self.gate = gate
        self.downloadGate = downloadGate
        self.result = result
    }

    var snapshot: State { state.withLock { $0 } }
    var isModelCached: Bool { state.withLock { $0.cached } }
    var isPrepared: Bool { state.withLock { $0.prepared } }

    func load() async throws {
        try state.withLock { state in
            state.loads += 1
            if state.failingLoads > 0 {
                state.failingLoads -= 1
                throw LoadFailure()
            }
            state.prepared = true
        }
    }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        state.withLock { $0.downloads += 1 }
        progress(0.5)
        if let downloadGate { await downloadGate.wait() }
        try Task.checkCancellation()
        state.withLock { $0.cached = true }
    }

    func embedding(of samples: [Float]) async throws -> [Float] {
        state.withLock { state in
            state.decodes.append(samples)
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
        }
        await Task.yield()
        if let gate { await gate.wait() }
        state.withLock { state in
            state.inFlight -= 1
            state.ended += 1
        }
        return try result(samples)
    }
}
