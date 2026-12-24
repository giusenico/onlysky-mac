// The Italian one-line rendering of events (CLI output).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Event text")
struct SessionEventTextTests {
    @Test("Dry-run and act describe willPerform differently, in words: no element id, no coordinates")
    func willPerform() {
        let event = SessionEvent.willPerform(.press(3), frame: CGRect(x: 100, y: 10, width: 80, height: 30))
        let dry = SessionEventText.line(for: event, mode: .dryRun, target: (label: "Salva", role: "AXButton"))
        let act = SessionEventText.line(for: event, mode: .act, target: (label: "Salva", role: "AXButton"))
        #expect(dry == "farei (Guida): clic su «Salva»")
        #expect(act == "eseguo: clic su «Salva»")
        #expect(!dry.contains("#3") && !dry.contains("100,10"))
    }

    @Test("A denied type never shows its text")
    func deniedTypeRedacted() {
        let line = SessionEventText.line(for: .denied(.type(element: 2, text: "hunter2"), "digitazione in un campo password"), mode: .act)
        #expect(!line.contains("hunter2"))
        #expect(line.contains("scrivo un testo"))
        #expect(line.contains("campo password"))
    }

    @Test("Routes, failures and states read in Italian")
    func italianLines() {
        #expect(SessionEventText.line(for: .routed(.instant([.scroll(.down, amount: 3)])), mode: .dryRun).contains("scorro giù di 3"))
        #expect(SessionEventText.line(for: .failed("Manca la chiave"), mode: .act).contains("Manca la chiave"))
        #expect(SessionEventText.line(for: .state(.awaitingConfirmation), mode: .act).contains("conferma"))
        #expect(SessionEventText.line(for: .voice(.preparing), mode: .act).lowercased().contains("voce in preparazione"))
        #expect(!SessionEventText.line(for: .finished(TurnRecord(route: "instant")), mode: .act).isEmpty)
    }
}
