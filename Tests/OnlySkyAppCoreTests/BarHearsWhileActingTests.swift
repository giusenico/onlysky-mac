// With OnlySky at work in Azione and continuous listening on, a small line stays on screen, off every target like all the rest: whether
// it is listening, what it heard, what it dropped.
import AppKit
import Foundation
import OnlySkyContract
import OnlySkyKit
import SwiftUI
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

    @Test("At work it does not look at rest: the same small pill from the first step to the last, whatever the task does; then «In ascolto»")
    func pill() {
        for listening in [true, false] {
            let (bar, scheduler) = acting(listening: listening)
            let working = BarContent.working(listening: listening)
            #expect(working.isPill && !working.isResting && working != .resting)
            #expect(bar.display?.content == working)
            for event: SessionEvent in [
                .actionTarget(label: "Cerca", role: "AXButton"), .willPerform(.press(4), frame: Sample.frame), .performed(.press(4), .ok),
                .willPerform(.scroll(.down, amount: 3), frame: nil), .replyPartial("Cerco"), .replyPartial(""),
                .performed(.scroll(.down, amount: 3), .failed("no")), .skipped("x"), .spoke("Fatto."), .state(.acting),
            ] {
                bar.apply(event)
                #expect(bar.display?.content == working, "\(event)")
            }
            bar.apply(.state(.idle))
            #expect(bar.display?.content.text == "Fatto.")
            scheduler.advance(by: BarModel.maxReadingTime + BarModel.maxLingerSeconds)
            #expect(bar.display?.content == (listening ? .resting : nil))
        }
    }

    @Test("What the pill says, in both languages: that it is at work, and that it still hears")
    func words() {
        func words(_ content: BarContent) -> [String?] { [content.text, content.detail] }
        #expect(words(.working(listening: true)) == ["Al lavoro", "ti ascolto"])
        #expect(words(.working(listening: false)) == ["Al lavoro", nil])
        AppLanguage.$forced.withValue(.english) {
            #expect(words(.working(listening: true)) == ["Working", "listening"])
            #expect(words(.working(listening: false)) == ["Working", nil])
        }
    }

    @Test("Switching listening on or off while it works changes only that word")
    func listeningSwitched() {
        let (bar, _) = acting()
        bar.continuousListening = false
        #expect(bar.display?.content == .working(listening: false))
        bar.continuousListening = true
        #expect(bar.display?.content == .working(listening: true))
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
        #expect(bar.display?.content == .working(listening: true))
    }

    @Test("Speech it did not take while it works: a pill like the working one, with the reason whole and no more of the words than makes them known")
    func overheard() {
        let (bar, scheduler) = acting()
        bar.apply(.ignoredSpeech("«domani piove» — non ero sicuro che parlassi con me"))
        #expect(bar.display?.content.isPill == true)
        #expect(bar.display?.content.mark == .ignored)
        #expect(bar.display?.content.text == "Ignorato")
        #expect(bar.display?.content.detail == "«domani piove» — non ero sicuro che parlassi con me")
        scheduler.advance(by: BarModel.queuedNoteSeconds)
        #expect(bar.display?.content == .working(listening: true))

        let reason = "troppe frasi dubbie nell'ultimo minuto, lascio stare questa"
        bar.apply(.ignoredSpeech("«e allora gli ho detto che domenica non se ne parla proprio perché» — \(reason)"))
        #expect(bar.display?.content.detail == "«e allora gli ho detto…» — \(reason)")
        // A new sentence takes its place at once, whatever it is.
        bar.apply(.instructionQueued("anche ieri"))
        #expect(bar.display?.content.text == "Aggiunto: «anche ieri»")
        bar.apply(.ignoredSpeech("“and so I told him that Sunday is out of the question” — just an acknowledgment, not a request"))
        #expect(bar.display?.content.detail == "“and so I told him that…” — just an acknowledgment, not a request")
        bar.apply(.state(.idle))
        scheduler.advance(by: BarModel.maxLingerSeconds)
        #expect(bar.display?.content == .resting)
    }

    @Test("On one line at every size and on every screen", arguments: BarTextSize.allCases)
    func overheardFits(_ size: BarTextSize) {
        let (bar, _) = acting()
        bar.apply(.ignoredSpeech("«e allora gli ho detto che domenica» — troppe frasi dubbie nell'ultimo minuto, lascio stare questa"))
        guard let content = bar.display?.content else { return }
        let pill = NSHostingView(rootView: BarView(content: .working(listening: true), size: size)).fittingSize
        for room in [976.0, 2_000] {
            let shown = NSHostingView(rootView: BarView(content: content, size: size, maxWidth: room)).fittingSize
            #expect(shown.height == pill.height && shown.width <= room && shown.width > pill.width)
        }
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
