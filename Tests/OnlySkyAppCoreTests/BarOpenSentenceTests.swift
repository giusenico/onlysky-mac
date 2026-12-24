// Continuous listening: while the session rests, Kit sends `.partial(text)` for a sentence that looks
// addressed to OnlySky as it forms, and `.partial("")` when that sentence led to nothing; a sentence that
// becomes a turn is followed by `.heard`. The bar shows the forming sentence in place of the «In ascolto»
// pill (or whatever it showed), and goes back on `.partial("")`. Nothing expires while it forms.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Bar: the sentence forming in continuous listening")
@MainActor
struct BarOpenSentenceTests {
    private func restingBar() -> (BarModel, ManualScheduler) {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.continuousListening = true
        return (bar, scheduler)
    }

    @Test("At rest: the forming sentence replaces the pill, updates as it grows, and the pill comes back on «»")
    func forms() {
        let (bar, _) = restingBar()
        #expect(bar.display?.content == .resting)
        bar.apply(.partial("apri le impo"))
        #expect(bar.display?.content.mark == .listening)
        #expect(bar.display?.content.text == "apri le impo")
        #expect(bar.display?.content.emphasis == .primary)
        bar.apply(.partial("apri le impostazioni"))
        #expect(bar.display?.content.text == "apri le impostazioni")
        bar.apply(.partial(""))
        #expect(bar.display?.content == .resting)
        bar.apply(.partial("x"))
        bar.apply(.partial("  \n "))
        #expect(bar.display?.content == .resting)
    }

    @Test("A sentence that becomes a turn: «heard» takes over as usual")
    func becomesTurn() {
        let (bar, _) = restingBar()
        bar.apply(.partial("apri safari"))
        bar.apply(.heard("apri safari"))
        bar.apply(.state(.thinking))
        #expect(bar.display?.content.utterance == "«apri safari»")
        #expect(bar.display?.content.text == BarReducer.thinkingText)
        #expect(bar.state.transcript == nil)
    }

    @Test("Over a reply still being read: the forming sentence shows, nothing expires meanwhile, the reply comes back on «»")
    func overReply() {
        let (bar, scheduler) = restingBar()
        bar.apply(.heard("che ore sono"))
        bar.apply(.state(.idle))
        bar.apply(.spoke("Sono le 10:30."))
        bar.apply(.partial("e a Tokyo"))
        #expect(bar.display?.content.text == "e a Tokyo")
        scheduler.advance(by: 60)
        #expect(bar.display?.content.text == "e a Tokyo")
        bar.apply(.partial(""))
        #expect(bar.display?.content.text == "Sono le 10:30.")
        scheduler.advance(by: BarModel.maxReadingTime + BarModel.maxLingerSeconds + 1)
        #expect(bar.display?.content == .resting)
    }

    @Test("While a turn runs, «Ci penso…» stays; the sentence is not left over when it ends")
    func duringTurn() {
        let (bar, _) = restingBar()
        bar.apply(.heard("apri safari"))
        bar.apply(.state(.thinking))
        bar.apply(.partial("poi chiudi"))
        #expect(bar.display?.content.text == BarReducer.thinkingText)
        bar.apply(.state(.idle))
        #expect(bar.state.transcript == nil)
    }

    @Test("Esc drops the forming sentence, even over a warning that stays; so does a new session")
    func escAndRebuild() {
        let (bar, _) = restingBar()
        bar.apply(.partial("apri"))
        bar.apply(.escapePressed)
        #expect(bar.display?.content == .resting)
        bar.apply(.willPerform(.press(4), frame: Sample.frame))
        bar.apply(.performed(.press(4), .staleTarget))
        bar.apply(.state(.idle))
        bar.apply(.partial("apri safari"))
        bar.apply(.escapePressed)
        #expect(bar.state.transcript == nil)
        #expect(bar.state.message?.kind == .warning)
        bar.apply(.partial("chiudi"))
        bar.sessionReplaced()
        #expect(bar.state.transcript == nil)
    }

    @Test("Holding the talk key: an empty live transcript reads «Ti ascolto…»")
    func holdEmpty() {
        let content = barContent([.state(.listening), .partial("")])
        #expect(content?.text == BarReducer.listeningText)
    }
}
