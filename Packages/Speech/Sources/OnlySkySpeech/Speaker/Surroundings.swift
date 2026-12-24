import Accelerate
import Foundation

/// A place a sentence could have been said in: a noise, a room, or both. At enrolment each sentence is also
/// learned as it would sound in the `learned` ones, so a voice learned in a quiet room is still known in a
/// noisy one. Made in code, the same every time, in memory; 16 kHz mono.
struct Surroundings: Sendable, Equatable {
    enum Noise: Sendable, Equatable {
        /// All frequencies alike: a fan, a tap.
        case hiss
        /// Mostly low: traffic, an engine.
        case rumble
    }

    var noise: Noise?
    /// How far under the voice the noise is, in dB.
    var below: Float = 0
    /// Seconds a sound takes to fall by 60 dB; `nil` for no room.
    var reverberation: Double?

    /// Chosen among nine on the measured clips; more of them add time and no certainty.
    static let learned = [
        Surroundings(noise: .rumble, below: 5), Surroundings(reverberation: 1),
        Surroundings(noise: .hiss, below: 12, reverberation: 0.7),
    ]

    /// `voiceLevel`: the level of the speech in `samples`, in dBFS (`SpokenAudio.level`).
    func applied(to samples: [Float], voiceLevel: Float) -> [Float] {
        guard !samples.isEmpty else { return [] }
        var heard = samples
        if let reverberation { heard = Self.room(heard, seconds: reverberation) }
        if let noise {
            let sound = Self.sound(of: noise, count: heard.count)
            let gain = pow(10, (voiceLevel - below) / 20) / vDSP.rootMeanSquare(sound)
            heard = vDSP.add(heard, vDSP.multiply(gain, sound))
        }
        return heard
    }

    private static func sound(of noise: Noise, count: Int) -> [Float] {
        var state: UInt32 = 0x2545_F491
        var low: Float = 0
        return (0..<count).map { _ in
            // xorshift32: even, cheap, and the same every time.
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            let white = Float(Int32(bitPattern: state)) / Float(Int32.max)
            guard noise == .rumble else { return white }
            low = 0.98 * low + white
            return low
        }
    }

    /// Schroeder's reverberator: four combs for the echoes, two all-passes to thicken them; as loud as the
    /// voice itself.
    private static func room(_ dry: [Float], seconds: Double) -> [Float] {
        var wet = [Float](repeating: 0, count: dry.count)
        for delay in [475, 593, 657, 699] {
            let gain = Float(pow(10, -3 * Double(delay) / 16_000 / seconds))
            var comb = dry
            for index in stride(from: delay, to: comb.count, by: 1) { comb[index] += gain * comb[index - delay] }
            wet = vDSP.add(wet, comb)
        }
        for delay in [80, 27] {
            let input = wet
            for index in wet.indices {
                wet[index] = -0.7 * input[index] + (index < delay ? 0 : input[index - delay] + 0.7 * wet[index - delay])
            }
        }
        let loudness = vDSP.rootMeanSquare(wet)
        guard loudness > 0 else { return dry }
        return vDSP.add(dry, vDSP.multiply(vDSP.rootMeanSquare(dry) / loudness, wet))
    }
}
