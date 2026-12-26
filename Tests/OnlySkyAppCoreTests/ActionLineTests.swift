// The bar never shows an internal id or coordinates: an action names its target by label («Clic su
// «Bluetooth»»), else by role in plain Italian («Clic su un pulsante»), else not at all («Clic»). Same for the
// dry-run line, the warnings and errors about an action, and the pointer gestures (double, triple, right,
// middle and modifier clicks, drags, pointer moves). Kit's `actionTarget(label:role:)` names the next action.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Action line: names, never ids")
struct ActionLineNamingTests {
    static let label = ActionTarget(label: "Bluetooth", role: "AXButton")
    static let roleOnly = ActionTarget(label: nil, role: "AXButton")
    static let none = ActionTarget(label: nil, role: nil)

    @Test("Clicks and presses: label, then role, then just «Clic»")
    func clicks() {
        for action in [Action.press(4), .clickElement(4)] {
            #expect(ActionLine.text(for: action, target: Self.label) == "Clic su «Bluetooth»")
            #expect(ActionLine.text(for: action, target: Self.roleOnly) == "Clic su un pulsante")
            #expect(ActionLine.text(for: action, target: Self.none) == "Clic")
            #expect(ActionLine.phrase(for: action, target: Self.label) == "clic su «Bluetooth»")
            #expect(ActionLine.phrase(for: action, target: Self.roleOnly) == "clic su un pulsante")
            #expect(ActionLine.phrase(for: action, target: Self.none) == "clic")
        }
        #expect(ActionLine.text(for: .clickPoint(x: 640, y: 360), target: Self.none) == "Clic")
        #expect(ActionLine.phrase(for: .clickPoint(x: 640, y: 360), target: Self.none) == "clic")
        #expect(ActionLine.text(for: .press(4), target: ActionTarget(label: "  \u{202E} ", role: "AXLink")) == "Clic su un link")
    }

    @Test("Typing: a count, and where when known; the dry-run phrase quotes the text unless it is redacted")
    func typing() {
        let field = ActionTarget(label: "Cerca", role: "AXSearchField")
        #expect(ActionLine.text(for: .type(element: 2, text: "ciao"), target: field) == "Scrivo 4 caratteri in «Cerca»")
        #expect(ActionLine.text(for: .type(element: 2, text: "x"), target: ActionTarget(label: nil, role: "AXTextField"))
            == "Scrivo 1 carattere in un campo di testo")
        #expect(ActionLine.text(for: .type(element: 2, text: "ciao"), target: Self.none) == "Scrivo 4 caratteri")
        #expect(ActionLine.text(for: .type(element: nil, text: "ciao"), target: Self.none) == "Scrivo 4 caratteri")
        #expect(ActionLine.phrase(for: .type(element: 2, text: "ciao"), target: field) == "scrivere «ciao» in «Cerca»")
        #expect(ActionLine.phrase(for: .type(element: 2, text: "segreto"), target: field, redactingText: true) == "scrivere un testo in «Cerca»")
        #expect(ActionLine.phrase(for: .type(element: 2, text: "ciao"), target: Self.none) == "scrivere «ciao»")
    }

    @Test("Other kinds are unchanged and name no target")
    func others() {
        #expect(ActionLine.text(for: .open(app: "Safari"), target: Self.none) == "Apro Safari")
        #expect(ActionLine.text(for: .key(KeyChord(modifiers: [.cmd], key: "s")), target: Self.none) == "Premo ⌘S")
        #expect(ActionLine.text(for: .scroll(.down, amount: 3), target: Self.none) == "Scorro giù")
        #expect(ActionLine.text(for: .wait(ms: 500), target: Self.none) == "Attendo")
        for action in [Action.say("ciao"), .ask("quale?"), .escalate, .done] {
            #expect(ActionLine.text(for: action, target: Self.label) == nil, "\(action)")
        }
    }

    @Test("The Mac's sound: what it does, not a key", arguments: [
        (SoundKey.setVolume(30), "Metto il volume al 30%", "mettere il volume al 30%"), (.changeVolume(-12), "Abbasso il volume", "abbassare il volume"), (.nextTrack, "Passo al prossimo brano", "passare al prossimo brano"),
        (.pause, "Metto in pausa la riproduzione", "mettere in pausa la riproduzione"),
    ])
    func sound(_ key: SoundKey, _ doing: String, _ toDo: String) {
        #expect(ActionLine.text(for: key.action, target: Self.none) == doing)
        #expect(ActionLine.phrase(for: key.action, target: Self.none) == toDo)
    }

    @Test("Roles in plain Italian; unknown roles say nothing")
    func roles() {
        #expect(ActionLine.roleName("AXButton") == "un pulsante")
        #expect(ActionLine.roleName("button") == "un pulsante")
        #expect(ActionLine.roleName("AXLink") == "un link")
        #expect(ActionLine.roleName("AXTextField") == "un campo di testo")
        #expect(ActionLine.roleName("AXTextArea") == "un campo di testo")
        #expect(ActionLine.roleName("AXSearchField") == "un campo di testo")
        #expect(ActionLine.roleName("AXSecureTextField") == "un campo password")
        #expect(ActionLine.roleName("AXCheckBox") == "una casella")
        #expect(ActionLine.roleName("AXRadioButton") == "un'opzione")
        #expect(ActionLine.roleName("AXMenuItem") == "una voce di menu")
        #expect(ActionLine.roleName("AXPopUpButton") == "un menu a comparsa")
        #expect(ActionLine.roleName("AXImage") == "un'immagine")
        #expect(ActionLine.roleName("AXCell") == "una riga")
        #expect(ActionLine.roleName("AXGroup") == nil)
        #expect(ActionLine.roleName("AXWebArea") == nil)
        #expect(ActionLine.roleName("") == nil)
    }

    @Test("Pointer clicks: double, triple, right, middle, with modifiers; named like a click")
    func pointerClicks() {
        func click(_ button: MouseButton, _ count: Int, _ modifiers: Set<Modifier> = []) -> Action {
            .pointerClick(x: 1234, y: 987, button: button, count: count, modifiers: modifiers)
        }
        let search = ActionTarget(label: "Cerca", role: "AXSearchField")
        #expect(ActionLine.text(for: click(.left, 2), target: search) == "Doppio clic su «Cerca»")
        #expect(ActionLine.text(for: click(.left, 3), target: search) == "Triplo clic su «Cerca»")
        #expect(ActionLine.text(for: click(.right, 1), target: search) == "Clic destro su «Cerca»")
        #expect(ActionLine.text(for: click(.middle, 1), target: search) == "Clic centrale su «Cerca»")
        #expect(ActionLine.text(for: click(.right, 2), target: search) == "Doppio clic destro su «Cerca»")
        #expect(ActionLine.text(for: click(.left, 1, [.cmd]), target: search) == "⌘-clic su «Cerca»")
        #expect(ActionLine.text(for: click(.left, 2, [.cmd, .shift]), target: search) == "⇧⌘-doppio clic su «Cerca»")
        #expect(ActionLine.text(for: click(.left, 1), target: search) == "Clic su «Cerca»")
        #expect(ActionLine.text(for: click(.left, 2), target: Self.roleOnly) == "Doppio clic su un pulsante")
        #expect(ActionLine.text(for: click(.right, 1), target: Self.none) == "Clic destro")
        #expect(ActionLine.text(for: click(.left, 1, [.alt]), target: Self.none) == "⌥-clic")
        #expect(ActionLine.phrase(for: click(.left, 2), target: search) == "doppio clic su «Cerca»")
        #expect(ActionLine.phrase(for: click(.right, 1), target: Self.none) == "clic destro")
        #expect(ActionLine.phrase(for: click(.left, 1, [.cmd]), target: search) == "⌘-clic su «Cerca»")
    }

    @Test("Drags: «Trascino «…»», the drop when known, modifiers; pointer moves: «Porto il puntatore su «…»»")
    func dragsAndMoves() {
        let drag = Action.drag(fromX: 1234, fromY: 987, toX: 1500, toY: 900, modifiers: [])
        let file = ActionTarget(label: "Rapporto.pdf", role: "AXImage")
        let folder = ActionTarget(label: "Archivio", role: "AXCell")
        #expect(ActionLine.text(for: drag, target: file) == "Trascino «Rapporto.pdf»")
        #expect(ActionLine.text(for: drag, target: file, drop: folder) == "Trascino «Rapporto.pdf» su «Archivio»")
        #expect(ActionLine.text(for: drag, target: Self.none, drop: folder) == "Trascino su «Archivio»")
        #expect(ActionLine.text(for: drag, target: Self.roleOnly) == "Trascino un pulsante")
        #expect(ActionLine.text(for: drag, target: Self.none) == "Trascino con il puntatore")
        #expect(ActionLine.text(for: .drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt]), target: file) == "Trascino «Rapporto.pdf» tenendo ⌥")
        #expect(ActionLine.phrase(for: drag, target: file, drop: folder) == "trascinare «Rapporto.pdf» su «Archivio»")
        #expect(ActionLine.phrase(for: drag, target: Self.none) == "trascinare con il puntatore")
        let move = Action.movePointer(x: 1234, y: 987)
        #expect(ActionLine.text(for: move, target: ActionTarget(label: "File", role: "AXMenuBarItem")) == "Porto il puntatore su «File»")
        #expect(ActionLine.text(for: move, target: Self.roleOnly) == "Porto il puntatore su un pulsante")
        #expect(ActionLine.text(for: move, target: Self.none) == "Sposto il puntatore")
        #expect(ActionLine.phrase(for: move, target: Self.none) == "spostare il puntatore")
        #expect(ActionLine.phrase(for: move, target: Self.label) == "portare il puntatore su «Bluetooth»")
    }

    @Test("The gestures that last: «Traccio un tratto», «Pressione prolungata su «…»», «Tengo premuto →»; scrolling with its modifiers")
    func longGestures() {
        let stroke = Action.stroke(points: [StrokePoint(x: 1234, y: 987), StrokePoint(x: 1300, y: 990)], holdMs: 0, smooth: true, modifiers: [.shift])
        let press = Action.stroke(points: [StrokePoint(x: 1234, y: 987)], holdMs: 800, smooth: false, modifiers: [])
        let hold = Action.holdKey(KeyChord(modifiers: [.shift], key: "right"), ms: 800)
        let zoom = Action.scroll(.up, amount: 3, modifiers: [.cmd])
        #expect(ActionLine.text(for: stroke, target: Self.label) == "Traccio un tratto tenendo ⇧")
        #expect(ActionLine.phrase(for: stroke, target: Self.none) == "tracciare un tratto tenendo ⇧")
        #expect(ActionLine.text(for: press, target: Self.label) == "Pressione prolungata su «Bluetooth»")
        #expect(ActionLine.text(for: press, target: Self.none) == "Pressione prolungata")
        #expect(ActionLine.phrase(for: press, target: Self.roleOnly) == "pressione prolungata su un pulsante")
        #expect(ActionLine.text(for: hold, target: Self.label) == "Tengo premuto ⇧→")
        #expect(ActionLine.phrase(for: hold, target: Self.none) == "tenere premuto ⇧→")
        #expect(ActionLine.text(for: zoom, target: Self.none) == "Scorro su tenendo ⌘")
        #expect(ActionLine.phrase(for: zoom, target: Self.none) == "scorrere su di 3 tenendo premuto ⌘")
    }

    @Test("Kit's actionTarget names the next willPerform (planner steps), then is spent; a denial before willPerform uses it too")
    func kitTarget() {
        let named: [SessionEvent] = [.heard("cerca"), .actionTarget(label: "Cerca", role: "AXSearchField")]
        #expect(reduceBar(named + [.willPerform(.clickPoint(x: 1234, y: 987), frame: nil)], mode: .act).actionLine == "Clic su «Cerca»")
        #expect(reduceBar(named + [.willPerform(.clickPoint(x: 1234, y: 987), frame: nil)]).actionLine == "Farei: clic su «Cerca»")
        let roleOnly: [SessionEvent] = [.heard("cerca"), .actionTarget(label: nil, role: "AXButton")]
        #expect(reduceBar(roleOnly + [.willPerform(.pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: []), frame: nil)], mode: .act)
            .actionLine == "Doppio clic su un pulsante")
        // Spent by its willPerform: the next action without one reads «Clic».
        let spent = named + [.willPerform(.clickPoint(x: 1, y: 2), frame: nil), .performed(.clickPoint(x: 1, y: 2), .ok),
                             .willPerform(.clickPoint(x: 3, y: 4), frame: nil)]
        #expect(reduceBar(spent, mode: .act).actionLine == "Clic")
        // Its outcome still names it.
        let failed = named + [.willPerform(.clickPoint(x: 1, y: 2), frame: nil), .performed(.clickPoint(x: 1, y: 2), .failed("x"))]
        #expect(reduceBar(failed, mode: .act).message?.text == "Non riuscito: clic su «Cerca»")
        // The gate refused before willPerform; then it is spent.
        #expect(reduceBar(named + [.denied(.clickPoint(x: 1, y: 2), "no")], mode: .act).message?.text == "Negato: clic su «Cerca»")
        #expect(reduceBar(named + [.denied(.clickPoint(x: 1, y: 2), "no"), .willPerform(.clickPoint(x: 3, y: 4), frame: nil)], mode: .act)
            .actionLine == "Clic")
        // A turn's failure or a skipped line spends it too.
        #expect(reduceBar(named + [.failed("x"), .willPerform(.clickPoint(x: 3, y: 4), frame: nil)], mode: .act).actionLine == "Clic")
        #expect(reduceBar(named + [.skipped("x"), .willPerform(.clickPoint(x: 3, y: 4), frame: nil)], mode: .act).actionLine == "Clic")
        // An outcome for another action than the one named is not given that name.
        let routedOther = SessionEvent.routed(.element(ElementMatch(element: UIElement(id: 5, role: "AXButton", label: "Altro", value: nil, frame: Sample.frame, enabled: true, focused: false, secure: false), score: 1, action: .press(5))))
        let mismatch = named + [routedOther, .willPerform(.clickPoint(x: 1, y: 2), frame: nil), .denied(.press(5), "no")]
        #expect(reduceBar(mismatch, mode: .act).message?.text == "Negato: clic su «Altro»")
        // Kit's name wins over the route's table; a new turn forgets it.
        let routed = SessionEvent.routed(.element(ElementMatch(element: UIElement(id: 4, role: "AXButton", label: "Invia", value: nil, frame: Sample.frame, enabled: true, focused: false, secure: false), score: 1, action: .press(4))))
        #expect(reduceBar([.heard("x"), routed, .actionTarget(label: "Altro", role: nil), .willPerform(.press(4), frame: nil)], mode: .act).actionLine == "Clic su «Altro»")
        #expect(reduceBar(named + [.heard("altro"), .willPerform(.clickPoint(x: 1, y: 2), frame: nil)], mode: .act).actionLine == "Clic")
        // Bookkeeping only: it shows nothing by itself.
        #expect(reduceBar([.actionTarget(label: "Cerca", role: nil)]).hasContent == false)
    }

    @Test("No rendered action line contains «#» or coordinates: every kind, every target, act and dry-run, every outcome")
    func noHash() {
        let actions: [Action] = [
            .press(4), .clickElement(12), .clickPoint(x: 1234, y: 987), .type(element: 2, text: "ciao"), .type(element: nil, text: "ciao"),
            .key(KeyChord(modifiers: [.cmd], key: "s")), .scroll(.up, amount: 2), .open(app: "Safari"), .wait(ms: 100),
            .pointerClick(x: 1234, y: 987, button: .right, count: 2, modifiers: [.cmd]),
            .pointerClick(x: 1234, y: 987, button: .left, count: 3, modifiers: []),
            .drag(fromX: 1234, fromY: 987, toX: 1111, toY: 999, modifiers: [.alt]), .movePointer(x: 1234, y: 987),
            .stroke(points: [StrokePoint(x: 1234, y: 987), StrokePoint(x: 1111, y: 999)], holdMs: 0, smooth: false, modifiers: []),
            .stroke(points: [StrokePoint(x: 1234, y: 987)], holdMs: 500, smooth: false, modifiers: []), .holdKey(KeyChord(modifiers: [], key: "up"), ms: 500),
        ]
        func element(_ id: Int, _ label: String, _ role: String) -> UIElement {
            UIElement(id: id, role: role, label: label, value: nil, frame: Sample.frame, enabled: true, focused: false, secure: false)
        }
        let routedLabel = SessionEvent.routed(.element(ElementMatch(element: element(4, "Invia", "AXButton"), score: 1, action: .press(4))))
        let routedNoLabel = SessionEvent.routed(.element(ElementMatch(element: element(12, "", "AXCheckBox"), score: 1, action: .press(12))))
        let prefixes: [[SessionEvent]] = [
            [], [routedLabel], [routedNoLabel], [.actionTarget(label: "Cerca", role: nil)], [.actionTarget(label: nil, role: "AXRow")],
            [.actionTarget(label: nil, role: nil)],
        ]
        var shown: [String] = []
        for mode in [ExecutionMode.act, .dryRun] {
            for prefix in prefixes {
                for action in actions {
                    let base = [SessionEvent.heard("fai")] + prefix + [.willPerform(action, frame: nil)]
                    for outcome in [[], [SessionEvent.performed(action, .ok)], [.performed(action, .staleTarget)],
                                    [.performed(action, .failed("no"))], [.denied(action, "no")]] {
                        let content = barContent(base + outcome, mode: mode)
                        shown += [content?.actionLine, content?.text, content?.detail].compactMap { $0 }
                    }
                    let denied = barContent([SessionEvent.heard("fai")] + prefix + [.denied(action, "no")], mode: mode)
                    shown += [denied?.text].compactMap { $0 }
                }
            }
        }
        #expect(shown.count > 500)
        for line in shown {
            #expect(!line.contains("#"), "\(line)")
            for number in ["1234", "987", "1111", "999"] {
                #expect(!line.contains(number), "\(line)")
            }
        }
    }
}
