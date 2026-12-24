/// Every number that decides who is speaking, in one place.
///
/// A similarity is read on a scale that goes from `differentVoices` (0) to the owner's own level (1), the
/// `agreement` measured at enrolment. On that scale there are two bars: at or above the owner bar it is the
/// owner, at or below the other bar it is someone else, between them it is "not sure". Under
/// `shortestForVerdict` there is no verdict at all.
///
/// Measured on CAM++ `_v2` with 25 synthetic voices reading Italian, 48 sentences each, clean, with noise, in a
/// room, with other people talking and with music (`SpeakerMeasurementTests`), each voice
/// learned as `OwnerVoiceEnrolment` does. Every similarity grows with the length of the
/// sentence, a stranger's too: so the bars go up with it. The owner bar is where, in each condition by itself, at
/// most 1 stranger's sentence in 100 passes. Synthetic voices do not change from day to day: to be measured again
/// on the owner's real voice.
struct SpeakerThresholds: Sendable, Equatable {
    /// A bar's place on the scale for the shortest sentence that gets a verdict and for a long one; in between
    /// it moves in a straight line.
    struct Bar: Sendable, Equatable {
        var short: Float
        var long: Float
    }

    /// Similarity of two different voices (FluidAudio's figure for CAM++ on people: 0.256).
    var differentVoices: Float = 0.26
    /// The owner's own level is kept in this range: above it the bar would ask more of the owner than of a
    /// recording studio, below it the bar would come down to strangers. Measured: 0.74 (room) to 0.89 (clean).
    var agreementRange: ClosedRange<Float> = 0.60...0.90
    /// The level to expect of two single sentences of a voice not learned (`Voiceprint.isSameVoice`).
    var agreementOfTwoSentences: Float = 0.90
    /// Seconds of speech under which the answer is always "not sure" (one or two words).
    var shortestForVerdict: Double = 1.2
    /// Seconds of speech from which more speech changes nothing.
    var longSpeech: Double = 4
    /// Lower than the synthetic clips ask for (0.72 to 0.80): a real voice comes out less like itself than a synthetic one, the more so in a short sentence. On the clips
    /// it takes about 3 strangers' sentences in 100 for the owner's (7 in the worst condition), against 0.05 at first. Provisional: no
    /// stranger's real voice was measured yet (`speakerScore` in the journal).
    var ownerBar = Bar(short: 0.40, long: 0.60)
    /// Lower than the clips allow (0.15 and 0.30): calling the owner someone else is the worse mistake, and a
    /// real voice varies more than a synthetic one.
    var otherBar = Bar(short: 0.10, long: 0.25)
    /// Which side a doubt leans to: at or above it, the owner's. About 6 strangers' sentences in 100 do.
    var leanBar = Bar(short: 0.35, long: 0.50)

    /// Enrolment: a sentence is at least this like the mean of those before it.
    var enrolmentLikeness: Float = 0.60
    /// Enrolment: least speech in one sentence, in seconds.
    var enrolmentShortest: Double = 1.5
    /// Enrolment: a voice under this level (dBFS) is too far or too low to learn from. Not measured: no clip
    /// comes from a microphone.
    var enrolmentQuietest: Float = -50

    static let standard = SpeakerThresholds()

    /// The bars as similarities.
    func bars(seconds: Double, agreement: Float) -> (owner: Float, lean: Float, other: Float) {
        let own = min(max(agreement, agreementRange.lowerBound), agreementRange.upperBound)
        let share = Float(min(max((seconds - shortestForVerdict) / (longSpeech - shortestForVerdict), 0), 1))
        func similarity(_ bar: Bar) -> Float {
            differentVoices + (bar.short + (bar.long - bar.short) * share) * (own - differentVoices)
        }
        return (similarity(ownerBar), similarity(leanBar), similarity(otherBar))
    }

    func verdict(similarity: Float, seconds: Double, agreement: Float) -> SpeakerVerdict {
        guard seconds.isFinite, seconds > 0, similarity.isFinite else { return .unsure(leansToOwner: false) }
        let bars = bars(seconds: seconds, agreement: agreement)
        if seconds >= shortestForVerdict {
            if similarity >= bars.owner { return .owner }
            if similarity <= bars.other { return .other }
        }
        return .unsure(leansToOwner: similarity >= bars.lean)
    }
}
