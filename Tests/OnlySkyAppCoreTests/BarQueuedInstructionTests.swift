// Kit's `instructionQueued`: something the owner said while a task ran was taken as an addition. The bar
// shows «Aggiunto: «…»» as a one-line note for 2.5 s under the unchanged sentence; in agisci, hidden while
// acting, it shows at the next moment the bar may be seen within those 2.5 s, otherwise it is dropped.
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Bar: «Aggiunto: …»")
@MainActor
struct BarQueuedInstructionTests {
    @Test("A one-line note for 2.5 s; the sentence and the rest unchanged")
    func note() {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.mode = .dryRun
        bar.apply(.heard("cerca i PDF"))
        bar.apply(.state(.thinking))
        let before = bar.display?.content
        bar.apply(.instructionQueued("anche quelli di ieri"))
        #expect(bar.display?.content.note == "Aggiunto: «anche quelli di ieri»")
        #expect(bar.display?.content.utterance == "«cerca i PDF»")
        #expect(bar.display?.content.text == before?.text)
        #expect(BarModel.queuedNoteSeconds == 2.5)
        scheduler.advance(by: BarModel.queuedNoteSeconds - 0.01)
        #expect(bar.display?.content.note != nil)
        scheduler.advance(by: 0.01)
        #expect(bar.display?.content == before)
    }

    @Test("Agisci while acting: a small line of its own, under the task's lines when they come back within 2.5 s, dropped after")
    func whileActing() {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.mode = .act
        bar.apply(.heard("cerca i PDF"))
        bar.apply(.state(.acting))
        bar.apply(.instructionQueued("anche quelli di ieri"))
        #expect(bar.display?.content == BarContent(mark: .acting, text: "Aggiunto: «anche quelli di ieri»", emphasis: .quiet))
        scheduler.advance(by: 1)
        bar.apply(.state(.thinking))
        #expect(bar.display?.content.note == "Aggiunto: «anche quelli di ieri»")
        scheduler.advance(by: 1.5)
        #expect(bar.display?.content.note == nil)

        bar.apply(.state(.acting))
        bar.apply(.instructionQueued("e quelli di oggi"))
        scheduler.advance(by: 3)
        bar.apply(.state(.thinking))
        #expect(bar.display?.content.note == nil)
        #expect(bar.display?.content.utterance == "«cerca i PDF»")
    }

    @Test("A new turn drops it at once; a second addition replaces the first and restarts the 2.5 s; bounded")
    func replaceAndBound() {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.apply(.heard("cerca"))
        bar.apply(.state(.thinking))
        bar.apply(.instructionQueued("primo"))
        scheduler.advance(by: 2)
        bar.apply(.instructionQueued("secondo"))
        scheduler.advance(by: 2)
        #expect(bar.display?.content.note == "Aggiunto: «secondo»")
        bar.apply(.heard("altro"))
        #expect(bar.display?.content.note == nil)
        bar.apply(.instructionQueued(String(repeating: "x", count: 500) + "\u{202E}"))
        let note = bar.display?.content.note ?? ""
        #expect(note.count <= "Aggiunto: ".count + BarReducer.maxQueuedNote + 3)
        #expect(!note.unicodeScalars.contains { $0.value == 0x202E })
        #expect(scheduler.pendingCount >= 1)
    }

    @Test("The reducer alone: the note is set, nothing else moves")
    func reducer() {
        let state = reduceBar([.heard("cerca"), .state(.thinking)])
        let next = BarReducer.reduce(state, .instructionQueued("anche ieri"), mode: .act)
        #expect(next.queuedNote == "Aggiunto: «anche ieri»")
        var same = next
        same.queuedNote = nil
        #expect(same == state)
    }
}
