// Long gestures, the panes of System Settings and «rifai quello di ieri», at their edges.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private struct Risky: RiskScoring {
    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double { 1 }
}

private func gate(_ scorer: RiskScoring? = nil) -> SafetyGate { SafetyGate(policy: SafetyPolicy(profile: .relaxed), scorer: scorer) }
private func line(_ points: [(Int, Int)]) -> Action {
    .stroke(points: points.map { StrokePoint(x: $0.0, y: $0.1) }, holdMs: 0, smooth: false, modifiers: [])
}
private func settings(_ title: String, texts: [String] = []) -> GateContext {
    GateContext(utterance: "sistema le impostazioni", appName: "Impostazioni di Sistema", bundleID: "com.apple.systempreferences", windowTexts: texts, windowTitle: title)
}

@Suite("Found in review — gestures")
struct ReviewGestureTests {
    @Test("a stroke of a drawing drops nothing: the title of its window is no upload and no Trash", arguments: ["Rete ufficio", "Schema del server", "Shared whiteboard", "Cestino e raccolta"])
    func drawing(title: String) async {
        let freeform = GateContext(utterance: "disegna lo schema della rete", appName: "Freeform", bundleID: "com.apple.freeform")
        let end = GateDropTarget(element: nil, appName: "Freeform", bundleID: "com.apple.freeform", containerLabels: [title])
        let decision = await gate().decide(line([(200, 200), (400, 260), (600, 200)]), target: nil, dropTarget: end, context: freeform)
        #expect(decision.verdict == .allow)
    }

    @Test("a short stroke on a send button nothing names asks as the click on it does", arguments: [8, 12, 25])
    func shortStrokeSends(length: Int) async {
        let chat = GateContext(utterance: "scrivi a Marco", appName: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", holdsDraft: true)
        let click = await gate().decide(.pointerClick(x: 900, y: 700, button: .left, count: 1, modifiers: []), target: nil, context: chat)
        #expect(click.reasonCode == "message_send")
        let end = GateDropTarget(element: nil)
        let decision = await gate().decide(line([(900, 700), (900 + length, 700)]), target: nil, dropTarget: end, context: chat)
        #expect(decision.reasonCode == "message_send")
    }

    @Test("a held key goes to the decider where one press would")
    func heldKeyDecider() async {
        let app = GateContext(utterance: "vai avanti", appName: "Negozio", bundleID: "com.example.shop")
        var asked = 0
        for label in ["Conferma ordine", "Abbonati", "Installa", "Disconnetti", "Salva", "Pubblica bozza", "Conferma", "Esci", "Reset", "Sostituisci"] {
            let button = element(1, label, focused: true)
            let press = await gate(Risky()).decide(.key(chord([], "space")), target: button, context: app)
            let held = await gate(Risky()).decide(.holdKey(chord([], "space"), ms: 100), target: button, context: app)
            // Which of these a press asks about, so that the test cannot pass for lack of cases.
            asked += press.verdict == .allow ? 0 : 1
            if press.verdict != .allow { #expect(held.verdict != .allow, "\(label): press \(press.reasonCode), held allowed") }
        }
        #expect(asked > 0)
    }

    @Test("a script on an app of the Dock, named in its value as in a Finder list")
    func dockValue() async {
        let finder = GateContext(utterance: "aprilo", appName: "Finder", bundleID: "com.apple.finder")
        let dock = GateDropTarget(element: element(9, "Python Launcher", role: "AXDockItem"), appName: "Dock", bundleID: "com.apple.dock")
        let drag = Action.drag(fromX: 100, fromY: 100, toX: 700, toY: 900, modifiers: [])
        for file in [element(1, "setup.command", role: "AXTextField"), element(1, "", role: "AXTextField", value: "setup.command")] {
            let decision = await gate().decide(drag, target: file, dropTarget: dock, context: finder)
            #expect(decision.reasonCode == "open_executable", "\(file.label)/\(file.value ?? "")")
        }
    }
}

@Suite("Found in review — System Settings")
struct ReviewSettingsTests {
    @Test("what a harmless pane still holds: the screen shown on another device, an input method let in, texts replaced, the default browser", arguments: [
        ("Schermi", "Duplica l’intero schermo", "AXMenuItem", []), ("Schermi", "Mirror Entire Screen", "AXMenuItem", []), ("Schermi", "Apple TV Salotto", "AXMenuItem", []),
        ("Tastiera", "Consenti", "AXButton", ["Vuoi consentire a Fast Keys di abilitare “Fast Keys”?"]),
        ("Tastiera", "Sostituzioni testo…", "AXButton", []), ("Tastiera", "Dettatura", "AXCheckBox", []),
        ("Scrivania e Dock", "Browser web di default", "AXPopUpButton", []),
    ] as [(String, String, String, [String])])
    func notHarmless(pane: String, label: String, role: String, texts: [String]) async {
        let decision = await gate().decide(.press(1), target: element(1, label, role: role), context: settings(pane, texts: texts))
        #expect(decision.verdict != .allow, "\(pane): \(label)")
    }

    /// `SecurityPrivacyExtension`, key DND: «Focus» / «Full immersion», the page where apps are let see it.
    @Test("the page of Privacy with the name of a harmless pane", arguments: ["Full immersion", "Focus"])
    func privacyPage(title: String) async {
        let context = settings(title, texts: ["Consenti alle seguenti applicazioni di visualizzare e condividere il tuo stato di full immersion."])
        let decision = await gate().decide(.press(1), target: element(1, "Spia", role: "AXCheckBox"), context: context)
        #expect(decision.verdict != .allow)
    }

    @Test("a slider dragged in a harmless pane does not ask")
    func slider() async {
        let slider = UIElement(id: 1, role: "AXSlider", label: "Volume di uscita", value: "50", frame: rect(500, 300, 200, 20), enabled: true, focused: false, secure: false)
        let end = GateDropTarget(element: slider, appName: "Impostazioni di Sistema", bundleID: "com.apple.systempreferences", containerLabels: ["Suono"])
        let drag = Action.drag(fromX: 600, fromY: 310, toX: 640, toY: 310, modifiers: [])
        #expect(await gate().decide(drag, target: slider, dropTarget: end, context: settings("Suono")).verdict == .allow)
        #expect(await gate().decide(.pointerClick(x: 640, y: 310, button: .left, count: 1, modifiers: []), target: slider, context: settings("Suono")).verdict == .allow)
    }
}

@Suite("Found in review — an earlier day")
struct ReviewEarlierDayTests {
    @Test("a message or a task that only mentions the same thing and a day is a request of its own", arguments: [
        "Scrivi a Marco che lunedì facciamo la stessa cosa", "Scrivi a Marco: grazie per quello che hai fatto ieri", "Metti la stessa sveglia di ieri per domani",
        "Rispondi a Luca che oggi va bene lo stesso", "Reply to Anna: thanks for what you did today", "Set the same alarm for Monday", "Create a meeting that will repeat every Monday",
        "Ripeti la canzone di oggi", "Crea una riunione alla stessa ora di giovedì",
    ])
    func ownRequest(_ sentence: String) {
        #expect(EarlierDay.interval(sentence, now: Date(timeIntervalSince1970: 1_798_200_000)) == nil)
    }
}
