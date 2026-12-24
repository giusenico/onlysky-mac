// Live hit-test: the element under a point, read live (`SystemActor.liveElement(at:)`), and a point click
// checked against what the gate judged there (`perform(_:snapshot:expectedAtPoint:)`). Fakes only: no
// real Accessibility, no input posted.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

/// A fake AX tree with parent links and pids, for `LiveElementReader`.
private final class FakeTree {
    private var parents: [ObjectIdentifier: FakeAXNode] = [:]
    private var pids: [ObjectIdentifier: pid_t] = [:]

    /// Links `children` under `parent` (in its `children` too) and returns `parent`.
    @discardableResult
    func link(_ parent: FakeAXNode, _ children: FakeAXNode...) -> FakeAXNode {
        for child in children {
            parent.children.append(child)
            parents[ObjectIdentifier(child)] = parent
        }
        return parent
    }

    func setPID(_ pid: pid_t, _ nodes: FakeAXNode...) {
        for node in nodes { pids[ObjectIdentifier(node)] = pid }
    }

    func parent(_ node: FakeAXNode) -> FakeAXNode? { parents[ObjectIdentifier(node)] }
    func pid(_ node: FakeAXNode) -> pid_t? { pids[ObjectIdentifier(node)] ?? FakeActorEnvironment.app.pid }
}

private let ownPID: pid_t = 4242

@Suite("LiveElementReader")
struct LiveElementReaderTests {
    private let tree = FakeTree()

    private func read(
        _ hit: FakeAXNode?,
        frontmost: FrontmostApp? = FakeActorEnvironment.app,
        excluded: Set<String> = []
    ) -> LiveHit {
        LiveElementReader.read(
            hit: hit, at: CGPoint(x: 140, y: 215), pid: tree.pid, parent: tree.parent, frontmost: frontmost, ownPID: ownPID,
            excludedBundleIDs: CaptureExclusion.normalize(excluded)
        )
    }

    @Test("a labelled button under an unlabeled group → the button, id 0, as a table row would show it")
    func buttonUnderGroup() {
        let button = FakeAXNode("AXButton", title: "Invia", frame: rect(100, 200, 80, 30), focused: true)
        let group = FakeAXNode("AXGroup", frame: rect(0, 0, 800, 600))
        tree.link(group, button)
        #expect(read(button) == .element(UIElement(
            id: 0, role: "AXButton", label: "Invia", value: nil, frame: rect(100, 200, 80, 30),
            enabled: true, focused: true, secure: false
        )))
    }

    @Test("text or an image inside a link or button → the link/button, labelled by its texts as in the table")
    func promotedToControl() {
        let text = FakeAXNode("AXStaticText", value: "Accedi", frame: rect(110, 205, 40, 16))
        let link = FakeAXNode("AXLink", frame: rect(100, 200, 80, 30))
        tree.link(FakeAXNode("AXWebArea", frame: rect(0, 0, 800, 600)), tree.link(link, text))
        #expect(read(text) == .element(UIElement(
            id: 0, role: "AXLink", label: "Accedi", value: nil, frame: rect(100, 200, 80, 30),
            enabled: true, focused: false, secure: false
        )))

        let icon = FakeAXNode("AXImage", frame: rect(305, 205, 20, 20))
        let inner = FakeAXNode("AXGroup", frame: rect(302, 202, 26, 26))
        let close = FakeAXNode("AXButton", desc: "Chiudi", frame: rect(300, 200, 30, 30))
        tree.link(close, tree.link(inner, icon))
        if case .element(let element) = read(icon) {
            #expect(element.role == "AXButton" && element.label == "Chiudi")
        } else {
            Issue.record("expected the button")
        }
    }

    @Test("no control within reach above the hit → the hit itself; the walk stops at the web area")
    func notPromoted() {
        let text = FakeAXNode("AXStaticText", value: "Benvenuto", frame: rect(10, 10, 200, 20))
        let paragraph = FakeAXNode("AXGroup", frame: rect(0, 0, 400, 40))
        let area = FakeAXNode("AXWebArea", frame: rect(0, 0, 800, 600))
        let outerLink = FakeAXNode("AXLink", title: "Tutta la pagina", frame: rect(0, 0, 800, 600))
        tree.link(outerLink, tree.link(area, tree.link(paragraph, text)))
        if case .element(let element) = read(text) {
            #expect(element.role == "AXStaticText" && element.label == "Benvenuto" && element.value == nil)
        } else {
            Issue.record("expected the text")
        }

        let deep = FakeAXNode("AXGroup", frame: rect(0, 0, 10, 10))
        var top = deep
        for _ in 0..<LiveElementReader.maxAncestors {
            let up = FakeAXNode("AXGroup", frame: rect(0, 0, 20, 20))
            tree.link(up, top)
            top = up
        }
        tree.link(FakeAXNode("AXButton", title: "Troppo in alto", frame: rect(0, 0, 30, 30)), top)
        if case .element(let element) = read(deep) {
            #expect(element.role == "AXGroup" && element.label.isEmpty)
        } else {
            Issue.record("expected the group")
        }
    }

    @Test("only the window or the application → bare; no hit or an unreadable element → unavailable")
    func bareAndUnavailable() {
        #expect(read(FakeAXNode("AXWindow", title: "Documento", frame: rect(0, 0, 800, 600))) == .bare)
        #expect(read(FakeAXNode("AXApplication", title: "Esempio")) == .bare)
        #expect(read(nil) == .unavailable)
        let gone = FakeAXNode("AXButton", title: "Invia", frame: rect(0, 0, 10, 10))
        gone.valid = false
        #expect(read(gone) == .unavailable)
    }

    @Test("a search field says what it is in its subrole: the table and the safety rules see it as one")
    func searchField() {
        #expect(ElementRoles.shown("AXTextField", subrole: "AXSearchField") == "AXSearchField")
        #expect(ElementRoles.shown("AXTextField", subrole: "AXSecureTextField") == "AXTextField")
        #expect(ElementRoles.shown("AXTextField", subrole: nil) == "AXTextField")
        #expect(ElementRoles.shown("AXButton", subrole: "AXSearchField") == "AXButton")
    }

    @Test("an element that gives no frame is known all the same: it stands at the point")
    func noFrame() {
        #expect(read(FakeAXNode("AXButton", title: "Senza riquadro")) == .element(UIElement(
            id: 0, role: "AXButton", label: "Senza riquadro", value: nil, frame: CGRect(x: 140, y: 215, width: 1, height: 1),
            enabled: true, focused: false, secure: false
        )))
    }

    @Test("another process at the point (an overlay, OnlySky's own window) → refused")
    func otherProcess() {
        let button = FakeAXNode("AXButton", title: "Invia", frame: rect(0, 0, 80, 30))
        tree.setPID(999, button)
        #expect(read(button) == .refused)
        tree.setPID(ownPID, button)
        #expect(read(button) == .refused)
        // OnlySky itself in front: its own windows are never read.
        #expect(read(button, frontmost: FrontmostApp(name: "OnlySky", bundleID: "local.onlysky.app", pid: ownPID)) == .refused)
        #expect(read(button, frontmost: nil) == .refused)
    }

    @Test("an excluded frontmost app → refused (case-insensitive, helpers included), whatever is under the point")
    func excludedApp() {
        let field = FakeAXNode("AXTextField", value: "segreto", frame: rect(0, 0, 200, 24))
        #expect(read(field, excluded: ["COM.Example.App"]) == .refused)
        #expect(read(field, excluded: ["com.example"]) == .refused)
        #expect(read(FakeAXNode("AXWindow", frame: rect(0, 0, 10, 10)), excluded: ["com.example.app"]) == .refused)
        #expect(field.valueReads == 0)
        if case .element(let element) = read(field, excluded: ["com.example.application"]) {
            #expect(element.value == "segreto")
        } else {
            Issue.record("not excluded: the field is read")
        }
    }

    @Test("a secure field (also reached from its inner text) → secure: true, no value, its value never read")
    func secureField() {
        let password = FakeAXNode("AXTextField", subrole: "AXSecureTextField", placeholder: "Password", value: "hunter2", frame: rect(0, 0, 200, 24))
        let bullets = FakeAXNode("AXStaticText", value: "•••••••", frame: rect(4, 4, 60, 16))
        tree.link(password, bullets)
        for hit in [password, bullets] {
            #expect(read(hit) == .element(UIElement(
                id: 0, role: "AXTextField", label: "Password", value: nil, frame: rect(0, 0, 200, 24),
                enabled: true, focused: false, secure: true
            )))
        }
        #expect(password.valueReads == 0)
        #expect(bullets.valueReads == 0)
    }

    @Test("labels and values cleaned and clipped exactly like table rows")
    func cleaning() {
        let raw = "\u{1B}[31mPaga\u{202E}ora\u{200B}  \n subito" + String(repeating: "x", count: 200)
        let button = FakeAXNode("AXButton", title: raw, frame: rect(0, 0, 80, 30))
        let field = FakeAXNode("AXTextField", title: "Nota", value: "\u{2066}riga\tuno " + String(repeating: "y", count: 300), frame: rect(0, 40, 200, 24))
        guard case .element(let pressed) = read(button), case .element(let typed) = read(field) else {
            Issue.record("expected both elements")
            return
        }
        #expect(pressed.label == ElementText.clip(raw, max: ElementText.maxLabelLength))
        #expect(pressed.label.hasPrefix("Pagaora subito"))
        #expect(pressed.label.count == ElementText.maxLabelLength)
        #expect(typed.value == ElementText.clip(field.value, max: ElementText.maxValueLength))
        #expect(typed.value?.hasPrefix("riga uno y") == true)
    }

    @Test("the same node read for the table and live gives the same role, label and value")
    func sameAsTable() {
        let cell = FakeAXNode("AXCell", frame: rect(200, 100, 400, 30), children: [
            FakeAXNode("AXStaticText", value: "Luca Rossi", frame: rect(210, 105, 80, 20)),
            FakeAXNode("AXStaticText", value: "Riunione 10:30", frame: rect(300, 105, 100, 20)),
        ])
        let window = FakeAXNode("AXWindow", frame: rect(0, 0, 800, 600), children: [cell])
        let row = ElementCollector().collect(root: window, maxElements: 10, deadline: nil, clock: { 0 }).elements.first?.element
        guard case .element(let live) = read(cell), let row else {
            Issue.record("expected the cell in both")
            return
        }
        #expect((live.role, live.label, live.value, live.frame) == (row.role, row.label, row.value, row.frame))
        #expect(live.id == 0)
    }
}

@Suite("A point that Accessibility does not describe")
struct UnreadablePointTests {
    private let button = LiveHit.element(PointExpectationRuleTests.element("AXButton", "Invia"))

    /// The reads in order (the last one goes on), the time each takes, and whose window is on top.
    private func settle(_ reads: [LiveHit], seconds: Double = 0.01, frontOnTop: Bool) -> (hit: LiveHit, reads: Int) {
        var (count, clock) = (0, 0.0)
        let hit = LiveElementReader.settled(
            read: {
                clock += seconds
                defer { count += 1 }
                return reads[min(count, reads.count - 1)]
            },
            pause: { clock += 0.04 }, now: { clock }, frontAppIsOnTop: { frontOnTop }
        )
        return (hit, count)
    }

    @Test("a slow app is asked again; what it answers then counts")
    func again() {
        #expect(settle([.unavailable, button], frontOnTop: false) == (button, 2))
        #expect(settle([button], frontOnTop: true) == (button, 1))
        #expect(settle([.refused], frontOnTop: true) == (.refused, 1))
    }

    @Test("still nothing: in the window of the app in front it is nothing identifiable; under any other window it stays unknown")
    func onTop() {
        #expect(settle([.unavailable], frontOnTop: true) == (.bare, LiveElementReader.maxReads))
        #expect(settle([.unavailable], frontOnTop: false) == (.unavailable, LiveElementReader.maxReads))
    }

    @Test("an app that does not answer at all is not asked for seconds")
    func hung() {
        #expect(settle([.unavailable], seconds: 1, frontOnTop: true) == (.bare, 1))
    }

    @Test("whose window is on top at a point: the Dock's see-through one over the whole screen is not")
    func owner() {
        let (screen, point) = (rect(0, 0, 1512, 982), CGPoint(x: 383, y: 392))
        func window(_ pid: pid_t, _ layer: Int, _ frame: CGRect, alpha: Double = 1) -> ListedWindow {
            ListedWindow(ownerPID: pid, layer: layer, frame: frame, alpha: alpha)
        }
        let (dock, telegram, firefox) = (window(3, ListedWindow.dockLayer, screen), window(10, 0, rect(230, 140, 894, 659)), window(11, 0, rect(0, 33, 1512, 872)))
        func top(_ windows: ListedWindow...) -> pid_t? { ListedWindow.owner(at: point, in: windows, displays: [screen]) }
        #expect(top(window(1, 24, rect(0, 0, 1512, 33)), dock, telegram, firefox) == 10)
        #expect(top(dock, firefox, telegram) == 11)
        #expect(top(window(99, 25, screen), dock, telegram) == 99)         // an overlay of another app
        #expect(top(window(99, 25, screen, alpha: 0), telegram) == 10)
        #expect(top(window(3, ListedWindow.dockLayer, rect(300, 300, 400, 200)), telegram) == 3)
        #expect(top(dock) == nil)
    }
}

private func == (one: (hit: LiveHit, reads: Int), other: (LiveHit, Int)) -> Bool { one.hit == other.0 && one.reads == other.1 }

@Suite("Why an action was refused as changed")
struct StaleReasonTests {
    private static let table = ExpectedPointClickTests.table

    private func reason(_ env: FakeActorEnvironment, _ action: Action, expected: UIElement? = nil, drop: UIElement? = nil) async -> String? {
        let performer = ActionPerformer(environment: env)
        #expect(await performer.perform(action, snapshot: Self.table, expectedAtPoint: expected, expectedAtDrop: drop) == .staleTarget)
        return performer.lastRefusal
    }

    @Test("At a point: another app there, nothing readable, another element (roles only, never the words)")
    func atPoint() async {
        let (env, click) = (FakeActorEnvironment(), Action.clickPoint(x: 140, y: 215))
        env.liveHitAt = { _ in .refused }
        #expect(await reason(env, click) == "point: other-app")
        env.liveHitAt = { _ in .unavailable }
        #expect(await reason(env, click) == "point: unreadable")
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXButton", "Elimina")) }
        #expect(await reason(env, click) == "point: nothing -> AXButton")
        #expect(await reason(env, click, expected: PointExpectationRuleTests.element("AXButton", "Invia")) == "point: AXButton, other label")
        #expect(await reason(env, click, expected: PointExpectationRuleTests.element("AXButton", "Elimina", rect(300, 200, 80, 30))) == "point: AXButton, moved")
        env.liveHitAt = { _ in .bare }
        #expect(await reason(env, click, expected: PointExpectationRuleTests.element("AXRow", "Jan")) == "point: AXRow -> nothing")
    }

    @Test("At either end of a drag, and with another app in front; an action that goes well leaves none")
    func others() async {
        let (env, drag) = (FakeActorEnvironment(), Action.drag(fromX: 140, fromY: 215, toX: 600, toY: 400, modifiers: []))
        env.liveHitAt = { $0.x == 600 ? .refused : .bare }
        #expect(await reason(env, drag) == "drop: other-app")
        env.liveHitAt = { $0.x == 140 ? .unavailable : .bare }
        #expect(await reason(env, drag) == "start: unreadable")
        env.frontmost = FrontmostApp(name: "Altra", bundleID: "com.example.other", pid: 77)
        #expect(await reason(env, .key(KeyChord(modifiers: [], key: "a"))) == "other app in front")
        env.frontmost = FakeActorEnvironment.app
        env.liveHitAt = { _ in .bare }
        let performer = ActionPerformer(environment: env)
        #expect(await performer.perform(.clickPoint(x: 140, y: 215), snapshot: Self.table, expectedAtPoint: nil) == .ok)
        #expect(performer.lastRefusal == nil)
    }
}

@Suite("PointExpectationRule")
struct PointExpectationRuleTests {
    static func element(_ role: String, _ label: String, _ frame: CGRect = rect(100, 200, 80, 30), secure: Bool = false) -> UIElement {
        UIElement(id: 0, role: role, label: label, value: nil, frame: frame, enabled: true, focused: false, secure: secure)
    }

    @Test("with an expectation: same role and label, frame within 40 pt, same secure flag")
    func matching() {
        let expected = Self.element("AXButton", "Invia")
        #expect(PointExpectationRule.allowsClick(live: .element(expected), expected: expected))
        #expect(PointExpectationRule.allowsClick(live: .element(Self.element("AXButton", "Invia", rect(120, 220, 80, 30))), expected: expected))
        #expect(!PointExpectationRule.allowsClick(live: .element(Self.element("AXButton", "Invia", rect(150, 200, 80, 30))), expected: expected))
        #expect(!PointExpectationRule.allowsClick(live: .element(Self.element("AXButton", "Elimina")), expected: expected))
        #expect(!PointExpectationRule.allowsClick(live: .element(Self.element("AXLink", "Invia")), expected: expected))
        #expect(!PointExpectationRule.allowsClick(live: .element(Self.element("AXButton", "Invia", secure: true)), expected: expected))
        #expect(!PointExpectationRule.allowsClick(live: .element(expected), expected: Self.element("AXButton", "Invia", secure: true)))
        for live: LiveHit in [.bare, .refused, .unavailable] {
            #expect(!PointExpectationRule.allowsClick(live: live, expected: expected))
        }
    }

    @Test("without an expectation: only nothing identifiable or a plain unlabeled container", arguments: [
        "AXGroup", "AXWebArea", "AXScrollArea", "AXRow", "AXCell", "AXUnknown",
    ])
    func plainContainers(role: String) {
        #expect(PointExpectationRule.allowsClick(live: .element(Self.element(role, "")), expected: nil))
        #expect(!PointExpectationRule.allowsClick(live: .element(Self.element(role, "Navigazione")), expected: nil))
    }

    @Test("without an expectation: a labelled control, text, a field, a secure element, refused or unavailable → no")
    func nothingExpected() {
        #expect(PointExpectationRule.allowsClick(live: .bare, expected: nil))
        #expect(!PointExpectationRule.allowsClick(live: .refused, expected: nil))
        #expect(!PointExpectationRule.allowsClick(live: .unavailable, expected: nil))
        for live in [
            Self.element("AXLink", "Accedi"), Self.element("AXButton", "Elimina"), Self.element("AXStaticText", "Benvenuto"),
            Self.element("AXTextField", ""), Self.element("AXButton", ""), Self.element("AXGroup", "", secure: true),
        ] {
            #expect(!PointExpectationRule.allowsClick(live: .element(live), expected: nil))
        }
    }
}

@Suite("ActionPerformer click x y against what was judged at the point")
struct ExpectedPointClickTests {
    static let point = CGPoint(x: 140, y: 215)
    static let button = PointExpectationRuleTests.element("AXButton", "Invia")
    static let table = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: "Pagina",
                                  elements: [], takenAt: Date(timeIntervalSince1970: 2000))
    let env = FakeActorEnvironment()
    var performer: ActionPerformer { ActionPerformer(environment: env) }

    func click(expected: UIElement?, snapshot: UISnapshot? = ExpectedPointClickTests.table) async -> ActionOutcome {
        await performer.perform(.clickPoint(x: Int(Self.point.x), y: Int(Self.point.y)), snapshot: snapshot, expectedAtPoint: expected)
    }

    @Test("liveElement returns what the live hit-test identifies, nil otherwise")
    func liveElement() {
        env.liveHitAt = { _ in .element(Self.button) }
        #expect(performer.liveElement(at: Self.point) == Self.button)
        for hit: LiveHit in [.bare, .refused, .unavailable] {
            env.liveHitAt = { _ in hit }
            #expect(performer.liveElement(at: Self.point) == nil)
        }
        #expect(env.liveHitChecks == Array(repeating: Self.point, count: 4))
    }

    @Test("judged a button, the button is still there → checked before moving and after the hover, then clicked")
    func matchingExpectation() async {
        env.liveHitAt = { _ in .element(Self.button) }
        let judged = performer.liveElement(at: Self.point)
        #expect(await click(expected: judged) == .ok)
        #expect(env.clicks == [Self.point])
        #expect(env.liveHitChecks.count == 3) // judge, before moving, after the hover
        #expect(env.pointChecks.isEmpty) // the row-vs-hit-test rule is not used on this path
    }

    @Test("another label there between judge and click → stale, nothing posted")
    func replacedBeforeClick() async {
        env.liveHitAt = { _ in .element(Self.button) }
        let judged = performer.liveElement(at: Self.point)
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXButton", "Elimina")) }
        #expect(await click(expected: judged) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("replaced during the hover → stale, no click")
    func replacedDuringHover() async {
        env.liveHitAt = { _ in .element(Self.button) }
        env.onMove = { [env] in env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXButton", "Elimina")) } }
        #expect(await click(expected: Self.button) == .staleTarget)
        #expect(env.clicks.isEmpty)
    }

    @Test("judged nothing identifiable: a plain container or bare window is clicked; a labelled control is not")
    func nothingJudged() async {
        for live: LiveHit in [.bare, .element(PointExpectationRuleTests.element("AXGroup", "", rect(0, 0, 800, 600))),
                              .element(PointExpectationRuleTests.element("AXWebArea", "", rect(0, 0, 800, 600)))] {
            let env = FakeActorEnvironment()
            env.liveHitAt = { _ in live }
            #expect(await ActionPerformer(environment: env).perform(.clickPoint(x: 140, y: 215), snapshot: Self.table, expectedAtPoint: nil) == .ok)
            #expect(env.clicks == [Self.point])
        }
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXLink", "Accedi")) }
        #expect(await click(expected: nil) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("excluded app, OnlySky's own window or an unreadable point → stale, also when nothing was judged")
    func refusedAndUnavailable() async {
        for live: LiveHit in [.refused, .unavailable] {
            env.liveHitAt = { _ in live }
            #expect(await click(expected: nil) == .staleTarget)
            #expect(await click(expected: Self.button) == .staleTarget)
        }
        #expect(env.sideEffectCount == 0)
    }

    @Test("a secure field where a non-secure element was judged → stale")
    func secureMismatch() async {
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXButton", "Invia", secure: true)) }
        #expect(await click(expected: Self.button) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("existing denies stay: secure input, another app in front, evicted table, no permission, off screen")
    func existingDenies() async {
        env.liveHitAt = { _ in .element(Self.button) }
        env.secureInput = .secureEventInput
        #expect(await click(expected: Self.button) == ActionPerformer.secureEventInputRefusal)
        env.secureInput = .none
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(await click(expected: Self.button) == .staleTarget)
        env.frontmost = FakeActorEnvironment.app
        env.retention = .evicted
        #expect(await click(expected: Self.button) == .staleTarget)
        env.retention = .retained
        env.postingAllowed = false
        #expect(await click(expected: Self.button) == ActionPerformer.noPostingPermission)
        env.postingAllowed = true
        #expect(env.sideEffectCount == 0)
        let offScreen = await performer.perform(.clickPoint(x: 5000, y: 5000), snapshot: Self.table, expectedAtPoint: Self.button)
        #expect(offScreen != .ok)
        #expect(env.sideEffectCount == 0)
    }

    @Test("the front app changing during the hover → stale, no click")
    func frontmostChangesDuringHover() async {
        env.liveHitAt = { _ in .element(Self.button) }
        env.onMove = { [env] in env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200) }
        #expect(await click(expected: Self.button) == .staleTarget)
        #expect(env.clicks.isEmpty)
    }

    @Test("other actions through the overload behave exactly as without an expectation")
    func otherActions() async {
        env.layout = ["s": LayoutKey(code: 1, modifiers: [])]
        env.commandLayout = ["s": LayoutKey(code: 1, modifiers: [])]
        #expect(await performer.perform(.key(KeyChord(modifiers: [.cmd], key: "s")), snapshot: Self.table, expectedAtPoint: Self.button) == .ok)
        #expect(env.liveHitChecks.isEmpty)
        #expect(env.keys.count == 1)
    }

    @Test("the old path keeps the strict row rule: an unlabeled row with a control under it is still stale")
    func strictPathUnchanged() async {
        let group = UIElement(id: 1, role: "AXGroup", label: "", value: nil, frame: rect(0, 0, 800, 600),
                              enabled: true, focused: false, secure: false)
        let table = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil,
                               elements: [group], takenAt: Date(timeIntervalSince1970: 3000))
        env.targets[1] = FakeTarget(from: group)
        env.pointHit = { _, _ in PointHit(pid: FakeActorEnvironment.app.pid, relation: .inside(below: [HitElement(role: "AXLink", label: "Accedi", pressable: true)])) }
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXLink", "Accedi")) }
        #expect(await performer.perform(.clickPoint(x: 140, y: 215), snapshot: table) == .staleTarget)
        let judged = performer.liveElement(at: Self.point)
        #expect(await performer.perform(.clickPoint(x: 140, y: 215), snapshot: table, expectedAtPoint: judged) == .ok)
    }
}
