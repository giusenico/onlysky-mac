import Accelerate
import Foundation

/// The spoken part of a recording and how much speech it holds: what `SpeakerRecognizer` and `OwnerVoice` need.
/// 16 kHz mono Float32. Pure; its description shows no audio.
///
/// Speech is told from silence by level alone, in 20 ms frames: enough for a segment the voice detector has
/// already cut. Pauses under `longestGap` belong to the speech; longer ones stay in `samples` (cutting them out
/// would leave seams) but do not count in `seconds`.
public struct SpokenAudio: Sendable, Redacted {
    /// From the first to the last spoken frame. Empty if nothing was said.
    public let samples: [Float]
    /// How much of it is speech.
    public let seconds: Double
    /// RMS level of the speech in dBFS (−120 if there is none).
    public let level: Float

    private static let sampleRate = 16_000
    private static let frame = 320
    /// Frames (200 ms): a closed consonant, a breath.
    private static let longestGap = 10
    /// Frames (60 ms): anything shorter is a click.
    private static let shortestSound = 3
    private static let silence: Float = -120
    /// Nothing under this level (dBFS) is speech.
    private static let floor: Float = -60

    /// A segment of `VADContinuousListener`. The pre-roll and the padding it adds around the speech (0.5 s in
    /// all with the default configuration) never count, even when they are noisy.
    public init(_ segment: SpeechSegment, configuration: VADContinuousListener.Configuration = .default) {
        self.init(
            segment.samples, skippingStart: Int(configuration.preRoll * Double(Self.sampleRate)),
            skippingEnd: Int(configuration.trailingPadding * Double(Self.sampleRate)))
    }

    /// Any other recording (push-to-talk).
    public init(samples: [Float]) {
        self.init(samples, skippingStart: 0, skippingEnd: 0)
    }

    private init(_ audio: [Float], skippingStart: Int, skippingEnd: Int) {
        let frame = Self.frame
        // The whole recording, padding included, tells how loud the room is.
        let levels = stride(from: 0, through: audio.count - frame, by: frame).map { start -> Float in
            let power = vDSP.meanSquare(audio[start..<(start + frame)])
            return power > 1e-12 ? 10 * log10(power) : Self.silence
        }
        let start = (skippingStart + frame - 1) / frame
        let end = max(0, audio.count - skippingEnd) / frame
        guard start < end, !levels.contains(where: \.isNaN) else {
            (samples, seconds, level) = ([], 0, Self.silence)
            return
        }
        let threshold = Self.threshold(levels)
        let sounds = Self.sounds(in: start..<end, louderThan: threshold, levels)
        guard let first = sounds.first, let last = sounds.last else {
            (samples, seconds, level) = ([], 0, Self.silence)
            return
        }
        samples = Array(audio[(first.lowerBound * frame)..<(last.upperBound * frame)])
        seconds = Double(sounds.reduce(0) { $0 + $1.count } * frame) / Double(Self.sampleRate)
        let loud = sounds.joined().filter { levels[$0] >= threshold }
        level = 10 * log10(loud.reduce(0) { $0 + pow(10, levels[$1] / 10) } / Float(loud.count))
    }

    /// Level above which a frame is speech: well over the quietest part of the recording and within 30 dB of
    /// the loudest, but never so high that a steady voice with no pause at all is taken for the room.
    private static func threshold(_ levels: [Float]) -> Float {
        let sorted = levels.sorted()
        let room = sorted[sorted.count / 10]
        let voice = sorted[min(sorted.count - 1, sorted.count * 95 / 100)]
        return max(floor, min(max(room + 6, voice - 30), voice - 10))
    }

    /// Runs of loud frames in `range`, joined across short gaps, clicks left out.
    private static func sounds(in range: Range<Int>, louderThan threshold: Float, _ levels: [Float]) -> [Range<Int>] {
        var sounds: [Range<Int>] = []
        for index in range where levels[index] >= threshold {
            if let last = sounds.last, index - last.upperBound <= longestGap {
                sounds[sounds.count - 1] = last.lowerBound..<(index + 1)
            } else {
                sounds.append(index..<(index + 1))
            }
        }
        return sounds.filter { $0.count >= shortestSound }
    }
}
