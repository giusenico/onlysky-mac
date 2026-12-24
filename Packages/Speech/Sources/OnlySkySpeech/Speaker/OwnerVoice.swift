import Foundation
import OnlySkyContract

/// Who said a sentence.
public enum SpeakerVerdict: Sendable, Equatable {
    case owner
    case other
    /// Too little was said, or the similarity is in between. `leansToOwner`: the nearer of the two.
    case unsure(leansToOwner: Bool)
}

/// The owner's voice, learned from several sentences (`OwnerVoiceEnrolment`). Pure: no audio, no model.
///
/// It is a convenience, not a lock: a recording of the owner passes for the owner.
public struct OwnerVoice: Sendable, Equatable, Redacted {
    /// The mean of the enrolment sentences' prints, as heard and elsewhere.
    public let voiceprint: Voiceprint
    /// How like the learned voice the owner's own sentences are: the mean similarity of each, as heard, to the
    /// mean of all the others. It sets where the bars of `classify` stand (`SpeakerThresholds`).
    public let agreement: Float

    /// - Parameter speechSeconds: the speech in the sentence, pauses and padding left out
    ///   (`SpokenAudio.seconds`), not its duration.
    public func classify(_ print: Voiceprint, speechSeconds: Double) -> SpeakerVerdict {
        guard print.isComparable(with: voiceprint) else { return .unsure(leansToOwner: false) }
        return SpeakerThresholds.standard.verdict(
            similarity: print.similarity(to: voiceprint), seconds: speechSeconds, agreement: agreement)
    }

    /// How like the learned voice a sentence is, from -1 to 1: a number, from which no voice can be made again. Nil when the two
    /// cannot be compared.
    public func similarity(of print: Voiceprint) -> Float? {
        print.isComparable(with: voiceprint) ? print.similarity(to: voiceprint) : nil
    }
}

extension OwnerVoice: Codable {
    private enum CodingKeys: String, CodingKey {
        case voiceprint, agreement
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        voiceprint = try container.decode(Voiceprint.self, forKey: .voiceprint)
        agreement = try container.decode(Float.self, forKey: .agreement)
        guard (-1...1).contains(agreement) else {
            throw DecodingError.dataCorruptedError(forKey: .agreement, in: container, debugDescription: "out of range")
        }
    }
}

/// One sentence of the enrolment, as prints only: how it was heard, and how the same words would sound with
/// noise and in other rooms. Made by `SpeakerRecognizer.enrolmentSentence(of:)`.
public struct EnrolmentSentence: Sendable, Redacted {
    let asHeard: Voiceprint
    let elsewhere: [Voiceprint]
    /// Speech in it, in seconds, and its level in dBFS.
    let seconds: Double
    let level: Float

    var all: [Voiceprint] { [asHeard] + elsewhere }
}

/// Learns the owner's voice from sentences said one after the other. Holds only prints, in memory; drop it
/// when done.
///
/// For each sentence: `refusal(of:)` first (it needs no model), then `SpeakerRecognizer.enrolmentSentence(of:)`,
/// then `add(_:)`; throw the audio away at once. `ownerVoice` is there as soon as `isComplete`.
public struct OwnerVoiceEnrolment: Sendable, Redacted {
    /// Sentences to ask for.
    public static let sentencesAsked = 5
    /// Speech needed in all, in seconds. If five sentences do not reach it, ask for more.
    public static let speechNeeded: Double = 12

    /// Why a sentence was not used. The descriptions are short reasons; the app adds context.
    public enum Refusal: Error, Sendable, Equatable, LocalizedError {
        case tooShort
        case tooQuiet
        case unlikeTheOthers

        public var errorDescription: String? {
            switch self {
            case .tooShort: tr("frase troppo corta", "sentence too short")
            case .tooQuiet: tr("voce troppo bassa", "voice too quiet")
            case .unlikeTheOthers: tr("voce diversa dalle altre frasi", "voice different from the other sentences")
            }
        }
    }

    public enum Outcome: Sendable, Equatable {
        /// Usually `droppingEarlier` is 0. It is more when this sentence and earlier refused ones turned out to
        /// be the voice heard most: those accepted before them (a television, someone else) are dropped.
        case accepted(droppingEarlier: Int)
        case refused(Refusal)
    }

    private var accepted: [EnrolmentSentence] = []
    /// Refused as `unlikeTheOthers`: kept in case the first sentences were the wrong voice.
    private var setAside: [EnrolmentSentence] = []

    public init() {}

    public var acceptedSentences: Int { accepted.count }
    /// Speech in the accepted sentences, in seconds.
    public var speechSeconds: Double { accepted.reduce(0) { $0 + $1.seconds } }
    public var isComplete: Bool { acceptedSentences >= Self.sentencesAsked && speechSeconds >= Self.speechNeeded }

    /// What is wrong with a recording, before spending a decode on it. One in which nothing was heard is
    /// `tooQuiet`.
    public static func refusal(of speech: SpokenAudio) -> Refusal? {
        refusal(seconds: speech.seconds, level: speech.level)
    }

    private static func refusal(seconds: Double, level: Float) -> Refusal? {
        if level < SpeakerThresholds.standard.enrolmentQuietest { return .tooQuiet }
        if seconds < SpeakerThresholds.standard.enrolmentShortest { return .tooShort }
        return nil
    }

    /// Adds a sentence, or refuses it and changes nothing.
    public mutating func add(_ sentence: EnrolmentSentence) -> Outcome {
        if let refusal = Self.refusal(seconds: sentence.seconds, level: sentence.level) { return .refused(refusal) }
        if accepted.isEmpty || isAlike(sentence, Voiceprint.mean(of: accepted.map(\.asHeard))) {
            accepted.append(sentence)
            return .accepted(droppingEarlier: 0)
        }
        let companions = setAside.filter { isAlike(sentence, $0.asHeard) } + [sentence]
        guard companions.count > accepted.count else {
            setAside.append(sentence)
            return .refused(.unlikeTheOthers)
        }
        let dropped = accepted
        accepted = companions
        setAside = dropped
        return .accepted(droppingEarlier: dropped.count)
    }

    /// The voice learned; `nil` until `isComplete`.
    public var ownerVoice: OwnerVoice? {
        guard isComplete, let mean = Voiceprint.mean(of: accepted.flatMap(\.all)) else { return nil }
        let likeness = accepted.indices.map { index in
            var others = accepted
            let one = others.remove(at: index)
            return Voiceprint.mean(of: others.flatMap(\.all)).map(one.asHeard.similarity) ?? 0
        }
        return OwnerVoice(voiceprint: mean, agreement: likeness.reduce(0, +) / Float(likeness.count))
    }

    private func isAlike(_ sentence: EnrolmentSentence, _ other: Voiceprint?) -> Bool {
        guard let other else { return false }
        return sentence.asHeard.similarity(to: other) >= SpeakerThresholds.standard.enrolmentLikeness
    }
}
