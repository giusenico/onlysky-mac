// What runs without a click in System Settings and Shortcuts (relaxed profile), and what still asks.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("System Settings and Shortcuts without a click for what is harmless")
struct SettingsStepsTests {
    private func decide(
        _ action: Action, _ target: UIElement?, title: String? = nil, app: String = "com.apple.systempreferences",
        containers: [String] = [], typed: String = "", profile: SafetyProfile = .relaxed
    ) async -> GateDecision {
        let context = GateContext(
            utterance: "metti la modalità scura", appName: "App", bundleID: app, containerLabels: containers, typedRun: typed, windowTitle: title)
        return await SafetyGate(policy: SafetyPolicy(profile: profile), scorer: nil).decide(action, target: target, context: context)
    }

    @Test("a harmless pane changes at once", arguments: ["Aspetto", "Appearance", "Sfondo", "Schermi", "Displays", "Suono", "Scrivania e Dock", "Desktop & Dock", "Trackpad", "Tastiera"])
    func harmlessPane(_ title: String) async {
        #expect(await decide(.press(1), element(1, "Scuro"), title: title).verdict == .allow)
        #expect(await decide(.clickPoint(x: 5, y: 5), element(1, "Attiva", role: "AXCheckBox"), title: title).verdict == .allow)
        #expect(await decide(.key(chord([], "right")), element(1, "Volume", role: "AXSlider"), title: title).verdict == .allow)
    }

    @Test("every other pane still asks", arguments: [
        "Privacy e sicurezza", "Privacy & Security", "Utenti e gruppi", "Rete", "Wi-Fi", "Condivisione", "Elementi login", "Accessibilità",
        "Schermata di blocco", "Notifiche", "Generali", "Apple Account", "Touch ID e password", "Un pannello nuovo", nil,
    ])
    func otherPanes(_ title: String?) async {
        #expect(await decide(.press(1), element(1, "OnlySky", role: "AXCheckBox"), title: title).code == .sensitiveApp)
        #expect(await decide(.clickPoint(x: 5, y: 5), nil, title: title).code == .sensitiveApp)
        #expect(await decide(.key(chord([], "space")), element(1, "Consenti", role: "AXCheckBox"), title: title).code == .sensitiveApp)
        #expect(await decide(.key(chord([], "down")), element(1, "Accesso", role: "AXPopUpButton"), title: title).code == .sensitiveApp)
    }

    @Test("opening a pane from the list, and looking for one, only shows it")
    func navigation() async {
        for title in ["Privacy e sicurezza", "Generali", nil] {
            #expect(await decide(.clickPoint(x: 5, y: 5), element(1, "Aspetto", role: "AXRow"), title: title).verdict == .allow)
            #expect(await decide(.press(1), element(1, "Privacy e sicurezza", role: "AXStaticText"), title: title).verdict == .allow)
            #expect(await decide(.type(element: nil, text: "scuro"), element(1, "Cerca", role: "AXTextField"), title: title).verdict == .allow)
            #expect(await decide(.key(chord([.cmd], "f")), nil, title: title).verdict == .allow)
        }
        // A switch that carries the name of a pane is no way to it.
        #expect(await decide(.press(1), element(1, "Siri", role: "AXCheckBox"), title: "Privacy e sicurezza").code == .sensitiveApp)
    }

    @Test("a grave word in a harmless pane still asks; the strict profile asks for everything")
    func stillAsks() async {
        #expect(await decide(.press(1), element(1, "Elimina"), title: "Sfondo").code == .sensitiveWord)
        #expect(await decide(.press(1), element(1, "Scuro"), title: "Aspetto", profile: .strict).code == .sensitiveApp)
        #expect(await decide(.press(1), element(1, "Aspetto", role: "AXRow"), title: "Aspetto", profile: .strict).code == .sensitiveApp)
    }

    @Test("the title of a window counts in System Settings alone")
    func otherAppsWithThatTitle() async {
        for app in ["com.apple.CoreServicesUIAgent", "com.apple.SecurityAgent", "com.apple.UserNotificationCenter", "com.apple.DiskUtility"] {
            #expect(await decide(.press(1), element(1, "Consenti"), title: "Aspetto", app: app).code == .sensitiveApp, "\(app)")
        }
    }

    private static let shortcuts = "com.apple.shortcuts"

    @Test("building a shortcut does not ask")
    func buildsShortcut() async {
        let steps: [(Action, UIElement?)] = [
            (.type(element: nil, text: "Notizie del mattino"), element(1, "Nome", role: "AXTextField")),
            (.type(element: nil, text: "feed"), element(1, "Cerca azioni", role: "AXTextField")),
            (.pointerClick(x: 5, y: 5, button: .left, count: 2, modifiers: []), element(1, "Ottieni elementi dal feed RSS", role: "AXStaticText")),
            (.clickPoint(x: 5, y: 5), element(1, "Lingua", role: "AXPopUpButton")),
            (.clickPoint(x: 5, y: 5), element(1, "Italiano", role: "AXMenuItem")),
            (.press(1), element(1, "Nuovo comando rapido")),
            (.key(chord([.cmd], "n")), nil), (.key(chord([], "escape")), nil), (.key(chord([.cmd], "z")), nil),
        ]
        for (action, target) in steps {
            #expect(await decide(action, target, app: Self.shortcuts).verdict == .allow, "\(action)")
        }
    }

    @Test("running, sharing, letting it act, and what looks like a command ask")
    func runsShortcut() async {
        let steps: [(Action, UIElement?)] = [
            (.key(chord([.cmd], "r")), nil), (.press(1), element(1, "Esegui")), (.press(1), element(1, "Run Shortcut")), (.press(1), element(1, "")),
            (.clickPoint(x: 5, y: 5), nil), (.press(1), element(1, "Condividi")), (.press(1), element(1, "Consenti sempre")),
            (.press(1), element(1, "Aggiungi comando rapido")), (.press(1), element(1, "Esegui immediatamente", role: "AXCheckBox")),
            (.clickPoint(x: 5, y: 5), element(1, "Esegui", role: "AXMenuItem")), (.press(1), element(1, "Notizie del mattino", role: "AXCell")),
            (.type(element: nil, text: "rm -rf ~/Documents"), element(1, "Script", role: "AXTextArea")),
            (.key(chord([.cmd], "v")), element(1, "Script", role: "AXTextArea")), (.type(element: nil, text: "ciao"), nil),
        ]
        for (action, target) in steps {
            let decision = await decide(action, target, app: Self.shortcuts)
            #expect(decision.verdict != .allow, "\(action) \(target?.label ?? "-"): \(decision)")
        }
        #expect(await decide(.clickPoint(x: 5, y: 5), element(1, "Notizie", role: "AXStaticText"), app: Self.shortcuts, containers: ["Esegui"]).code == .sensitiveApp)
        #expect(await decide(.press(1), element(1, "Nuovo comando rapido"), app: Self.shortcuts, profile: .strict).code == .sensitiveApp)
        #expect(await decide(.press(1), element(1, "Nuovo"), app: "com.apple.Automator").code == .sensitiveApp)
    }
}
