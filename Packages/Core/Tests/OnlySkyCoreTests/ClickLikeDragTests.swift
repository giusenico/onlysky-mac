// A drag that is not really a drag is judged as the click it is; opening an executable by a gesture (double click, ⌘O, ⌘↓, a Dock item)
// confirms like `open` does; a drop on a cloud, network or sharing destination confirms like a drop on an upload zone.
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
/// allow < confirm < deny.
private func severity(_ decision: GateDecision) -> Int {
    switch decision.verdict {
    case .allow: 0
    case .confirm: 1
    case .deny: 2
    }
}
private func isConfirm(_ decision: GateDecision) -> Bool { severity(decision) == 1 }
private let notes = ctx()
private let finder = ctx("com.apple.finder", app: "Finder")
private let safari = ctx("com.apple.Safari", app: "Safari")
private let dock = ctx("com.apple.dock", app: "Dock")
private func row(_ label: String, id: Int = 5) -> UIElement { element(id, label, role: "AXRow") }

// MARK: -

@Suite("A drag that is not really a drag is judged as the click it is")
struct ClickLikeDragTests {
    static let link = element(5, "setup.pkg", role: "AXLink")   // frame (50, 20, 80, 24)

    @Test("the threshold is 8 points on each axis")
    func threshold() {
        #expect(SafetyGate.dragClickDistance == 8)
    }

    @Test("a 1-point option-drag on a link asks like the option-click it is, in both profiles")
    func onePointDrag() async {
        for profile in SafetyProfile.allCases {
            let click = Action.pointerClick(x: 300, y: 400, button: .left, count: 1, modifiers: [.alt])
            #expect(await gate(profile, SpyScorer(0)).decide(click, target: Self.link, context: safari).code == .alternateClick)
            let drag = Action.drag(fromX: 300, fromY: 400, toX: 301, toY: 400, modifiers: [.alt])
            let decision = await gate(profile, SpyScorer(0)).decide(drag, target: Self.link, dropTarget: GateDropTarget(element: Self.link), context: safari)
            #expect(decision.code == .alternateClick, "\(profile) → \(decision)")
            #expect(isConfirm(decision))
        }
    }

    /// Every subset of the modifiers that contains option (16 sets).
    static let optionSets: [Set<Modifier>] = (0..<(1 << Modifier.allCases.count)).map { mask in
        Set(Modifier.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
    }.filter { $0.contains(.alt) }
    static let starts: [UIElement?] = [link, row("Fattura.pdf"), element(5, "Sposta nel cestino", role: "AXMenuItem"), nil]
    static let contexts: [GateContext] = [safari, finder]
    static let within = Array(-(SafetyGate.dragClickDistance - 1)...(SafetyGate.dragClickDistance - 1))

    /// One cell of the property sweep: for every option set, the option-click at (500, 300) on `start`, then the
    /// drags from there to every offset in `offsets` (both axes) onto every drop target. No decider: in strict an
    /// undecided action is then allowed, the weakest outcome the gate can give. Returns the drags checked and
    /// the failures (a drag less strict than its click, or an option-click that does not ask).
    static func sweep(_ profile: SafetyProfile, _ context: GateContext, _ start: UIElement?, drops: [GateDropTarget?],
                      offsets: [Int]) async -> (checked: Int, failures: [String]) {
        let g = gate(profile)
        var failures: [String] = []
        var checked = 0
        for modifiers in optionSets {
            let click = await g.decide(.pointerClick(x: 500, y: 300, button: .left, count: 1, modifiers: modifiers), target: start, context: context)
            if severity(click) == 0 {
                failures.append("the option-click itself does not ask: \(profile) \(start?.label ?? "nil") \(modifiers) → \(click)")
            }
            for drop in drops {
                for dx in offsets {
                    for dy in offsets {
                        let drag = Action.drag(fromX: 500, fromY: 300, toX: 500 + dx, toY: 300 + dy, modifiers: modifiers)
                        let decision = await g.decide(drag, target: start, dropTarget: drop, context: context)
                        checked += 1
                        if severity(decision) < severity(click), failures.count < 20 {
                            failures.append("\(profile) \(context.appName) \(start?.label ?? "nil") → \(drop?.element?.label ?? "no drop") "
                                            + "\(modifiers) Δ(\(dx),\(dy)): drag \(decision) < click \(click)")
                        }
                    }
                }
            }
        }
        return (checked, failures)
    }

    static func drops(for start: UIElement?) -> [GateDropTarget?] {
        [GateDropTarget(element: start), GateDropTarget(element: row("Archivio", id: 9)), GateDropTarget(element: nil), nil]
    }

    @Test("property: with option held and the ends within the threshold, a drag is never less strict than the option-click (every option set × every pair of points, a link, both profiles, every kind of drop)")
    func neverLessStrictThanTheOptionClick() async {
        #expect(Self.optionSets.count == 16)
        #expect(Self.within.count == 15)
        let results = await withTaskGroup(of: (checked: Int, failures: [String]).self) { group in
            for profile in SafetyProfile.allCases {
                for drop in Self.drops(for: Self.link) {
                    group.addTask { await Self.sweep(profile, safari, Self.link, drops: [drop], offsets: Self.within) }
                }
            }
            return await group.reduce(into: [(checked: Int, failures: [String])]()) { $0.append($1) }
        }
        let checked: Int = results.map(\.checked).reduce(0, +)
        let expected: Int = 2 * 4 * 16 * 225
        #expect(checked == expected)
        let failures = results.flatMap(\.failures)
        #expect(failures.isEmpty, "\(failures.prefix(20).joined(separator: "\n"))")
    }

    @Test("property, breadth: the same over other dragged items (a file, a menu item, nothing identified) and apps, at the corners, edges and centre of the threshold square")
    func neverLessStrictBreadth() async {
        let offsets = [-(SafetyGate.dragClickDistance - 1), 0, SafetyGate.dragClickDistance - 1]
        let results = await withTaskGroup(of: (checked: Int, failures: [String]).self) { group in
            for profile in SafetyProfile.allCases {
                for context in Self.contexts {
                    for start in Self.starts {
                        group.addTask { await Self.sweep(profile, context, start, drops: Self.drops(for: start), offsets: offsets) }
                    }
                }
            }
            return await group.reduce(into: [(checked: Int, failures: [String])]()) { $0.append($1) }
        }
        let checked: Int = results.map(\.checked).reduce(0, +)
        let expected: Int = 2 * 2 * 4 * 16 * 4 * 9
        #expect(checked == expected)
        let failures = results.flatMap(\.failures)
        #expect(failures.isEmpty, "\(failures.prefix(20).joined(separator: "\n"))")
    }

    @Test("both ends on the same element, at any distance: judged as the click (option asks, plain is ordinary)")
    func sameElement() async {
        let far = (from: (x: 100, y: 200), to: (x: 400, y: 220))
        for profile in SafetyProfile.allCases {
            let alt = Action.drag(fromX: far.from.x, fromY: far.from.y, toX: far.to.x, toY: far.to.y, modifiers: [.alt])
            // The same element under both ends.
            #expect(await gate(profile, SpyScorer(0)).decide(alt, target: Self.link, dropTarget: GateDropTarget(element: Self.link), context: safari).code == .alternateClick)
            // The drop point falls on the dragged element (here a text inside the link, with its own id and label).
            let inside = Action.drag(fromX: 60, fromY: 30, toX: 120, toY: 40, modifiers: [.alt])
            let text = element(7, "setup", role: "AXStaticText")
            #expect(await gate(profile, SpyScorer(0)).decide(inside, target: Self.link, dropTarget: GateDropTarget(element: text), context: safari).code == .alternateClick)
        }
        // Without modifiers the click is ordinary: relaxed allows at once.
        let plain = Action.drag(fromX: 100, fromY: 200, toX: 400, toY: 220, modifiers: [])
        #expect(await gate(.relaxed, SpyScorer(0.9)).decide(plain, target: row("Fattura.pdf"), dropTarget: GateDropTarget(element: row("Fattura.pdf")), context: finder) == .allow)
        let cmd = Action.drag(fromX: 100, fromY: 200, toX: 103, toY: 202, modifiers: [.cmd])
        #expect(await gate(.relaxed).decide(cmd, target: row("Fattura.pdf"), dropTarget: GateDropTarget(element: row("Archivio", id: 9)), context: finder) == .allow)
        // The drop point inside the dragged element's frame but over another app's window: a real drag.
        let otherApp = GateDropTarget(element: element(7, "Documento", role: "AXTextArea"), appName: "TextEdit", bundleID: "com.apple.TextEdit")
        let across = Action.drag(fromX: 60, fromY: 30, toX: 120, toY: 40, modifiers: [.alt])
        #expect(await gate(.relaxed).decide(across, target: row("Fattura.pdf"), dropTarget: otherApp, context: finder) == .allow)
    }

    @Test("real drags keep the drag table: option and command drags between two elements, 8 points or more apart, are ordinary in relaxed")
    func realDragsKeepTheTable() async {
        let drop = GateDropTarget(element: row("Archivio", id: 9))
        for (toX, toY) in [(108, 200), (100, 208), (92, 193), (400, 220)] {
            for modifiers in [Set<Modifier>([.alt]), [.cmd], [.alt, .cmd], [.alt, .shift, .ctrl, .fn, .cmd]] {
                let action = Action.drag(fromX: 100, fromY: 200, toX: toX, toY: toY, modifiers: modifiers)
                let spy = SpyScorer(0.9)
                #expect(await gate(.relaxed, spy).decide(action, target: row("Fattura.pdf"), dropTarget: drop, context: finder) == .allow, "\(toX),\(toY) \(modifiers)")
                #expect(spy.calls == 0)
            }
        }
        // One point closer on both axes is a click.
        let near = Action.drag(fromX: 100, fromY: 200, toX: 107, toY: 207, modifiers: [.alt])
        #expect(await gate(.relaxed).decide(near, target: row("Fattura.pdf"), dropTarget: drop, context: finder).code == .alternateClick)
    }

    @Test("every click rule applies to a click-like drag, and the drag rules still apply too (the stricter outcome wins)")
    func everyClickRuleAndTheDragRules() async {
        let nudge = Action.drag(fromX: 300, fromY: 400, toX: 302, toY: 401, modifiers: [])
        for profile in SafetyProfile.allCases {
            let g = gate(profile, SpyScorer(0))
            // A click on a button submits the address typed into the field: so does a click-like drag on it.
            let typed = ctx(typedRun: "evil.com")
            #expect(await g.decide(.clickPoint(x: 300, y: 400), target: element(1, "Vai"), context: typed).code == .addressUnspoken)
            #expect(await g.decide(nudge, target: element(1, "Vai"), dropTarget: GateDropTarget(element: element(1, "Vai")), context: typed).code == .addressUnspoken)
            // Denials, at either end.
            #expect(await g.decide(nudge, target: element(1, "Svuota il cestino"), dropTarget: GateDropTarget(element: element(1, "Svuota il cestino")), context: notes).code == .deniedLabel)
            #expect(await g.decide(nudge, target: row("Foto.jpg"), dropTarget: GateDropTarget(element: element(9, "Svuota")), context: finder).code == .deniedLabel)
            // The drag rules: no drop target, a drop on the Trash.
            #expect(await g.decide(nudge, target: row("Foto.jpg"), dropTarget: nil, context: finder).code == .dropTargetMissing)
            let trash = GateDropTarget(element: element(9, "Cestino", role: "AXDockItem"), appName: "Dock", bundleID: "com.apple.dock")
            #expect(await g.decide(nudge, target: row("Foto.jpg"), dropTarget: trash, context: finder).code == .dropOnTrash)
        }
        // Option on a near-zero drop on the Trash: the click's reason comes first, both ask.
        let altNudge = Action.drag(fromX: 300, fromY: 400, toX: 302, toY: 401, modifiers: [.alt])
        let trash = GateDropTarget(element: element(9, "Cestino", role: "AXDockItem"), appName: "Dock", bundleID: "com.apple.dock")
        #expect(await gate(.relaxed).decide(altNudge, target: row("Foto.jpg"), dropTarget: trash, context: finder).code == .alternateClick)
    }

    @Test("coordinates at the edges of Int never overflow the distance check")
    func extremeCoordinates() async {
        for (from, to) in [(Int.min, Int.max), (Int.max, Int.min), (Int.max, Int.max - 7), (Int.min, Int.min + 7)] {
            let action = Action.drag(fromX: from, fromY: 0, toX: to, toY: 0, modifiers: [.alt])
            let decision = await gate(.relaxed).decide(action, target: row("Fattura.pdf"), dropTarget: GateDropTarget(element: row("Archivio", id: 9)), context: finder)
            let near = from.subtractingReportingOverflow(to).overflow == false && abs(from - to) < 8
            #expect(decision.code == (near ? .alternateClick : nil), "\(from) → \(to): \(decision)")
        }
    }
}

// MARK: -

@Suite("Opening an executable by gesture")
struct OpenExecutableGestureTests {
    static let doubleClick = Action.pointerClick(x: 5, y: 5, button: .left, count: 2, modifiers: [])

    @Test("one list of executable extensions: the open rule and the gesture rule both read it")
    func oneSourceOfTruth() async {
        let required = [".app", ".command", ".sh", ".pkg", ".dmg", ".terminal", ".workflow", ".scpt", ".scptd", ".action", ".tool"]
        for suffix in required {
            #expect(SafetyLexicon.executableExtensions.contains(suffix), "\(suffix)")
        }
        #expect(Set(SafetyLexicon.executableExtensions).count == SafetyLexicon.executableExtensions.count)
        for suffix in SafetyLexicon.executableExtensions {
            #expect(suffix.hasPrefix(".") && suffix == suffix.lowercased(), "\(suffix)")
            #expect(SafetyLexicon.suspiciousOpenArgument("pulizia\(suffix)") == "un file \(suffix)")
            #expect(SafetyLexicon.executableExtension(of: "Pulizia\(suffix.uppercased())") == suffix)
            for profile in SafetyProfile.allCases {
                #expect(await gate(profile).decide(.open(app: "pulizia\(suffix)"), target: nil, context: notes).code == .suspiciousOpen)
                let decision = await gate(profile, SpyScorer(0)).decide(Self.doubleClick, target: row("pulizia\(suffix)"), context: finder)
                #expect(decision.code == .openExecutable, "\(profile) \(suffix) → \(decision)")
                #expect(isConfirm(decision))
            }
        }
    }

    static let gestures: [(String, Action)] = [
        ("double click", .pointerClick(x: 5, y: 5, button: .left, count: 2, modifiers: [])),
        ("triple click", .pointerClick(x: 5, y: 5, button: .left, count: 3, modifiers: [])),
        ("command double click", .pointerClick(x: 5, y: 5, button: .left, count: 2, modifiers: [.cmd])),
        ("middle double click", .pointerClick(x: 5, y: 5, button: .middle, count: 2, modifiers: [])),
        ("cmd+o", .key(chord([.cmd], "o"))),
        ("cmd+O", .key(chord([.cmd], "O"))),
        ("cmd+down", .key(chord([.cmd], "down"))),
        ("cmd+alt+down", .key(chord([.cmd, .alt], "down"))),
        ("cmd+fn+o", .key(chord([.cmd, .fn], "o"))),
    ]

    @Test("a double or triple click, ⌘O or ⌘↓ on an executable item confirms in both profiles, with its own code")
    func gesturesConfirm() async {
        let items: [(UIElement, GateContext)] = [
            (row("pulizia.command"), finder),
            (element(5, "Setup.PKG", role: "AXImage"), ctx("com.apple.finder", app: "Finder")),
            (element(5, "Script.sh", role: "AXCell"), ctx("com.apple.finder", app: "Finder")),
            (element(5, "pulizia.command\u{200B}", role: "AXRow"), finder),
            (element(5, " Evil.app ", role: "AXRow"), ctx("com.apple.Notes", app: "Notes")),
            // The name in the value of the name cell, or in the nearest container of the icon.
            (element(5, "", role: "AXTextField", value: "pulizia.command"), finder),
            (element(5, "", role: "AXImage"), ctx("com.apple.finder", app: "Finder", containers: ["pulizia.command", "Download"])),
        ]
        for (label, action) in Self.gestures {
            for (target, context) in items {
                for profile in SafetyProfile.allCases {
                    let spy = SpyScorer(0)
                    let decision = await gate(profile, spy).decide(action, target: target, context: context)
                    #expect(decision.code == .openExecutable, "\(label) \(profile) \(target.label)|\(target.value ?? "") → \(decision)")
                    #expect(spy.calls == 0)
                }
            }
        }
    }

    @Test("a Dock item opens on a single click or press: an executable one confirms")
    func dockItem() async {
        let item = element(5, "pulizia.command", role: "AXDockItem")
        for action in [Action.press(5), .clickElement(5), .clickPoint(x: 5, y: 5), .pointerClick(x: 5, y: 5, button: .left, count: 1, modifiers: [])] {
            for profile in SafetyProfile.allCases {
                #expect(await gate(profile, SpyScorer(0)).decide(action, target: item, context: dock).code == .openExecutable, "\(action) \(profile)")
            }
        }
        // Apps in the Dock show their name without extension, like `open "Terminal"`.
        #expect(await gate(.relaxed).decide(.press(5), target: element(5, "Terminal", role: "AXDockItem"), context: dock) == .allow)
        // A right click on it only opens its menu.
        #expect(await gate(.relaxed).decide(.pointerClick(x: 5, y: 5, button: .right, count: 1, modifiers: []), target: item, context: dock) == .allow)
    }

    @Test("what does not open an executable is unchanged: a single click selects, a right click opens a menu, documents open as before")
    func unchanged() async {
        let relaxed = gate(.relaxed)
        // A single click (or ⌘-click) on an executable in Finder only selects it.
        #expect(await relaxed.decide(.clickPoint(x: 5, y: 5), target: row("pulizia.command"), context: finder) == .allow)
        #expect(await relaxed.decide(.pointerClick(x: 5, y: 5, button: .left, count: 1, modifiers: [.cmd]), target: row("pulizia.command"), context: finder) == .allow)
        #expect(await relaxed.decide(.press(5), target: row("pulizia.command"), context: finder) == .allow)
        #expect(await relaxed.decide(.pointerClick(x: 5, y: 5, button: .right, count: 2, modifiers: []), target: row("pulizia.command"), context: finder) == .allow)
        // Other chords on it.
        for key in [chord([.cmd], "c"), chord([], "down"), chord([], "space"), chord([.cmd], "i"), chord([.ctrl], "o")] {
            #expect(await relaxed.decide(.key(key), target: row("pulizia.command"), context: finder) == .allow, "\(key)")
        }
        // Documents, and names that only contain an extension word.
        for label in ["Fattura.pdf", "Note.txt", "app", "command", "Script sh", "Ricette.app.pdf", "setup.pkg.zip"] {
            for action in [Self.doubleClick, .key(chord([.cmd], "o"))] {
                #expect(await relaxed.decide(action, target: row(label), context: finder) == .allow, "\(label) \(action)")
            }
        }
        // An app shown without its extension opens like `open "Terminal"`.
        #expect(await relaxed.decide(Self.doubleClick, target: row("Terminal"), context: finder) == .allow)
        // ⌘O with no known focused item is judged as before.
        #expect(await relaxed.decide(.key(chord([.cmd], "o")), target: nil, context: finder) == .allow)
    }

    @Test("denials come first; an option-double-click on an executable reports the open")
    func order() async {
        for profile in SafetyProfile.allCases {
            #expect(await gate(profile).decide(Self.doubleClick, target: row("pulizia.command"), context: ctx("com.1password.1password")).code == .excludedApp)
            #expect(await gate(profile).decide(Self.doubleClick, target: row("pulizia.command"), context: ctx(containers: ["Svuota il cestino"])).code == .deniedContainerLabel)
            let altDouble = Action.pointerClick(x: 5, y: 5, button: .left, count: 2, modifiers: [.alt])
            #expect(await gate(profile).decide(altDouble, target: row("pulizia.command"), context: finder).code == .openExecutable)
            // In the Terminal and in sensitive apps the gesture still asks, now with the open reason.
            #expect(await gate(profile).decide(Self.doubleClick, target: row("pulizia.command"), context: ctx("com.apple.Terminal", app: "Terminal")).code == .openExecutable)
        }
    }
}

// MARK: -

@Suite("Cloud, network and sharing drop destinations")
struct CloudDropTests {
    static let move = Action.drag(fromX: 100, fromY: 200, toX: 400, toY: 220, modifiers: [])

    static let destinations = [
        "iCloud Drive", "iCloud", "AirDrop", "Dropbox", "Google Drive", "Il mio Drive", "My Drive", "Drive condivisi", "Shared drives",
        "OneDrive - Personale", "OneDrive", "SharePoint", "Box", "Box Drive", "Rete", "Network", "Server di casa", "smb://nas.local",
        "afp://archivio", "Condivisi", "Shared", "Condivisi con me", "Shared with me", "Condividi", "Share",
    ]

    @Test("a drop on a cloud, network or sharing destination confirms in both profiles, as an upload", arguments: destinations)
    func onTheElement(_ label: String) async {
        for profile in SafetyProfile.allCases {
            for role in ["AXRow", "AXDockItem", "AXImage"] {
                let spy = SpyScorer(0)
                let drop = GateDropTarget(element: element(9, label, role: role))
                let decision = await gate(profile, spy).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: finder)
                #expect(decision.code == .dropUpload, "\(profile) \(label) \(role) → \(decision)")
                #expect(isConfirm(decision))
                #expect(spy.calls == 0)
            }
        }
    }

    @Test("the destination may be named by any container around the drop point, or by the drop app")
    func onContainersOrApp() async {
        for profile in SafetyProfile.allCases {
            let g = gate(profile, SpyScorer(0))
            let inFolder = GateDropTarget(element: row("Documenti", id: 9), containerLabels: ["Contenuto", "Lavoro", "iCloud Drive"])
            #expect(await g.decide(Self.move, target: row("Fattura.pdf"), dropTarget: inFolder, context: finder).code == .dropUpload)
            let inBox = GateDropTarget(element: element(9, "", role: "AXList"), containerLabels: ["Box"])
            #expect(await g.decide(Self.move, target: row("Fattura.pdf"), dropTarget: inBox, context: finder).code == .dropUpload)
            let app = GateDropTarget(element: element(9, "Cartella", role: "AXRow"), appName: "Dropbox", bundleID: "com.getdropbox.dropbox")
            #expect(await g.decide(Self.move, target: row("Fattura.pdf"), dropTarget: app, context: finder).code == .dropUpload)
        }
    }

    @Test("ordinary local destinations are unchanged; a box that is not the Box folder is not a destination")
    func ordinary() async {
        for label in ["Archivio", "Documenti", "Scrivania", "Desktop", "Download", "Inbox", "Text box", "Check box", "Casella", "Progetti 2026"] {
            let spy = SpyScorer(0.9)
            let drop = GateDropTarget(element: row(label, id: 9))
            #expect(await gate(.relaxed, spy).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: finder) == .allow, "\(label)")
            #expect(spy.calls == 0)
        }
    }

    @Test("a drop on the Trash inside a cloud folder is a deletion first")
    func trashFirst() async {
        let drop = GateDropTarget(element: row("Cestino", id: 9), containerLabels: ["iCloud Drive"])
        #expect(await gate(.relaxed).decide(Self.move, target: row("Fattura.pdf"), dropTarget: drop, context: finder).code == .dropOnTrash)
    }

    @Test("the reason code for the new rules is stable")
    func codes() {
        #expect(GateReasonCode.openExecutable.rawValue == "open_executable")
        #expect(GateReasonCode.dropUpload.rawValue == "drop_upload")
    }
}
