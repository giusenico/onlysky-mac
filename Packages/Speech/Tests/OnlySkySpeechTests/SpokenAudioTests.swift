import Foundation
import Testing
@testable import OnlySkySpeech

@Suite("SpokenAudio: how much of a recording is speech")
struct SpokenAudioTests {
    private func noise(seconds: Double, amplitude: Float) -> [Float] {
        var generator = SplitMix(seed: 7)
        return (0..<Int(seconds * 16_000)).map { _ in Float.random(in: -amplitude...amplitude, using: &generator) }
    }

    @Test("a listener's segment: the pre-roll and the closing silence count for nothing")
    func segment() {
        let segment = SpeechSegment(samples: silence(seconds: 0.4) + tone(seconds: 1) + silence(seconds: 0.3))
        let speech = SpokenAudio(segment)
        #expect(abs(speech.seconds - 1) < 0.03)
        #expect(abs(Double(speech.samples.count) / 16_000 - 1) < 0.03)
    }

    @Test("the pre-roll and padding never count, even full of noise as loud as the voice")
    func segmentInNoise() {
        let speech = SpokenAudio(SpeechSegment(samples: tone(seconds: 1.7)))
        #expect(abs(speech.seconds - 1) < 0.03)  // 1.7 s less 0.4 s and 0.3 s
    }

    @Test("a recording with room noise around the words: only the words count")
    func noisyRecording() {
        let hush = noise(seconds: 1, amplitude: 0.004)
        let speech = SpokenAudio(samples: hush + tone(seconds: 0.8) + hush)
        #expect(abs(speech.seconds - 0.8) < 0.05)
    }

    @Test("a long pause between words is not speech, though it stays in the audio; a short one is part of it")
    func pauses() {
        let long = SpokenAudio(samples: tone(seconds: 0.5) + silence(seconds: 0.6) + tone(seconds: 0.5))
        #expect(abs(long.seconds - 1) < 0.05)
        #expect(abs(Double(long.samples.count) / 16_000 - 1.6) < 0.05)
        let short = SpokenAudio(samples: tone(seconds: 0.5) + silence(seconds: 0.1) + tone(seconds: 0.5))
        #expect(abs(short.seconds - 1.1) < 0.05)
    }

    @Test("a lone click before the words is neither speech nor kept")
    func click() {
        let click = tone(seconds: 0.02, amplitude: 0.3)
        let speech = SpokenAudio(samples: click + silence(seconds: 0.5) + tone(seconds: 0.6) + silence(seconds: 0.2))
        #expect(abs(speech.seconds - 0.6) < 0.05)
        #expect(abs(Double(speech.samples.count) / 16_000 - 0.6) < 0.05)
    }

    @Test("silence, nothing, or a segment shorter than its own padding: no speech")
    func empty() {
        for speech in [
            SpokenAudio(samples: []), SpokenAudio(samples: silence(seconds: 2)),
            SpokenAudio(SpeechSegment(samples: tone(seconds: 0.4))), SpokenAudio(samples: [Float](repeating: .nan, count: 9_000)),
        ] {
            #expect(speech.seconds == 0)
            #expect(speech.samples.isEmpty)
        }
    }

    @Test("the level is that of the voice, silence left out")
    func level() {
        // A sine of amplitude 0.1 is −23 dBFS.
        #expect(abs(SpokenAudio(samples: tone(seconds: 1) + silence(seconds: 3)).level + 23) < 0.5)
        #expect(abs(SpokenAudio(samples: tone(seconds: 1, amplitude: 0.01)).level + 43) < 0.5)
    }

    @Test("printing it shows no audio")
    func neverPrinted() {
        let speech = SpokenAudio(samples: [Float](repeating: 0.123, count: 8_000))
        var dumped = ""
        dump(speech, to: &dumped)
        #expect(!"\(speech)\(String(reflecting: speech))\(dumped)".contains("0.123"))
    }
}

struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
