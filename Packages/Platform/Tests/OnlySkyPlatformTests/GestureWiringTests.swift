// The Contract's gesture cases through `perform`, and `hitTestPoints(for:snapshot:)`. Fakes only:
// nothing is posted, the pointer never moves.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private func moved(_ point: CGPoint) -> PointerEvent { .move(to: point) }

private func event(_ kind: PointerEvent.Kind, _ point: CGPoint, _ button: MouseButton = .left, state: Int = 1,
                   _ modifiers: Set<Modifier> = []) -> PointerEvent {
    PointerEvent(kind: kind, button: button, location: point, clickState: state, modifiers: modifiers)
}

private let table = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil, elements: [],
                               takenAt: Date(timeIntervalSince1970: 5000))

private func labelled(_ role: String, _ label: String, _ frame: CGRect) -> UIElement {
    UIElement(id: 0, role: role, label: label, value: nil, frame: frame, enabled: true, focused: false, secure: false)
}

@Suite("Gesture cases through perform")
struct GestureWiringTests {
    let env = FakeActorEnvironment()
    var performer: ActionPerformer { ActionPerformer(environment: env) }

    @Test("the three cases post input")
    func postsInput() {
        #expect(ActionPerformer.postsInput(.pointerClick(x: 1, y: 2, button: .right, count: 1, modifiers: [])))
        #expect(ActionPerformer.postsInput(.drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [])))
        #expect(ActionPerformer.postsInput(.movePointer(x: 1, y: 2)))
    }

    @Test("perform(_:snapshot:) — pointer click judged by the table row, as the plain click x y")
    func pointerClickTableRow() async {
        let row = UIElement(id: 1, role: "AXButton", label: "Invia", value: nil, frame: rect(100, 200, 80, 30),
                            enabled: true, focused: false, secure: false)
        let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil, elements: [row],
                                  takenAt: Date(timeIntervalSince1970: 5100))
        env.targets[1] = FakeTarget(from: row)
        let outcome = await performer.perform(.pointerClick(x: 140, y: 215, button: .middle, count: 2, modifiers: [.cmd]), snapshot: snapshot)
        #expect(outcome == .ok)
        let p = CGPoint(x: 140, y: 215)
        #expect(env.pointer == [moved(p), event(.down, p, .middle, state: 1, [.cmd]), event(.up, p, .middle, state: 1, [.cmd]),
                                event(.down, p, .middle, state: 2, [.cmd]), event(.up, p, .middle, state: 2, [.cmd])])
        #expect(env.pointChecks.count == 2)
        #expect(env.liveHitChecks.isEmpty)
    }

    @Test("perform(_:snapshot:expectedAtPoint:) — pointer click judged against the expected element")
    func pointerClickJudged() async {
        let invia = labelled("AXButton", "Invia", rect(100, 200, 80, 30))
        env.liveHitAt = { _ in .element(invia) }
        let action = Action.pointerClick(x: 140, y: 215, button: .right, count: 1, modifiers: [])
        #expect(await performer.perform(action, snapshot: table, expectedAtPoint: invia) == .ok)
        #expect(env.liveHitChecks.count == 2)
        #expect(env.pointChecks.isEmpty)
        #expect(env.pointer.filter { $0.kind == .down }.map(\.button) == [.right])

        let other = FakeActorEnvironment()
        other.liveHitAt = { _ in .element(labelled("AXButton", "Elimina", rect(100, 200, 80, 30))) }
        #expect(await ActionPerformer(environment: other).perform(action, snapshot: table, expectedAtPoint: invia) == .staleTarget)
        #expect(other.sideEffectCount == 0)
    }

    @Test("perform(_:snapshot:) — drag judged by the table at both ends")
    func dragTableRow() async {
        let action = Action.drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: [.alt])
        #expect(await performer.perform(action, snapshot: table) == .ok)
        #expect(env.pointChecks.map(\.point) == [CGPoint(x: 100, y: 100), CGPoint(x: 600, y: 400), CGPoint(x: 100, y: 100), CGPoint(x: 600, y: 400),
                                                  CGPoint(x: 600, y: 400)])
        #expect(env.pointer.first == moved(CGPoint(x: 100, y: 100)))
        #expect(env.pointer.last == event(.up, CGPoint(x: 600, y: 400), state: 1, [.alt]))
    }

    @Test("perform(_:snapshot:expectedAtPoint:expectedAtDrop:) — the item and the drop target judged separately")
    func dragJudged() async {
        let start = CGPoint(x: 100, y: 100)
        let file = labelled("AXImage", "rapporto.pdf", rect(80, 80, 40, 40))
        let folder = labelled("AXImage", "Archivio", rect(580, 380, 40, 40))
        env.liveHitAt = { $0 == start ? .element(file) : .element(folder) }
        let action = Action.drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: [])
        #expect(await performer.perform(action, snapshot: table, expectedAtPoint: file, expectedAtDrop: folder) == .ok)
        #expect(env.liveHitChecks == [start, CGPoint(x: 600, y: 400), start, CGPoint(x: 600, y: 400), CGPoint(x: 600, y: 400)])

        // Another drop target than the one judged: nothing happens.
        let trash = FakeActorEnvironment()
        trash.liveHitAt = { $0 == start ? .element(file) : .element(labelled("AXImage", "Cestino", rect(580, 380, 40, 40))) }
        #expect(await ActionPerformer(environment: trash).perform(action, snapshot: table, expectedAtPoint: file, expectedAtDrop: folder) == .staleTarget)
        #expect(trash.sideEffectCount == 0)
    }

    @Test("perform(_:snapshot:expectedAtPoint:) for a drag: the drop judged as nothing identifiable")
    func dragWithoutDropExpectation() async {
        let start = CGPoint(x: 100, y: 100)
        let file = labelled("AXImage", "rapporto.pdf", rect(80, 80, 40, 40))
        let action = Action.drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: [])
        env.liveHitAt = { $0 == start ? .element(file) : .element(labelled("AXImage", "Archivio", rect(580, 380, 40, 40))) }
        #expect(await performer.perform(action, snapshot: table, expectedAtPoint: file) == .staleTarget)
        #expect(env.sideEffectCount == 0)

        let plain = FakeActorEnvironment()
        plain.liveHitAt = { $0 == start ? .element(file) : .element(labelled("AXScrollArea", "", rect(0, 0, 1512, 982))) }
        #expect(await ActionPerformer(environment: plain).perform(action, snapshot: table, expectedAtPoint: file) == .ok)
    }

    @Test("move pointer through every perform form")
    func movePointer() async {
        let point = CGPoint(x: 300, y: 200)
        #expect(await performer.perform(.movePointer(x: 300, y: 200), snapshot: table) == .ok)
        #expect(await performer.perform(.movePointer(x: 300, y: 200), snapshot: table, expectedAtPoint: nil) == .ok)
        #expect(await performer.perform(.movePointer(x: 300, y: 200), snapshot: nil, expectedAtPoint: nil, expectedAtDrop: nil) == .ok)
        #expect(env.pointer == [moved(point), moved(point), moved(point)])
    }

    @Test("secure keyboard input refuses all three, through every form, with nothing posted")
    func secureInput() async {
        env.secureInput = .secureEventInput
        let actions: [Action] = [
            .pointerClick(x: 140, y: 215, button: .left, count: 3, modifiers: []),
            .drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: []),
            .movePointer(x: 300, y: 200),
        ]
        for action in actions {
            #expect(await performer.perform(action, snapshot: table) == ActionPerformer.secureEventInputRefusal)
            #expect(await performer.perform(action, snapshot: table, expectedAtPoint: nil) == ActionPerformer.secureEventInputRefusal)
            #expect(await performer.perform(action, snapshot: table, expectedAtPoint: nil, expectedAtDrop: nil) == ActionPerformer.secureEventInputRefusal)
        }
        #expect(env.sideEffectCount == 0)
    }

    @Test("the four-argument form leaves every other action as before")
    func otherActions() async {
        env.liveHitAt = { _ in .bare }
        #expect(await performer.perform(.clickPoint(x: 300, y: 200), snapshot: table, expectedAtPoint: nil, expectedAtDrop: nil) == .ok)
        #expect(env.clicks == [CGPoint(x: 300, y: 200)])
        #expect(await performer.perform(.wait(ms: 10), snapshot: nil, expectedAtPoint: nil, expectedAtDrop: nil) == .ok)
        #expect(await performer.perform(.done, snapshot: nil, expectedAtPoint: nil, expectedAtDrop: nil) == .ok)
    }
}

@Suite("hitTestPoints(for:snapshot:)")
struct HitTestPointsTests {
    static let button = UIElement(id: 3, role: "AXButton", label: "Invia", value: nil, frame: rect(100, 200, 80, 30),
                                  enabled: true, focused: false, secure: false)
    static let field = UIElement(id: 4, role: "AXTextField", label: "A", value: nil, frame: rect(100, 300, 300, 24),
                                 enabled: true, focused: false, secure: false)
    static let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil,
                                     elements: [button, field], takenAt: Date(timeIntervalSince1970: 5200))
    let env: FakeActorEnvironment
    var performer: ActionPerformer { ActionPerformer(environment: env) }

    init() {
        env = FakeActorEnvironment()
        env.targets[3] = FakeTarget(from: Self.button)
        env.targets[4] = FakeTarget(from: Self.field)
    }

    /// Nothing posted, nothing hit-tested: a pure read.
    func expectNoEffects() {
        #expect(env.sideEffectCount == 0)
        #expect(env.hitTests.isEmpty && env.pointChecks.isEmpty && env.liveHitChecks.isEmpty)
    }

    @Test("point actions: the point; a drag: both ends")
    func points() {
        let p = CGPoint(x: 640, y: 360)
        #expect(performer.hitTestPoints(for: .clickPoint(x: 640, y: 360), snapshot: Self.snapshot) == [p])
        #expect(performer.hitTestPoints(for: .pointerClick(x: 640, y: 360, button: .right, count: 2, modifiers: [.cmd]), snapshot: nil) == [p])
        #expect(performer.hitTestPoints(for: .movePointer(x: 640, y: 360), snapshot: Self.snapshot) == [p])
        #expect(performer.hitTestPoints(for: .drag(fromX: 10, fromY: 20, toX: 1600, toY: 40, modifiers: []), snapshot: Self.snapshot)
            == [CGPoint(x: 10, y: 20), CGPoint(x: 1600, y: 40)])
        expectNoEffects()
    }

    @Test("element actions: the centre of the element's visible part, as the click would use")
    func elements() {
        #expect(performer.hitTestPoints(for: .press(3), snapshot: Self.snapshot) == [CGPoint(x: 140, y: 215)])
        #expect(performer.hitTestPoints(for: .clickElement(3), snapshot: Self.snapshot) == [CGPoint(x: 140, y: 215)])
        #expect(performer.hitTestPoints(for: .type(element: 4, text: "ciao"), snapshot: Self.snapshot) == [CGPoint(x: 250, y: 312)])
        // Clipped by the scroll area recorded with the table: the visible part's centre.
        env.clips[3] = rect(0, 0, 1000, 210)
        #expect(performer.hitTestPoints(for: .clickElement(3), snapshot: Self.snapshot) == [CGPoint(x: 140, y: 205)])
        // The element's current frame, not the table's.
        env.targets[4]?.observed = ObservedElement(role: "AXTextField", label: "A", frame: rect(110, 300, 300, 24), secure: false)
        #expect(performer.hitTestPoints(for: .type(element: 4, text: "x"), snapshot: Self.snapshot) == [CGPoint(x: 260, y: 312)])
        expectNoEffects()
    }

    @Test("nothing where the action stops before any hit-test")
    func nothing() {
        // Off screen; a drag with one end off screen; a click count out of range.
        #expect(performer.hitTestPoints(for: .clickPoint(x: 9000, y: 10), snapshot: nil).isEmpty)
        #expect(performer.hitTestPoints(for: .drag(fromX: 10, fromY: 20, toX: 9000, toY: 40, modifiers: []), snapshot: nil).isEmpty)
        #expect(performer.hitTestPoints(for: .pointerClick(x: 10, y: 20, button: .left, count: 4, modifiers: []), snapshot: nil).isEmpty)
        // No table, an id not in it, an element that changed or is gone.
        #expect(performer.hitTestPoints(for: .press(3), snapshot: nil).isEmpty)
        #expect(performer.hitTestPoints(for: .press(99), snapshot: Self.snapshot).isEmpty)
        env.targets[3]?.observed = ObservedElement(role: "AXButton", label: "Elimina", frame: rect(100, 200, 80, 30), secure: false)
        #expect(performer.hitTestPoints(for: .clickElement(3), snapshot: Self.snapshot).isEmpty)
        env.targets[4] = nil
        #expect(performer.hitTestPoints(for: .type(element: 4, text: "x"), snapshot: Self.snapshot).isEmpty)
        // Actions with no hit-test.
        for action: Action in [.type(element: nil, text: "x"), .key(KeyChord(modifiers: [.cmd], key: "s")), .scroll(.down, amount: 2),
                               .open(app: "Safari"), .wait(ms: 5), .say("ok"), .ask("?"), .escalate, .done] {
            #expect(performer.hitTestPoints(for: action, snapshot: Self.snapshot).isEmpty)
        }
        expectNoEffects()
    }

    @Test("refused like liveElement(at:): an evicted table, an excluded app's or OnlySky's own table")
    func refused() {
        env.retention = .evicted
        #expect(performer.hitTestPoints(for: .clickPoint(x: 640, y: 360), snapshot: Self.snapshot).isEmpty)
        #expect(performer.hitTestPoints(for: .press(3), snapshot: Self.snapshot).isEmpty)
        env.retention = .retained
        env.refusedSnapshot = true
        #expect(performer.hitTestPoints(for: .press(3), snapshot: Self.snapshot).isEmpty)
        #expect(performer.hitTestPoints(for: .clickPoint(x: 640, y: 360), snapshot: Self.snapshot).isEmpty)
        // A point action without a table has nothing to refuse by: the hit-test itself refuses then.
        #expect(performer.hitTestPoints(for: .clickPoint(x: 640, y: 360), snapshot: nil) == [CGPoint(x: 640, y: 360)])
        expectNoEffects()
    }

    @Test("volatile conditions do not hide the points: secure input, another app in front")
    func volatile() {
        env.secureInput = .secureEventInput
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(performer.hitTestPoints(for: .press(3), snapshot: Self.snapshot) == [CGPoint(x: 140, y: 215)])
        #expect(performer.hitTestPoints(for: .clickPoint(x: 640, y: 360), snapshot: Self.snapshot) == [CGPoint(x: 640, y: 360)])
        expectNoEffects()
    }
}
