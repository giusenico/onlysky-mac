// Pure presentation helpers: status item per state, Italian action texts, overlay geometry.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Status item presentation")
struct StatusPresentationTests {
    @Test("Six states, six distinct symbols and Italian labels")
    func sixStates() {
        let states: [SessionState] = [.idle, .listening, .thinking, .acting, .awaitingConfirmation, .background]
        let presentations = states.map(StatusPresentation.init(state:))
        #expect(Set(presentations.map(\.symbolName)).count == 6)
        #expect(presentations.map(\.label) == ["pronto", "ascolto", "penso", "agisco", "in attesa di conferma", "in background"])
    }

    @Test("The menu's state line: the state, and the mode only in dry-run")
    func stateLine() {
        #expect(StatusMenuLines.state(.idle, mode: .dryRun) == "OnlySky — pronto · Guida")
        #expect(StatusMenuLines.state(.acting, mode: .act) == "OnlySky — agisco")
        #expect(StatusMenuLines.state(.idle, mode: .act, continuousListening: true) == "OnlySky — in ascolto")
        #expect(StatusMenuLines.state(.idle, mode: .dryRun, continuousListening: true) == "OnlySky — in ascolto · Guida")
    }
}

@Suite("Status menu: the short version")
struct StatusMenuShortTests {
    @Test("One problem line, only when something needs the owner, most pressing first; none when all is well")
    func problem() {
        func line(error: String? = nil, talk: Bool = true, key: Bool = true, voice: VoicePreparationModel.Phase = .ready) -> String? {
            StatusMenuLines.problem(startError: error, talkKeyActive: talk, keyPresent: key, voice: voice)
        }
        #expect(line() == nil)
        #expect(line(error: "Il microfono non risponde", talk: false, key: false, voice: .notPrepared) == "Il microfono non risponde")
        #expect(line(talk: false, key: false, voice: .notPrepared)
            == "Concedi Accessibilità (Altro › Permessi e voce…) per il tasto per parlare")
        #expect(line(key: false, voice: .notPrepared) == "Manca la chiave API (Impostazioni… › Chiave API)")
        #expect(line(voice: .notPrepared) == "Voce da scaricare (Altro › Permessi e voce…)")
        #expect(line(voice: .preparing) == "Voce in preparazione…")
        #expect(line(voice: .failed("rete")) == "Voce non disponibile (Altro › Permessi e voce…)")
        #expect((line(error: String(repeating: "e", count: 300)) ?? "").count <= 91)
        #expect(line(error: "a\u{202E}b") == "ab")
    }

    @Test("«Ferma tutto» is enabled only while something runs or listening is on")
    func stop() {
        #expect(!StatusMenuLines.stopEnabled(state: .idle, continuousListening: false))
        #expect(StatusMenuLines.stopEnabled(state: .idle, continuousListening: true))
        for state in [SessionState.listening, .thinking, .acting, .awaitingConfirmation, .background] {
            #expect(StatusMenuLines.stopEnabled(state: state, continuousListening: false), "\(state)")
        }
        #expect(StatusMenuLabels.stop == "Ferma tutto")
        #expect(StatusMenuLabels.stopHint == "Esc Esc")
    }

    @Test("Labels: the real talk key in the listening hint; «Altro» holds permissions and the journal")
    func labels() {
        #expect(StatusMenuLabels.continuousListeningShortcut(.rightOption) == "tocco breve di ⌥ destro")
        #expect(StatusMenuLabels.continuousListeningShortcut(.rightControl) == "tocco breve di ⌃ destro")
        #expect(StatusMenuLabels.more == "Altro")
        #expect(StatusMenuLabels.permissionsAndVoicePath == "Altro › Permessi e voce…")
        #expect(StatusMenuLabels.settings == "Impostazioni…")
        #expect(StatusMenuLabels.journal == "Apri il diario")
        #expect(StatusMenuLabels.quit == "Esci da OnlySky")
    }

    @Test("«Ultima risposta…»: a one-line preview as its tooltip; standard sensitivity (it only shows text)")
    func lastReply() {
        #expect(StatusMenuLabels.lastReply == "Ultima risposta…")
        #expect(StatusMenuLabels.lastReplyPreview("Ho aperto la cartella.") == "«Ho aperto la cartella.»")
        #expect(StatusMenuLabels.lastReplyPreview("riga uno\nriga due") == "«riga uno riga due»")
        #expect(StatusMenuLabels.lastReplyPreview(String(repeating: "a", count: 200)).count <= StatusMenuLabels.lastReplyPreviewLength + 3)
        #expect(StatusMenuLabels.lastReplyWindowTitle == "OnlySky — ultima risposta")
        #expect(StatusMenuAction.lastReply.sensitivity == .standard)
    }

    @Test("Every menu action keeps its sensitivity, the ones moved into «Altro» too")
    func guards() {
        let expected: [StatusMenuAction: InputSensitivity] = [
            .open: .standard, .submit: .guarded, .stop: .guarded, .chooseDryRun: .guarded, .chooseAct: .guarded,
            .onboarding: .standard, .settings: .guarded, .journal: .standard, .quit: .guarded,
            .continuousListening: .guarded, .onlyOwner: .guarded, .lastReply: .standard,
        ]
        #expect(expected.count == StatusMenuAction.allCases.count)
        for action in StatusMenuAction.allCases {
            #expect(action.sensitivity == expected[action], "\(action)")
        }
    }
}

@Suite("Italian action texts")
struct ItalianTextTests {
    @Test("Every DSL verb has a plain Italian description")
    func everyVerb() {
        let cases: [(Action, String?, String)] = [
            (.press(12), nil, "premere questo elemento"),
            (.press(12), "Invia", "premere «Invia»"),
            (.clickElement(4), nil, "fare clic su questo elemento"),
            (.clickElement(4), "OK", "fare clic su «OK»"),
            (.clickPoint(x: 640, y: 360), nil, "fare clic su questo punto"),
            (.clickPoint(x: 640, y: 360), "Cerca", "fare clic su «Cerca»"),
            (.pointerClick(x: 640, y: 360, button: .left, count: 2, modifiers: []), nil, "fare doppio clic su questo punto"),
            (.pointerClick(x: 640, y: 360, button: .left, count: 3, modifiers: []), "Titolo", "fare triplo clic su «Titolo»"),
            (.pointerClick(x: 640, y: 360, button: .right, count: 1, modifiers: []), "File", "fare clic destro su «File»"),
            (.pointerClick(x: 640, y: 360, button: .middle, count: 1, modifiers: []), nil, "fare clic centrale su questo punto"),
            (.pointerClick(x: 640, y: 360, button: .left, count: 1, modifiers: [.cmd]), "Link", "fare ⌘-clic su «Link»"),
            (.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: []), "Rapporto.pdf", "trascinare «Rapporto.pdf»"),
            (.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: []), nil, "trascinare questo elemento"),
            (.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt]), nil, "trascinare questo elemento tenendo premuto ⌥"),
            (.movePointer(x: 640, y: 360), nil, "portare il puntatore su questo punto"),
            (.movePointer(x: 640, y: 360), "File", "portare il puntatore su «File»"),
            (.type(element: nil, text: "ciao"), nil, "scrivere «ciao»"),
            (.type(element: 7, text: "ciao"), nil, "scrivere «ciao» in questo elemento"),
            (.type(element: 7, text: "ciao"), "Cerca", "scrivere «ciao» in «Cerca»"),
            (.key(KeyChord(modifiers: [.cmd], key: "s")), nil, "premere ⌘S"),
            (.key(KeyChord(modifiers: [.cmd, .shift], key: "s")), nil, "premere ⇧⌘S"),
            (.key(KeyChord(modifiers: [.ctrl, .alt], key: "tab")), nil, "premere ⌃⌥Tab"),
            (.key(KeyChord(modifiers: [], key: "return")), nil, "premere Invio"),
            (.key(KeyChord(modifiers: [], key: "escape")), nil, "premere Esc"),
            (.scroll(.down, amount: 3), nil, "scorrere giù di 3"),
            (.scroll(.up, amount: 1), nil, "scorrere su di 1"),
            (.scroll(.left, amount: 2), nil, "scorrere a sinistra di 2"),
            (.scroll(.right, amount: 2), nil, "scorrere a destra di 2"),
            (.open(app: "Safari"), nil, "aprire «Safari»"),
            (.wait(ms: 300), nil, "attendere 300 ms"),
            (.say("fatto"), nil, "dire «fatto»"),
            (.ask("quale file?"), nil, "chiedere «quale file?»"),
            (.escalate, nil, "passare al planner con visione"),
            (.done, nil, "concludere"),
        ]
        for (action, label, expected) in cases {
            #expect(ItalianText.describe(action, targetLabel: label) == expected)
        }
    }

    @Test("Without a label: the role in plain Italian, else «questo elemento» / «questo punto»; never an id or coordinates")
    func neverIDs() {
        #expect(ItalianText.describe(.press(4), targetLabel: nil, targetRole: "AXButton") == "premere un pulsante")
        #expect(ItalianText.describe(.clickPoint(x: 1, y: 2), targetLabel: nil, targetRole: "AXLink") == "fare clic su un link")
        #expect(ItalianText.describe(.type(element: 3, text: "x"), targetLabel: nil, targetRole: "AXSecureTextField", redactingText: true)
            == "scrivere un testo in un campo password")
        #expect(ItalianText.describe(.press(4), targetLabel: "Invia", targetRole: "AXButton") == "premere «Invia»")
        #expect(ItalianText.describe(.press(4), targetLabel: " ", targetRole: nil) == "premere questo elemento")
        let actions: [Action] = [
            .press(41), .clickElement(42), .clickPoint(x: 1234, y: 987), .type(element: 43, text: "a"),
            .pointerClick(x: 1234, y: 987, button: .right, count: 3, modifiers: [.cmd]), .drag(fromX: 1234, fromY: 987, toX: 1111, toY: 999, modifiers: []),
            .movePointer(x: 1234, y: 987),
        ]
        for action in actions {
            for role in [nil, "AXButton", "AXGroup"] {
                let text = ItalianText.describe(action, targetLabel: nil, targetRole: role)
                for forbidden in ["#", "41", "42", "43", "1234", "987", "1111", "999"] {
                    #expect(!text.contains(forbidden), "\(text)")
                }
            }
        }
    }

    @Test("Redacted descriptions hide typed text")
    func redacted() {
        #expect(ItalianText.describe(.type(element: nil, text: "pw"), targetLabel: nil, redactingText: true) == "scrivere un testo")
    }

    @Test("Control characters and long labels are flattened and clipped")
    func sanitized() {
        let label = "Invia\u{0007}" + String(repeating: "x", count: 200)
        let text = ItalianText.describe(.press(1), targetLabel: label)
        #expect(!text.contains("\u{0007}"))
        #expect(text.count < 100)
    }
}

@Suite("Sanitising screen and model text")
struct SanitizingTests {
    private func clean(_ text: String) -> String { ItalianText.clean(text, maxLength: 200) }

    @Test("Every newline-class character is a visible ⏎, CR LF once")
    func newlines() {
        #expect(clean("a\nb") == "a⏎b")
        #expect(clean("a\r\nb") == "a⏎b")
        #expect(clean("a\rb") == "a⏎b")
        #expect(clean("a\u{2028}b") == "a⏎b")
        #expect(clean("a\u{2029}b") == "a⏎b")
        #expect(clean("a\u{0085}b") == "a⏎b")
        #expect(clean("a\u{000B}b\u{000C}c") == "a⏎b⏎c")
        let hasLineBreak = clean("OK\u{2028}App: Finder").contains(where: \.isNewline)
        #expect(!hasLineBreak)
    }

    @Test("Bidi overrides, isolates and marks are removed (no reordered text)")
    func bidi() {
        let text = clean("Invia\u{202E}txt.exe\u{202C} \u{2066}x\u{2069}\u{200E}\u{200F}\u{061C}")
        #expect(text == "Inviatxt.exe x")
        for scalar in ["\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"] {
            #expect(!clean("a\(scalar)b").contains(scalar))
        }
    }

    @Test("Zero-width characters are removed")
    func zeroWidth() {
        #expect(clean("In\u{200B}via\u{200C}\u{200D}\u{2060}\u{FEFF}") == "Invia")
        #expect(clean("\u{00AD}OK") == "OK")
    }

    @Test("A flood of 500 combining marks is capped per character")
    func combiningFlood() {
        let flood = "a" + String(repeating: "\u{0301}", count: 500) + "b"
        let text = clean(flood)
        #expect(text.unicodeScalars.count <= 1 + ItalianText.maxMarksPerCharacter + 1)
        #expect(Array(text.unicodeScalars) == ["a", "\u{0301}", "\u{0301}", "b"])   // base + 2 marks, then b
        #expect(text.hasSuffix("b"))
        #expect(clean("e\u{0301}") == "e\u{0301}")       // an ordinary accent stays
        #expect(clean("\u{0301}\u{0301}x") == "x")       // marks with no base are dropped
    }

    @Test("Guillemets in quoted text are replaced, so a label cannot close the quote")
    func quotes() {
        #expect(ItalianText.quoted("Invia» e «Annulla", maxLength: 60) == "«Invia› e ‹Annulla»")
        #expect(ItalianText.describe(.open(app: "A»B"), targetLabel: nil) == "aprire «A›B»")
        #expect(ItalianText.route(.background("x» y")) == "In background: «x› y»")
    }

    @Test("Every run of whitespace (any Unicode space, tabs, control characters) is one space, before clipping")
    func whitespaceRuns() {
        #expect(clean("Invia" + String(repeating: " ", count: 400) + "ora") == "Invia ora")
        #expect(clean("a\u{00A0}\u{2003}\u{3000} \t\u{2009}b") == "a b")
        #expect(clean("  x  ") == " x ")
        #expect(clean("a⏎b") == "a⏎b")
        #expect(clean("a \n b") == "a ⏎ b")                  // line breaks stay visible, each one
        #expect(ItalianText.clean("a" + String(repeating: " ", count: 300) + "bcdef", maxLength: 4) == "a bc…")
    }

    @Test("Clipping counts characters after sanitising")
    func clipping() {
        #expect(ItalianText.clean(String(repeating: "\u{200B}", count: 300) + "ok", maxLength: 5) == "ok")
        #expect(ItalianText.clean("abcdefgh", maxLength: 3) == "abc…")
    }
}

@Suite("Mode shown in the menu and the settings")
struct ModeDisplayTests {
    @Test("The running mode is selected; nothing pending when the settings match it")
    func settled() {
        let display = ModeDisplay(running: .act, desired: .act, waitingForBackgroundTask: false)
        #expect(display.selected == .act)
        #expect(display.pending == nil)
        #expect(display.pendingTitle(for: .act) == nil)
        #expect(display.pendingTitle(for: .dryRun) == nil)
    }

    @Test("A change not yet applied is pending: «in attivazione…», or waiting for the background task")
    func pending() {
        let switching = ModeDisplay(running: .dryRun, desired: .act, waitingForBackgroundTask: false)
        #expect(switching.selected == .dryRun)
        #expect(switching.pending == .act)
        #expect(switching.pendingTitle(for: .act) == "Azione — in attivazione…")
        let waiting = ModeDisplay(running: .dryRun, desired: .act, waitingForBackgroundTask: true)
        #expect(waiting.pendingTitle(for: .act) == "Azione — attivo al termine del compito in background")
        #expect(waiting.pendingTitle(for: .dryRun) == nil)
        let back = ModeDisplay(running: .act, desired: .dryRun, waitingForBackgroundTask: true)
        #expect(back.pendingTitle(for: .dryRun) == "Guida — attivo al termine del compito in background")
    }

    @Test("No session yet: the settings' mode is shown")
    func noSession() {
        let display = ModeDisplay(running: nil, desired: .act, waitingForBackgroundTask: false)
        #expect(display.selected == .act)
        #expect(display.pending == nil)
    }
}

@Suite("Approval panel placement and focus")
struct ApprovalPlacementTests {
    private let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let right = CGRect(x: 1440, y: -100, width: 1920, height: 1080)

    @Test("The panel goes on the screen holding most of the frontmost window")
    func bestScreen() {
        #expect(ScreenGeometry.bestScreenIndex(for: CGRect(x: 100, y: 100, width: 600, height: 400), screens: [left, right]) == 0)
        #expect(ScreenGeometry.bestScreenIndex(for: CGRect(x: 2000, y: 100, width: 600, height: 400), screens: [left, right]) == 1)
        // Straddling: the larger share wins.
        #expect(ScreenGeometry.bestScreenIndex(for: CGRect(x: 1300, y: 100, width: 600, height: 400), screens: [left, right]) == 1)
        // Off every screen, or unknown: nil (the caller falls back to the main screen).
        #expect(ScreenGeometry.bestScreenIndex(for: CGRect(x: 9000, y: 9000, width: 10, height: 10), screens: [left, right]) == nil)
        #expect(ScreenGeometry.bestScreenIndex(for: CGRect(x: 10, y: 10, width: 10, height: 10), screens: []) == nil)
        #expect(ScreenGeometry.bestScreenIndex(for: CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), screens: [left]) == nil)
    }

    @Test("Re-activate the previous app only when focus would not come back by itself")
    func reactivation() {
        #expect(!ApprovalFocus.needsReactivation(previousPID: 10, frontmostPID: 10, ownAppActive: false))
        #expect(ApprovalFocus.needsReactivation(previousPID: 10, frontmostPID: 20, ownAppActive: false))
        #expect(ApprovalFocus.needsReactivation(previousPID: 10, frontmostPID: 10, ownAppActive: true))
        #expect(ApprovalFocus.needsReactivation(previousPID: 10, frontmostPID: nil, ownAppActive: false))
        #expect(!ApprovalFocus.needsReactivation(previousPID: nil, frontmostPID: 20, ownAppActive: true))
    }
}

@Suite("Overlay geometry")
struct OverlayGeometryTests {
    @Test("Top-left screen points → AppKit (bottom-left) coordinates of the main screen")
    func conversion() {
        let rect = ScreenGeometry.appKitRect(fromTopLeft: CGRect(x: 100, y: 200, width: 80, height: 24), mainScreenHeight: 1_000)
        #expect(rect == CGRect(x: 100, y: 776, width: 80, height: 24))
    }

    @Test("The ring is four strips around the target: none of them covers any point of the target")
    func stripsLeaveTargetFree() {
        let target = CGRect(x: 100, y: 100, width: 80, height: 24)
        let strips = OverlayGeometry.ringStrips(around: target, thickness: 3, gap: 2)
        #expect(strips.count == 4)
        for strip in strips {
            #expect(!strip.intersects(target))
            #expect(strip.width > 0 && strip.height > 0)
        }
        let center = CGPoint(x: target.midX, y: target.midY)
        #expect(!strips.contains { $0.contains(center) })
        // Together they enclose the target.
        let union = strips.dropFirst().reduce(strips[0]) { $0.union($1) }
        #expect(union.contains(target))
    }

    @Test("The pill yields when the target overlaps it (with margin), not otherwise")
    func pillYields() {
        let pill = CGRect(x: 400, y: 900, width: 560, height: 64)
        #expect(OverlayGeometry.overlaps(pill, CGRect(x: 500, y: 920, width: 40, height: 20), margin: 4))
        #expect(OverlayGeometry.overlaps(pill, CGRect(x: 380, y: 880, width: 22, height: 22), margin: 4))
        #expect(!OverlayGeometry.overlaps(pill, CGRect(x: 0, y: 0, width: 40, height: 20), margin: 4))
    }

    @Test("Usable frames are finite and non-empty")
    func usable() {
        #expect(OverlayGeometry.isUsable(CGRect(x: 1, y: 2, width: 3, height: 4)))
        #expect(!OverlayGeometry.isUsable(.zero))
        #expect(!OverlayGeometry.isUsable(CGRect(x: 0, y: 0, width: -3, height: 4)))
        #expect(!OverlayGeometry.isUsable(CGRect(x: CGFloat.nan, y: 0, width: 3, height: 4)))
        #expect(!OverlayGeometry.isUsable(CGRect(x: 0, y: 0, width: 3, height: CGFloat.infinity)))
    }
}

@Suite("Silent speaker")
struct SilentSpeakerTests {
    @Test("Voice replies off: speaking returns at once and says nothing")
    func silent() async {
        let speaker = SilentSpeaker()
        await speaker.speak("ciao")
        speaker.stop()
    }
}
