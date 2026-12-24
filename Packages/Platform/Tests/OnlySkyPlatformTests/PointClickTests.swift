// `click x y`: what must be under the cursor right before the button goes down.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private let pid: pid_t = 100

private func control(_ role: String, _ label: String = "", pressable: Bool = true) -> HitElement {
    HitElement(role: role, label: label, pressable: pressable)
}

private func text(_ label: String, pressable: Bool = false) -> HitElement {
    HitElement(role: "AXStaticText", label: label, pressable: pressable)
}

@Suite("PointClickRule")
struct PointClickRuleTests {
    static let mailRow = JudgedRow(role: "AXCell", label: "Luca Rossi Riunione 10:30")
    static let sendButton = JudgedRow(role: "AXButton", label: "Invia")

    func allows(_ hit: PointHit?, row: JudgedRow?, expected: pid_t? = pid) -> Bool {
        PointClickRule.allowsClick(hit: hit, row: row, expectedPID: expected)
    }

    @Test("a hover-revealed unlabeled button inside a labeled cell is refused")
    func hoverButtonInCell() {
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton")])), row: Self.mailRow))
    }

    @Test("so is the icon inside that button, even if the icon itself is not actionable")
    func iconOfHoverButton() {
        let below = [HitElement(role: "AXImage", label: "", pressable: false), control("AXButton")]
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: below)), row: Self.mailRow))
    }

    @Test("the judged button itself is clicked")
    func sameButton() {
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [])), row: Self.sendButton))
    }

    @Test("static text inside the judged button is clicked")
    func textInsideButton() {
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Invia")])), row: Self.sendButton))
    }

    @Test("inside a leaf control, plain content is fine and a different nested control is not", arguments: [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuBarItem", "AXPopUpButton",
        "AXMenuButton", "AXTab", "AXSlider", "AXDisclosureTriangle",
        "AXTextField", "AXTextArea", "AXSecureTextField", "AXComboBox", "AXSearchField",
    ])
    func leafControls(role: String) {
        let row = JudgedRow(role: role, label: "X")
        let plain = HitElement(role: "AXImage", label: "", pressable: false)
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [plain, HitElement(role: "AXGroup", label: "", pressable: false)])), row: row))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton", "Altro")])), row: row))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [plain, control("AXButton")])), row: row))
    }

    // MARK: Nested controls inside a leaf row

    @Test("a web card (link) wrapping an unlabeled icon button: refused on the button and on its icon")
    func cardWithIconButton() {
        let card = JudgedRow(role: "AXLink", label: "Le novità di macOS")
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton")])), row: card))
        let icon = HitElement(role: "AXImage", label: "", pressable: true)
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [icon, control("AXButton")])), row: card))
    }

    @Test("a rich-text area with a × button inside: the button is refused, the text is not")
    func richTextWithCloseButton() {
        let body = JudgedRow(role: "AXTextArea", label: "Corpo del messaggio")
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton", "×")])), row: body))
        // The text inside a field is its content, not its label: clickable even when web content makes it pressable.
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Ciao Luca, ci vediamo domani", pressable: true)])), row: body))
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [])), row: body))
    }

    @Test("a link whose inner text is part of its label is clicked")
    func linkText() {
        let link = JudgedRow(role: "AXLink", label: "Leggi l'articolo completo")
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Leggi l'articolo completo", pressable: true)])), row: link))
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("l'articolo completo", pressable: true)])), row: link))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [text("Elimina", pressable: true)])), row: link))
    }

    @Test("a button containing an image is clicked; an unlabeled pressable image inside a link is not")
    func imageInsideButton() {
        let send = JudgedRow(role: "AXButton", label: "Invia")
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [HitElement(role: "AXImage", label: "", pressable: false)])), row: send))
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [HitElement(role: "AXImage", label: "Invia", pressable: true)])), row: send))
        // Cannot tell an inherited AXPress from the image's own click handler: refused.
        let logo = JudgedRow(role: "AXLink", label: "Pagina iniziale")
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [HitElement(role: "AXImage", label: "", pressable: true)])), row: logo))
    }

    @Test("a tab with a close button: the close button is refused, the tab's title is clicked")
    func tabWithCloseButton() {
        let tab = JudgedRow(role: "AXRadioButton", label: "Documento.txt")
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton", "Chiudi scheda")])), row: tab))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton")])), row: tab))
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Documento.txt")])), row: tab))
    }

    @Test("an inner control with the row's own label is clicked")
    func innerControlSameLabel() {
        let link = JudgedRow(role: "AXLink", label: "Apri")
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Apri"), control("AXButton", "Apri")])), row: link))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton")])), row: JudgedRow(role: "AXLink", label: "")))
    }

    @Test("a snapshot cut short: the judged row is a large leaf, the real target a smaller control missing from the table → refused")
    func truncatedSnapshot() {
        let card = JudgedRow(role: "AXLink", label: "Le novità di macOS")
        let below = [text("Elimina", pressable: true), control("AXButton", "Elimina")]
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: below)), row: card))
    }

    @Test("another app's window over the point is refused, with or without a judged row")
    func otherApp() {
        #expect(!allows(PointHit(pid: 200, relation: .inside(below: [])), row: Self.sendButton))
        #expect(!allows(PointHit(pid: 200, relation: .outside), row: nil))
    }

    @Test("no judged row (the session asked the user): only the process is checked")
    func noJudgedRow() {
        #expect(allows(PointHit(pid: pid, relation: .outside), row: nil))
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton")])), row: nil))
    }

    @Test("a failed hit-test, or an unknown frontmost process, is refused")
    func failures() {
        #expect(!allows(nil, row: Self.sendButton))
        #expect(!allows(nil, row: nil))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [])), row: Self.sendButton, expected: nil))
    }

    @Test("an element of the same app outside the judged row is refused")
    func outsideRow() {
        #expect(!allows(PointHit(pid: pid, relation: .outside), row: Self.sendButton))
        #expect(!allows(PointHit(pid: pid, relation: .outside), row: Self.mailRow))
    }

    @Test("non-actionable content of a cell is clicked")
    func plainContent() {
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Luca Rossi")])), row: Self.mailRow))
        let image = HitElement(role: "AXImage", label: "", pressable: false)
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [image, HitElement(role: "AXGroup", label: "", pressable: false)])), row: Self.mailRow))
    }

    @Test("a control inside a cell is clicked only if its label is the row's label (never when both are empty)")
    func sameLabelControl() {
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton", "Luca Rossi Riunione 10:30")])), row: Self.mailRow))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton", "Elimina")])), row: Self.mailRow))
        let unlabeledRow = JudgedRow(role: "AXCell", label: "")
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXButton")])), row: unlabeledRow))
    }

    @Test("an element with AXPress counts as a control even with a container role")
    func pressableGroup() {
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [control("AXGroup", "Archivia")])), row: Self.mailRow))
    }

    @Test("pressable text (web content inheriting the row's click handler) is fine only if it is part of the row's label")
    func pressableText() {
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("Luca Rossi", pressable: true)])), row: Self.mailRow))
        #expect(allows(PointHit(pid: pid, relation: .inside(below: [text("10:30", pressable: true)])), row: Self.mailRow))
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [text("Archivia", pressable: true)])), row: Self.mailRow))
        // Whole words only: "Ross" is not part of "Luca Rossi …".
        #expect(!allows(PointHit(pid: pid, relation: .inside(below: [text("Ross", pressable: true)])), row: Self.mailRow))
    }

    @Test("the judged row is the smallest element containing the point, the first one on a tie (as Kit picks it)")
    func judgedRow() {
        func element(_ id: Int, _ frame: CGRect) -> UIElement {
            UIElement(id: id, role: "AXButton", label: "\(id)", value: nil, frame: frame, enabled: true, focused: false, secure: false)
        }
        let window = element(1, rect(0, 0, 800, 600))
        let cell = element(2, rect(10, 10, 200, 40))
        let twin = element(3, rect(10, 10, 200, 40))
        let snapshot = UISnapshot(appName: "A", bundleID: "a", windowTitle: nil, elements: [window, cell, twin], takenAt: Date())
        #expect(PointClickRule.judgedRow(at: CGPoint(x: 20, y: 20), in: snapshot)?.id == 2)
        #expect(PointClickRule.judgedRow(at: CGPoint(x: 500, y: 500), in: snapshot)?.id == 1)
        #expect(PointClickRule.judgedRow(at: CGPoint(x: 900, y: 500), in: snapshot) == nil)
    }
}

@Suite("RowPath")
struct RowPathTests {
    final class Node {
        let parent: Node?
        let info: HitElement?
        init(_ parent: Node? = nil, _ info: HitElement? = HitElement(role: "AXGroup", label: "", pressable: false)) {
            self.parent = parent
            self.info = info
        }
    }

    func walk(_ hit: Node, _ row: Node, maxLevels: Int = TargetAncestry.maxLevels) -> RowRelation? {
        RowPath.relation(of: hit, to: row, maxLevels: maxLevels, parent: { $0.parent }, same: { $0 === $1 }, describe: { $0.info })
    }

    @Test("the hit element and its ancestors below the row are listed, hit first; the row itself gives an empty list")
    func inside() {
        let row = Node(Node())
        let button = Node(row, control("AXButton"))
        let icon = Node(button, HitElement(role: "AXImage", label: "", pressable: false))
        #expect(walk(icon, row) == .inside(below: [HitElement(role: "AXImage", label: "", pressable: false), control("AXButton")]))
        #expect(walk(row, row) == .inside(below: []))
    }

    @Test("an element outside the row, or beyond the bound, is outside")
    func outside() {
        let window = Node()
        let row = Node(window)
        #expect(walk(Node(window), row) == .outside)
        #expect(walk(window, row) == .outside)
        var deep = Node(row)
        for _ in 0..<5 { deep = Node(deep) }
        #expect(walk(deep, row, maxLevels: 6) != .outside)
        #expect(walk(deep, row, maxLevels: 5) == .outside)
    }

    @Test("an element below the row that cannot be read makes the whole hit-test fail")
    func unreadable() {
        let row = Node()
        let broken = Node(row, nil)
        #expect(walk(Node(broken), row) == nil)
    }
}

@Suite("ActionPerformer click x y")
struct ActionPerformerPointClickTests {
    // A mail row (cell) with a "Invia" button elsewhere; the cell's id is the smallest containing (300, 115).
    static let send = UIElement(id: 1, role: "AXButton", label: "Invia", value: nil,
                                frame: rect(100, 100, 80, 30), enabled: true, focused: false, secure: false)
    static let mail = UIElement(id: 2, role: "AXCell", label: "Luca Rossi Riunione 10:30", value: nil,
                                frame: rect(200, 100, 400, 30), enabled: true, focused: false, secure: false)
    static let list = UIElement(id: 3, role: "AXCell", label: "Elenco", value: nil,
                                frame: rect(200, 100, 400, 300), enabled: true, focused: false, secure: false)
    static let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: "Finestra",
                                     elements: [send, mail, list], takenAt: Date(timeIntervalSince1970: 1000))
    static let onButton = Action.clickPoint(x: 140, y: 115)
    static let onMail = Action.clickPoint(x: 300, y: 115)
    static let nowhere = Action.clickPoint(x: 700, y: 500)

    let env: FakeActorEnvironment
    let performer: ActionPerformer

    init() {
        let env = FakeActorEnvironment()
        for element in Self.snapshot.elements {
            env.targets[element.id] = FakeTarget(from: element)
        }
        self.env = env
        self.performer = ActionPerformer(environment: env)
    }

    func perform(_ action: Action, snapshot: UISnapshot? = ActionPerformerPointClickTests.snapshot) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot)
    }

    @Test("hit-test before moving and again after the hover pause, judged against the smallest containing row")
    func checksAroundHover() async {
        let env = self.env
        var seen: [(moves: Int, sleeps: Int, clicks: Int)] = []
        env.pointHit = { _, _ in
            seen.append((env.moves.count, env.sleeps.count, env.clicks.count))
            return PointHit(pid: 100, relation: .inside(below: [text("Invia")]))
        }
        #expect(await perform(Self.onButton) == .ok)
        let point = CGPoint(x: 140, y: 115)
        #expect(env.pointChecks.map(\.point) == [point, point])
        #expect(env.pointChecks.allSatisfy { $0.row === env.targets[1] })
        // Second check after the move and the pause, both before the click.
        #expect(seen.map(\.moves) == [0, 1])
        #expect(seen.map(\.sleeps) == [0, 1])
        #expect(seen.map(\.clicks) == [0, 0])
        #expect(env.mouse == [.move(point), .click(point)])
    }

    @Test("a hover-revealed unlabeled button inside the labeled cell: the cursor moved, nothing is clicked")
    func hoverRevealedButton() async {
        let env = self.env
        env.pointHit = { _, _ in
            env.moves.isEmpty
                ? PointHit(pid: 100, relation: .inside(below: [text("Luca Rossi")]))
                : PointHit(pid: 100, relation: .inside(below: [control("AXButton")]))
        }
        #expect(await perform(Self.onMail) == .staleTarget)
        #expect(env.pointChecks.first?.row === env.targets[2])
        #expect(env.moves == [CGPoint(x: 300, y: 115)])
        #expect(env.clicks.isEmpty)
    }

    @Test("another app's window over the point: refused before the cursor moves")
    func otherAppOnTop() async {
        env.pointHit = { _, _ in PointHit(pid: 200, relation: .outside) }
        #expect(await perform(Self.onButton) == .staleTarget)
        #expect(await perform(Self.nowhere) == .staleTarget)
        #expect(env.mouse.isEmpty)
    }

    @Test("a hit-test that fails (AX error or timeout) is stale, with no mouse events")
    func hitTestFails() async {
        env.pointHit = { _, _ in nil }
        #expect(await perform(Self.onButton) == .staleTarget)
        #expect(env.mouse.isEmpty)
    }

    @Test("a hit-test that fails only after hovering: nothing is clicked")
    func hitTestFailsAfterHover() async {
        let env = self.env
        env.pointHit = { _, _ in env.moves.isEmpty ? PointHit(pid: 100, relation: .inside(below: [])) : nil }
        #expect(await perform(Self.onButton) == .staleTarget)
        #expect(env.clicks.isEmpty)
    }

    @Test("no snapshot element contains the point: any element of the snapshot's process is clicked")
    func noJudgedRow() async {
        env.pointHit = { _, row in PointHit(pid: 100, relation: row == nil ? .outside : .inside(below: [])) }
        #expect(await perform(Self.nowhere) == .ok)
        #expect(env.pointChecks.allSatisfy { $0.row == nil })
        #expect(env.clicks == [CGPoint(x: 700, y: 500)])
    }

    @Test("the judged row must still be the one in the table (re-read: role, label, 40 pt), or it is stale before moving")
    func judgedRowChanged() async {
        env.targets[1]!.observed = ObservedElement(role: "AXButton", label: "Elimina", frame: Self.send.frame, secure: false)
        #expect(await perform(Self.onButton) == .staleTarget)
        env.targets[2] = nil
        #expect(await perform(Self.onMail) == .staleTarget)
        #expect(env.mouse.isEmpty)
        #expect(env.pointChecks.isEmpty)
    }

    @Test("a snapshot cut short: a big card is the judged row, its delete button never made the table → refused before moving")
    func truncatedSnapshotCard() async {
        let card = UIElement(id: 1, role: "AXLink", label: "Le novità di macOS", value: nil,
                             frame: rect(100, 100, 500, 300), enabled: true, focused: false, secure: false)
        let truncated = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: "Finestra",
                                   elements: [card], takenAt: Date(timeIntervalSince1970: 1000))
        env.targets[1] = FakeTarget(from: card)
        env.pointHit = { _, _ in PointHit(pid: 100, relation: .inside(below: [text("Elimina", pressable: true), control("AXButton", "Elimina")])) }
        #expect(await perform(.clickPoint(x: 560, y: 120), snapshot: truncated) == .staleTarget)
        #expect(env.pointChecks.first?.row === env.targets[1])
        #expect(env.mouse.isEmpty)
    }

    @Test("a snapshot the registry does not know: the hit must belong to the live frontmost process")
    func unknownSnapshotPID() async {
        env.snapshotPIDValue = nil
        env.frontmost = FrontmostApp(name: "Esempio", bundleID: "com.example.app", pid: 555)
        env.pointHit = { _, _ in PointHit(pid: 555, relation: .inside(below: [])) }
        #expect(await perform(Self.onButton) == .ok)
        env.pointHit = { _, _ in PointHit(pid: 100, relation: .inside(below: [])) }
        #expect(await perform(Self.onButton) == .staleTarget)
        #expect(env.clicks.count == 1)
    }

    @Test("without a snapshot, the hit must belong to the live frontmost process")
    func noSnapshot() async {
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200)
        env.pointHit = { _, _ in PointHit(pid: 200, relation: .outside) }
        #expect(await perform(Self.onButton, snapshot: nil) == .ok)
        env.pointHit = { _, _ in PointHit(pid: 300, relation: .outside) }
        #expect(await perform(Self.onButton, snapshot: nil) == .staleTarget)
        env.frontmost = nil
        #expect(await perform(Self.onButton, snapshot: nil) == .staleTarget)
        #expect(env.clicks.count == 1)
    }
}
