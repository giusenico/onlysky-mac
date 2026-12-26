// Guida in the bar: while OnlySky waits for the owner to do the step it showed (`guidanceWaiting(true)`),
// the bar shows the step sentence with a distinct «Tocca a te» mark, and stays — no reading-time expiry —
// until the wait ends. VoiceOver hears the step and the note once per wait.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Bar: «Tocca a te»")
@MainActor
struct BarGuidanceTests {
    static let point = CGPoint(x: 600, y: 400)
    static let note = "Clicca su «Impostazioni di Sistema»"
    static let step: [SessionEvent] = [
        .heard("come accendo il bluetooth"), .state(.thinking), .replyPartial("Apri il menu Apple"),
        .guidancePoint(point: point, note: note), .guidanceWaiting(true),
    ]

    @Test("The mark: its own symbol, colour and name")
    func mark() {
        #expect(BarContent.Mark.yourTurn.symbolName == "hand.point.up.left")
        #expect(BarContent.Mark.yourTurn.tint == .teal)
        #expect(BarContent.Mark.yourTurn.name == "tocca a te")
        let others = BarContent.Mark.allCases.filter { $0 != .yourTurn }
        #expect(!others.contains { $0.symbolName == "hand.point.up.left" })
        // Its colour only with the other state in which OnlySky waits for the owner.
        #expect(others.filter { $0.tint == .teal } == [.paused])
    }

    @Test("Waiting: «Tocca a te», the step sentence, the note under it")
    func waiting() throws {
        let content = try #require(barContent(Self.step))
        #expect(content.mark == .yourTurn)
        #expect(content.actionLine == "Tocca a te")
        #expect(content.text == "Apri il menu Apple")
        #expect(content.emphasis == .primary)
        #expect(content.detail == Self.note)
        #expect(content.utterance == "«come accendo il bluetooth»")
    }

    @Test("No step sentence yet: the note is the text; the same note is not repeated under it")
    func noteOnly() throws {
        let content = try #require(barContent([.heard("x"), .guidancePoint(point: Self.point, note: Self.note), .guidanceWaiting(true)]))
        #expect(content.text == Self.note)
        #expect(content.detail == nil)
    }

    @Test("The step stays through a new sentence while waiting; the wait's end and a cleared mark end it")
    func ends() throws {
        let heard = try #require(barContent(Self.step + [.heard("fatto")]))
        #expect(heard.mark == .yourTurn)
        #expect(heard.text == "Apri il menu Apple")
        #expect(barContent(Self.step + [.guidanceWaiting(false)])?.mark != .yourTurn)
        #expect(barContent(Self.step + [.guidanceCleared])?.mark != .yourTurn)
        #expect(reduceBar(Self.step + [.guidanceCleared]).guidanceNote == nil)
    }

    @Test("A warning or an error during the wait wins the mark")
    func warningWins() {
        #expect(barContent(Self.step + [.failed("Qualcosa non va")])?.mark == .error)
    }

    @Test("BarModel: no reading-time expiry while waiting; afterwards the reply reads out as usual")
    func noExpiry() throws {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.mode = .dryRun
        for event in Self.step { bar.apply(event) }
        bar.apply(.state(.idle))
        scheduler.advance(by: 120)
        #expect(bar.display?.content.mark == .yourTurn)
        #expect(bar.state.message?.text == "Apri il menu Apple")
        #expect(bar.display?.content.utterance == "«come accendo il bluetooth»")
        bar.apply(.guidanceWaiting(false))
        bar.apply(.state(.idle))
        scheduler.advance(by: BarModel.maxReadingTime + BarModel.maxLingerSeconds + 1)
        #expect(bar.display == nil)
    }

    @Test("Azione while acting hides the bar, but never the «Tocca a te» wait")
    func shownInAct() {
        let bar = BarModel(scheduler: ManualScheduler())
        bar.mode = .act
        for event in Self.step { bar.apply(event) }
        bar.apply(.state(.acting))
        #expect(bar.display?.content.mark == .yourTurn)
    }

    @Test("VoiceOver: the step and the note, once per wait")
    func announce() {
        let bar = BarModel(scheduler: ManualScheduler())
        var heard: [String] = []
        bar.onAnnounce = { heard.append($0) }
        for event in Self.step { bar.apply(event) }
        bar.apply(.guidanceWaiting(true))
        #expect(heard == ["Tocca a te: Apri il menu Apple. Clicca su «Impostazioni di Sistema»"])
        bar.apply(.guidanceWaiting(false))
        bar.apply(.guidancePoint(point: Self.point, note: "Poi su «Bluetooth»"))
        bar.apply(.guidanceWaiting(true))
        #expect(heard.count == 2)
        #expect(heard.last == "Tocca a te: Apri il menu Apple. Poi su «Bluetooth»")
    }

    @Test("A session rebuild ends the wait")
    func rebuild() {
        let bar = BarModel(scheduler: ManualScheduler())
        for event in Self.step { bar.apply(event) }
        bar.sessionReplaced()
        #expect(bar.display?.content.mark != .yourTurn)
        #expect(bar.state.guidanceWaiting == false)
    }
}
