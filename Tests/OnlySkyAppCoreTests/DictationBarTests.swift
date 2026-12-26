// A dictation that goes on is always on the bar: the words being said, that it is on when there are none, and how to end it.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Bar: a dictation goes on")
@MainActor
struct DictationBarTests {
    private let scheduler = ManualScheduler()
    private let bar: BarModel

    init() {
        bar = BarModel(scheduler: scheduler)
        bar.mode = .act
        bar.continuousListening = true
    }

    private var content: BarContent? { bar.display?.content }
    private let waiting = BarContent(mark: .dictating, text: "Scrivo sotto dettatura", emphasis: .quiet, detail: "Per finire: «fine dettatura»")

    @Test("The words being said, then that it goes on, then the pill")
    func words() {
        bar.apply(.dictation(""))
        #expect(content == waiting)
        bar.apply(.dictation("Ciao Marco,"))
        #expect(content == BarContent(mark: .dictating, text: "Ciao Marco,", detail: "Per finire: «fine dettatura»"))
        bar.apply(.dictation(""))
        scheduler.advance(by: 600)
        #expect(content == waiting)
        bar.apply(.dictation(nil))
        #expect(content == .resting)
    }

    @Test("The turn that began it is read, and gives way to the first words")
    func afterItsTurn() {
        bar.apply(.heard("inizia a dettare"))
        bar.apply(.state(.thinking))
        bar.apply(.dictation(""))
        bar.apply(.spoke("Scrivo quello che dici."))
        bar.apply(.state(.idle))
        #expect(content?.text == "Scrivo quello che dici." && content?.note == "Scrivo sotto dettatura")
        bar.apply(.dictation("Ciao"))
        #expect(content?.mark == .dictating && content?.text == "Ciao" && content?.utterance == nil)
    }

    @Test("A request made meanwhile keeps its lines, and the dictation its own")
    func duringATurn() {
        bar.apply(.dictation(""))
        bar.apply(.heard("OnlySky, apri Safari"))
        bar.apply(.state(.thinking))
        #expect(content?.mark == .thinking && content?.note == "Scrivo sotto dettatura")
        bar.apply(.state(.acting))
        #expect(content == waiting)
        bar.apply(.state(.idle))
        scheduler.advance(by: 600)
        #expect(content == waiting)
    }

    @Test("What is said of it goes under it; Esc on the bar does not hide it")
    func notices() {
        bar.apply(.dictation("Ciao"))
        bar.apply(.voiceNotice("Questo campo ha una riga sola: non vado a capo."))
        #expect(content?.mark == .dictating && content?.asides.map(\.text) == ["Questo campo ha una riga sola: non vado a capo."])
        bar.apply(.escapePressed)
        #expect(content?.mark == .dictating && content?.asides.isEmpty == true)
    }

    @Test("Another session has no dictation")
    func replaced() {
        bar.apply(.dictation("Ciao"))
        bar.sessionReplaced()
        #expect(content == .resting)
    }
}
