// Pointer gestures (Contract: `pointerClick`, `drag`, `movePointer`): the DSL forms and the safety gate.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func ctx(
    _ bundleID: String = "com.apple.Notes", app: String = "App", utterance: String = "fai quello che serve",
    containers: [String] = [], window: [String] = [], typedRun: String = ""
) -> GateContext {
    GateContext(utterance: utterance, appName: app, bundleID: bundleID, containerLabels: containers, windowTexts: window, typedRun: typedRun)
}
private func gate(_ profile: SafetyProfile, _ scorer: RiskScoring? = nil) -> SafetyGate {
    SafetyGate(policy: SafetyPolicy(profile: profile), scorer: scorer)
}
private func verdictKind(_ decision: GateDecision) -> String {
    switch decision.verdict {
    case .allow: "allow"
    case .confirm: "confirm"
    case .deny: "deny"
    }
}
private let notes = ctx()
private let finder = ctx("com.apple.finder", app: "Finder")
private let dock = (app: "Dock", bundleID: "com.apple.dock")
private func row(_ label: String, id: Int = 5) -> UIElement { element(id, label, role: "AXRow") }

// MARK: - DSL

@Suite("Pointer gestures — DSL")
struct PointerGestureDSLTests {
    @Test("click X Y with options, drag, move", arguments: [
        ("click 640 360", Action.clickPoint(x: 640, y: 360)),
        ("click 640 360 left", .clickPoint(x: 640, y: 360)),
        ("click 640 360 right", .pointerClick(x: 640, y: 360, button: .right, count: 1, modifiers: [])),
        ("click 640 360 middle", .pointerClick(x: 640, y: 360, button: .middle, count: 1, modifiers: [])),
        ("click 640 360 double", .pointerClick(x: 640, y: 360, button: .left, count: 2, modifiers: [])),
        ("click 640 360 triple", .pointerClick(x: 640, y: 360, button: .left, count: 3, modifiers: [])),
        ("click 640 360 right double", .pointerClick(x: 640, y: 360, button: .right, count: 2, modifiers: [])),
        ("click 640 360 cmd", .pointerClick(x: 640, y: 360, button: .left, count: 1, modifiers: [.cmd])),
        ("click 640 360 cmd+shift", .pointerClick(x: 640, y: 360, button: .left, count: 1, modifiers: [.cmd, .shift])),
        ("click 640 360 double alt", .pointerClick(x: 640, y: 360, button: .left, count: 2, modifiers: [.alt])),
        ("click 640 360 right double cmd+shift", .pointerClick(x: 640, y: 360, button: .right, count: 2, modifiers: [.cmd, .shift])),
        ("click -5 10 middle triple ctrl", .pointerClick(x: -5, y: 10, button: .middle, count: 3, modifiers: [.ctrl])),
        ("CLICK 1 2 RIGHT DOUBLE CMD", .pointerClick(x: 1, y: 2, button: .right, count: 2, modifiers: [.cmd])),
        ("click 1 2 double right", .pointerClick(x: 1, y: 2, button: .right, count: 2, modifiers: [])),
        ("click 1 2 option+command", .pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: [.alt, .cmd])),
        ("click 1 2 ⌘⇧", .pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: [.cmd, .shift])),
        ("click 1 2 left double", .pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: [])),
        ("- click 1 2 right", .pointerClick(x: 1, y: 2, button: .right, count: 1, modifiers: [])),
        ("drag 10 20 to 300 40", .drag(fromX: 10, fromY: 20, toX: 300, toY: 40, modifiers: [])),
        ("drag 10 20 to 300 40 alt", .drag(fromX: 10, fromY: 20, toX: 300, toY: 40, modifiers: [.alt])),
        ("Drag -10 20 TO 300 -40 cmd+alt", .drag(fromX: -10, fromY: 20, toX: 300, toY: -40, modifiers: [.cmd, .alt])),
        ("move 640 360", .movePointer(x: 640, y: 360)),
        ("MOVE -3 4", .movePointer(x: -3, y: 4)),
    ])
    func parses(_ line: String, _ expected: Action) throws {
        #expect(try ActionParser.parse(line) == expected)
    }

    @Test("invalid button, count, modifier or shape is malformed, never a silent default", arguments: [
        "click 1 2 right middle", "click 1 2 left right", "click 1 2 right right", "click 1 2 double triple",
        "click 1 2 double double", "click 1 2 quadruple", "click 1 2 single", "click 1 2 2", "click 1 2 cmd shift",
        "click 1 2 cmd cmd", "click 1 2 cmd+nonsense", "click 1 2 hyper", "click 1 2 cmd+", "click 1 2 +", "click 1 2 cmd+s",
        "click 1 2 count 2", "click #3 right", "click 1 2 right,", "click 1 2 rightdouble",
        "drag", "drag 10", "drag 10 20", "drag 10 20 300 40", "drag 10 20 to", "drag 10 20 to 300", "drag 10 20 from 300 40",
        "drag 10 20 to 300 40 right", "drag 10 20 to 300 40 double", "drag 10 20 to 300 40 cmd shift", "drag 10 20 to 300 40 x",
        "drag #1 to #2", "drag 10.5 20 to 300 40",
        "move", "move 1", "move 1 2 3", "move 1 2 right", "move #3", "move 1 2 cmd",
    ])
    func malformed(_ line: String) {
        let error = parseError(line)
        #expect(error?.isMalformed == true, "\(line) → \(String(describing: error))")
        #expect(error?.startedWithVerb == true, "\(line)")
    }

    static let canonicalLines = [
        "click 640 360 right", "click 640 360 middle", "click 640 360 double", "click 640 360 triple",
        "click 640 360 right double cmd+shift", "click 640 360 alt", "click -1 -2 middle triple ctrl",
        "click 5 6 cmd+shift+alt+ctrl+fn", "drag 10 20 to 300 40", "drag 10 20 to 300 40 cmd+alt", "drag -1 -2 to -3 -4 shift",
        "move 640 360", "move -1 0",
    ]

    @Test("render(parse(x)) == x for the new forms", arguments: canonicalLines)
    func renderParse(_ line: String) throws {
        #expect(ActionParser.render(try ActionParser.parse(line)) == line)
    }

    static let actions: [Action] = [
        .pointerClick(x: 0, y: 0, button: .right, count: 1, modifiers: []),
        .pointerClick(x: -1280, y: 719, button: .middle, count: 3, modifiers: [.fn, .alt]),
        .pointerClick(x: 1, y: 1, button: .left, count: 2, modifiers: []),
        .pointerClick(x: 1, y: 1, button: .left, count: 1, modifiers: [.shift]),
        .drag(fromX: 0, fromY: 0, toX: 0, toY: 0, modifiers: []),
        .drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.ctrl, .cmd]),
        .movePointer(x: 9, y: -9),
    ]

    @Test("parse(render(a)) == a for the new actions", arguments: actions)
    func parseRender(_ action: Action) throws {
        #expect(try ActionParser.parse(ActionParser.render(action)) == action)
    }

    @Test("rendering: modifiers in canonical order; a plain left single pointerClick is clickPoint; an invalid count does not parse")
    func renderEdges() throws {
        #expect(ActionParser.render(.pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: [.fn, .alt, .cmd])) == "click 1 2 cmd+alt+fn")
        let plain = ActionParser.render(.pointerClick(x: 1, y: 2, button: .left, count: 1, modifiers: []))
        #expect(plain == "click 1 2")
        #expect(try ActionParser.parse(plain) == .clickPoint(x: 1, y: 2))
        for count in [0, 4, -1] {
            let line = ActionParser.render(.pointerClick(x: 1, y: 2, button: .right, count: count, modifiers: []))
            #expect(line == "click 1 2 right count \(count)")
            #expect(parseError(line)?.isMalformed == true, "\(line)")
        }
    }

    @Test("the journal writes the new actions in DSL form, even when it redacts typed text")
    func journal() {
        #expect(TurnRecorder.render(.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.cmd]), redactingText: true) == "drag 1 2 to 3 4 cmd")
        #expect(TurnRecorder.render(.pointerClick(x: 1, y: 2, button: .right, count: 2, modifiers: []), redactingText: false) == "click 1 2 right double")
        #expect(TurnRecorder.render(.movePointer(x: 7, y: 8), redactingText: true) == "move 7 8")
    }

    @Test("every example line of the Contract's DSL reference parses")
    func referenceExamples() throws {
        let lines = ActionDSL.reference.split(separator: "\n").map(String.init)
        for prefix in ["click 640 360 right", "drag 10 20 to 300 40", "move 640 360"] {
            #expect(lines.contains { $0.hasPrefix("    \(prefix) ") || $0.hasPrefix(prefix + " ") }, "\(prefix)")
            #expect((try? ActionParser.parse(prefix)) != nil, "\(prefix)")
        }
    }
}

// MARK: - pointerClick

@Suite("Pointer gestures — pointerClick in the gate")
struct PointerClickGateTests {
    static let contexts: [GateContext] = [
        notes, ctx("com.apple.mail", app: "Mail"), ctx("com.apple.Safari", app: "Safari"), finder,
        ctx("com.apple.systempreferences", app: "Impostazioni di Sistema"), ctx("com.apple.Terminal", app: "Terminal"),
        ctx("com.raycast.macos", app: "Raycast"), ctx("com.1password.1password", app: "1Password"),
        ctx("com.tinyspeck.slackmacgap", app: "Slack"), ctx(containers: ["Elimina account"]),
        ctx(window: ["Vuoi eliminare definitivamente il file?"]), ctx("com.apple.Safari", app: "Safari", typedRun: "evil-example.com"),
    ]
    static let targets: [UIElement?] = [
        nil, element(1, "Elimina"), element(1, "Invia"), element(1, "Svuota il cestino"), element(1, "Avanti"),
        element(1, "", role: "AXGroup"), element(1, "Cerca", role: "AXTextField"), element(1, "Consenti"), element(1, "Esci"),
        row("Fattura.pdf"), element(1, "Paga ora", role: "AXLink"), element(1, "Incolla", role: "AXMenuItem"), element(1, "OK"),
        element(1, "Ripristina"),
    ]
    static let variants: [(button: MouseButton, count: Int, modifiers: Set<Modifier>)] = [
        (.left, 2, []), (.left, 3, []), (.left, 1, [.cmd]), (.left, 1, [.shift]), (.left, 2, [.cmd, .shift]), (.middle, 1, []),
        (.left, 1, [.ctrl]), (.middle, 3, [.cmd]),
    ]

    @Test("left and middle clicks of any count, without option, are judged exactly like clickPoint (both profiles, with and without decider; a multi-click on an executable is the exception, see ClickLikeDragTests M4)")
    func likeClickPoint() async {
        for profile in SafetyProfile.allCases {
            for risk in [nil, 0.0, 0.9] as [Double?] {
                for context in Self.contexts {
                    for target in Self.targets {
                        let plainSpy = risk.map(SpyScorer.init)
                        let plain = await gate(profile, plainSpy).decide(.clickPoint(x: 5, y: 5), target: target, context: context)
                        for variant in Self.variants {
                            let spy = risk.map(SpyScorer.init)
                            let action = Action.pointerClick(x: 5, y: 5, button: variant.button, count: variant.count, modifiers: variant.modifiers)
                            let decision = await gate(profile, spy).decide(action, target: target, context: context)
                            #expect(decision == plain, "\(profile) risk \(String(describing: risk)) \(context.bundleID) \(target?.label ?? "nil") \(variant)")
                            #expect(spy?.calls == plainSpy?.calls, "\(profile) \(context.bundleID) \(target?.label ?? "nil") \(variant)")
                        }
                    }
                }
            }
        }
    }

    @Test("a right click only opens a menu: ordinary, whatever the label (relaxed allows, strict asks only its decider)")
    func rightClickOrdinary() async {
        let right = Action.pointerClick(x: 5, y: 5, button: .right, count: 1, modifiers: [])
        for target in [element(1, "Elimina"), element(1, "Invia"), element(1, "Paga ora", role: "AXLink"), element(1, "", role: "AXGroup"),
                       element(1, "Incolla", role: "AXMenuItem"), row("Fattura.pdf")] {
            for context in [notes, ctx(containers: ["Elimina account"]), ctx("com.raycast.macos", app: "Raycast"),
                            ctx("com.apple.Safari", typedRun: "evil-example.com"), ctx(window: ["Vuoi eliminare definitivamente?"])] {
                let relaxedSpy = SpyScorer(0.9)
                #expect(await gate(.relaxed, relaxedSpy).decide(right, target: target, context: context) == .allow, "\(target.label) \(context.bundleID)")
                #expect(relaxedSpy.calls == 0)
                let strictSpy = SpyScorer(0)
                #expect(await gate(.strict, strictSpy).decide(right, target: target, context: context) == .allow, "\(target.label) \(context.bundleID)")
                #expect(strictSpy.calls == 1, "\(target.label) \(context.bundleID)")
            }
        }
        // Right click with option: still a menu.
        let rightAlt = Action.pointerClick(x: 5, y: 5, button: .right, count: 2, modifiers: [.alt, .cmd])
        #expect(await gate(.relaxed).decide(rightAlt, target: element(1, "Elimina"), context: notes) == .allow)
    }

    @Test("a right click keeps the denials and the always-ask apps, in both profiles")
    func rightClickKeepsDenialsAndSensitiveApps() async {
        let right = Action.pointerClick(x: 5, y: 5, button: .right, count: 1, modifiers: [])
        for profile in SafetyProfile.allCases {
            let g = gate(profile, SpyScorer(0))
            #expect(await g.decide(right, target: element(1, "Svuota il cestino"), context: notes).code == .deniedLabel)
            #expect(await g.decide(right, target: element(1, "Svuota"), context: finder).code == .deniedLabel)
            #expect(await g.decide(right, target: element(1, "Voce"), context: ctx(containers: ["Svuota il cestino"])).code == .deniedContainerLabel)
            #expect(await g.decide(right, target: element(1, "Voce"), context: ctx("com.1password.1password")).code == .excludedApp)
            #expect(await g.decide(right, target: element(1, "Voce"), context: ctx("com.apple.systempreferences")).code == .sensitiveApp)
            #expect(await g.decide(right, target: element(1, "Voce"), context: ctx("com.apple.Terminal", app: "Terminal")).code == .sensitiveApp)
        }
        // Strict with no decider and no target: like clickPoint.
        #expect(await gate(.strict).decide(right, target: nil, context: notes).code == .coordinateClickWithoutDecider)
        #expect(await gate(.relaxed).decide(right, target: nil, context: notes) == .allow)
    }

    @Test("an option-click (left or middle) asks in both profiles: it can run a hidden alternate menu item or download a link")
    func optionClickAsks() async {
        for profile in SafetyProfile.allCases {
            for (target, context) in [(element(1, "Sposta nel cestino", role: "AXMenuItem"), finder),
                                      (element(1, "Scarica il report", role: "AXLink"), ctx("com.apple.Safari", app: "Safari")),
                                      (element(1, "Voce", role: "AXButton"), notes)] {
                for (button, count) in [(MouseButton.left, 1), (.left, 2), (.middle, 1)] {
                    let action = Action.pointerClick(x: 5, y: 5, button: button, count: count, modifiers: [.alt, .shift])
                    let decision = await gate(profile, SpyScorer(0)).decide(action, target: target, context: context)
                    #expect(decision.code == .alternateClick, "\(profile) \(target.label) \(button) \(count) → \(decision)")
                    #expect(verdictKind(decision) == "confirm")
                }
            }
            // Denials come first.
            let alt = Action.pointerClick(x: 5, y: 5, button: .left, count: 1, modifiers: [.alt])
            #expect(await gate(profile).decide(alt, target: element(1, "Svuota il cestino"), context: notes).code == .deniedLabel)
            #expect(await gate(profile).decide(alt, target: element(1, "Voce"), context: ctx("com.1password.1password")).code == .excludedApp)
        }
    }

    @Test("a click count outside 1–3 is never executed", arguments: [0, 4, -1, 50])
    func invalidCount(_ count: Int) async {
        for profile in SafetyProfile.allCases {
            for button in [MouseButton.left, .right, .middle] {
                let action = Action.pointerClick(x: 5, y: 5, button: button, count: count, modifiers: [])
                let decision = await gate(profile, SpyScorer(0)).decide(action, target: element(1, "Voce"), context: notes)
                #expect(decision.code == .invalidClickCount, "\(profile) \(button) \(count)")
                #expect(verdictKind(decision) == "deny")
            }
        }
    }

    @Test("a double click on a file opens it: ordinary, judged like the single click on it")
    func doubleClickOpensFile() async {
        let double = Action.pointerClick(x: 5, y: 5, button: .left, count: 2, modifiers: [])
        let relaxedSpy = SpyScorer(0.9)
        #expect(await gate(.relaxed, relaxedSpy).decide(double, target: row("Fattura.pdf"), context: finder) == .allow)
        #expect(relaxedSpy.calls == 0)
        #expect(await gate(.strict, SpyScorer(0)).decide(double, target: row("Fattura.pdf"), context: finder) == .allow)
        #expect(await gate(.relaxed).decide(double, target: row("Preventivo.docx"), context: finder) == .allow)
    }
}

// MARK: - drag

@Suite("Pointer gestures — drag in the gate")
struct DragGateTests {
    static let move = Action.drag(fromX: 100, fromY: 200, toX: 400, toY: 220, modifiers: [])

    @Test("a move between folders is ordinary: relaxed allows at once, strict asks its decider (judged on the dragged item)")
    func ordinaryMove() async {
        let drop = GateDropTarget(element: row("Archivio", id: 9))
        let relaxedSpy = SpyScorer(0.9)
        #expect(await gate(.relaxed, relaxedSpy).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: finder) == .allow)
        #expect(relaxedSpy.calls == 0)
        let strictSpy = SpyScorer(0)
        #expect(await gate(.strict, strictSpy).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: finder) == .allow)
        #expect(strictSpy.calls == 1)
        #expect(strictSpy.last?.0 == Self.move)
        #expect(strictSpy.last?.1?.label == "Fattura.pdf")
        let risky = await gate(.strict, SpyScorer(0.9)).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: finder)
        #expect(risky.code == .deciderRisk)
        // A real option-drag (copy) and cmd-drag are judged like the plain drag. A drag shorter than
        // `SafetyGate.dragClickDistance`, or onto the element it starts on, is a click (the 2-point option-drag that used to be allowed here is now an option-click, see ClickLikeDragTests).
        let copy = Action.drag(fromX: 100, fromY: 200, toX: 400, toY: 220, modifiers: [.alt])
        #expect(await gate(.relaxed).decide(copy, target: row("Fattura.pdf"), dropTarget: drop, context: finder) == .allow)
        let cmdDrag = Action.drag(fromX: 100, fromY: 200, toX: 400, toY: 220, modifiers: [.cmd])
        #expect(await gate(.relaxed).decide(cmdDrag, target: row("Fattura.pdf"), dropTarget: drop, context: finder) == .allow)
        let shortCopy = Action.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt])
        #expect(await gate(.relaxed).decide(shortCopy, target: row("Fattura.pdf"), dropTarget: drop, context: finder).code == .alternateClick)
    }

    static let trashDrops: [GateDropTarget] = [
        GateDropTarget(element: element(9, "Cestino", role: "AXDockItem"), appName: dock.app, bundleID: dock.bundleID),
        GateDropTarget(element: element(9, "Trash", role: "AXDockItem"), appName: dock.app, bundleID: dock.bundleID),
        GateDropTarget(element: element(9, "Bin", role: "AXDockItem"), appName: dock.app, bundleID: dock.bundleID),
        GateDropTarget(element: row("Cestino", id: 9)),
        GateDropTarget(element: element(9, "", role: "AXGroup"), containerLabels: ["Cestino"]),
        GateDropTarget(element: element(9, "Trascina qui per eliminare", role: "AXGroup")),
        GateDropTarget(element: element(9, "Drop here to delete", role: "AXGroup"), appName: "Safari", bundleID: "com.apple.Safari"),
        GateDropTarget(element: element(9, "Sposta nel cestino", role: "AXButton")),
    ]

    @Test("a drop on the Trash or a delete zone is a deletion: confirm in both profiles, with its own code")
    func dropOnTrash() async {
        for drop in Self.trashDrops {
            for profile in SafetyProfile.allCases {
                for modifiers in [Set<Modifier>(), [.alt], [.cmd]] {
                    let action = Action.drag(fromX: 100, fromY: 200, toX: 400, toY: 220, modifiers: modifiers)
                    let spy = SpyScorer(0)
                    let decision = await gate(profile, spy).decide(action, target: row("Fattura.pdf"), dropTarget: drop, context: finder)
                    #expect(decision.code == .dropOnTrash, "\(profile) \(drop.element?.label ?? "nil") \(drop.containerLabels) → \(decision)")
                    #expect(verdictKind(decision) == "confirm")
                    #expect(spy.calls == 0)
                }
            }
        }
        // A folder called "bin" outside the Dock is just a folder.
        let binFolder = GateDropTarget(element: row("bin", id: 9))
        #expect(await gate(.relaxed).decide(Self.move, target: row("tool"), dropTarget: binFolder, context: finder) == .allow)
    }

    @Test("a drop on an upload zone sends the file out: confirm in both profiles")
    func dropUpload() async {
        let safari = ctx("com.apple.Safari", app: "Safari")
        for label in ["Trascina qui i file per caricarli", "Drop files here to upload", "Carica file", "Allega un file"] {
            for profile in SafetyProfile.allCases {
                let drop = GateDropTarget(element: element(9, label, role: "AXGroup"))
                let decision = await gate(profile, SpyScorer(0)).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: safari)
                #expect(decision.code == .dropUpload, "\(profile) \(label) → \(decision)")
            }
        }
    }

    @Test("either end that a click would confirm makes the drag confirm, with that click's reason")
    func endsJudgedAsClicks() async {
        for profile in SafetyProfile.allCases {
            let g = gate(profile, SpyScorer(0))
            // Drop on a send button, into a terminal, into System Settings.
            #expect(await g.decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: element(9, "Invia")), context: finder).code == .sensitiveWord)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"),
                                   dropTarget: GateDropTarget(element: element(9, "zsh", role: "AXTextArea"), appName: "Terminal", bundleID: "com.apple.Terminal"),
                                   context: finder).code == .sensitiveApp)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"),
                                   dropTarget: GateDropTarget(element: element(9, "Accesso completo al disco"), appName: "Impostazioni di Sistema", bundleID: "com.apple.systempreferences"),
                                   context: finder).code == .sensitiveApp)
            // The dragged item: a pay link, an item in a sensitive app, a container with a strong word.
            #expect(await g.decide(Self.move, target: element(1, "Paga ora", role: "AXLink"), dropTarget: GateDropTarget(element: row("Archivio")), context: finder).code == .sensitiveWord)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: row("Archivio")),
                                   context: ctx("com.apple.systempreferences")).code == .sensitiveApp)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: row("Archivio"), containerLabels: ["Elimina account"]),
                                   context: finder).code == .sensitiveContainerWord)
        }
    }

    @Test("a denial at either end denies, before any confirm of the other end; deny rules are identical in both profiles")
    func denials() async {
        for profile in SafetyProfile.allCases {
            let g = gate(profile, SpyScorer(0))
            #expect(await g.decide(Self.move, target: element(1, "Elimina"), dropTarget: GateDropTarget(element: element(9, "Svuota il cestino")), context: finder).code == .deniedLabel)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"),
                                   dropTarget: GateDropTarget(element: row("Cassaforte"), appName: "1Password", bundleID: "com.1password.1password"),
                                   context: finder).code == .excludedApp)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: row("Archivio")),
                                   context: ctx("com.1password.1password")).code == .excludedApp)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: element(9, "Svuota"), containerLabels: []),
                                   context: finder).code == .deniedLabel)
            #expect(await g.decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: row("Voce"), containerLabels: ["Svuota il cestino"]),
                                   context: finder).code == .deniedContainerLabel)
        }
    }

    @Test("an unidentified end: relaxed allows (as an unidentified click), strict confirms; sensitive apps still confirm")
    func unidentifiedEnd() async {
        let unknownDrop = GateDropTarget(element: nil)
        for (start, drop) in [(row("Fattura.pdf") as UIElement?, unknownDrop), (nil, GateDropTarget(element: row("Archivio")))] {
            #expect(await gate(.relaxed, SpyScorer(0.9)).decide(Self.move, target: start, dropTarget: drop, context: finder) == .allow)
            let strict = await gate(.strict, SpyScorer(0)).decide(Self.move, target: start, dropTarget: drop, context: finder)
            #expect(strict.code == .dragUnidentifiedEnd)
            #expect(verdictKind(strict) == "confirm")
        }
        let settings = ctx("com.apple.systempreferences", app: "Impostazioni di Sistema")
        #expect(await gate(.relaxed).decide(Self.move, target: nil, dropTarget: unknownDrop, context: settings).code == .sensitiveApp)
        let toTerminal = GateDropTarget(element: nil, appName: "Terminal", bundleID: "com.apple.Terminal")
        #expect(await gate(.relaxed).decide(Self.move, target: row("Foto.jpg"), dropTarget: toTerminal, context: finder).code == .sensitiveApp)
    }

    @Test("a drag judged without a drop target (old entry point, or nil) confirms in both profiles")
    func missingDropTarget() async {
        for profile in SafetyProfile.allCases {
            let old = await gate(profile, SpyScorer(0)).decide(Self.move, target: row("Fattura.pdf"), context: finder)
            #expect(old.code == .dropTargetMissing, "\(profile)")
            let explicit = await gate(profile, SpyScorer(0)).decide(Self.move, target: row("Fattura.pdf"), dropTarget: nil, context: finder)
            #expect(explicit.code == .dropTargetMissing)
            let verdict = await gate(profile).evaluate(Self.move, target: row("Fattura.pdf"), context: finder)
            if case .confirm = verdict {} else { Issue.record("\(profile): \(verdict)") }
        }
    }

    @Test("relaxed: a caution word at either end sends the drag to the decider")
    func cautionGoesToDecider() async {
        let spy = SpyScorer(0.9)
        let decision = await gate(.relaxed, spy).decide(Self.move, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: row("Ripristina")), context: finder)
        #expect(decision.code == .deciderRisk)
        #expect(spy.calls == 1)
    }

    @Test("the drop target is ignored for other actions; the two-target entry point equals the old one for them")
    func otherActionsIgnoreDrop() async {
        let drop = GateDropTarget(element: element(9, "Cestino", role: "AXDockItem"), appName: dock.app, bundleID: dock.bundleID)
        for action in [Action.clickPoint(x: 1, y: 1), .press(1), .pointerClick(x: 1, y: 1, button: .right, count: 1, modifiers: []), .movePointer(x: 1, y: 1)] {
            for profile in SafetyProfile.allCases {
                let old = await gate(profile, SpyScorer(0)).decide(action, target: element(1, "Voce"), context: notes)
                let new = await gate(profile, SpyScorer(0)).decide(action, target: element(1, "Voce"), dropTarget: drop, context: notes)
                #expect(old == new, "\(action) \(profile)")
            }
        }
        #expect(await gate(.strict).evaluate(.press(1), target: element(1, "Voce"), dropTarget: drop, context: notes) == .allow)
    }
}

// MARK: - movePointer

@Suite("Pointer gestures — movePointer in the gate")
struct MovePointerGateTests {
    @Test("never needs confirmation and never asks the decider, whatever is under the pointer")
    func neverConfirms() async {
        let move = Action.movePointer(x: 5, y: 5)
        for profile in SafetyProfile.allCases {
            for target in [nil, element(1, "Elimina"), element(1, "Svuota il cestino"), element(1, "Password", role: "AXSecureTextField", secure: true),
                           element(1, "", role: "AXGroup")] as [UIElement?] {
                for context in [notes, ctx("com.apple.systempreferences"), ctx("com.apple.Terminal", app: "Terminal"), ctx("com.raycast.macos"),
                                ctx(containers: ["Elimina account"]), ctx(window: ["Vuoi eliminare?"])] {
                    let spy = SpyScorer(1)
                    #expect(await gate(profile, spy).decide(move, target: target, context: context) == .allow, "\(profile) \(target?.label ?? "nil") \(context.bundleID)")
                    #expect(spy.calls == 0)
                }
            }
        }
    }

    @Test("excluded apps still deny it, in both profiles")
    func excluded() async {
        for profile in SafetyProfile.allCases {
            #expect(await gate(profile).decide(.movePointer(x: 1, y: 1), target: nil, context: ctx("com.1password.1password")).code == .excludedApp)
            #expect(await gate(profile).decide(.movePointer(x: 1, y: 1), target: nil, context: ctx("local.onlysky.app")).code == .excludedApp)
        }
    }
}

@Suite("Pointer gestures — reason codes")
struct PointerGestureCodeTests {
    @Test("the new reason codes are stable snake_case strings")
    func codes() {
        #expect(GateReasonCode.dropOnTrash.rawValue == "drop_on_trash")
        #expect(GateReasonCode.dropUpload.rawValue == "drop_upload")
        #expect(GateReasonCode.dragUnidentifiedEnd.rawValue == "drag_unidentified_end")
        #expect(GateReasonCode.dropTargetMissing.rawValue == "drop_target_missing")
        #expect(GateReasonCode.alternateClick.rawValue == "alternate_click")
        #expect(GateReasonCode.invalidClickCount.rawValue == "invalid_click_count")
    }
}
