import Foundation

/// A voice as numbers (CAM++: 192 of them, unit length). No audio, and no way back to it.
///
/// It is private data: nothing prints it. Descriptions, `dump`, the errors of its decoding and every type that
/// holds one show a fixed text instead. Only encoding it (for `VoiceprintStore`) gives the numbers away.
public struct Voiceprint: Sendable, Equatable, Redacted {
    let numbers: [Float]

    /// `nil` when the numbers are no voice: none, all zero, or not finite. Any length is accepted; the scale
    /// does not matter.
    public init?(_ numbers: [Float]) {
        let length = numbers.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length.isFinite, length > 1e-6 else { return nil }
        self.numbers = numbers.map { $0 / length }
    }

    /// Cosine similarity, −1…1: near 1 for the same voice. 0 for prints of different sizes, which come from
    /// different models and say nothing about each other. What a value means depends on how much was said:
    /// see `OwnerVoice.classify` and `isSameVoice(as:speechSeconds:)`.
    public func similarity(to other: Voiceprint) -> Float {
        guard isComparable(with: other) else { return 0 }
        return zip(numbers, other.numbers).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// Whether two sentences, from voices not learned, were said by the same voice; `nil` when it cannot be
    /// told. `speechSeconds`: the speech in the shorter of the two (`SpokenAudio.seconds`).
    public func isSameVoice(as other: Voiceprint, speechSeconds: Double) -> Bool? {
        guard isComparable(with: other) else { return nil }
        let thresholds = SpeakerThresholds.standard
        switch thresholds.verdict(
            similarity: similarity(to: other), seconds: speechSeconds, agreement: thresholds.agreementOfTwoSentences)
        {
        case .owner: return true
        case .other: return false
        case .unsure: return nil
        }
    }

    func isComparable(with other: Voiceprint) -> Bool { numbers.count == other.numbers.count }

    /// The voice the prints have in common; `nil` if there are none or their sizes differ.
    static func mean(of prints: [Voiceprint]) -> Voiceprint? {
        guard let first = prints.first, prints.allSatisfy({ $0.isComparable(with: first) }) else { return nil }
        return Voiceprint(first.numbers.indices.map { index in prints.reduce(0) { $0 + $1.numbers[index] } })
    }
}

/// Encoded as one base64 string of little-endian floats, not as a list of numbers: a decoder's error message
/// can quote a number it stumbles on, never the content of this string.
extension Voiceprint: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let data = try container.decode(Data.self)
        let size = MemoryLayout<UInt32>.size
        let numbers = stride(from: 0, to: data.count - data.count % size, by: size).map { offset in
            Float(bitPattern: data.dropFirst(offset).prefix(size).reversed().reduce(0) { $0 << 8 | UInt32($1) })
        }
        guard data.count % size == 0, let print = Voiceprint(numbers) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a voiceprint")
        }
        self = print
    }

    public func encode(to encoder: any Encoder) throws {
        var data = Data(capacity: numbers.count * MemoryLayout<UInt32>.size)
        for number in numbers { withUnsafeBytes(of: number.bitPattern.littleEndian) { data.append(contentsOf: $0) } }
        var container = encoder.singleValueContainer()
        try container.encode(data)
    }
}

/// A value that must never be readable in a log, an error or a debugger dump: always "TypeName(private)".
protocol Redacted: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

extension Redacted {
    public var description: String { "\(Self.self)(private)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
