// With OnlySky at work in Azione and continuous listening on, a small line stays on screen, off every target like all the rest: whether
// it is listening, what it heard, what it dropped.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Bar: it says that it listens while OnlySky acts")
@MainActor
struct BarHearsWhileActingTests {
    private func acting(listening: Bool = true) -> (bar: BarModel, scheduler: ManualScheduler) {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.mode = .act
        bar.continuousListening = listening
        bar.apply(.heard("cerca i PDF"))
        bar.apply(.state(.thinking))
        bar.apply(.state(.acting))
        return (bar, scheduler)
    }

    @Test("Only the small pill, whatever the task does; nothing with listening off")
    func pill() {
        let (bar, _) = acting()
        #expect(bar.display?.content == .resting)
        bar.apply(.willPerform(.scroll(.down, amount: 3), frame: nil))
        bar.apply(.replyPartial("Cerco"))
        #expect(bar.display?.content == .resting)
        bar.continuousListening = false
        #expect(bar.display == nil)
        #expect(acting(listening: false).bar.display == nil)
    }

    @Test("It keeps off the action's target and the squares about to be hit-tested")
    func keepsOff() {
        let (bar, _) = acting()
        bar.apply(.willPerform(.press(4), frame: Sample.frame))
        bar.clear(boxes: [CGRect(x: 1, y: 1, width: 4, height: 4)])
        #expect(bar.display?.keepOut == [Sample.frame, CGRect(x: 1, y: 1, width: 4, height: 4)])
    }

    @Test("The sentence being said, then what became of it for 2.5 s, then the pill")
    func sentence() {
        let (bar, scheduler) = acting()
        bar.apply(.partial("anche quelli"))
        #expect(bar.display?.content == BarContent(mark: .listening, text: "anche quelli"))
        bar.apply(.instructionQueued("anche quelli di ieri"))
        bar.apply(.partial(""))
        #expect(bar.display?.content == BarContent(mark: .listening, text: "Aggiunto: «anche quelli di ieri»", emphasis: .quiet))
        scheduler.advance(by: BarModel.queuedNoteSeconds)
        #expect(bar.display?.content == .resting)
        bar.apply(.ignoredSpeech("«domani piove» — non ero sicuro che parlassi con me"))
        #expect(bar.display?.content.text == "Ignorato: «domani piove» — non ero sicuro che parlassi con me")
        scheduler.advance(by: BarModel.queuedNoteSeconds)
        #expect(bar.display?.content == .resting)
    }

    @Test("While it thinks: the sentence being said is a line under the task's own")
    func thinking() {
        let bar = BarModel(scheduler: ManualScheduler())
        bar.apply(.heard("cerca i PDF"))
        bar.apply(.state(.thinking))
        bar.apply(.partial("anche quelli"))
        #expect(bar.display?.content.utterance == "«cerca i PDF»")
        #expect(bar.display?.content.note == "Ti sento: «anche quelli»")
        bar.apply(.partial(""))
        #expect(bar.display?.content.note == nil)
    }

    @Test("A sentence dropped while a reply is up is said under it, for 2.5 s; the reply and its time stay")
    func ignoredUnderReply() {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.continuousListening = true
        bar.apply(.heard("cerca i PDF"))
        bar.apply(.spoke("Ne ho trovati tre: li ho aperti tutti quanti, uno accanto all'altro."))
        bar.apply(.state(.idle))
        bar.apply(.ignoredSpeech("«sì» — nessuno ha chiesto niente"))
        #expect(bar.display?.content.text?.hasPrefix("Ne ho trovati tre") == true)
        #expect(bar.display?.content.note == "Ignorato: «sì» — nessuno ha chiesto niente")
        scheduler.advance(by: BarModel.queuedNoteSeconds)
        #expect(bar.display?.content.note == nil)
        #expect(bar.display?.content.text?.hasPrefix("Ne ho trovati tre") == true)
    }
}
