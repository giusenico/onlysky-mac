// The gate reads control labels, not the user's content; the scripting-only text denials are scoped; mail clients are not chat apps.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func context(_ bundleID: String, app: String) -> GateContext {
    GateContext(utterance: "fai la cosa", appName: app, bundleID: bundleID)
}

private let notesApp = context("com.apple.Notes", app: "Note")
private let terminalApp = context("com.apple.Terminal", app: "Terminale")
private let vscode = context("com.microsoft.VSCode", app: "Code")
private let scriptEditor = context("com.apple.ScriptEditor2", app: "Script Editor")
private let mailApp = context("com.apple.mail", app: "Mail")
private let outlook = context("com.microsoft.Outlook", app: "Microsoft Outlook")
private let messages = context("com.apple.MobileSMS", app: "Messaggi")

private func isConfirm(_ verdict: GateVerdict) -> Bool {
    if case .confirm = verdict { return true }
    return false
}
private func isDeny(_ verdict: GateVerdict) -> Bool {
    if case .deny = verdict { return true }
    return false
}

private let draft = "svuota il cestino, compra il pane, invia il post e poi esci"
private func noteBody(_ value: String = draft, label: String = "Nota") -> UIElement {
    element(7, label, role: "AXTextArea", value: value)
}

@Suite("Safety gate — text inputs are read by label only")
struct SafetyGateTextContentTests {
    @Test("return in a text area whose value holds dangerous words: not denied, allowed with a low-risk scorer")
    func returnInDraft() async {
        let plain = await SafetyGate().evaluate(.key(chord([], "return")), target: noteBody(), context: notesApp)
        #expect(!isDeny(plain), "\(plain)")
        let scored = await SafetyGate(scorer: SpyScorer(0.1)).evaluate(.key(chord([], "return")), target: noteBody(), context: notesApp)
        #expect(scored == .allow, "\(scored)")
    }

    @Test("clicking into that text area is allowed (no scorer)")
    func clickIntoDraft() async {
        #expect(await SafetyGate().evaluate(.clickElement(7), target: noteBody(), context: notesApp) == .allow)
        #expect(await SafetyGate().evaluate(.clickPoint(x: 10, y: 10), target: noteBody(), context: notesApp) == .allow)
    }

    @Test("clicking into an unlabeled, empty text input is allowed (no scorer)", arguments: ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"])
    func unlabeledInput(_ role: String) async {
        let input = element(8, "", role: role)
        #expect(await SafetyGate().evaluate(.clickElement(8), target: input, context: notesApp) == .allow, "\(role)")
        #expect(await SafetyGate().evaluate(.clickPoint(x: 1, y: 1), target: input, context: notesApp) == .allow, "\(role)")
    }

    @Test("a word in a text input's value never decides, mixed scripts included", arguments: ["Elimina", "P\u{0430}y", "Svuota il Cestino"])
    func valueIgnored(_ value: String) async {
        let field = element(8, "Titolo", role: "AXTextField", value: value)
        #expect(await SafetyGate().evaluate(.clickElement(8), target: field, context: notesApp) == .allow, "\(value)")
    }

    @Test("a text input's label is still read: return in a field labelled 'Invia un messaggio' confirms")
    func labelStillRead() async {
        let field = element(9, "Invia un messaggio", role: "AXTextField")
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.key(chord([], "return")), target: field, context: notesApp)))
        let trash = element(9, "Svuota il Cestino", role: "AXTextField")
        #expect(isDeny(await SafetyGate().evaluate(.clickElement(9), target: trash, context: notesApp)))
    }

    @Test("press on an unlabeled button still confirms", arguments: ["AXButton", "AXLink", "AXMenuItem", "AXCheckBox", "AXPopUpButton"])
    func unlabeledButton(_ role: String) async {
        let control = element(3, "", role: role)
        #expect(isConfirm(await SafetyGate().evaluate(.press(3), target: control, context: notesApp)), "\(role)")
    }

    @Test("ruling: press/click on any unlabeled non-text element confirms (icon buttons exposed as groups or images)",
          arguments: ["AXGroup", "AXImage", "AXRow", "AXUnknown", "custom"])
    func unlabeledNonText(_ role: String) async {
        let thing = element(6, "", role: role)
        #expect(isConfirm(await SafetyGate().evaluate(.clickElement(6), target: thing, context: notesApp)), "\(role)")
        #expect(isConfirm(await SafetyGate().evaluate(.press(6), target: thing, context: notesApp)), "\(role)")
        #expect(isConfirm(await SafetyGate().evaluate(.clickPoint(x: 2, y: 2), target: thing, context: notesApp)), "\(role)")
    }

    @Test("a control's value is still read", arguments: ["AXButton", "AXPopUpButton", "AXCheckBox"])
    func controlValueRead(_ role: String) async {
        let control = element(3, "Azione", role: role, value: "Elimina")
        #expect(isConfirm(await SafetyGate(scorer: SpyScorer(0)).evaluate(.press(3), target: control, context: notesApp)), "\(role)")
    }
}

@Suite("Safety gate — scripting-only text denials")
struct SafetyGateScopedTextTests {
    static let trashTexts = ["ricordati di svuotare il cestino", "svuota il cestino", "Empty the trash", "remember to empty the trash"]

    @Test("trash sentences typed in a note are not denied", arguments: trashTexts)
    func notesAllowed(_ text: String) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: text), target: noteBody(""), context: notesApp)
        #expect(!isDeny(verdict), "\(text) → \(verdict)")
    }

    @Test("the same sentences typed in a terminal are denied", arguments: trashTexts)
    func terminalDenied(_ text: String) async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: text), target: element(4, "Shell", role: "AXTextArea"), context: terminalApp)
        #expect(isDeny(verdict), "\(text) → \(verdict)")
    }

    @Test("osascript in an editor: allowed in the editor, denied in its integrated terminal")
    func osascriptInEditor() async {
        let command = "osascript -e 'tell app \"Finder\" to empty trash'"
        let editor = await SafetyGate().evaluate(.type(element: nil, text: command), target: element(4, "Editor", role: "AXTextArea"), context: vscode)
        #expect(!isDeny(editor), "\(editor)")
        let terminal = await SafetyGate().evaluate(.type(element: nil, text: command), target: element(4, "Terminal 1", role: "AXTextArea"), context: vscode)
        #expect(isDeny(terminal), "\(terminal)")
    }

    @Test("osascript in a sensitive app (Script Editor) is denied")
    func osascriptInScriptEditor() async {
        let verdict = await SafetyGate().evaluate(.type(element: nil, text: "do shell script \"osascript x\""), target: element(4, "Script", role: "AXTextArea"), context: scriptEditor)
        #expect(isDeny(verdict), "\(verdict)")
    }

    @Test("rm -rf and sudo stay denied everywhere")
    func globalPatterns() async {
        for text in ["rm -rf ~/Documents", "sudo shutdown -h now"] {
            #expect(isDeny(await SafetyGate().evaluate(.type(element: nil, text: text), target: noteBody(""), context: notesApp)), "\(text)")
        }
    }
}

@Suite("Safety gate — mail clients")
struct SafetyGateMailTests {
    static let body = element(5, "Corpo del messaggio", role: "AXTextArea")

    @Test("plain return in Mail only inserts a line break: allowed with a low-risk scorer")
    func returnInMail() async {
        #expect(await SafetyGate(scorer: SpyScorer(0.1)).evaluate(.key(chord([], "return")), target: Self.body, context: mailApp) == .allow)
        #expect(await SafetyGate(scorer: SpyScorer(0.1)).evaluate(.key(chord([], "return")), target: Self.body, context: outlook) == .allow)
    }

    @Test("Mail's and Outlook's send chords confirm", arguments: [
        (chord([.cmd, .shift], "d"), "com.apple.mail"), (chord([.cmd], "return"), "com.microsoft.Outlook"),
        (chord([.cmd], "return"), "com.apple.mail"), (chord([.cmd, .shift], "d"), "com.microsoft.Outlook"),
        (KeyChord(modifiers: [.cmd, .fn], key: "Enter"), "com.microsoft.Outlook"),
    ])
    func sendChords(_ keys: KeyChord, _ bundleID: String) async {
        let verdict = await SafetyGate().evaluate(.key(keys), target: Self.body, context: context(bundleID, app: "Mail"))
        #expect(isConfirm(verdict), "\(keys) in \(bundleID) → \(verdict)")
    }

    @Test("typing several lines in Mail is not a send")
    func multilineInMail() async {
        #expect(await SafetyGate().evaluate(.type(element: nil, text: "riga uno\nriga due"), target: Self.body, context: mailApp) == .allow)
    }

    @Test("defaults: mail clients are in mailBundleIDs, not in messagingBundleIDs; both lists are configurable")
    func defaults() async {
        let policy = SafetyPolicy.default
        #expect(policy.mailBundleIDs.isSuperset(of: ["com.apple.mail", "com.microsoft.Outlook", "org.mozilla.thunderbird", "com.readdle.SparkDesktop"]))
        #expect(!policy.messagingBundleIDs.contains("com.apple.mail"))
        #expect(!policy.messagingBundleIDs.contains("com.microsoft.Outlook"))
        for id in ["com.apple.MobileSMS", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.tinyspeck.slackmacgap",
                   "com.hnc.Discord", "com.microsoft.teams2", "org.whispersystems.signal-desktop"] {
            #expect(policy.messagingBundleIDs.contains(id), "\(id)")
        }
        let none = SafetyGate(policy: SafetyPolicy(mailBundleIDs: []))
        #expect(await none.evaluate(.key(chord([.cmd, .shift], "d")), target: Self.body, context: mailApp) == .allow)
    }

    @Test("chat apps keep return as a send")
    func chatStillSends() async {
        #expect(isConfirm(await SafetyGate().evaluate(.key(chord([], "return")), target: Self.body, context: messages)))
        #expect(isConfirm(await SafetyGate().evaluate(.type(element: nil, text: "ciao\n"), target: Self.body, context: messages)))
    }
}
