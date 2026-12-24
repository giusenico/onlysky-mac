// Whole turns as Kit sends them, with every display the bar went through. A turn the owner replaced
// («lascia stare, apri Spotify») ends with no error and no reply: the bar goes straight to the new request. A
// chat turn shows its reply like any other, with nothing about looking at the screen or acting.
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class RecordingBar {
    let scheduler = ManualScheduler()
    let model: BarModel
    private(set) var shown: [BarDisplay?] = []
    private var subscription: AnyCancellable?

    init(mode: ExecutionMode, continuous: Bool = true) {
        model = BarModel(scheduler: scheduler)
        model.mode = mode
        model.continuousListening = continuous
        subscription = model.$display.dropFirst().sink { [unowned self] in shown.append($0) }
    }

    func apply(_ events: SessionEvent...) { events.forEach(model.apply) }

    var contents: [BarContent] { shown.compactMap { $0?.content } }
    /// Every word shown since the start.
    var words: String {
        contents.flatMap { [$0.utterance, $0.actionLine, $0.text, $0.detail, $0.note].compactMap { $0 } + $0.asides.map(\.text) }.joined(separator: "\n")
    }

    func forget() { shown = [] }
}

@Suite("Bar: a turn the owner replaced")
@MainActor
struct BarReplacedTurnTests {
    private func startOld(_ bar: RecordingBar) {
        bar.apply(.heard("cerca i voli per Parigi"), .state(.thinking), .routed(.planner), .replyPartial("Guardo lo schermo."), .state(.acting),
                  .willPerform(.open(app: "Safari"), frame: nil), .performed(.open(app: "Safari"), .ok), .replyPartial("Cerco i voli"))
        bar.forget()
    }

    private func checkNew(_ bar: RecordingBar) {
        #expect(!bar.words.contains("Sospeso"))
        #expect(!bar.words.contains("Interrotto"))
        #expect(bar.contents.allSatisfy { $0.mark != .warning && $0.mark != .error })
        #expect(bar.model.display?.content == BarContent(mark: .thinking, utterance: "«apri Spotify»", text: "Ci penso…", emphasis: .quiet))
        // Nothing of the old turn is left to come back.
        #expect(bar.model.state.message == nil)
        #expect(bar.model.state.actionLine == nil)
    }

    @Test("Between two actions or while thinking: from the old request to the new one, with nothing in between")
    func replaced() {
        for mode in [ExecutionMode.act, .dryRun] {
            let bar = RecordingBar(mode: mode)
            startOld(bar)
            bar.apply(.replyPartial(""), .finished(Sample.record), .heard("apri Spotify"), .state(.thinking))
            checkNew(bar)
            // Whatever showed on the way was the old request, then the new one.
            #expect(bar.contents.allSatisfy { ["«cerca i voli per Parigi»", "«apri Spotify»"].contains($0.utterance) })
        }
    }

    @Test("In the middle of an action (no outcome arrives), and with its question on screen")
    func cutShort() {
        let bar = RecordingBar(mode: .act)
        startOld(bar)
        bar.apply(.willPerform(.press(4), frame: Sample.frame))
        bar.model.clear(boxes: [Sample.frame])
        bar.apply(.replyPartial(""), .finished(Sample.record), .heard("apri Spotify"), .state(.thinking))
        checkNew(bar)
        #expect(bar.model.display?.keepOut == [])

        let asking = RecordingBar(mode: .act)
        startOld(asking)
        asking.apply(.state(.awaitingConfirmation))
        asking.model.confirmationShown(frame: Sample.frame)
        asking.forget()
        asking.apply(.state(.acting), .finished(Sample.record), .heard("apri Spotify"), .state(.thinking))
        checkNew(asking)
        #expect(asking.model.display?.keepOut == [])
    }

    @Test("The new sentence forming while the old task runs does not disturb it")
    func forming() {
        let bar = RecordingBar(mode: .act)
        startOld(bar)
        bar.apply(.partial("lascia stare apri"), .partial("lascia stare apri Spotify"), .replyPartial(""), .finished(Sample.record),
                  .heard("apri Spotify"), .state(.thinking))
        checkNew(bar)
    }

    @Test("«Lascia stare» heard first, which stops the task by itself: «Fermato…» until the sentence goes on, then the new request")
    func stoppedByItsFirstWords() {
        let bar = RecordingBar(mode: .act)
        startOld(bar)
        bar.apply(.partial("lascia stare"), .spoke("Fermato su tua richiesta."), .state(.idle), .finished(Sample.record))
        #expect(!bar.words.contains("Sospeso") && !bar.words.contains("Interrotto"))
        bar.apply(.partial("lascia stare, apri Spotify"))
        #expect(bar.model.display?.content == BarContent(mark: .listening, text: "lascia stare, apri Spotify"))
        bar.apply(.heard("apri Spotify"), .state(.thinking))
        checkNew(bar)
    }

    @Test("An aside of the old task: kept only if it was finished less than 2 s before")
    func withAside() {
        let bar = RecordingBar(mode: .act)
        startOld(bar)
        bar.apply(.aside("Ho trovato tre voli.", done: true))
        bar.scheduler.advance(by: 3)
        bar.apply(.finished(Sample.record), .heard("apri Spotify"), .state(.thinking))
        checkNew(bar)
    }
}

@Suite("Bar: a chat turn")
@MainActor
struct BarChatTurnTests {
    @Test("«Ci penso…», the reply as it is written, the reply: no action line, no «Guardo lo schermo.», no route note")
    func chat() {
        for mode in [ExecutionMode.act, .dryRun] {
            let bar = RecordingBar(mode: mode)
            bar.forget()
            bar.apply(.heard("come stai"), .state(.thinking), .replyPartial("Bene"), .replyPartial("Bene, grazie."), .spoke("Bene, grazie."),
                      .state(.idle), .finished(Sample.record))
            #expect(bar.contents.allSatisfy { $0.actionLine == nil && $0.detail == nil && $0.note == nil && $0.asides.isEmpty })
            #expect(bar.contents.allSatisfy { $0.utterance == "«come stai»" })
            #expect(bar.contents.allSatisfy { ![.acting, .warning, .error, .done].contains($0.mark) })
            #expect(!bar.words.contains("schermo"))
            #expect(!bar.shown.contains(nil))
            #expect(bar.model.display?.content == BarContent(mark: .reply, utterance: "«come stai»", text: "Bene, grazie."))
            bar.scheduler.advance(by: BarModel.minReadingTime)
            #expect(bar.model.display?.content == .resting)
        }
    }

    @Test("A chat after a task: nothing of the task's last action comes back under the reply")
    func afterTask() {
        let bar = RecordingBar(mode: .act)
        bar.apply(.heard("apri Safari"), .state(.thinking), .state(.acting), .willPerform(.open(app: "Safari"), frame: nil),
                  .performed(.open(app: "Safari"), .ok), .state(.idle), .finished(Sample.record), .heard("grazie"), .state(.thinking), .spoke("Prego."))
        #expect(bar.model.display?.content.actionLine == nil)
        #expect(bar.model.display?.content.text == "Prego.")
    }
}
