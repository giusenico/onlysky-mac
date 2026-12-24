import Foundation
import Testing
@testable import OnlySkySpeech

@Suite("OwnerVoice: enrolment")
struct OwnerVoiceEnrolmentTests {
    private func add(
        _ enrolment: inout OwnerVoiceEnrolment, voice: Int, variant: Int, seconds: Double = 3
    ) -> OwnerVoiceEnrolment.Outcome {
        enrolment.add(FakeVoices.sentence(voice: voice, variant: variant, seconds: seconds))
    }

    @Test("five sentences and 12 s of speech teach the voice")
    func learns() throws {
        var enrolment = OwnerVoiceEnrolment()
        for variant in 0..<5 {
            #expect(!enrolment.isComplete)
            #expect(enrolment.ownerVoice == nil)
            #expect(add(&enrolment, voice: 0, variant: variant) == .accepted(droppingEarlier: 0))
        }
        #expect(enrolment.isComplete)
        #expect(enrolment.acceptedSentences == 5)
        #expect(enrolment.speechSeconds == 15)
        let owner = try #require(enrolment.ownerVoice)
        #expect(owner.voiceprint.similarity(to: FakeVoices.print(voice: 0)) > 0.95)
        // Two sentences are 0.9025 alike; one against the mean of the other four, a little more.
        #expect(owner.agreement > 0.9 && owner.agreement < 0.96)
    }

    @Test("five sentences with too little speech in all are not enough: more are asked for")
    func needsTwelveSeconds() {
        var enrolment = OwnerVoiceEnrolment()
        for variant in 0..<5 { _ = add(&enrolment, voice: 0, variant: variant, seconds: 2) }
        #expect(enrolment.acceptedSentences == 5)
        #expect(!enrolment.isComplete)
        #expect(enrolment.ownerVoice == nil)
        _ = add(&enrolment, voice: 0, variant: 5, seconds: 2.5)
        #expect(enrolment.isComplete)
    }

    @Test("too short and too quiet are said before spending a decode, and refused again when added")
    func shortAndQuiet() {
        let short = FakeVoices.spoken(seconds: 0.8)
        let quiet = FakeVoices.spoken(seconds: 3, amplitude: 0.001)
        #expect(OwnerVoiceEnrolment.refusal(of: short) == .tooShort)
        #expect(OwnerVoiceEnrolment.refusal(of: quiet) == .tooQuiet)
        #expect(OwnerVoiceEnrolment.refusal(of: SpokenAudio(samples: silence(seconds: 3))) == .tooQuiet)
        #expect(OwnerVoiceEnrolment.refusal(of: FakeVoices.spoken(seconds: 3)) == nil)
        var enrolment = OwnerVoiceEnrolment()
        #expect(enrolment.add(FakeVoices.sentence(voice: 0, seconds: 0.8)) == .refused(.tooShort))
        #expect(enrolment.add(FakeVoices.sentence(voice: 0, level: -63)) == .refused(.tooQuiet))
        #expect(enrolment.acceptedSentences == 0 && enrolment.speechSeconds == 0)
    }

    @Test("a sentence from a different voice is refused and changes nothing")
    func refusesAnotherVoice() throws {
        var enrolment = OwnerVoiceEnrolment()
        for variant in 0..<2 { _ = add(&enrolment, voice: 0, variant: variant) }
        #expect(add(&enrolment, voice: 1, variant: 0) == .refused(.unlikeTheOthers))
        #expect(enrolment.acceptedSentences == 2)
        #expect(add(&enrolment, voice: 2, variant: 0) == .refused(.unlikeTheOthers))
        for variant in 2..<5 { #expect(add(&enrolment, voice: 0, variant: variant) == .accepted(droppingEarlier: 0)) }
        let owner = try #require(enrolment.ownerVoice)
        #expect(owner.voiceprint.similarity(to: FakeVoices.print(voice: 0)) > 0.95)
        #expect(abs(owner.voiceprint.similarity(to: FakeVoices.print(voice: 1))) < 0.01)
    }

    @Test("if the first sentence was the wrong voice, the owner's next two replace it")
    func wrongVoiceFirst() throws {
        var enrolment = OwnerVoiceEnrolment()
        #expect(add(&enrolment, voice: 1, variant: 0) == .accepted(droppingEarlier: 0))
        #expect(add(&enrolment, voice: 0, variant: 0) == .refused(.unlikeTheOthers))
        #expect(add(&enrolment, voice: 0, variant: 1) == .accepted(droppingEarlier: 1))
        #expect(enrolment.acceptedSentences == 2)
        #expect(add(&enrolment, voice: 1, variant: 1) == .refused(.unlikeTheOthers))
        for variant in 2..<5 { _ = add(&enrolment, voice: 0, variant: variant) }
        let owner = try #require(enrolment.ownerVoice)
        #expect(owner.voiceprint.similarity(to: FakeVoices.print(voice: 0)) > 0.95)
    }

    @Test("a print of another size (another model) is refused")
    func anotherModel() {
        var enrolment = OwnerVoiceEnrolment()
        _ = add(&enrolment, voice: 0, variant: 0)
        let print = Voiceprint([1, 0])!
        #expect(
            enrolment.add(EnrolmentSentence(asHeard: print, elsewhere: [print], seconds: 3, level: -23))
                == .refused(.unlikeTheOthers))
    }

    /// Voice 0 heard in a place that adds something of its own (direction 150) to every print.
    private func echoing(variant: Int) -> Voiceprint {
        var numbers = FakeVoices.numbers(voice: 0, likeness: 0.95, variant: variant)
        numbers[150] = 1
        return Voiceprint(numbers)!
    }

    @Test("the voice is learned in the other places too: there it is known better, and here still well")
    func learnsElsewhere() throws {
        func learned(elsewhere: (Int) -> [Voiceprint]) throws -> OwnerVoice {
            var enrolment = OwnerVoiceEnrolment()
            for variant in 0..<5 {
                let here = FakeVoices.print(voice: 0, likeness: 0.95, variant: variant)
                _ = enrolment.add(EnrolmentSentence(asHeard: here, elsewhere: elsewhere(variant), seconds: 3, level: -23))
            }
            return try #require(enrolment.ownerVoice)
        }
        let onlyHere = try learned { _ in [] }
        let everywhere = try learned { [echoing(variant: $0)] }
        let there = echoing(variant: 9)
        #expect(everywhere.voiceprint.similarity(to: there) > onlyHere.voiceprint.similarity(to: there) + 0.1)
        #expect(everywhere.voiceprint.similarity(to: FakeVoices.print(voice: 0)) > 0.85)
        // The level to expect of the owner here is that of the sentences as heard, against what was learned.
        #expect(everywhere.agreement < onlyHere.agreement)
        #expect(everywhere.agreement > 0.8)
    }

    @Test("whether a sentence is like the others is decided as heard, not by how it would sound elsewhere")
    func alikeAsHeard() {
        var enrolment = OwnerVoiceEnrolment()
        let owner = { FakeVoices.print(voice: 0, likeness: 0.95, variant: $0) }
        let stranger = FakeVoices.print(voice: 1)
        _ = enrolment.add(EnrolmentSentence(asHeard: owner(0), elsewhere: [stranger], seconds: 3, level: -23))
        #expect(
            enrolment.add(EnrolmentSentence(asHeard: stranger, elsewhere: [owner(1)], seconds: 3, level: -23))
                == .refused(.unlikeTheOthers))
        #expect(
            enrolment.add(EnrolmentSentence(asHeard: owner(2), elsewhere: [stranger], seconds: 3, level: -23))
                == .accepted(droppingEarlier: 0))
    }

    @Test("the refusals are said in Italian")
    func messages() {
        #expect(OwnerVoiceEnrolment.Refusal.tooShort.errorDescription == "frase troppo corta")
        #expect(OwnerVoiceEnrolment.Refusal.tooQuiet.errorDescription == "voce troppo bassa")
        #expect(OwnerVoiceEnrolment.Refusal.unlikeTheOthers.errorDescription == "voce diversa dalle altre frasi")
    }
}

@Suite("OwnerVoice: who is speaking")
struct OwnerVoiceClassifyTests {
    private let owner = FakeVoices.owner()
    private let shortest = SpeakerThresholds.standard.shortestForVerdict
    private let long = SpeakerThresholds.standard.longSpeech

    @Test("a long sentence: the owner's voice is the owner, another voice is someone else")
    func longSentence() {
        #expect(owner.classify(FakeVoices.print(voice: 0, likeness: 0.95, variant: 9), speechSeconds: long) == .owner)
        #expect(owner.classify(FakeVoices.print(voice: 1), speechSeconds: long) == .other)
    }

    @Test("one or two words are never guessed: not sure, whatever the similarity", arguments: [0.3, 0.5, 0.8])
    func shortSentence(seconds: Double) {
        #expect(seconds < shortest)
        #expect(owner.classify(owner.voiceprint, speechSeconds: seconds) == .unsure(leansToOwner: true))
        #expect(owner.classify(FakeVoices.print(voice: 1), speechSeconds: seconds) == .unsure(leansToOwner: false))
    }

    @Test("a length that makes no sense is not sure and leans to nobody", arguments: [0, -1, .nan, .infinity] as [Double])
    func senselessLength(seconds: Double) {
        #expect(owner.classify(owner.voiceprint, speechSeconds: seconds) == .unsure(leansToOwner: false))
    }

    @Test("a print of another size (another model) is not sure and leans to nobody")
    func anotherModel() {
        #expect(owner.classify(Voiceprint([1, 0])!, speechSeconds: 5) == .unsure(leansToOwner: false))
    }

    @Test("the bars never go down as more is said: every similarity grows with the length, a stranger's too")
    func barsRise() {
        var before = SpeakerThresholds.standard.bars(seconds: 0.2, agreement: 0.8)
        for seconds in stride(from: 0.4, through: 8, by: 0.2) {
            let bars = SpeakerThresholds.standard.bars(seconds: seconds, agreement: 0.8)
            #expect(bars.owner >= before.owner && bars.lean >= before.lean && bars.other >= before.other)
            before = bars
        }
    }

    @Test("at the shortest length with a verdict it takes a clear similarity: in between it is still not sure")
    func justLongEnough() {
        let verdict = { SpeakerThresholds.standard.verdict(similarity: $0, seconds: shortest, agreement: 0.85) }
        #expect(verdict(0.85) == .owner)
        #expect(verdict(0.48) == .unsure(leansToOwner: true))
        #expect(verdict(0.40) == .unsure(leansToOwner: false))
        #expect(verdict(0.20) == .other)
    }

    @Test("a full sentence is recognised at a similarity that is not enough for a shorter one", arguments: [
        (0.62, 3.0, true), (0.70, 4.2, true), (0.56, 2.4, true), (0.44, 1.8, false),
    ] as [(Float, Double, Bool)])
    func realSentences(similarity: Float, seconds: Double, recognised: Bool) {
        let verdict = SpeakerThresholds.standard.verdict(similarity: similarity, seconds: seconds, agreement: 0.85)
        #expect((verdict == .owner) == recognised)
        #expect(verdict != .other)
    }

    @Test("between the bars it is not sure, leaning to the nearer side; the bars are never crossed", arguments: [0, 0.3, 0.7, 0.95, 1] as [Float])
    func barsInOrder(agreement: Float) {
        for seconds in stride(from: 0.2, through: 8, by: 0.2) {
            let bars = SpeakerThresholds.standard.bars(seconds: seconds, agreement: agreement)
            #expect(bars.other < bars.lean && bars.lean < bars.owner && bars.owner < 1)
            let verdict = { SpeakerThresholds.standard.verdict(similarity: $0, seconds: seconds, agreement: agreement) }
            #expect(verdict(bars.lean + 0.001) == .unsure(leansToOwner: true))
            #expect(verdict(bars.lean - 0.001) == .unsure(leansToOwner: false))
        }
    }

    @Test("an owner whose own sentences are less alike is recognised at a lower similarity, but never a stranger's")
    func adaptsToTheOwner() {
        let steady = SpeakerThresholds.standard.bars(seconds: 5, agreement: 0.95)
        let varied = SpeakerThresholds.standard.bars(seconds: 5, agreement: 0.65)
        let absurd = SpeakerThresholds.standard.bars(seconds: 5, agreement: 0.1)
        #expect(varied.owner < steady.owner)
        #expect(absurd.owner > SpeakerThresholds.standard.differentVoices)
        #expect(absurd.owner <= varied.owner)
    }

    @Test("two unknown voices: the same, different, or cannot tell")
    func twoUnknownVoices() {
        let one = FakeVoices.print(voice: 1, likeness: 0.95, variant: 0)
        let same = FakeVoices.print(voice: 1, likeness: 0.95, variant: 1)
        let other = FakeVoices.print(voice: 2)
        #expect(one.isSameVoice(as: same, speechSeconds: long) == true)
        #expect(one.isSameVoice(as: other, speechSeconds: long) == false)
        #expect(one.isSameVoice(as: same, speechSeconds: 0.5) == nil)
        #expect(one.isSameVoice(as: other, speechSeconds: 0.5) == nil)
        #expect(one.isSameVoice(as: Voiceprint([1, 0])!, speechSeconds: long) == nil)
    }
}
