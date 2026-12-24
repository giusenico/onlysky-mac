// L9: screen- and model-derived text printed by the CLI cannot drive the terminal, and `ax dump` prints
// nothing of an excluded app.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Terminal text")
struct TerminalTextTests {
    @Test("ANSI escapes, control and format characters, keys: removed or replaced", arguments: [
        ("Invia\u{1B}[2J\u{1B}[31m", "Invia"),
        ("ok\u{1B}]0;titolo falso\u{07}fine", "okfine"),
        ("a\u{202E}gnp.exe", "a gnp.exe"),
        ("riga\nnuova\rritorno\tTab", "riga nuova ritorno Tab"),
        ("zero\u{200B}width", "zero width"),
        ("chiave sk-ant-api03-ABCdef_123", "chiave [redatto]"),
        ("Salva", "Salva"),
    ])
    func clean(raw: String, expected: String) {
        #expect(TerminalText.clean(raw) == expected)
    }

    @Test("Long text is clipped")
    func clipped() {
        #expect(TerminalText.clean(String(repeating: "x", count: 500)).count == 201)
    }

    @Test("The confirmation prompt cleans the label, the app name, the reason and the typed text")
    func prompt() {
        let request = ConfirmationRequest(
            action: .type(element: nil, text: "ciao\u{1B}[8m"), targetLabel: "Elimina\u{1B}[2K\u{202E}",
            appName: "Mail\u{1B}[0m\n", reason: "motivo\u{07}", targetFrame: CGRect(x: 1, y: 2, width: 3, height: 4)
        )
        let text = TerminalText.confirmationPrompt(request)
        #expect(!text.unicodeScalars.contains { $0 == "\u{1B}" || $0 == "\u{202E}" || $0 == "\u{07}" })
        #expect(text.hasPrefix("conferma richiesta: "))
        #expect(text.contains("«Elimina »") && text.contains(" in Mail "))
        #expect(text.hasSuffix("\nConfermi? [s/N] "))
        #expect(text.filter { $0 == "\n" }.count == 1)
    }

    @Test("The confirmation prints the whole typed text (380 and 2000 characters), cleaned, with its count", arguments: [380, 2_000])
    func wholeTypedText(length: Int) {
        // A command typed into Terminal: the owner approves all of it, not its head.
        let command = String(String(repeating: "rm -rf ~/x\"; ", count: length / 12 + 1).prefix(length - 8)) + "\u{1B}[2Jfine"
        #expect(command.count == length)
        let request = ConfirmationRequest(
            action: .type(element: nil, text: command), targetLabel: "shell", appName: "Terminale", reason: "comando in un terminale", targetFrame: nil
        )
        let text = TerminalText.confirmationPrompt(request)
        let rendered = TerminalText.clean(ActionParser.render(.type(element: nil, text: command)), maxLength: TerminalText.actionMaxLength)
        #expect(!rendered.hasSuffix("…"))
        #expect(text.contains(rendered + " (\(length) caratteri)"))
        #expect(text.contains("fine\""))                       // the very end of the text is shown
        #expect(!text.unicodeScalars.contains("\u{1B}"))
        #expect(text.filter { $0 == "\n" }.count == 1)
    }

    @Test("Labels and the app name stay clipped; actions other than type carry no count")
    func labelsStayClipped() {
        let request = ConfirmationRequest(
            action: .press(4), targetLabel: String(repeating: "L", count: 500), appName: String(repeating: "A", count: 500),
            reason: "motivo", targetFrame: nil
        )
        let text = TerminalText.confirmationPrompt(request)
        #expect(text.contains("«" + String(repeating: "L", count: 200) + "…»"))
        #expect(text.contains(" in " + String(repeating: "A", count: 80) + "…"))
        #expect(!text.contains("caratteri"))
    }

    @Test("ax dump: an excluded app in front → one refusal line; others → the table", arguments: [
        ("com.1password.1password", true), ("com.apple.keychainaccess", true), ("local.onlysky.app", true),
        ("com.example.vault", true), ("com.apple.TextEdit", false),
    ])
    func axDump(bundleID: String, refused: Bool) {
        var policy = SafetyPolicy.default
        policy.excludedBundleIDs.insert("com.example.vault")
        #expect((TerminalText.axDumpRefusal(bundleID: bundleID, policy: policy) == Messages.excludedApp) == refused)
        if !refused { #expect(TerminalText.axDumpRefusal(bundleID: bundleID, policy: policy) == nil) }
    }
}
