// Strokes, press and hold, held keys, scrolls with modifiers and drags that end in another app: what the gate asks,
// refuses and lets through (Contract: `stroke`, `holdKey`, `scroll`).
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func app(_ name: String, _ bundleID: String, containers: [String] = [], run: String = "", host: String? = nil) -> GateContext {
    GateContext(utterance: "fai quello che serve", appName: name, bundleID: bundleID, containerLabels: containers, typedRun: run, pageHost: host)
}

private func code(
    _ action: Action, _ target: UIElement? = nil, _ context: GateContext, drop: GateDropTarget? = nil, profile: SafetyProfile = .relaxed
) async -> String {
    let decision = await SafetyGate(policy: SafetyPolicy(profile: profile)).decide(action, target: target, dropTarget: drop, context: context)
    if case .allow = decision.verdict { return "allow" }
    if case .deny = decision.verdict { return "deny " + decision.reasonCode }
    return decision.reasonCode
}

private let finder = app("Finder", "com.apple.finder")
private let drawing = app("Freeform", "com.apple.freeform")
private let photo = element(1, "foto.jpg", role: "AXImage")

private func stroke(_ points: [(Int, Int)], hold: Int = 0, modifiers: Set<Modifier> = []) -> Action {
    .stroke(points: points.map { StrokePoint(x: $0.0, y: $0.1) }, holdMs: hold, smooth: false, modifiers: modifiers)
}

private func hold(_ key: String, _ modifiers: Set<Modifier> = []) -> Action {
    .holdKey(KeyChord(modifiers: modifiers, key: key), ms: 800)
}

@Suite("Drags into another app — what they ask")
struct CrossAppDropGateTests {
    static let drag = Action.drag(fromX: 100, fromY: 200, toX: 900, toY: 420, modifiers: [])

    @Test("a page or a chat takes the file off the Mac: asks as the Open panel does, in both profiles", arguments: [
        ("Google Chrome", "com.google.Chrome"), ("Safari", "com.apple.Safari"), ("Gmail", "com.google.Chrome.app.gmail"),
        ("WhatsApp", "net.whatsapp.WhatsApp"), ("Messaggi", "com.apple.MobileSMS"),
    ])
    func pageOrChat(name: String, bundleID: String) async {
        for element in [nil, element(9, "", role: "AXGroup"), element(9, "Note", role: "AXTextArea")] as [UIElement?] {
            let drop = GateDropTarget(element: element, appName: name, bundleID: bundleID)
            for profile in SafetyProfile.allCases {
                #expect(await code(Self.drag, photo, finder, drop: drop, profile: profile) == "drop_upload", "\(name) \(profile)")
            }
        }
    }

    @Test("the reason names what goes and where")
    func reason() async {
        let drop = GateDropTarget(element: nil, appName: "Google Chrome", bundleID: "com.google.Chrome")
        let verdict = await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).evaluate(Self.drag, target: photo, dropTarget: drop, context: finder)
        #expect(verdict == .confirm("«foto.jpg» va a Google Chrome: lascerebbe il Mac"))
    }

    @Test("a drop inside one page is no file leaving")
    func samePage() async {
        let chrome = app("Google Chrome", "com.google.Chrome")
        let drop = GateDropTarget(element: nil, appName: "Google Chrome", bundleID: "com.google.Chrome")
        #expect(await code(Self.drag, photo, chrome, drop: drop) == "allow")
        #expect(await code(Self.drag, photo, chrome, drop: GateDropTarget(element: nil)) == "allow")
    }

    @Test("an ordinary app, a Finder window, a mail that is still to be sent: at once", arguments: [
        ("Pages", "com.apple.iWork.Pages"), ("Finder", "com.apple.finder"), ("Freeform", "com.apple.freeform"), ("Mail", "com.apple.mail"),
    ])
    func localApps(name: String, bundleID: String) async {
        for element in [nil, element(9, "", role: "AXGroup"), element(9, "Documento", role: "AXTextArea")] as [UIElement?] {
            let drop = GateDropTarget(element: element, appName: name, bundleID: bundleID, containerLabels: ["Bozza"])
            #expect(await code(Self.drag, photo, app("Foto", "com.apple.Photos"), drop: drop) == "allow", "\(name)")
        }
    }

    @Test("the Trash, a shared folder, a terminal, an excluded app: as before, wherever the drag starts")
    func stillAsked() async {
        let trash = GateDropTarget(element: element(9, "Cestino", role: "AXDockItem"), appName: "Dock", bundleID: "com.apple.dock")
        #expect(await code(Self.drag, photo, app("Foto", "com.apple.Photos"), drop: trash) == "drop_on_trash")
        let shared = GateDropTarget(element: element(9, "iCloud Drive", role: "AXStaticText"), appName: "Finder", bundleID: "com.apple.finder")
        #expect(await code(Self.drag, photo, app("Foto", "com.apple.Photos"), drop: shared) == "drop_upload")
        let terminal = GateDropTarget(element: nil, appName: "Terminale", bundleID: "com.apple.Terminal")
        #expect(await code(Self.drag, photo, finder, drop: terminal) == "sensitive_app")
        let vault = GateDropTarget(element: nil, appName: "1Password", bundleID: "com.1password.1password")
        #expect(await code(Self.drag, photo, finder, drop: vault) == "deny excluded_app")
    }

    @Test("on an app of the Dock the file is opened with it: a terminal would run it, and a file that runs asks anywhere there")
    func dockApps() async {
        func dock(_ name: String) -> GateDropTarget {
            GateDropTarget(element: element(9, name, role: "AXDockItem"), appName: "Dock", bundleID: "com.apple.dock")
        }
        #expect(await code(Self.drag, photo, finder, drop: dock("Terminale")) == "open_executable")
        #expect(await code(Self.drag, element(1, "aggiorna.command", role: "AXImage"), finder, drop: dock("Anteprima")) == "open_executable")
        #expect(await code(Self.drag, photo, finder, drop: dock("Anteprima")) == "allow")
    }
}

@Suite("Strokes and press and hold — what they ask")
struct StrokeGateTests {
    static let line = [(300, 300), (420, 380), (600, 310)]
    static let circle = [(400, 300), (500, 400), (400, 500), (300, 400), (400, 300)]

    @Test("on a canvas nothing is identified, and nothing is asked: a line, a closed shape, a dot held")
    func canvas() async {
        for points in [Self.line, Self.circle] {
            for canvas in [nil, element(4, "", role: "AXScrollArea"), element(4, "Tela", role: "AXImage")] as [UIElement?] {
                #expect(await code(stroke(points), canvas, drawing, drop: GateDropTarget(element: canvas)) == "allow")
                #expect(await code(stroke(points, modifiers: [.shift]), canvas, drawing, drop: GateDropTarget(element: canvas)) == "allow")
            }
        }
        #expect(await code(stroke([(400, 300)], hold: 900), nil, drawing) == "allow")
    }

    @Test("both ends are judged as a drag's")
    func bothEnds() async {
        let trash = GateDropTarget(element: element(9, "Cestino", role: "AXDockItem"), appName: "Dock", bundleID: "com.apple.dock")
        #expect(await code(stroke(Self.line), photo, finder, drop: trash) == "drop_on_trash")
        let page = GateDropTarget(element: nil, appName: "Safari", bundleID: "com.apple.Safari")
        #expect(await code(stroke(Self.line), photo, finder, drop: page) == "drop_upload")
        #expect(await code(stroke(Self.line), element(1, "Svuota il cestino"), finder, drop: GateDropTarget(element: nil)) == "deny denied_label")
        #expect(await code(stroke(Self.line), photo, finder) == "drop_target_missing")
        #expect(await code(stroke(Self.line), nil, drawing, drop: GateDropTarget(element: nil), profile: .strict) == "drag_unidentified_end")
        #expect(await code(stroke(Self.line), nil, app("1Password", "com.1password.1password"), drop: GateDropTarget(element: nil)) == "deny excluded_app")
    }

    @Test("a shape that ends where it began is also a click there")
    func closedOnAButton() async {
        let send = element(3, "Invia")
        #expect(await code(stroke(Self.circle), send, drawing, drop: GateDropTarget(element: send)) == "sensitive_word")
    }

    @Test("press and hold: judged as a click on what is there")
    func pressAndHold() async {
        let point = stroke([(400, 300)], hold: 900)
        #expect(await code(point, element(3, "Elimina"), finder) == "sensitive_word")
        #expect(await code(point, element(3, "Svuota il cestino"), finder) == "deny denied_label")
        #expect(await code(point, photo, finder) == "allow")
        #expect(await code(point, nil, drawing, profile: .strict) == "coordinate_click_without_decider")
        #expect(await code(stroke([(400, 300)], hold: 900, modifiers: [.alt]), photo, finder) == "alternate_click")
        #expect(await code(point, nil, app("Impostazioni di Sistema", "com.apple.systempreferences")) == "sensitive_app")
    }

    @Test("no point at all is no gesture")
    func empty() async {
        #expect(await code(stroke([]), nil, drawing) == "deny drop_target_missing")
    }
}

@Suite("Held keys — what they may be")
struct HeldKeyGateTests {
    private static let game = app("Pinball", "com.example.pinball")
    private static let field = element(2, "Messaggio", role: "AXTextArea", focused: true)

    @Test("keys that move, draw, play or write", arguments: ["right", "up", "pagedown", "space", "w", "z", "tab", "f5"])
    func harmless(key: String) async {
        #expect(await code(hold(key), nil, Self.game) == "allow")
        #expect(await code(hold(key, [.shift]), nil, Self.game) == "allow")
    }

    @Test("zoom is the one shortcut that may repeat", arguments: ["+", "-", "="])
    func zoom(key: String) async {
        #expect(await code(hold(key, [.cmd]), nil, app("Safari", "com.apple.Safari")) == "allow")
    }

    @Test("what sends, deletes, quits or closes is not held, and nobody is asked: a single press will do")
    func refused() async {
        for (key, modifiers) in [
            ("return", []), ("return", [.cmd]), ("enter", []), ("delete", []), ("forwarddelete", []), ("backspace", [.alt]), ("escape", []),
            ("w", [.cmd]), ("q", [.cmd]), ("z", [.cmd]), ("v", [.cmd]), ("d", [.ctrl]), ("delete", [.cmd, .shift]), ("down", [.cmd]),
        ] as [(String, Set<Modifier>)] {
            for profile in SafetyProfile.allCases {
                let said = await code(hold(key, modifiers), Self.field, Self.game, profile: profile)
                #expect(said == "deny held_key" || said == "deny denied_chord", "\(key) \(modifiers) → \(said)")
            }
        }
    }

    @Test("what a single press would ask about is not held")
    func whatWouldAsk() async {
        #expect(await code(hold("space"), element(3, "Elimina"), finder) == "deny held_key")
        #expect(await code(hold("a"), nil, app("Terminale", "com.apple.Terminal")) == "deny held_key")
        #expect(await code(hold("right"), nil, app("Impostazioni di Sistema", "com.apple.systempreferences")) == "deny held_key")
        #expect(await code(hold("a"), element(3, "Password", role: "AXSecureTextField", secure: true), finder) == "deny secure_field_key")
        #expect(await code(hold("right"), nil, app("1Password", "com.1password.1password")) == "deny excluded_app")
    }

    @Test("in a mail a letter is a command on every message it meets, unless one is writing")
    func mailShortcuts() async {
        let web = app("Google Chrome", "com.google.Chrome", host: "mail.google.com")
        let mail = app("Mail", "com.apple.mail")
        for context in [web, mail] {
            #expect(await code(hold("e"), nil, context) == "deny held_key")
            #expect(await code(hold("e"), Self.field, context) == "allow")
            #expect(await code(hold("down"), nil, context) == "allow")
        }
    }
}

@Suite("The new gestures in the journal")
struct LongGestureTextTests {
    @Test func rendered() {
        #expect(ActionParser.render(stroke([(1, 2), (3, 4)], hold: 500, modifiers: [.shift, .cmd])) == "stroke 1 2, 3 4 hold 500 cmd+shift")
        #expect(ActionParser.render(.stroke(points: [StrokePoint(x: 1, y: 2), StrokePoint(x: 3, y: 4)], holdMs: 0, smooth: true, modifiers: []))
            == "stroke 1 2, 3 4 smooth")
        #expect(ActionParser.render(hold("right", [.shift])) == "hold shift+right 800")
        #expect(ActionParser.render(.scroll(.up, amount: 3, modifiers: [.cmd])) == "scroll up 3 cmd")
        #expect(ActionParser.render(.scroll(.up, amount: 3)) == "scroll up 3")
    }

    @Test("a scroll that zooms is a scroll")
    func scroll() async {
        #expect(await code(.scroll(.up, amount: 3, modifiers: [.cmd]), nil, app("Mappe", "com.apple.Maps")) == "allow")
        #expect(await code(.scroll(.up, amount: 3, modifiers: [.cmd]), nil, app("1Password", "com.1password.1password")) == "deny excluded_app")
    }

    @Test func codes() {
        #expect(GateReasonCode.heldKey.rawValue == "held_key")
    }
}
