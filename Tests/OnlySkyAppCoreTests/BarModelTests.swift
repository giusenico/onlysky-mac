// The bar's model: reading time and linger, the resting «In ascolto» pill, VoiceOver and the last reply, and
// the rule that keeps the bar off every click target.
import AppKit
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class BarRig {
    let scheduler = ManualScheduler()
    lazy var model = BarModel(scheduler: scheduler)
    var announced: [String] = []

    init(mode: ExecutionMode = .act) {
        model.mode = mode
        model.onAnnounce = { [unowned self] in announced.append($0) }
    }

    var text: String? { model.display?.content.text }
}

@Suite("Bar: reading time and linger")
struct BarTimingRuleTests {
    @Test("Reading time: 2.5 s + 55 ms a character, at least 4 s")
    func readingTime() {
        func time(_ count: Int) -> TimeInterval { BarModel.readingTime(for: String(repeating: "a", count: count)) }
        #expect(BarModel.baseReadingTime == 2.5)
        #expect(BarModel.readingTimePerCharacter == 0.055)
        #expect(time(0) == 4)
        #expect(time(27) == 4)
        #expect(abs(time(28) - 4.04) < 0.000_001)
        #expect(abs(time(100) - 8.0) < 0.000_001)
    }

    @Test("Of a reply that is cut only what is on the bar counts: enough for its six lines, whatever follows and at every size")
    func readingTimeOfCutReply() {
        let sentence = "Il diretto parte da Porta Garibaldi e arriva in circa sette ore, passando per Zurigo ci vuole un po' di più. "
        for size in BarTextSize.allCases {
            let shown = BarPages.first(of: String(repeating: sentence, count: 10), size: size)
            #expect((380...540).contains(shown.count), "\(size): \(shown.count)")
            let time = BarModel.readingTime(for: String(repeating: sentence, count: 10), size: size)
            #expect(time > 23 && time <= BarModel.maxReadingTime)
            #expect(time == BarModel.readingTime(for: String(repeating: sentence, count: 30), size: size))
        }
        #expect(BarModel.maxReadingTime == 30)
        // Whole on the bar: all of it counts.
        #expect(BarPages.first(of: String(sentence.prefix(230)), size: .standard).count == min(230, sentence.count))
        // Short lines: six of them, not six full ones.
        let list = (1...20).map { "\($0). Milano" }.joined(separator: "\n")
        #expect(BarPages.first(of: list, size: .standard).split(separator: "\n").count == BarModel.maxLines)
        #expect(BarPages.first(of: "", size: .standard).isEmpty)
    }

    @Test("A warning or an error has the time to be noticed and read: at least 5 s, longer with its text and its small line")
    func messageTime() {
        #expect(BarModel.messageTime(for: "Non ho sentito nulla") == 5)
        #expect(abs(BarModel.messageTime(for: String(repeating: "a", count: 60), detail: String(repeating: "b", count: 39)) - 8) < 0.000_001)
        #expect(BarModel.messageTime(for: String(repeating: "Non riesco a leggere. ", count: 90)) <= BarModel.maxReadingTime)
    }

    @Test("Linger: 2.5 s up to 60 characters, then 60 ms a character, at most 12 s")
    func linger() {
        #expect(BarModel.linger(characters: 0) == 2.5)
        #expect(BarModel.linger(characters: 60) == 2.5)
        #expect(abs(BarModel.linger(characters: 160) - 8.5) < 0.000_001)
        #expect(BarModel.linger(characters: 5000) == BarModel.maxLingerSeconds)
        #expect(BarModel.maxLingerSeconds == 12)
        #expect(BarModel.ignoredLingerSeconds == 2)
    }
}

@Suite("Bar model: replies")
@MainActor
struct BarReplyTests {
    @Test("A reply is written, stays its reading time, then the bar is empty")
    func readingTime() {
        let rig = BarRig()
        let text = "Ho aperto la cartella Download."
        rig.model.apply(.spoke(text))
        #expect(rig.text == text)
        rig.scheduler.advance(by: BarModel.readingTime(for: text) - 0.001)
        #expect(rig.text == text)
        rig.scheduler.advance(by: 0.001)
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("New text restarts the reading time; other events do not")
    func restart() {
        let rig = BarRig()
        rig.model.apply(.spoke("Primo."))                // 4 s
        rig.scheduler.advance(by: 3)
        rig.model.apply(.spoke("Secondo."))              // 4 s again, from now
        rig.scheduler.advance(by: 2)
        for event: SessionEvent in [.finished(Sample.record), .state(.idle), .voice(.ready), .continuousListening(.on), .routed(.stop)] {
            rig.model.apply(event)
        }
        rig.scheduler.advance(by: 1.5)
        #expect(rig.text == "Secondo.")
        rig.scheduler.advance(by: 0.5)
        #expect(rig.model.display == nil)
    }

    @Test("Written live; VoiceOver and the menu get only the final reply, once")
    func live() {
        let rig = BarRig()
        rig.model.apply(.replyPartial("Sto"))
        rig.scheduler.advance(by: 3)
        rig.model.apply(.replyPartial("Sto cercando"))
        rig.scheduler.advance(by: 3)
        #expect(rig.model.display?.content.emphasis == .writing)
        #expect(rig.text == "Sto cercando")
        #expect(rig.announced.isEmpty)
        #expect(rig.model.lastReply == nil)
        rig.model.apply(.spoke("Sto cercando il file."))
        #expect(rig.model.display?.content.emphasis == .primary)
        #expect(rig.announced == ["Sto cercando il file."])
        #expect(rig.model.lastReply == "Sto cercando il file.")
        rig.model.apply(.replyPartial(""))               // a finished reply keeps its time
        #expect(rig.text == "Sto cercando il file.")
        #expect(rig.scheduler.pendingCount == 1)
    }

    @Test("Narration that expires during the run falls back to what the session is doing")
    func narrationFallsBack() {
        let rig = BarRig()
        rig.model.apply(.heard("cerca"))
        rig.model.apply(.state(.thinking))
        rig.model.apply(.replyPartial("Guardo lo schermo"))
        rig.scheduler.advance(by: BarModel.maxReadingTime)
        #expect(rig.text == "Ci penso…")
        #expect(rig.model.display?.content.utterance == "«cerca»")
    }

    @Test("A question stays until the next turn; a later reply times out normally")
    func question() {
        let rig = BarRig()
        rig.model.apply(.spoke("Quale file vuoi aprire?"))
        #expect(rig.model.display?.content.isQuestion == true)
        #expect(rig.scheduler.pendingCount == 0)
        rig.scheduler.advance(by: 600)
        #expect(rig.text == "Quale file vuoi aprire?")
        rig.model.apply(.state(.listening))
        #expect(rig.text == "Ti ascolto…")
        rig.model.apply(.state(.idle))
        rig.model.apply(.spoke("Dimmi quale?"))
        rig.model.apply(.spoke("Va bene."))
        rig.scheduler.advance(by: BarModel.minReadingTime)
        #expect(rig.model.display == nil)
    }

    @Test("A new turn clears at once; Esc closes the reply")
    func newTurnAndEscape() {
        let rig = BarRig()
        rig.model.apply(.spoke("Fatto."))
        rig.model.apply(.heard("apri Mail"))
        #expect(rig.text == nil)
        #expect(rig.model.display?.content.utterance == "«apri Mail»")
        rig.model.apply(.spoke("Quale casella?"))
        rig.model.apply(.state(.idle))
        rig.model.apply(.escapePressed)
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Bounded replies; the full reply stays for the menu; a rebuilt session keeps it")
    func lastReply() throws {
        let rig = BarRig()
        let line = String(repeating: "c", count: 49)
        let manyLines = Array(repeating: line, count: 100).joined(separator: "\n")
        rig.model.apply(.spoke(manyLines))
        let expected = String(manyLines.prefix(BarModel.maxStoredCharacters)) + "…"
        #expect(rig.text == expected)
        #expect(rig.model.lastReply == expected)
        rig.model.apply(.spoke(String(repeating: "a", count: BarModel.maxStoredCharacters + 50)))
        #expect(rig.text == String(repeating: "a", count: BarModel.maxStoredCharacters) + "…")
        let exact = String(repeating: "b", count: BarModel.maxStoredCharacters)
        rig.model.apply(.spoke(exact))
        #expect(rig.text == exact)
        rig.model.sessionReplaced()
        #expect(rig.model.lastReply == exact)
        #expect(rig.announced.count == 3)
    }
}

@Suite("Bar model: linger, notices, the resting pill")
@MainActor
struct BarLingerTests {
    @Test("A finished turn lingers 2.5 s at rest; a new turn cancels the hide")
    func turnLingers() {
        let rig = BarRig()
        rig.model.apply(.heard("scorri giù"))
        rig.model.apply(.state(.thinking))
        rig.model.apply(.state(.idle))
        #expect(rig.model.display?.content.utterance == "«scorri giù»")
        rig.scheduler.advance(by: BarModel.lingerSeconds - 0.1)
        #expect(rig.model.display != nil)
        rig.scheduler.advance(by: 0.1)
        #expect(rig.model.display == nil)
        rig.model.apply(.voice(.preparing))
        rig.scheduler.advance(by: 1)
        rig.model.apply(.state(.listening))
        rig.scheduler.advance(by: 30)
        #expect(rig.text == "Ti ascolto…")
    }

    @Test("A warning stays while the turn runs and lingers by its length once at rest")
    func warningLinger() {
        let rig = BarRig()
        rig.model.apply(.state(.thinking))
        rig.model.apply(.skipped("Non ho sentito nulla"))
        rig.scheduler.advance(by: 60)
        #expect(rig.text == "Non ho sentito nulla")
        rig.model.apply(.state(.idle))
        rig.scheduler.advance(by: BarModel.minMessageTime - 0.01)
        #expect(rig.text == "Non ho sentito nulla")
        rig.scheduler.advance(by: 0.01)
        #expect(rig.model.display == nil)
        let long = String(repeating: "Non riesco a leggere lo schermo. ", count: 6)
        rig.model.apply(.failed(long))
        rig.scheduler.advance(by: BarModel.messageTime(for: long) - 0.2)
        #expect(rig.model.display != nil)
        rig.scheduler.advance(by: 0.3)
        #expect(rig.model.display == nil)
    }

    @Test("A host notice is a warning that lingers out; a rebuilt session rests and lingers out")
    func noticeAndReplaced() {
        let rig = BarRig()
        rig.model.showNotice("Compito in background interrotto dal cambio di impostazioni")
        #expect(rig.model.display?.content == BarContent(mark: .warning, text: "Compito in background interrotto dal cambio di impostazioni", emphasis: .warning))
        rig.scheduler.advance(by: BarModel.messageTime(for: rig.text ?? ""))
        #expect(rig.model.display == nil)
        rig.model.apply(.heard("premi"))
        rig.model.apply(.willPerform(.press(4), frame: Sample.frame))
        rig.model.sessionReplaced()
        #expect(rig.model.state.session == .idle)
        #expect(rig.model.state.targetFrame == nil)
        rig.scheduler.advance(by: BarModel.lingerSeconds)
        #expect(rig.model.display == nil)
    }

    @Test("VoiceOver: a warning, an error and the wait for a click are said once each, with their small line; ignored speech is not")
    func announced() {
        let rig = BarRig()
        rig.model.apply(.heard("apri Note"))
        rig.model.apply(.state(.thinking))
        rig.model.apply(.skipped("Non trovo Note"))
        rig.model.apply(.state(.acting))
        rig.scheduler.advance(by: 10)
        #expect(rig.announced == ["Non trovo Note"])
        rig.model.apply(.state(.awaitingConfirmation))
        rig.model.apply(.instructionQueued("quella di lavoro"))
        rig.model.apply(.state(.awaitingConfirmation))
        #expect(rig.announced == ["Non trovo Note", BarReducer.awaitingText])
        rig.model.apply(.state(.acting))
        rig.model.apply(.willPerform(.press(4), frame: nil))
        rig.model.apply(.performed(.press(4), .failed("non risponde")))
        rig.model.apply(.state(.idle))
        rig.scheduler.advance(by: 30)
        #expect(rig.announced.count == 3)
        #expect(rig.announced.last == "Non riuscito: clic. non risponde")
        rig.model.apply(.ignoredSpeech("«domani piove» — nessuno ha chiesto niente"))
        #expect(rig.announced.count == 3)
        // The same thing gone wrong again, later, is said again.
        rig.model.showNotice("Microfono cambiato")
        rig.scheduler.advance(by: 30)
        rig.model.showNotice("Microfono cambiato")
        #expect(rig.announced.suffix(2) == ["Microfono cambiato", "Microfono cambiato"])
    }

    @Test("Ignored speech: faint for 2 s, then forgotten")
    func ignored() {
        let rig = BarRig()
        rig.model.apply(.ignoredSpeech("«accendi la luce» — non è una richiesta"))
        #expect(rig.model.display?.content.mark == .ignored)
        rig.scheduler.advance(by: 1.9)
        #expect(rig.model.display != nil)
        rig.scheduler.advance(by: 0.1)
        #expect(rig.model.display == nil)
        #expect(rig.model.state.message == nil)
    }

    @Test("The «In ascolto» pill: on and at rest with nothing else; gives way to everything, back after")
    func restingPill() {
        let rig = BarRig()
        #expect(rig.model.display == nil)
        rig.model.continuousListening = true
        #expect(rig.model.display?.content == .resting)
        rig.model.apply(.heard("apri Safari"))
        rig.model.apply(.state(.thinking))
        #expect(rig.model.display?.content.isResting == false)
        rig.model.apply(.state(.idle))
        rig.scheduler.advance(by: BarModel.lingerSeconds)
        #expect(rig.model.display?.content == .resting)
        rig.model.apply(.ignoredSpeech("bla"))
        #expect(rig.model.display?.content.mark == .ignored)
        rig.scheduler.advance(by: BarModel.ignoredLingerSeconds)
        #expect(rig.model.display?.content == .resting)
        rig.model.continuousListening = false
        #expect(rig.model.display == nil)
    }
}

@Suite("Bar model: never over a click target")
@MainActor
struct BarSafetyTests {
    @Test("Agisci: only the pill from .state(.acting) until the session leaves it, whatever arrives meanwhile")
    func offWhileActing() {
        let rig = BarRig(mode: .act)
        rig.model.apply(.heard("premi invia"))
        rig.model.apply(.state(.thinking))
        #expect(rig.model.display != nil)
        rig.model.apply(.state(.acting))
        #expect(rig.model.display?.content == .working(listening: false))
        for event: SessionEvent in [.willPerform(.press(4), frame: Sample.frame), .replyPartial("Premo"), .performed(.press(4), .ok),
                                    .skipped("x"), .spoke("Fatto?"), .failed("y"), .willPerform(.type(element: 2, text: "ciao"), frame: nil)] {
            rig.model.apply(event)
            #expect(rig.model.display?.content == .working(listening: false), "\(event)")
        }
        rig.model.apply(.state(.awaitingConfirmation))
        #expect(rig.model.display != nil)
        rig.model.apply(.state(.acting))
        #expect(rig.model.display?.content == .working(listening: false))
        rig.model.continuousListening = true
        #expect(rig.model.display?.content == .working(listening: true))
        rig.model.apply(.state(.idle))
        #expect(rig.model.display != nil)
    }

    @Test("Switching to agisci while acting closes the bar to its pill at once, off the target; dry-run keeps it (nothing is clicked)")
    func followsMode() {
        let rig = BarRig(mode: .dryRun)
        rig.model.apply(.state(.acting))
        rig.model.apply(.willPerform(.press(4), frame: Sample.frame))
        #expect(rig.model.display?.content.actionLine == "Farei: clic")
        #expect(rig.model.display?.keepOut == [Sample.frame])
        rig.model.mode = .act
        #expect(rig.model.display?.content == .working(listening: false))
        #expect(rig.model.display?.keepOut == [Sample.frame])
    }

    @Test("A confirmation's frame stays a keep-out zone from the panel until the action's outcome")
    func confirmationKeepOut() {
        let rig = BarRig(mode: .act)
        rig.model.apply(.heard("premi invia"))
        rig.model.apply(.state(.awaitingConfirmation))
        rig.model.confirmationShown(frame: Sample.frame)
        #expect(rig.model.display?.keepOut == [Sample.frame])
        // The panel closes (approved); Kit's `.state(.acting)` has not arrived yet: still kept out.
        rig.model.apply(.replyPartial("Premo"))
        #expect(rig.model.display?.keepOut == [Sample.frame])
        rig.model.apply(.state(.acting))
        #expect(rig.model.display?.content == .working(listening: false))
        rig.model.apply(.performed(.press(4), .ok))
        rig.model.apply(.state(.thinking))
        #expect(rig.model.display?.keepOut == [])
        // Every outcome (and a new turn, a rebuilt session) ends it; an unusable frame is none.
        for end: SessionEvent in [.skipped("x"), .denied(.press(4), "no"), .failed("x"), .finished(Sample.record), .heard("y"), .state(.idle), .state(.listening)] {
            rig.model.confirmationShown(frame: Sample.frame)
            rig.model.apply(end)
            #expect(rig.model.confirmationFrame == nil, "\(end)")
        }
        rig.model.confirmationShown(frame: Sample.frame)
        rig.model.sessionReplaced()
        #expect(rig.model.confirmationFrame == nil)
        rig.model.confirmationShown(frame: CGRect(x: 0, y: 0, width: 0, height: 0))
        #expect(rig.model.confirmationFrame == nil)
    }

    @Test("Geometry: bottom centre above the Dock; steps aside within 12 pt of a keep-out frame")
    func geometry() {
        let visible = CGRect(x: 0, y: 80, width: 1440, height: 800)          // Dock below y = 80
        let frame = BarGeometry.frame(size: CGSize(width: 600, height: 80), visibleFrame: visible)
        #expect(frame == CGRect(x: 420, y: 80 + BarGeometry.bottomMargin, width: 600, height: 80))
        let mainHeight: CGFloat = 900
        // Top-left frames: the bar occupies y (top-left) 900-224 = 676 … 756.
        let onTop = CGRect(x: 600, y: 700, width: 40, height: 20)
        let near = CGRect(x: 600, y: 760, width: 40, height: 20)             // 4 pt below the bar
        let far = CGRect(x: 600, y: 300, width: 40, height: 20)
        #expect(BarGeometry.mustStepAside(frame, keepOut: [onTop], mainScreenHeight: mainHeight))
        #expect(BarGeometry.mustStepAside(frame, keepOut: [near], mainScreenHeight: mainHeight))
        #expect(!BarGeometry.mustStepAside(frame, keepOut: [far], mainScreenHeight: mainHeight))
        #expect(!BarGeometry.mustStepAside(frame, keepOut: [], mainScreenHeight: mainHeight))
        #expect(BarGeometry.mustStepAside(frame, keepOut: [far, near], mainScreenHeight: mainHeight))
        #expect(BarGeometry.keepOutMargin == 12)
        #expect(BarGeometry.maxWidth == 640)
    }
}

@Suite("Bar: colours")
@MainActor
struct BarColourTests {
    @Test("Warning text reads on the light bar: at least 4.5:1 on white; in the dark, the system orange")
    func warningText() throws {
        func resolved(_ name: NSAppearance.Name) throws -> NSColor {
            var color: NSColor?
            try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                color = NSColor(cgColor: BarView.warningText.cgColor)?.usingColorSpace(.sRGB)
            }
            return try #require(color)
        }
        func luminance(_ color: NSColor) -> Double {
            func linear(_ value: CGFloat) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
        }
        #expect(1.05 / (luminance(try resolved(.aqua)) + 0.05) >= 4.5)
        #expect((luminance(try resolved(.darkAqua)) + 0.05) / 0.06 >= 4.5)
    }
}
