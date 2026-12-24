// Pointer gestures: clicks with any button, 1–3 clicks and modifiers; drags; hover; and a region
// capture's geometry. Fakes only: no event is posted, the pointer never moves, the screen is not captured.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private func down(_ point: CGPoint, _ button: MouseButton = .left, state: Int = 1, _ modifiers: Set<Modifier> = []) -> PointerEvent {
    PointerEvent(kind: .down, button: button, location: point, clickState: state, modifiers: modifiers)
}

private func up(_ point: CGPoint, _ button: MouseButton = .left, state: Int = 1, _ modifiers: Set<Modifier> = []) -> PointerEvent {
    PointerEvent(kind: .up, button: button, location: point, clickState: state, modifiers: modifiers)
}

private func moved(_ point: CGPoint) -> PointerEvent {
    PointerEvent(kind: .moved, button: .left, location: point, clickState: 0, modifiers: [])
}

/// Every button that went down came up again, in order, and nothing is down at the end.
private func buttonsReleased(_ events: [PointerEvent]) -> Bool {
    var held: MouseButton?
    for event in events {
        switch event.kind {
        case .down:
            guard held == nil else { return false }
            held = event.button
        case .up:
            guard held == event.button else { return false }
            held = nil
        case .dragged:
            guard held == event.button else { return false }
        case .moved:
            guard held == nil else { return false }
        }
    }
    return held == nil
}

@Suite("PointerGestures plan")
struct PointerGesturePlanTests {
    @Test("the gap between clicks of a double/triple click fits well inside the system interval")
    func interClick() {
        #expect(PointerGestures.interClickMs(doubleClickInterval: 0.5) == 70)
        #expect(PointerGestures.interClickMs(doubleClickInterval: 5) == 70)
        #expect(PointerGestures.interClickMs(doubleClickInterval: 0.15) == 37)
        #expect(PointerGestures.interClickMs(doubleClickInterval: 0.02) == PointerGestures.minInterClickMs)
        for interval in [0.15, 0.25, 0.5, 1.0, 2.0] {
            #expect(Double(PointerGestures.interClickMs(doubleClickInterval: interval)) < interval * 1000 / 2)
        }
    }

    @Test("a drag path: 10–30 steps along the line, never the start, ending exactly at the end")
    func dragPath() {
        let start = CGPoint(x: 100, y: 100)
        for (end, steps) in [(CGPoint(x: 120, y: 100), 10), (CGPoint(x: 600, y: 100), 20), (CGPoint(x: 2100, y: 1100), 30)] {
            let path = PointerGestures.dragPath(from: start, to: end)
            #expect(path.count == steps)
            #expect(path.last == end)
            #expect(!path.contains(start))
            let distances = path.map { hypot($0.x - start.x, $0.y - start.y) }
            #expect(distances == distances.sorted())
        }
        #expect(PointerGestures.maxDragDurationMs <= 1000)
    }
}

@Suite("EventPoster pointer events (built, never posted)")
struct PointerEventBuildTests {
    @Test("button, type, click state, flags and OnlySky's marker on every event")
    func build() throws {
        let point = CGPoint(x: 300, y: 200)
        let cases: [(PointerEvent, CGEventType, Int64)] = [
            (down(point, .left, state: 2, [.cmd]), .leftMouseDown, 0),
            (up(point, .left, state: 2, [.cmd]), .leftMouseUp, 0),
            (down(point, .right), .rightMouseDown, 1),
            (up(point, .right), .rightMouseUp, 1),
            (down(point, .middle, [.alt]), .otherMouseDown, 2),
            (up(point, .middle, [.alt]), .otherMouseUp, 2),
            (PointerEvent(kind: .dragged, button: .left, location: point, clickState: 1, modifiers: [.shift]), .leftMouseDragged, 0),
            (moved(point), .mouseMoved, 0),
        ]
        for (pointer, type, buttonNumber) in cases {
            let event = try #require(EventPoster.makeEvent(pointer))
            #expect(event.type == type)
            #expect(event.location == point)
            #expect(event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData)
            #expect(event.getIntegerValueField(.mouseEventButtonNumber) == buttonNumber)
            if pointer.kind == .moved {
                #expect(event.flags.intersection(EventPoster.flags(for: [.cmd, .alt, .shift, .ctrl, .fn])).isEmpty)
            } else {
                #expect(event.flags.contains(EventPoster.flags(for: pointer.modifiers)))
                #expect(event.getIntegerValueField(.mouseEventClickState) == Int64(pointer.clickState))
            }
        }
    }

    @Test("moves and drag steps carry the distance from the previous position")
    func deltas() throws {
        let dragged = PointerEvent(kind: .dragged, button: .left, location: CGPoint(x: 300, y: 200), clickState: 1, modifiers: [])
        let event = try #require(EventPoster.makeEvent(dragged, previous: CGPoint(x: 290, y: 205)))
        #expect(event.getIntegerValueField(.mouseEventDeltaX) == 10)
        #expect(event.getIntegerValueField(.mouseEventDeltaY) == -5)
    }

    @Test("a drag's moves, a hover and the clicks never read as the owner's activity; unmarked they would")
    func neverOwnerActivity() throws {
        let start = CGPoint(x: 100, y: 100)
        let end = CGPoint(x: 400, y: 300)
        var events = [moved(start), down(start, .left, state: 1, [.alt])]
        events += PointerGestures.dragPath(from: start, to: end).map {
            PointerEvent(kind: .dragged, button: .left, location: $0, clickState: 1, modifiers: [.alt])
        }
        events += [up(end, .left, state: 1, [.alt]), moved(end), down(end, .right), up(end, .right),
                   down(end, .middle), up(end, .middle), down(end, state: 2), up(end, state: 2)]
        var marked = InputInterpreter(clock: { 0 })
        var unmarked = InputInterpreter(activityInterval: 0, clock: { 0 })
        var reportedUnmarked = 0
        for pointer in events {
            let event = try #require(EventPoster.makeEvent(pointer))
            let raw = try #require(RawInputEvent(type: event.type, event: event))
            #expect(marked.interpret(raw) == [])
            var plain = raw
            plain.userData = 0
            reportedUnmarked += unmarked.interpret(plain).filter { $0 == .userActivity }.count
        }
        #expect(reportedUnmarked == events.filter { $0.kind != .moved }.count)
    }
}

@Suite("ActionPerformer pointer clicks")
struct PointerClickTests {
    static let point = CGPoint(x: 140, y: 215)
    static let button = UIElement(id: 0, role: "AXButton", label: "Invia", value: nil, frame: rect(100, 200, 80, 30),
                                  enabled: true, focused: false, secure: false)
    static let table = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil, elements: [],
                                  takenAt: Date(timeIntervalSince1970: 4000))
    let env: FakeActorEnvironment
    var performer: ActionPerformer { ActionPerformer(environment: env) }

    init() {
        env = FakeActorEnvironment()
        env.liveHitAt = { _ in .element(Self.button) }
    }

    func click(_ button: MouseButton = .left, count: Int = 1, _ modifiers: Set<Modifier> = [],
               expectation: PointExpectation = .judged(PointerClickTests.button)) async -> ActionOutcome {
        await performer.pointerClick(x: 140, y: 215, button: button, count: count, modifiers: modifiers,
                                     snapshot: Self.table, expectation: expectation)
    }

    @Test("double click with ⌘: hover, then down/up with click states 1 and 2, flags on the clicks only")
    func doubleClick() async {
        #expect(await click(count: 2, [.cmd]) == .ok)
        let p = Self.point
        #expect(env.pointer == [moved(p), down(p, state: 1, [.cmd]), up(p, state: 1, [.cmd]),
                                down(p, state: 2, [.cmd]), up(p, state: 2, [.cmd])])
        #expect(env.sleeps == [ActionPerformer.hoverPauseMs, PointerGestures.interClickMs(doubleClickInterval: 0.5)])
        #expect(env.liveHitChecks.count == 2) // before moving, after the hover; not between the clicks
        #expect(env.keys.isEmpty && env.clicks.isEmpty)
    }

    @Test("triple click: click states 1, 2, 3 within the system interval")
    func tripleClick() async {
        env.doubleClickSeconds = 0.2
        #expect(await click(count: 3) == .ok)
        #expect(env.pointer.filter { $0.kind == .down }.map(\.clickState) == [1, 2, 3])
        #expect(env.pointer.filter { $0.kind == .up }.map(\.clickState) == [1, 2, 3])
        #expect(env.sleeps.dropFirst().allSatisfy { $0 == PointerGestures.interClickMs(doubleClickInterval: 0.2) })
        #expect(buttonsReleased(env.pointer))
    }

    @Test("right and middle clicks use their own button", arguments: [MouseButton.right, .middle])
    func otherButtons(button: MouseButton) async {
        #expect(await click(button, [.shift]) == .ok)
        #expect(env.pointer == [moved(Self.point), down(Self.point, button, state: 1, [.shift]), up(Self.point, button, state: 1, [.shift])])
    }

    @Test("count outside 1–3 → failed, nothing posted", arguments: [0, 4, -1])
    func badCount(count: Int) async {
        guard case .failed = await click(count: count) else {
            Issue.record("expected a failure")
            return
        }
        #expect(env.sideEffectCount == 0)
    }

    @Test("judged like the plain click: changed → stale, nothing posted; nil + plain container → clicked")
    func expectations() async {
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXButton", "Elimina")) }
        #expect(await click(.right) == .staleTarget)
        #expect(env.sideEffectCount == 0)
        env.liveHitAt = { _ in .refused }
        #expect(await click(count: 2, expectation: .judged(nil)) == .staleTarget)
        #expect(env.sideEffectCount == 0)
        env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXGroup", "", rect(0, 0, 800, 600))) }
        #expect(await click(count: 2, expectation: .judged(nil)) == .ok)
        #expect(env.pointer.filter { $0.kind == .up }.count == 2)
    }

    @Test("changed during the hover → stale, no button goes down")
    func changedDuringHover() async {
        env.onPointer = { [env] event in
            if event.kind == .moved { env.liveHitAt = { _ in .element(PointExpectationRuleTests.element("AXLink", "Altro")) } }
            return true
        }
        #expect(await click(count: 2) == .staleTarget)
        #expect(env.pointer == [moved(Self.point)])
    }

    @Test("strict profile: the table's row under the point decides, as for the plain click")
    func strictProfile() async {
        let row = UIElement(id: 1, role: "AXButton", label: "Invia", value: nil, frame: rect(100, 200, 80, 30),
                            enabled: true, focused: false, secure: false)
        let table = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil, elements: [row],
                               takenAt: Date(timeIntervalSince1970: 4100))
        env.targets[1] = FakeTarget(from: row)
        #expect(await performer.pointerClick(x: 140, y: 215, button: .right, count: 1, modifiers: [], snapshot: table, expectation: .tableRow) == .ok)
        #expect(env.pointChecks.count == 2)
        #expect(env.liveHitChecks.isEmpty)
        env.pointHit = { _, _ in PointHit(pid: FakeActorEnvironment.app.pid, relation: .outside) }
        #expect(await performer.pointerClick(x: 140, y: 215, button: .left, count: 2, modifiers: [], snapshot: table, expectation: .tableRow) == .staleTarget)
    }

    @Test("existing denies: secure input, another app in front, evicted table, no permission, off screen")
    func denies() async {
        env.secureInput = .secureEventInput
        #expect(await click() == ActionPerformer.secureEventInputRefusal)
        env.secureInput = .none
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(await click() == .staleTarget)
        env.frontmost = FakeActorEnvironment.app
        env.retention = .evicted
        #expect(await click() == .staleTarget)
        env.retention = .retained
        env.postingAllowed = false
        #expect(await click() == ActionPerformer.noPostingPermission)
        env.postingAllowed = true
        let offScreen = await performer.pointerClick(x: 9000, y: 9000, button: .left, count: 1, modifiers: [], snapshot: Self.table, expectation: .judged(nil))
        #expect(offScreen != .ok)
        #expect(env.sideEffectCount == 0)
    }

    @Test("secure input coming on between the clicks: stops with every button up")
    func secureBetweenClicks() async {
        env.onPointer = { [env] event in
            if event.kind == .up { env.secureInput = .secureEventInput }
            return true
        }
        #expect(await click(count: 3) == ActionPerformer.secureEventInputRefusal)
        #expect(env.pointer.filter { $0.kind == .down }.count == 1)
        #expect(buttonsReleased(env.pointer))
    }

    @Test("cancelled between the clicks: no further click, every button up")
    func cancelledBetweenClicks() async {
        let env = self.env
        env.onPointer = { event in
            if event.kind == .up, event.clickState == 1 { withUnsafeCurrentTask { $0?.cancel() } }
            return true
        }
        let outcome = await Task { await ActionPerformer(environment: env).pointerClick(
            x: 140, y: 215, button: .left, count: 2, modifiers: [], snapshot: Self.table, expectation: .judged(Self.button)
        ) }.value
        #expect(outcome != .ok)
        #expect(env.pointer.filter { $0.kind == .down }.count == 1)
        #expect(buttonsReleased(env.pointer))
    }

    @Test("an up that fails is posted again; a down that fails posts nothing more")
    func upRetried() async {
        var upFailures = 1
        env.onPointer = { event in
            if event.kind == .up, upFailures > 0 {
                upFailures -= 1
                return false
            }
            return true
        }
        #expect(await click() == .ok)
        #expect(env.pointer.filter { $0.kind == .up }.count == 2)

        let failing = FakeActorEnvironment()
        failing.liveHitAt = { _ in .element(Self.button) }
        failing.onPointer = { $0.kind != .down }
        let outcome = await ActionPerformer(environment: failing).pointerClick(
            x: 140, y: 215, button: .left, count: 2, modifiers: [], snapshot: Self.table, expectation: .judged(Self.button))
        #expect(outcome != .ok)
        #expect(failing.pointer.filter { $0.kind == .up }.isEmpty)

        let stuck = FakeActorEnvironment()
        stuck.liveHitAt = { _ in .element(Self.button) }
        stuck.onPointer = { $0.kind != .up }
        let unreleased = await ActionPerformer(environment: stuck).pointerClick(
            x: 140, y: 215, button: .right, count: 1, modifiers: [], snapshot: Self.table, expectation: .judged(Self.button))
        #expect(unreleased == ActionPerformer.buttonNotReleased)
        #expect(stuck.pointer.filter { $0.kind == .up }.count == PointerGestures.releaseAttempts)
    }
}

@Suite("ActionPerformer drag")
struct DragTests {
    static let start = CGPoint(x: 100, y: 100)
    static let end = CGPoint(x: 600, y: 400)
    static let file = UIElement(id: 0, role: "AXImage", label: "rapporto.pdf", value: nil, frame: rect(80, 80, 40, 40),
                                enabled: true, focused: false, secure: false)
    static let folder = UIElement(id: 0, role: "AXImage", label: "Archivio", value: nil, frame: rect(580, 380, 40, 40),
                                  enabled: true, focused: false, secure: false)
    static let table = PointerClickTests.table
    let env: FakeActorEnvironment
    var performer: ActionPerformer { ActionPerformer(environment: env) }

    init() {
        env = FakeActorEnvironment()
        env.liveHitAt = { point in point == DragTests.start ? .element(DragTests.file) : .element(DragTests.folder) }
    }

    func drag(_ modifiers: Set<Modifier> = [], on env: FakeActorEnvironment? = nil) async -> ActionOutcome {
        await ActionPerformer(environment: env ?? self.env).drag(
            fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: modifiers, snapshot: Self.table,
            start: .judged(Self.file), end: .judged(Self.folder)
        )
    }

    @Test("move to the start, press, drag along the path with the flags, release at the end")
    func happyPath() async {
        #expect(await drag([.alt]) == .ok)
        let path = PointerGestures.dragPath(from: Self.start, to: Self.end)
        let dragged = path.map { PointerEvent(kind: .dragged, button: .left, location: $0, clickState: 1, modifiers: [.alt]) }
        #expect(env.pointer == [moved(Self.start), down(Self.start, state: 1, [.alt])] + dragged + [up(Self.end, state: 1, [.alt])])
        #expect(env.sleeps.reduce(0, +) <= ActionPerformer.hoverPauseMs + PointerGestures.maxDragDurationMs)
        #expect(env.sleeps.first == ActionPerformer.hoverPauseMs)
        #expect(env.keys.isEmpty) // modifiers are flags on the events, never a key held down
        // Both ends judged before moving and again after the hover, before the button goes down; the drop
        // point once more over the target, right before the release.
        #expect(env.liveHitChecks == [Self.start, Self.end, Self.start, Self.end, Self.end])
    }

    @Test("the dragged item or the drop target changed → stale, no button goes down", arguments: [true, false])
    func endsChecked(startChanges: Bool) async {
        env.liveHitAt = { point in
            if point == DragTests.start { return .element(startChanges ? PointExpectationRuleTests.element("AXImage", "altro.pdf") : DragTests.file) }
            return .element(startChanges ? DragTests.folder : PointExpectationRuleTests.element("AXImage", "Cestino"))
        }
        #expect(await drag() == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("changed during the hover at the start → stale, the pointer moved but no button went down")
    func changedDuringHover() async {
        env.onPointer = { [env] event in
            if event.kind == .moved { env.liveHitAt = { _ in .refused } }
            return true
        }
        #expect(await drag() == .staleTarget)
        #expect(env.pointer == [moved(Self.start)])
    }

    /// The events of an aborted drag's end: back to the start and released there, without modifiers.
    static let backToStart = [
        PointerEvent(kind: .dragged, button: .left, location: start, clickState: 1, modifiers: []),
        PointerEvent(kind: .up, button: .left, location: start, clickState: 1, modifiers: []),
    ]

    @Test("the drop point is judged again over the target, after the last step and the pause, right before the release")
    func dropRecheckedLast() async {
        var pointerCountAtChecks: [Int] = []
        let env = self.env
        env.liveHitAt = { point in
            pointerCountAtChecks.append(env.pointer.count)
            return point == DragTests.start ? .element(DragTests.file) : .element(DragTests.folder)
        }
        #expect(await drag([.cmd]) == .ok)
        let steps = PointerGestures.dragPath(from: Self.start, to: Self.end).count
        // move + down + every step were posted when the last check ran, the release right after it.
        #expect(pointerCountAtChecks.last == 2 + steps)
        #expect(env.pointer.count == 2 + steps + 1)
        #expect(env.pointer.last == up(Self.end, state: 1, [.cmd]))
        #expect(env.sleeps.suffix(1) == [PointerGestures.dragDropPauseMs])
    }

    @Test("something else under the drop point by the time the pointer is there (an overlay shown while dragging): no release there, back to the start, stale")
    func dropChangedDuringDrag() async {
        let overlay = PointExpectationRuleTests.element("AXGroup", "Rilascia i file qui", rect(0, 0, 1512, 982))
        env.onPointer = { [env] event in
            if event.kind == .dragged {
                env.liveHitAt = { point in point == DragTests.start ? .element(DragTests.file) : .element(overlay) }
            }
            return true
        }
        #expect(await drag([.alt]) == .staleTarget)
        #expect(!env.pointer.contains { $0.kind == .up && $0.location == Self.end })
        #expect(Array(env.pointer.suffix(2)) == Self.backToStart)
        #expect(buttonsReleased(env.pointer))
    }

    @Test("the drop point cannot be read at that moment, or is refused: abort safely, back to the start", arguments: [
        LiveHit.unavailable, .refused, .bare,
    ])
    func dropUnreadableDuringDrag(live: LiveHit) async {
        env.onPointer = { [env] event in
            if event.kind == .dragged {
                env.liveHitAt = { point in point == DragTests.start ? .element(DragTests.file) : live }
            }
            return true
        }
        #expect(await drag() == .staleTarget)
        #expect(Array(env.pointer.suffix(2)) == Self.backToStart)
        #expect(buttonsReleased(env.pointer))
    }

    @Test("nothing identifiable judged at the drop: a labelled element appearing there aborts the drop")
    func dropNilExpectation() async {
        env.liveHitAt = { point in point == DragTests.start ? .element(DragTests.file) : .bare }
        env.onPointer = { [env] event in
            if event.kind == .dragged {
                env.liveHitAt = { point in
                    point == DragTests.start ? .element(DragTests.file) : .element(PointExpectationRuleTests.element("AXButton", "Carica"))
                }
            }
            return true
        }
        let outcome = await performer.drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: [], snapshot: Self.table,
                                           start: .judged(Self.file), end: .judged(nil))
        #expect(outcome == .staleTarget)
        #expect(Array(env.pointer.suffix(2)) == Self.backToStart)
    }

    @Test("table-row profile: the drop point's hit-test is repeated too; a failure or another process aborts")
    func dropTableRow() async {
        #expect(await performer.drag(fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: [], snapshot: Self.table,
                                     start: .tableRow, end: .tableRow) == .ok)
        #expect(env.pointChecks.map(\.point) == [Self.start, Self.end, Self.start, Self.end, Self.end])
        #expect(env.pointer.last == up(Self.end))

        for hit in [nil, PointHit(pid: 200, relation: .outside)] as [PointHit?] {
            let other = FakeActorEnvironment()
            other.onPointer = { [other] event in
                if event.kind == .dragged { other.pointHit = { point, _ in point == DragTests.end ? hit : PointHit(pid: 100, relation: .outside) } }
                return true
            }
            let outcome = await ActionPerformer(environment: other).drag(
                fromX: 100, fromY: 100, toX: 600, toY: 400, modifiers: [], snapshot: Self.table, start: .tableRow, end: .tableRow)
            #expect(outcome == .staleTarget)
            #expect(Array(other.pointer.suffix(2)) == Self.backToStart)
            #expect(buttonsReleased(other.pointer))
        }
    }

    @Test("cancelled mid-drag: no further step, back to the start, released there")
    func cancelledMidDrag() async {
        let env = self.env
        var draggedCount = 0
        env.onPointer = { event in
            if event.kind == .dragged {
                draggedCount += 1
                if draggedCount == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return true
        }
        let outcome = await Task { await self.drag(on: env) }.value
        #expect(outcome != .ok)
        let path = PointerGestures.dragPath(from: Self.start, to: Self.end)
        #expect(Array(env.pointer.suffix(2)) == [
            PointerEvent(kind: .dragged, button: .left, location: Self.start, clickState: 1, modifiers: []),
            up(Self.start),
        ])
        #expect(env.pointer.filter { $0.kind == .dragged }.count == 3 + 1)
        #expect(!env.pointer.contains { $0.location == path.last && $0.kind == .up })
        #expect(buttonsReleased(env.pointer))
    }

    @Test("a step that fails mid-drag: back to the start, released there, failed")
    func failureMidDrag() async {
        var draggedCount = 0
        env.onPointer = { event in
            guard event.kind == .dragged else { return true }
            draggedCount += 1
            return draggedCount != 4
        }
        guard case .failed = await drag([.cmd]) else {
            Issue.record("expected a failure")
            return
        }
        // The way back and the release carry no modifiers: ⌥ released at the start would copy the item there.
        #expect(Array(env.pointer.suffix(2)) == [
            PointerEvent(kind: .dragged, button: .left, location: Self.start, clickState: 1, modifiers: []),
            up(Self.start),
        ])
        #expect(buttonsReleased(env.pointer))
    }

    @Test("cancelled before any movement: released in place, nothing dragged")
    func cancelledBeforeMoving() async {
        let env = self.env
        env.onPointer = { event in
            if event.kind == .down { withUnsafeCurrentTask { $0?.cancel() } }
            return true
        }
        let outcome = await Task { await self.drag(on: env) }.value
        #expect(outcome != .ok)
        #expect(env.pointer == [moved(Self.start), down(Self.start), up(Self.start)])
    }

    @Test("secure input coming on mid-drag: refused, and the button is still released")
    func secureMidDrag() async {
        var draggedCount = 0
        env.onPointer = { [env] event in
            if event.kind == .dragged {
                draggedCount += 1
                if draggedCount == 2 { env.secureInput = .secureEventInput }
            }
            return true
        }
        #expect(await drag() == ActionPerformer.secureEventInputRefusal)
        #expect(env.pointer.last == up(Self.start))
        #expect(buttonsReleased(env.pointer))
    }

    @Test("an excluded app or OnlySky's window at the drop point → stale, nothing posted")
    func refusedEnd() async {
        env.liveHitAt = { point in point == DragTests.start ? .element(DragTests.file) : .refused }
        #expect(await drag() == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("denies before anything moves: secure input, another app in front, an end off screen")
    func denies() async {
        env.secureInput = .secureEventInput
        #expect(await drag() == ActionPerformer.secureEventInputRefusal)
        env.secureInput = .none
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(await drag() == .staleTarget)
        env.frontmost = FakeActorEnvironment.app
        let offScreen = await performer.drag(fromX: 100, fromY: 100, toX: 9000, toY: 9000, modifiers: [], snapshot: Self.table,
                                             start: .judged(Self.file), end: .judged(nil))
        #expect(offScreen != .ok)
        #expect(env.sideEffectCount == 0)
    }
}

@Suite("ActionPerformer hover")
struct HoverTests {
    static let table = PointerClickTests.table
    let env = FakeActorEnvironment()
    var performer: ActionPerformer { ActionPerformer(environment: env) }

    @Test("moves the pointer without clicking, whatever is identifiable there", arguments: [
        LiveHit.unavailable, .bare, .element(PointerClickTests.button),
    ])
    func moves(live: LiveHit) async {
        env.liveHitAt = { _ in live }
        #expect(await performer.movePointer(x: 300, y: 200, snapshot: Self.table) == .ok)
        #expect(env.pointer == [moved(CGPoint(x: 300, y: 200))])
        #expect(env.clicks.isEmpty)
    }

    @Test("refused on an excluded app or OnlySky's window, under secure input, with another app in front")
    func refused() async {
        env.liveHitAt = { _ in .refused }
        #expect(await performer.movePointer(x: 300, y: 200, snapshot: Self.table) == .staleTarget)
        env.liveHitAt = { _ in .bare }
        env.secureInput = .secureEventInput
        #expect(await performer.movePointer(x: 300, y: 200, snapshot: Self.table) == ActionPerformer.secureEventInputRefusal)
        env.secureInput = .none
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.example.other", pid: 200)
        #expect(await performer.movePointer(x: 300, y: 200, snapshot: Self.table) == .staleTarget)
        env.frontmost = FakeActorEnvironment.app
        env.retention = .evicted
        #expect(await performer.movePointer(x: 300, y: 200, snapshot: Self.table) == .staleTarget)
        env.retention = .retained
        #expect(await performer.movePointer(x: 9000, y: 9000, snapshot: Self.table) != .ok)
        #expect(env.sideEffectCount == 0)
    }
}

@Suite("Region capture geometry")
struct RegionCaptureGeometryTests {
    static let display = rect(0, 0, 1512, 982)

    @Test("the region is clipped to the display and given in display points")
    func source() {
        #expect(CaptureGeometry.regionSource(rect(100, 50, 200, 100), display: Self.display) == rect(100, 50, 200, 100))
        #expect(CaptureGeometry.regionSource(rect(1400, 900, 300, 300), display: Self.display) == rect(1400, 900, 112, 82))
        #expect(CaptureGeometry.regionSource(rect(-50, -50, 100, 100), display: Self.display) == rect(0, 0, 50, 50))
        #expect(CaptureGeometry.regionSource(rect(2000, 100, 50, 50), display: Self.display) == nil)
        #expect(CaptureGeometry.regionSource(rect(100, 100, 0.5, 40), display: Self.display) == nil)
        #expect(CaptureGeometry.regionSource(CGRect.null, display: Self.display) == nil)
        #expect(CaptureGeometry.regionSource(CGRect.infinite, display: Self.display) == nil)
        // A display not at the origin: points become relative to it.
        #expect(CaptureGeometry.regionSource(rect(1600, 100, 100, 100), display: rect(1512, 0, 1920, 1080)) == rect(88, 100, 100, 100))
    }

    @Test("native resolution: points × backing scale, capped only by the long-edge limit")
    func nativeSize() {
        let size = CaptureGeometry.outputSize(pointSize: CGSize(width: 200, height: 100), backingScale: 2, maxLongEdge: ScreenCapturer.defaultRegionLongEdge)
        #expect(size.width == 400 && size.height == 200)
        let capped = CaptureGeometry.outputSize(pointSize: CGSize(width: 1512, height: 982), backingScale: 2, maxLongEdge: ScreenCapturer.defaultRegionLongEdge)
        #expect(max(capped.width, capped.height) == ScreenCapturer.defaultRegionLongEdge)
    }
}

@Suite("Region capture (live)")
struct RegionCaptureLiveTests {
    @Test("a region at native resolution, in memory; nothing for a region off the display",
          .enabled(if: LiveTests.e2e && CGPreflightScreenCaptureAccess(), "requires ONLYSKY_PLATFORM_E2E=1 and Screen Recording"))
    func liveRegion() async throws {
        let capturer: any RegionCapturing = ScreenCapturer()
        let frame = try #require(try await capturer.captureRegion(rect(0, 0, 200, 100), maxLongEdge: 1280))
        let scale = Double(frame.pixelWidth) / 200
        #expect(scale >= 1)
        #expect(frame.pixelHeight == Int((100 * scale).rounded()))
        #expect(abs(frame.pointsPerPixel - 1 / scale) < 0.01)
        #expect(frame.jpeg.starts(with: [0xFF, 0xD8]))
        #expect(try await capturer.captureRegion(rect(-500, -500, 100, 100), maxLongEdge: 1280) == nil)
    }
}
