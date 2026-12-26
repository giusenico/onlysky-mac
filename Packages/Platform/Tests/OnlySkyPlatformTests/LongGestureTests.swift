// Strokes, press and hold, held keys, drags that end in another app: what is posted, and that nothing stays down whatever
// happens on the way. Fakes only: no event is posted.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private func event(_ kind: PointerEvent.Kind, _ point: CGPoint, _ modifiers: Set<Modifier> = []) -> PointerEvent {
    PointerEvent(kind: kind, button: .left, location: point, clickState: kind == .moved ? 0 : 1, modifiers: modifiers)
}

private func named(_ label: String, _ frame: CGRect, role: String = "AXImage", secure: Bool = false) -> UIElement {
    UIElement(id: 0, role: role, label: label, value: nil, frame: frame, enabled: true, focused: false, secure: secure)
}

private let table = PointerClickTests.table
private let start = CGPoint(x: 100, y: 100)
private let end = CGPoint(x: 600, y: 400)
private let file = named("rapporto.pdf", rect(80, 80, 40, 40))
/// The app the drop lands on.
private let pages = FrontmostApp(name: "Pages", bundleID: "com.apple.iWork.Pages", pid: 300)

private func spot(
    _ element: UIElement? = named("Documento", rect(500, 200, 400, 500), role: "AXTextArea"), title: String? = "Relazione",
    of app: FrontmostApp = pages, window: CGRect? = rect(480, 100, 600, 700)
) -> DropSpot {
    DropSpot(appName: app.name, bundleID: app.bundleID, pid: app.pid, element: element, containerLabels: [title].compactMap(\.self), windowTitle: title,
             windowFrame: window)
}

/// What can go wrong while a button or a key is down.
enum Mishap: CaseIterable, Sendable {
    case stop, secureInput, otherAppInFront, postFails

    func happen(to env: FakeActorEnvironment) {
        switch self {
        case .stop: withUnsafeCurrentTask { $0?.cancel() }
        case .secureInput: env.secureInput = .secureEventInput
        case .otherAppInFront: env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        case .postFails: break
        }
    }
}

/// The button is up at the end, and it came up only where the gesture began.
private func isBackAtStart(_ events: [PointerEvent]) -> Bool {
    events.last == event(.up, start) && events.filter { $0.kind == .up }.count == 1
        && (events.filter { $0.kind == .dragged }.isEmpty || events.dropLast().last == event(.dragged, start))
}

/// `mishap` at the `step`-th pointer event with the button down.
private func arrange(_ mishap: Mishap, at step: Int, in env: FakeActorEnvironment) {
    var seen = 0
    env.onPointer = { [unowned env] posted in
        guard posted.kind == .down || posted.kind == .dragged else { return true }
        seen += 1
        guard seen == step else { return true }
        mishap.happen(to: env)
        return mishap != .postFails || posted.kind == .down
    }
}

// MARK: - The path

@Suite("A stroke's path")
struct StrokePathTests {
    private func points(_ pairs: [(Double, Double)]) -> [CGPoint] { pairs.map { CGPoint(x: $0.0, y: $0.1) } }

    @Test("straight: close steps through every point, the last exactly")
    func straight() {
        let corners = points([(100, 100), (300, 100), (300, 250)])
        let path = StrokePath.steps(through: corners, smooth: false)
        #expect(path.contains(corners[1]) && path.last == corners[2] && !path.contains(corners[0]))
        #expect(path.allSatisfy { $0.y == 100 || $0.x == 300 })
        for (a, b) in zip([corners[0]] + path, path) { #expect(hypot(a.x - b.x, a.y - b.y) <= StrokePath.stepPoints + 0.001) }
    }

    @Test("smooth: eight points of a circle make a circle")
    func circle() {
        let centre = CGPoint(x: 500, y: 400)
        let round = (0...8).map { CGPoint(x: centre.x + 100 * cos(Double($0) * .pi / 4), y: centre.y + 100 * sin(Double($0) * .pi / 4)) }
        let path = StrokePath.steps(through: round + [], smooth: true)
        #expect(path.allSatisfy { abs(hypot($0.x - centre.x, $0.y - centre.y) - 100) < 3 })
        #expect(StrokePath.steps(through: round, smooth: false).contains { abs(hypot($0.x - centre.x, $0.y - centre.y) - 100) > 5 })
    }

    @Test("smooth through two points is the line; a point given twice changes nothing")
    func degenerate() {
        let line = points([(0, 0), (100, 0)])
        #expect(StrokePath.steps(through: line, smooth: true).allSatisfy { $0.y == 0 })
        #expect(StrokePath.steps(through: points([(0, 0), (0, 0), (100, 0), (100, 0)]), smooth: true).allSatisfy { $0.x.isFinite && $0.y == 0 })
        #expect(StrokePath.steps(through: points([(5, 5), (5, 5)]), smooth: true) == points([(5, 5)]))
    }

    @Test("however long, it ends within a few seconds")
    func bounded() {
        let zigzag = (0..<GestureLimits.maxStrokePoints).map { CGPoint(x: $0 % 2 == 0 ? 0 : 3000, y: Double($0) * 10) }
        let steps = StrokePath.steps(through: zigzag, smooth: true).count
        #expect(steps * StrokePath.stepMs <= 4000)
    }
}

// MARK: - Strokes and press and hold

@Suite("ActionPerformer stroke")
struct StrokeTests {
    let env = FakeActorEnvironment()
    static let path = [StrokePoint(x: 100, y: 100), StrokePoint(x: 350, y: 500), StrokePoint(x: 600, y: 400)]

    init() { env.liveHitAt = { _ in .bare } }

    private func stroke(_ points: [StrokePoint] = path, hold: Int = 0, smooth: Bool = false, _ modifiers: Set<Modifier> = []) async -> ActionOutcome {
        await ActionPerformer(environment: env).perform(
            .stroke(points: points, holdMs: hold, smooth: smooth, modifiers: modifiers), snapshot: table, expectedAtPoint: nil, expectedAtDrop: nil
        )
    }

    @Test("press, follow the path with the flags, release at the last point")
    func happyPath() async {
        #expect(await stroke([.init(x: 100, y: 100), .init(x: 350, y: 500), .init(x: 600, y: 400)], smooth: true, [.shift]) == .ok)
        #expect(env.pointer.prefix(2) == [event(.moved, start), event(.down, start, [.shift])])
        #expect(env.pointer.last == event(.up, end, [.shift]))
        let steps = env.pointer.filter { $0.kind == .dragged }
        #expect(steps.map(\.location) == StrokePath.steps(through: Self.path.map { CGPoint(x: $0.x, y: $0.y) }, smooth: true))
        #expect(steps.allSatisfy { $0.modifiers == [.shift] })
        #expect(env.keys.isEmpty && env.keyEvents.isEmpty)
        #expect(env.liveHitChecks == [start, end, start, end, end])
    }

    @Test("it may hold before it moves")
    func holdsFirst() async {
        #expect(await stroke(hold: 500) == .ok)
        let beforeMoving = env.trace.drop { $0 != .down(start) }.dropFirst().prefix { if case .pause = $0 { true } else { false } }
        let held = beforeMoving.reduce(0) { sum, entry in if case .pause(let ms) = entry { sum + ms } else { sum } }
        #expect(held >= 500)
    }

    @Test("one point: down, still for that long, up there; never longer than the limit")
    func pressAndHold() async {
        #expect(await stroke([.init(x: 100, y: 100)], hold: 800, [.cmd]) == .ok)
        #expect(env.pointer == [event(.moved, start), event(.down, start, [.cmd]), event(.up, start, [.cmd])])
        #expect(env.sleeps.reduce(0, +) == ActionPerformer.hoverPauseMs + 800)

        let long = FakeActorEnvironment()
        long.liveHitAt = { _ in .bare }
        let outcome = await ActionPerformer(environment: long).perform(
            .stroke(points: [.init(x: 100, y: 100)], holdMs: 60_000, smooth: false, modifiers: []), snapshot: table, expectedAtPoint: nil)
        #expect(outcome == .ok)
        #expect(long.sleeps.reduce(0, +) == ActionPerformer.hoverPauseMs + GestureLimits.maxPressHoldMs)
    }

    @Test("what the long press brings up is under the pointer by then: it is not a change")
    func menuUnderTheHold() async {
        env.onPointer = { [env] posted in
            if posted.kind == .down { env.liveHitAt = { _ in .element(named("Copia", rect(80, 80, 90, 30), role: "AXMenuItem")) } }
            return true
        }
        #expect(await stroke([.init(x: 100, y: 100)], hold: 800) == .ok)
        #expect(env.pointer.last == event(.up, start))
    }

    @Test("whatever happens, at any step, the button comes up where it went down", arguments: Mishap.allCases, [1, 2, 9, 40])
    func releasedAlways(mishap: Mishap, step: Int) async {
        arrange(mishap, at: step, in: env)
        let outcome = await Task { await self.stroke() }.value
        if mishap == .postFails, step == 1 { return #expect(outcome == .ok) }
        #expect(outcome != .ok)
        #expect(isBackAtStart(env.pointer), "\(mishap) \(step): \(env.pointer.suffix(3))")
    }

    @Test("the same while it holds still", arguments: [Mishap.stop, .secureInput, .otherAppInFront], [1, 60_000])
    func releasedWhileHolding(mishap: Mishap, hold: Int) async {
        arrange(mishap, at: 1, in: env)
        let outcome = await Task { await self.stroke([.init(x: 100, y: 100)], hold: hold) }.value
        #expect(outcome != .ok)
        #expect(env.pointer == [event(.moved, start), event(.down, start), event(.up, start)])
        #expect(env.sleeps.reduce(0, +) <= ActionPerformer.hoverPauseMs + 2 * PointerGestures.dragPressHoldMs)
    }

    @Test("something over the last point, whenever it comes: not released on it", arguments: [1, 2, 9, 40])
    func overlay(step: Int) async {
        var seen = 0
        env.onPointer = { [env] _ in
            seen += 1
            if seen == step + 1 { env.liveHitAt = { $0 == end ? .element(named("Elimina", rect(560, 380, 80, 40), role: "AXButton")) : .bare } }
            return true
        }
        #expect(await stroke() == .staleTarget)
        #expect(isBackAtStart(env.pointer))
    }

    @Test("nothing is pressed for a point off the screens, no point, too many, an end that changed, another app in front")
    func refusedBefore() async {
        #expect(await stroke([.init(x: 100, y: 100), .init(x: 9000, y: 9000), .init(x: 600, y: 400)]) != .ok)
        #expect(await stroke([]) != .ok)
        #expect(await stroke(Array(repeating: .init(x: 100, y: 100), count: GestureLimits.maxStrokePoints + 1)) != .ok)
        env.liveHitAt = { $0 == end ? .element(named("Elimina", rect(560, 380, 80, 40), role: "AXButton")) : .bare }
        #expect(await stroke() == .staleTarget)
        env.liveHitAt = { _ in .refused }
        #expect(await stroke([.init(x: 100, y: 100)], hold: 500) == .staleTarget)
        env.liveHitAt = { _ in .bare }
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(await stroke() == .staleTarget)
        env.secureInput = .secureEventInput
        #expect(await stroke() == ActionPerformer.secureEventInputRefusal)
        #expect(env.sideEffectCount == 0)
    }

    @Test("by the table, and the points it hit-tests: both ends, or the only one")
    func wiring() async {
        let performer = ActionPerformer(environment: env)
        #expect(await performer.perform(.stroke(points: Self.path, holdMs: 0, smooth: false, modifiers: []), snapshot: table) == .ok)
        #expect(env.pointChecks.map(\.point) == [start, end, start, end, end])
        #expect(ActionPerformer.postsInput(.stroke(points: Self.path, holdMs: 0, smooth: false, modifiers: [])))
        #expect(performer.hitTestPoints(for: .stroke(points: Self.path, holdMs: 0, smooth: false, modifiers: []), snapshot: table) == [start, end])
        #expect(performer.hitTestPoints(for: .stroke(points: [Self.path[0]], holdMs: 9, smooth: false, modifiers: []), snapshot: table) == [start])
        #expect(performer.hitTestPoints(for: .stroke(points: [], holdMs: 9, smooth: false, modifiers: []), snapshot: table) == [])
    }
}

// MARK: - Drags into another app

@Suite("ActionPerformer drag into another app")
struct CrossAppDragTests {
    let env = FakeActorEnvironment()

    init() {
        env.liveHitAt = { $0 == start ? .element(file) : .refused }
        env.dropHitAt = { _ in .spot(spot()) }
    }

    private func drag(_ drop: DropSpot = spot(), anywhere: Bool = false, _ modifiers: Set<Modifier> = []) async -> ActionOutcome {
        await ActionPerformer(environment: env).perform(
            .drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: modifiers), snapshot: table, expectedAtPoint: file,
            end: .otherApp(drop, anywhereInWindow: anywhere)
        )
    }

    @Test("dropped there, that app checked before moving, before pressing and before letting go")
    func happyPath() async {
        #expect(await drag([.alt]) == .ok)
        #expect(env.pointer.last == event(.up, end, [.alt]))
        #expect(env.liveHitChecks == [start, start])
        #expect(env.dropHitChecks == [end, end, end])
    }

    private func drag(_ modifiers: Set<Modifier>) async -> ActionOutcome { await drag(spot(), modifiers) }

    @Test("the app dropped on may come to the front while the button is down; any other may not")
    func springLoading() async {
        arrangeFront(pages)
        #expect(await drag() == .ok)

        let other = CrossAppDragTests()
        other.arrangeFront(FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200))
        #expect(await other.drag() == .staleTarget)
        #expect(isBackAtStart(other.env.pointer))
    }

    private func arrangeFront(_ app: FrontmostApp) {
        env.onPointer = { [env] posted in
            if posted.kind == .dragged { env.frontmost = app }
            return true
        }
    }

    @Test("in front before anything is pressed, that app means the item is no longer the one judged")
    func alreadyInFront() async {
        env.frontmost = pages
        #expect(await drag() == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    static let changes: [DropHit] = [
        .refused, .unavailable, .spot(spot(of: FrontmostApp(name: "Mail", bundleID: "com.apple.mail", pid: 301))), .spot(spot(title: "Un'altra")),
        .spot(spot(window: rect(20, 20, 600, 700))),
    ]

    @Test("another app or window there by the time of the release: back to the start", arguments: changes, [false, true])
    func changedMeanwhile(now: DropHit, anywhere: Bool) async {
        env.onPointer = { [env] posted in
            if posted.kind == .dragged { env.dropHitAt = { _ in now } }
            return true
        }
        #expect(await drag(spot(), anywhere: anywhere) == .staleTarget)
        #expect(isBackAtStart(env.pointer))
    }

    @Test("the same change before the button goes down: nothing is pressed", arguments: changes)
    func changedBefore(now: DropHit) async {
        env.dropHitAt = { _ in now }
        #expect(await drag(spot(), anywhere: true) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("another element in the same window: only where the owner approved the drop into it")
    func zoneShownMeanwhile() async {
        for anywhere in [false, true] {
            let case_ = CrossAppDragTests()
            case_.env.onPointer = { [env = case_.env] posted in
                if posted.kind == .dragged { env.dropHitAt = { _ in .spot(spot(named("Rilascia qui i file", rect(480, 100, 600, 700), role: "AXGroup"))) } }
                return true
            }
            #expect(await case_.drag(spot(), anywhere: anywhere) == (anywhere ? .ok : .staleTarget))
        }
        env.onPointer = { [env] posted in
            if posted.kind == .dragged { env.dropHitAt = { _ in .spot(spot(named("Password", rect(480, 100, 600, 30), role: "AXTextField", secure: true))) } }
            return true
        }
        #expect(await drag(spot(), anywhere: true) == .staleTarget)
    }

    @Test("whatever happens, at any step, back to the start", arguments: Mishap.allCases, [1, 2, 9, 20])
    func releasedAlways(mishap: Mishap, step: Int) async {
        arrange(mishap, at: step, in: env)
        let outcome = await Task { await self.drag() }.value
        if mishap == .postFails, step == 1 { return #expect(outcome == .ok) }
        #expect(outcome != .ok)
        #expect(isBackAtStart(env.pointer), "\(mishap) \(step): \(env.pointer.suffix(3))")
    }

    @Test("a stroke may end there too")
    func stroke() async {
        let outcome = await ActionPerformer(environment: env).perform(
            .stroke(points: StrokeTests.path, holdMs: 600, smooth: false, modifiers: []), snapshot: table, expectedAtPoint: file,
            end: .otherApp(spot(), anywhereInWindow: false)
        )
        #expect(outcome == .ok)
        #expect(env.dropHitChecks == [end, end, end])
    }

    @Test("what the gate is given: the other app's place, or that it must not be touched; the app in front is read the usual way")
    func dropPlace() {
        let performer = ActionPerformer(environment: env)
        #expect(performer.dropPlace(at: end) == .otherApp(spot()))
        #expect(env.dropHitsBesides == [FakeActorEnvironment.app.pid])
        env.dropHitAt = { _ in .refused }
        #expect(performer.dropPlace(at: end) == .refused)
        for hit in [DropHit.unavailable, .inFront] {
            env.dropHitAt = { _ in hit }
            #expect(performer.dropPlace(at: end) == .inFront)
        }
        env.dropHitAt = { _ in .spot(spot()) }
        env.frontmost = nil
        #expect(performer.dropPlace(at: end) == .inFront)
    }
}

@Suite("What is under a drop point")
struct DropReaderTests {
    private static let own: pid_t = 4242
    private static let vault = FrontmostApp(name: "1Password", bundleID: "com.1password.1password", pid: 500)

    private final class Tree {
        var parents: [ObjectIdentifier: FakeAXNode] = [:]
        func inside(_ parent: FakeAXNode, _ child: FakeAXNode) -> FakeAXNode { parents[ObjectIdentifier(child)] = parent; return child }
    }

    private func read(_ hit: FakeAXNode?, owner: pid_t = 300, besides front: pid_t? = nil, top: ListedWindow? = nil, in tree: Tree = Tree(), window: FakeAXNode? = nil) -> DropHit {
        let parent: (FakeAXNode) -> FakeAXNode? = { tree.parents[ObjectIdentifier($0)] }
        return DropReader.read(
            hit: hit, top: top, pid: { _ in owner }, parent: parent, window: { _ in window },
            app: { [300: pages, 500: Self.vault, Self.own: FrontmostApp(name: "OnlySky", bundleID: "local.onlysky.app", pid: Self.own)][$0] },
            live: { app in
                let live = LiveElementReader.read(hit: hit, at: end, pid: { _ in owner }, parent: parent, frontmost: app, ownPID: Self.own, excludedBundleIDs: [])
                return live == .unavailable && top?.ownerPID == app.pid ? .bare : live
            },
            besides: front, ownPID: Self.own, excludedBundleIDs: CaptureExclusion.normalize(["com.1password.1password"])
        )
    }

    private func listed(_ pid: pid_t) -> ListedWindow { ListedWindow(ownerPID: pid, layer: 0, frame: rect(480, 100, 600, 700), alpha: 1) }

    @Test("the element, what holds it, the window's title and place, and whose they are")
    func identified() {
        let tree = Tree()
        let window = FakeAXNode("AXWindow", title: "Relazione", frame: rect(480, 100, 600, 700))
        let box = tree.inside(window, FakeAXNode("AXGroup", title: "Pagina 1", frame: rect(490, 150, 500, 600)))
        let image = tree.inside(box, FakeAXNode("AXButton", title: "Segnaposto", frame: rect(560, 380, 80, 40)))
        let found = read(image, top: listed(300), in: tree, window: window)
        #expect(found == .spot(DropSpot(
            appName: "Pages", bundleID: "com.apple.iWork.Pages", pid: 300, element: named("Segnaposto", rect(560, 380, 80, 40), role: "AXButton"),
            containerLabels: ["Pagina 1", "Relazione"], windowTitle: "Relazione", windowFrame: rect(480, 100, 600, 700)
        )))
    }

    @Test("an app that does not describe itself, but whose window is on top: nothing identifiable there")
    func undescribed() {
        #expect(read(nil, top: listed(300)) == .spot(DropSpot(
            appName: "Pages", bundleID: "com.apple.iWork.Pages", pid: 300, element: nil, windowFrame: rect(480, 100, 600, 700))))
        #expect(read(nil) == .unavailable)
    }

    @Test("the app in front is left to its own reader, whatever kind of app it is", arguments: [300, 777])
    func inFront(owner: pid_t) {
        #expect(read(FakeAXNode("AXButton", title: "Ok", frame: rect(560, 380, 80, 40)), owner: owner, besides: owner, top: listed(owner)) == .inFront)
        #expect(read(nil, owner: owner, besides: owner, top: listed(owner)) == .inFront)
    }

    @Test("OnlySky, an excluded app, and what is no app: refused, described or not", arguments: [own, 500, 777])
    func refused(owner: pid_t) {
        #expect(read(FakeAXNode("AXButton", title: "Ok", frame: rect(560, 380, 80, 40)), owner: owner, top: listed(owner)) == .refused)
        #expect(read(nil, owner: owner, top: listed(owner)) == .refused)
    }
}

// MARK: - Held key

@Suite("ActionPerformer held key")
struct HeldKeyTests {
    let env = FakeActorEnvironment()
    private static let right: CGKeyCode = 124

    private func hold(_ chord: KeyChord = KeyChord(modifiers: [.shift], key: "right"), ms: Int = 1000) async -> ActionOutcome {
        await ActionPerformer(environment: env).perform(.holdKey(chord, ms: ms), snapshot: table)
    }

    @Test("down, repeated as a keyboard does, up after that long, with its modifiers as flags")
    func held() async {
        let began = env.uptime()
        #expect(await hold() == .ok)
        #expect(env.keyEvents.first == KeyEvent(kind: .down, code: Self.right, modifiers: [.shift]))
        #expect(env.keyEvents.last == KeyEvent(kind: .up, code: Self.right, modifiers: [.shift]))
        let repeats = env.keyEvents.dropFirst().dropLast()
        #expect(repeats.allSatisfy { $0 == KeyEvent(kind: .again, code: Self.right, modifiers: [.shift]) })
        #expect((10...30).contains(repeats.count))
        #expect(abs(env.uptime() - began - 1) < 0.001)
        #expect(env.keys.isEmpty)
    }

    @Test("a short one does not repeat, a long one ends at the limit")
    func bounds() async {
        #expect(await hold(ms: 200) == .ok)
        #expect(env.keyEvents.map(\.kind) == [.down, .up])
        let began = env.uptime()
        #expect(await hold(ms: 300_000) == .ok)
        #expect(env.uptime() - began <= Double(GestureLimits.maxKeyHoldMs) / 1000 + 0.001)
    }

    @Test("whatever happens while it is down, it comes up at once", arguments: Mishap.allCases, [1, 2, 5])
    func releasedAlways(mishap: Mishap, step: Int) async {
        var seen = 0
        env.onKey = { [env] _ in
            seen += 1
            guard seen == step else { return true }
            mishap.happen(to: env)
            return mishap != .postFails
        }
        let outcome = await Task { await self.hold(ms: 4000) }.value
        guard case .failed = outcome else { return #expect(Bool(false), "\(outcome)") }
        if mishap == .postFails, step == 1 { return #expect(env.keyEvents.map(\.kind) == [.down]) }
        #expect(env.keyEvents.count == step + 1)
        #expect(env.keyEvents.last?.kind == .up)
    }

    @Test("an up that fails is tried again, and said when it never goes")
    func stuck() async {
        env.onKey = { $0.kind != .up }
        #expect(await hold(ms: 100) == ActionPerformer.keyNotReleased)
        #expect(env.keyEvents.filter { $0.kind == .up }.count == PointerGestures.releaseAttempts)
    }

    @Test("nothing goes down with another app in front, under secure input, for an unknown key or no time")
    func refused() async {
        #expect(await hold(KeyChord(modifiers: [], key: "boh")) != .ok)
        #expect(await hold(ms: 0) != .ok)
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(await hold() == .staleTarget)
        env.secureInput = .secureEventInput
        #expect(await hold() == ActionPerformer.secureEventInputRefusal)
        #expect(env.sideEffectCount == 0)
        #expect(ActionPerformer.postsInput(.holdKey(KeyChord(modifiers: [], key: "a"), ms: 10)))
    }

    @Test("a character is looked up in the keyboard layout, as for a press")
    func layout() async {
        env.layout["+"] = LayoutKey(code: 30, modifiers: [.shift])
        env.commandLayout["+"] = LayoutKey(code: 30, modifiers: [])
        #expect(await hold(KeyChord(modifiers: [], key: "+"), ms: 50) == .ok)
        #expect(env.keyEvents.first == KeyEvent(kind: .down, code: 30, modifiers: [.shift]))
    }
}

@Suite("The new events (built, never posted)")
struct LongGestureEventTests {
    @Test("key events: the repeat says it is one, all carry the flags and OnlySky's marker")
    func keyEvents() throws {
        for kind in [KeyEvent.Kind.down, .again, .up] {
            let event = try #require(EventPoster.makeEvent(KeyEvent(kind: kind, code: 124, modifiers: [.shift])))
            #expect(event.type == (kind == .up ? .keyUp : .keyDown))
            #expect(event.getIntegerValueField(.keyboardEventKeycode) == 124)
            #expect(event.getIntegerValueField(.keyboardEventAutorepeat) == (kind == .again ? 1 : 0))
            #expect(event.flags.contains(.maskShift))
            #expect(event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData)
        }
    }

    @Test("a scroll carries its modifiers, and only those")
    func scroll() async throws {
        let zoom = try #require(EventPoster.makeScroll(deltaX: 0, deltaY: 80, at: CGPoint(x: 5, y: 6), flags: .maskCommand))
        #expect(zoom.flags == .maskCommand && zoom.location == CGPoint(x: 5, y: 6))
        #expect(try #require(EventPoster.makeScroll(deltaX: 0, deltaY: 80, at: nil, flags: [])).flags == [])

        let env = FakeActorEnvironment()
        #expect(await ActionPerformer(environment: env).perform(.scroll(.up, amount: 2, modifiers: [.cmd]), snapshot: table) == .ok)
        #expect(env.scrolls.map(\.modifiers) == [[.cmd], [.cmd]])
    }
}
