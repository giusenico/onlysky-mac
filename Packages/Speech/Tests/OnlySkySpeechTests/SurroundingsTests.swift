import Foundation
import Testing
@testable import OnlySkySpeech

@Suite("Surroundings: the same words as heard elsewhere")
struct SurroundingsTests {
    private let voice = tone(seconds: 2)
    private let voiceLevel: Float = -23  // a sine of amplitude 0.1

    private func level(_ samples: some Collection<Float>) -> Float {
        10 * log10(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
    }

    /// How much of the energy is in fast changes: low for a rumble, high for a hiss.
    private func roughness(_ samples: [Float]) -> Float {
        level(zip(samples.dropFirst(), samples).map { $0 - $1 }) - level(samples)
    }

    @Test("every one gives as much audio as it got, different from it, finite, and the same every time")
    func deterministic() {
        for surroundings in Surroundings.learned {
            let heard = surroundings.applied(to: voice, voiceLevel: voiceLevel)
            #expect(heard.count == voice.count)
            #expect(heard != voice)
            #expect(!heard.contains { !$0.isFinite })
            #expect(heard == surroundings.applied(to: voice, voiceLevel: voiceLevel))
        }
        #expect(!Surroundings.learned.isEmpty)
    }

    @Test("the noise stands as far under the voice as asked", arguments: [Surroundings.Noise.hiss, .rumble], [5, 20] as [Float])
    func noiseLevel(noise: Surroundings.Noise, below: Float) {
        let heard = Surroundings(noise: noise, below: below).applied(to: voice, voiceLevel: voiceLevel)
        let added = zip(heard, voice).map { $0 - $1 }
        #expect(abs(level(added) - (voiceLevel - below)) < 0.5)
    }

    @Test("hiss is high and rumble is low")
    func colours() {
        let added = { (noise: Surroundings.Noise) in
            zip(Surroundings(noise: noise, below: 0).applied(to: voice, voiceLevel: voiceLevel), voice).map { $0 - $1 }
        }
        #expect(roughness(added(.hiss)) > 0)
        #expect(roughness(added(.rumble)) < -10)
    }

    @Test("a room makes a sound last, and lose 60 dB in the time asked", arguments: [0.3, 0.8])
    func room(seconds: Double) {
        let knock = [1] + [Float](repeating: 0, count: 31_999)
        let heard = Surroundings(reverberation: seconds).applied(to: knock, voiceLevel: 0)
        let part = { (from: Double, to: Double) in level(heard[Int(from * 16_000)..<Int(to * 16_000)]) }
        let fall = part(0.05, 0.15) - part(0.05 + seconds / 2, 0.15 + seconds / 2)
        #expect(abs(fall - 30) < 5)
    }

    @Test("nothing in, nothing out")
    func empty() {
        for surroundings in Surroundings.learned { #expect(surroundings.applied(to: [], voiceLevel: -120).isEmpty) }
    }
}
