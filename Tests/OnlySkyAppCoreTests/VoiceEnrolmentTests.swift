// The learning window: one sentence at a time, going on by itself, another one when one is refused; closing the
// window in any way ends it in Kit.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class LearningRig {
    let session = FakeOwnerVoice(OwnerVoiceState(isModelOnDisk: true))
    var finished = 0
    lazy var model = VoiceEnrolmentModel { [session] in session }

    func begin() async {
        model.onLearned = { [unowned self] in finished += 1 }
        model.begin()
        _ = await eventually { session.enrolment != nil }
    }

    func send(_ event: VoiceEnrolmentEvent, until condition: @MainActor () -> Bool) async -> Bool {
        session.enrolment?.yield(event)
        return await eventually(condition)
    }
}

@Suite("The sentences to read")
struct EnrolmentSentenceTests {
    private let sentences = VoiceEnrolmentModel.sentences(in: .italian)

    @Test("Five and a few spare ones, all different, each 4 to 6 seconds read aloud", arguments: AppLanguage.allCases)
    func lengths(language: AppLanguage) {
        let sentences = VoiceEnrolmentModel.sentences(in: language)
        #expect(sentences.count >= 8)
        #expect(Set(sentences).count == sentences.count)
        for sentence in sentences {
            // Read calmly, both languages go at about 15 characters a second.
            #expect((62...92).contains(sentence.count), "\(sentence.count): \(sentence)")
            #expect(sentence.hasSuffix("."))
        }
    }

    @Test("None is a command for OnlySky, nor stops it", arguments: AppLanguage.allCases)
    func noCommands(language: AppLanguage) {
        for sentence in VoiceEnrolmentModel.sentences(in: language) {
            for text in [sentence] + sentence.split(separator: ",").map(String.init) {
                #expect(Router().route(text, snapshot: nil, whileRunning: true) == .planner, "\(text)")
            }
        }
    }

    @Test("The first five have the sounds of Italian between them")
    func sounds() {
        let first = sentences.prefix(5).joined(separator: " ").lowercased()
        for sound in ["gli", "gn", "sc", "ch", "qu", "z", "rr", "tt", "cc", "v", "f", "b", "d", "gg"] {
            #expect(first.contains(sound), "\(sound)")
        }
    }

    @Test("In English too")
    func englishSounds() {
        let first = VoiceEnrolmentModel.sentences(in: .english).prefix(5).joined(separator: " ").lowercased()
        for sound in ["th", "sh", "ch", "ng", "w", "wh", "r", "s", "v", "f", "b", "p", "d", "g", "k", "oo", "ay"] {
            #expect(first.contains(sound), "\(sound)")
        }
    }

    @Test("They are in the language the owner speaks, not the interface's, from the moment the window opens")
    @MainActor
    func spokenLanguage() {
        var spoken = AppLanguage.english
        let session = FakeOwnerVoice(OwnerVoiceState(isModelOnDisk: true))
        let model = VoiceEnrolmentModel(language: { spoken }) { session }
        #expect(model.sentence == VoiceEnrolmentModel.sentences(in: .english)[0])
        spoken = .italian
        model.begin()
        #expect(model.sentence == VoiceEnrolmentModel.sentences(in: .italian)[0])
        spoken = .english
        #expect(model.sentence == VoiceEnrolmentModel.sentences(in: .italian)[0])
        model.end()
    }
}

@Suite("Learning the owner's voice")
@MainActor
struct VoiceEnrolmentTests {
    @Test("One sentence at a time, going on by itself, up to «ho imparato»")
    func whole() async {
        let rig = LearningRig()
        await rig.begin()
        #expect(rig.model.phase == .starting)
        #expect(await rig.send(.ready) { rig.model.phase == .hearing })
        #expect(rig.model.progress == "Frase 1 di 5")
        #expect(rig.model.sentence == VoiceEnrolmentModel.sentences(in: .italian)[0])
        for count in 1...4 {
            #expect(await rig.send(.accepted(count, of: 5)) { rig.model.progress == "Frase \(count + 1) di 5" })
            #expect(rig.model.sentence == VoiceEnrolmentModel.sentences(in: .italian)[count])
            #expect(rig.model.phase == .hearing)
        }
        #expect(await rig.send(.accepted(5, of: 5)) { rig.model.phase == .checking })
        // They were short: one more.
        #expect(await rig.send(.accepted(5, of: 6)) { rig.model.phase == .hearing })
        #expect(rig.model.progress == "Frase 6 di 6")
        #expect(await rig.send(.accepted(6, of: 6)) { rig.model.phase == .checking })
        #expect(await rig.send(.learned) { rig.model.phase == .learned })
        #expect(rig.finished == 1)
    }

    @Test("Refused: Kit's reason, the same step, another sentence; both go with the next one")
    func refused() async {
        let rig = LearningRig()
        await rig.begin()
        _ = await rig.send(.accepted(1, of: 5)) { rig.model.progress == "Frase 2 di 5" }
        let before = rig.model.sentence
        let reason = "Frase troppo corta: leggila tutta, con calma."
        #expect(await rig.send(.refused(reason)) { rig.model.note == reason })
        #expect(rig.model.progress == "Frase 2 di 5")
        #expect(rig.model.sentence != before)
        #expect(rig.model.phase == .hearing)
        #expect(await rig.send(.accepted(2, of: 5)) { rig.model.note == nil })
        #expect(rig.model.progress == "Frase 3 di 5")
    }

    @Test("However many are refused, the next is never the one just read")
    func neverTheSame() async {
        let rig = LearningRig()
        await rig.begin()
        for turn in 0..<20 {
            let before = rig.model.sentence
            #expect(await rig.send(.refused("no \(turn)")) { rig.model.note == "no \(turn)" })
            #expect(rig.model.sentence != before)
        }
    }

    @Test("The count goes down (the first ones were another voice): it says why")
    func goesDown() async {
        let rig = LearningRig()
        await rig.begin()
        _ = await rig.send(.accepted(3, of: 5)) { rig.model.progress == "Frase 4 di 5" }
        #expect(await rig.send(.accepted(1, of: 5)) { rig.model.progress == "Frase 2 di 5" })
        #expect(rig.model.note == OwnerVoiceTexts.earlierDropped)
    }

    @Test("Failed, or ended without a word: a plain line, and «Riprova» starts over")
    func failed() async {
        let rig = LearningRig()
        await rig.begin()
        #expect(await rig.send(.failed("Il microfono non è disponibile.")) { rig.model.phase == .failed("Il microfono non è disponibile.") })
        rig.model.retry()
        #expect(rig.model.phase == .starting)
        #expect(await eventually { rig.session.count("begin") == 2 })
        #expect(rig.session.log == ["begin", "end", "begin"])
        rig.session.enrolment?.finish()
        #expect(await eventually { rig.model.phase == .failed(OwnerVoiceTexts.learningStopped) })
        #expect(rig.finished == 0)
    }

    @Test("Closing the window ends it in Kit, whatever it was showing", arguments: [
        [VoiceEnrolmentEvent](), [.ready], [.ready, .accepted(2, of: 5)], [.ready, .refused("x")], [.ready, .accepted(5, of: 5), .learned], [.failed("x")],
    ])
    func closing(events: [VoiceEnrolmentEvent]) async {
        let rig = LearningRig()
        await rig.begin()
        events.forEach { rig.session.enrolment?.yield($0) }
        if !events.isEmpty { #expect(await eventually { rig.model.phase != .starting }) }
        rig.model.end()
        #expect(await eventually { rig.session.count("end") == 1 })
        rig.model.end()
        await Task.yield()
        #expect(rig.session.count("end") == 1)
    }

    @Test("Closed: what still arrives changes nothing; opened again, it starts from the first after the old one has ended")
    func reopened() async {
        let rig = LearningRig()
        await rig.begin()
        _ = await rig.send(.accepted(2, of: 5)) { rig.model.progress == "Frase 3 di 5" }
        rig.session.holdsEnd = true
        rig.session.enrolment?.yield(.learned)
        rig.model.end()
        rig.model.begin()
        rig.model.begin()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.session.log == ["begin"])
        #expect(rig.model.phase == .starting)
        #expect(rig.model.progress == "Frase 1 di 5")
        rig.session.releaseEnd()
        #expect(await eventually { rig.session.log == ["begin", "end", "begin"] })
        #expect(rig.finished == 0)
    }

    @Test("Closed before Kit was asked: Kit is not asked any more")
    func closedAtOnce() async {
        let rig = LearningRig()
        rig.model.begin()
        rig.model.end()
        #expect(await eventually { rig.session.count("end") == 1 })
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.session.count("begin") == 0)
    }

    @Test("Without a session it says so")
    func noSession() {
        let model = VoiceEnrolmentModel { nil }
        model.begin()
        #expect(model.phase == .failed(OwnerVoiceTexts.noSession))
        model.end()
    }
}
