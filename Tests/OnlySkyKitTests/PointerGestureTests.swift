// Pointer gestures, Kit side: the app's overlays cleared before every live hit-test (bounded), the target the
// action lands on (`.actionTarget`), pointer clicks, drags and hovers through the gate, the confirmation and
// action texts, the planner's zoom, and the owner-takeover rule for synthetic gestures.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

enum GestureSample {
    /// Inside WebSample's unlabeled group only (the table identifies nothing there).
    static let inGroup = (x: 400, y: 250)
    static let dropPoint = (x: 450, y: 280)
    static let double = Action.pointerClick(x: 400, y: 250, button: .left, count: 2, modifiers: [])
    static let rightClick = Action.pointerClick(x: 400, y: 250, button: .right, count: 1, modifiers: [])
    static let optionClick = Action.pointerClick(x: 400, y: 250, button: .left, count: 1, modifiers: [.alt])
    static let fourClicks = Action.pointerClick(x: 400, y: 250, button: .left, count: 4, modifiers: [])
    /// On WebSample's #4 «Salva»: the table identifies it.
    static let doubleOnSalva = Action.pointerClick(x: 230, y: 215, button: .left, count: 2, modifiers: [])
    static let hover = Action.movePointer(x: 400, y: 250)
    static let drag = Action.drag(fromX: 400, fromY: 250, toX: 450, toY: 280, modifiers: [])

    static let photo = element(0, "AXImage", "foto.jpg", x: 380, y: 240, width: 40, height: 20)
    static let folder = element(0, "AXStaticText", "Documenti", x: 430, y: 270, width: 60, height: 20)
    static let otherFolder = element(0, "AXStaticText", "Scrivania", x: 430, y: 270, width: 60, height: 20)
    static let trash = element(0, "AXButton", "Cestino", x: 430, y: 270, width: 60, height: 20)
    static let upload = element(0, "AXButton", "Allega file", x: 430, y: 270, width: 60, height: 20)
    static let emptyTrash = element(0, "AXButton", "Svuota il cestino", x: 430, y: 270, width: 60, height: 20)

    static let start = CGPoint(x: 400, y: 250)
    static let drop = CGPoint(x: 450, y: 280)
}

/// A capturer that also captures regions (`RegionCapturing`, as `ScreenCapturer`): records every region asked.
final class FakeRegionCapturer: FakeCapturer, RegionCapturing, @unchecked Sendable {
    let regions = Locked<[(CGRect, Int)]>([])
    private let regionFrame: CapturedFrame?

    init(frame: CapturedFrame?, regionFrame: CapturedFrame?) {
        self.regionFrame = regionFrame
        super.init(frame: frame)
    }

    func captureRegion(_ region: CGRect, maxLongEdge: Int) async throws -> CapturedFrame? {
        regions.withLock { $0.append((region, maxLongEdge)) }
        return regionFrame
    }
}

/// One turn, waited for at most 3 s; if it does not finish, the given latches open and the session is
/// cancelled, so a regression fails the test instead of hanging the run.
private func boundedTurn(_ harness: Harness, _ utterance: String = Sample.modelUtterance, unblocking latches: [Latch] = []) async -> Bool {
    let before = harness.events.records.count
    let turn = Task { await harness.session.handle(utterance: utterance) }
    let finished = await harness.events.waitForTurns(before + 1)
    if !finished {
        latches.forEach { $0.signal() }
        harness.confirmer.release?.signal()
        harness.session.cancel()
    }
    let ended = await finishes(turn)
    harness.advance(seconds: 5)
    return finished && ended
}

/// The event right before each `.willPerform`.
private func eventsBeforeWillPerform(_ events: [SessionEvent]) -> [SessionEvent?] {
    events.indices.compactMap { index in
        guard case .willPerform = events[index] else { return nil }
        return index > 0 ? events[index - 1] : nil
    }
}

private func gestureHarness(
    _ steps: [FakePlanner.Step], live: [UIElement?], profile: SafetyProfile = .relaxed, confirm: Bool = false,
    snapshot: UISnapshot = WebSample.snapshot(), reader: FakeReader? = nil, mode: ExecutionMode = .act,
    overlays: Bool = true, hangingOverlays: Bool = false, capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame)
) -> (harness: Harness, actor: FakeActor, planner: FakePlanner, overlays: FakeOverlays) {
    let actor = WebSample.actor(live: live)
    let fake = FakeOverlays(order: actor.order, hangs: hangingOverlays)
    let planner = FakePlanner(steps)
    let harness = visionHarness(
        mode: mode, planner: planner, reader: reader ?? FakeReader(snapshot), actor: actor, profile: profile, confirm: confirm,
        capturer: capturer, overlays: overlays ? fake : nil
    )
    return (harness, actor, planner, fake)
}

// MARK: - Overlay safety

@Suite("Pointer gestures — the app's overlays are cleared before every live hit-test")
struct OverlayClearingTests {
    @Test("A coordinate click on an unidentified point: cleared before the live hit-test, and again before the click")
    func clickPointOrder() async {
        let rig = gestureHarness([.perform(WebSample.point)], live: [WebSample.search])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.order.current == ["points", "clear", "live", "points", "clear", "perform"])
        #expect(rig.overlays.calls.current == [[GestureSample.start], [GestureSample.start]])
    }

    @Test("A press on element N: the centre of the element is cleared before the action")
    func pressOrder() async {
        let rig = gestureHarness([.perform(.press(4))], live: [])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.order.current == ["points", "clear", "perform"])
        #expect(rig.overlays.calls.current == [[CGPoint(x: 240, y: 215)]])
    }

    @Test("A drag: both ends cleared once before the two live hit-tests, then again before the drag")
    func dragOrder() async {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.folder])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.order.current == ["points", "clear", "live", "live", "points", "clear", "perform"])
        #expect(rig.overlays.calls.current == [[GestureSample.start, GestureSample.drop], [GestureSample.start, GestureSample.drop]])
        #expect(rig.actor.liveCalls.current == [GestureSample.start, GestureSample.drop])
    }

    @Test("After an approval the re-check's live hit-test is cleared first too")
    func recheckOrder() async {
        let rig = gestureHarness(
            [.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.trash, GestureSample.photo, GestureSample.trash],
            confirm: true
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.actor.order.current == [
            "points", "clear", "live", "live", "points", "clear", "live", "live", "points", "clear", "perform",
        ])
    }

    @Test("No point to hit-test (a scroll) or no overlays: nothing is cleared and the action still runs")
    func nothingToClear() async {
        let scroll = gestureHarness([.perform(.scroll(.down, amount: 2))], live: [])
        #expect(await boundedTurn(scroll.harness))
        #expect(scroll.overlays.calls.current.isEmpty)
        #expect(scroll.actor.performed == [.scroll(.down, amount: 2)])

        let without = gestureHarness([.perform(WebSample.point)], live: [WebSample.search], overlays: false)
        #expect(await boundedTurn(without.harness))
        #expect(without.actor.order.current == ["live", "perform"])
        #expect(without.actor.performed == [WebSample.point])
    }

    @Test("Overlays that never answer: Kit waits at most the bound each time and the click still runs")
    func boundedWait() async {
        let rig = gestureHarness([.perform(WebSample.point)], live: [WebSample.search], hangingOverlays: true)
        // The overlays answer only if the turn has not ended by itself within 3 s (then `finished` is false).
        let finished = await boundedTurn(rig.harness, unblocking: [rig.overlays.release])
        #expect(finished)
        #expect(rig.overlays.calls.current.count == 2)
        #expect(rig.actor.performed == [WebSample.point])
        #expect(SessionTiming.live.overlayClearTimeoutMs == 150)
    }

    @Test("The executor's coordinate gestures are the planner's: skipped, nothing hit-tested, cleared or performed")
    func executorSkips() async {
        let actor = FakeActor()
        let overlays = FakeOverlays(order: actor.order)
        let executor = FakeExecutor(lines: ["click 400 250 double", "drag 400 250 to 450 280", "move 400 250"])
        let harness = Harness(mode: .act, actor: actor, executor: executor, overlays: overlays)
        #expect(await boundedTurn(harness))
        #expect(harness.events.skips.filter { $0 == Messages.clickPointReserved }.count == 3)
        #expect(actor.order.current.isEmpty)
        #expect(actor.performed.isEmpty)
    }
}

// MARK: - The target the action lands on

@Suite("Pointer gestures — .actionTarget names the target right before willPerform")
struct ActionTargetEventTests {
    @Test("A double click on a live «Cerca»: label and raw role, right before willPerform")
    func pointerClickTarget() async {
        let rig = gestureHarness([.perform(GestureSample.double)], live: [WebSample.search])
        #expect(await boundedTurn(rig.harness))
        #expect(eventsBeforeWillPerform(rig.harness.events.all) == [.actionTarget(label: "Cerca", role: "AXButton")])
        // Where the cursor goes: a 24 pt square around the point, as for `click x y` (a drag: where it starts).
        let frames = rig.harness.events.all.compactMap { event -> CGRect? in
            if case .willPerform(_, let frame) = event { return frame }
            return nil
        }
        #expect(frames == [CGRect(x: 388, y: 238, width: 24, height: 24)])
        #expect(TurnRun.frame(for: GestureSample.drag, target: GestureSample.photo) == CGRect(x: 388, y: 238, width: 24, height: 24))
        #expect(TurnRun.confirmationFrame(for: GestureSample.drag, target: GestureSample.photo) == GestureSample.photo.frame)
        #expect(TurnRun.confirmationFrame(for: GestureSample.hover, target: nil) == CGRect(x: 378, y: 228, width: 44, height: 44))
    }

    @Test("A press on element N names that row; a coordinate click the table identifies names the row too")
    func tableTargets() async {
        let press = gestureHarness([.perform(.press(4))], live: [])
        #expect(await boundedTurn(press.harness))
        #expect(eventsBeforeWillPerform(press.harness.events.all) == [.actionTarget(label: "Salva", role: "AXButton")])

        let click = gestureHarness([.perform(GestureSample.doubleOnSalva)], live: [])
        #expect(await boundedTurn(click.harness))
        #expect(eventsBeforeWillPerform(click.harness.events.all) == [.actionTarget(label: "Salva", role: "AXButton")])
        #expect(click.actor.liveCalls.current.isEmpty)
    }

    @Test("A drag names the dragged item")
    func dragTarget() async {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.folder])
        #expect(await boundedTurn(rig.harness))
        #expect(eventsBeforeWillPerform(rig.harness.events.all) == [.actionTarget(label: "foto.jpg", role: "AXImage")])
    }

    @Test("Never typed text: a field whose label holds the text being typed is named by its role only")
    func neverTypedText() {
        let field = element(2, "AXTextField", "Messaggio: ciao Marco", x: 0, y: 0, width: 100, height: 20, focused: true)
        #expect(TurnRun.actionTargetEvent(for: .type(element: nil, text: "ciao Marco"), target: field) == .actionTarget(label: nil, role: "AXTextField"))
        #expect(TurnRun.actionTargetEvent(for: .type(element: nil, text: "x"), target: field) == .actionTarget(label: "Messaggio: ciao Marco", role: "AXTextField"))
        #expect(TurnRun.actionTargetEvent(for: .press(1), target: nil) == nil)
        let blank = element(3, " ", "  ", x: 0, y: 0, width: 1, height: 1)
        #expect(TurnRun.actionTargetEvent(for: .press(3), target: blank) == nil)
    }

    @Test("Nothing known (a scroll): no .actionTarget")
    func noTarget() async {
        let rig = gestureHarness([.perform(.scroll(.down, amount: 2))], live: [])
        #expect(await boundedTurn(rig.harness))
        #expect(eventsBeforeWillPerform(rig.harness.events.all).allSatisfy { if case .actionTarget = $0 { false } else { true } })
    }
}

// MARK: - The gate

@Suite("Pointer gestures — clicks, drags and hovers through the gate")
struct PointerGateTests {
    @Test("Relaxed: a double click on a live «Cerca» runs without a panel, checked against that button")
    func doubleClickRuns() async {
        let rig = gestureHarness([.perform(GestureSample.double)], live: [WebSample.search])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.actor.performed == [GestureSample.double])
        #expect(rig.actor.pointExpectations.current == [WebSample.search])
    }

    @Test("A double click on a live «Acquista ora» asks like a coordinate click, naming the button")
    func doubleClickAsks() async throws {
        let rig = gestureHarness([.perform(GestureSample.double)], live: [WebSample.buy])
        #expect(await boundedTurn(rig.harness))
        let asked = try #require(rig.harness.confirmer.asked.first)
        #expect(asked.targetLabel == "Acquista ora")
        #expect(rig.actor.performed.isEmpty)
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "sensitive_word")
    }

    @Test("Strict: a double click on a point nothing identifies asks; relaxed runs it expecting nothing there")
    func unidentifiedDoubleClick() async {
        let strict = gestureHarness([.perform(GestureSample.double)], live: [], profile: .strict)
        #expect(await boundedTurn(strict.harness))
        #expect(strict.harness.confirmer.asked.count == 1)
        #expect(strict.actor.performed.isEmpty)

        let relaxed = gestureHarness([.perform(GestureSample.double)], live: [])
        #expect(await boundedTurn(relaxed.harness))
        #expect(relaxed.harness.confirmer.asked.isEmpty)
        #expect(relaxed.actor.pointExpectations.current == [nil])
    }

    @Test("Relaxed, in a terminal Core does not list: a double click on an unidentified point asks with Kit's unidentified_point")
    func terminalUnknownPoint() async {
        let rig = gestureHarness(
            [.perform(GestureSample.double)], live: [], snapshot: WebSample.snapshot(bundleID: "com.example.ops", app: "Terminale Pro")
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == TurnRun.unidentifiedPointCode)
        #expect(rig.actor.performed.isEmpty)
    }

    @Test("A gesture is judged on a table read for it, even right after a screenshot's own read")
    func freshTableForGesture() async throws {
        let changed = Locked(false)
        let buy = element(5, "AXButton", "Acquista ora", x: 380, y: 240, width: 90, height: 20)
        let reader = FakeReader { _ in changed.current ? WebSample.snapshot(elements: WebSample.elements + [buy]) : WebSample.snapshot() }
        let rig = gestureHarness(
            [.capture, .call { changed.withLock { $0 = true } }, .perform(GestureSample.double)], live: [WebSample.search], reader: reader
        )
        #expect(await boundedTurn(rig.harness))
        let asked = try #require(rig.harness.confirmer.asked.first)
        #expect(asked.targetLabel == "Acquista ora")
        #expect(rig.actor.performed.isEmpty)
    }

    @Test("Right after the planner's approved request (a fresh read), a gesture still reads the table for itself")
    func freshTableAfterPlannerApproval() async {
        let changed = Locked(false)
        let emptyTrash = element(5, "AXButton", "Svuota il cestino", x: 380, y: 240, width: 90, height: 20)
        let reader = FakeReader { _ in
            changed.current ? WebSample.snapshot(elements: WebSample.elements + [emptyTrash]) : WebSample.snapshot()
        }
        let rig = gestureHarness(
            [.confirm("Faccio doppio clic sul risultato"), .call { changed.withLock { $0 = true } }, .perform(GestureSample.double)],
            live: [WebSample.search], confirm: true, reader: reader
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.performed.isEmpty)
        #expect(rig.harness.events.denials.count == 1)
    }

    @Test("The screen cannot be read before a gesture: «before the click» failure, nothing performed")
    func unreadableBeforeGesture() async {
        let failing = Locked(false)
        let error = FakeError(message: "lettura negata")
        let reader = FakeReader { _ in
            if failing.current { throw error }
            return WebSample.snapshot()
        }
        let rig = gestureHarness([.call { failing.withLock { $0 = true } }, .perform(GestureSample.drag)], live: [], reader: reader)
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.performed.isEmpty)
        #expect(rig.harness.events.failures.contains(Messages.screenBeforeClickFailed(error)))
    }

    @Test("Approved click on a point nothing identifies: performed on the fresh table (the point was approved), not the shown one")
    func approvedUnknownPointOnFreshTable() async throws {
        let reader = FakeReader { index in
            Sample.snapshot(title: "Documento", elements: WebSample.elements, takenAt: 1_000 + Double(index))
        }
        let rig = gestureHarness([.perform(GestureSample.double)], live: [], profile: .strict, confirm: true, reader: reader)
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.performed == [GestureSample.double])
        let used = try #require(rig.actor.snapshots.last ?? nil)
        #expect(used.takenAt == Date(timeIntervalSince1970: 1_000 + Double(rig.harness.reader.calls - 1)))
    }

    @Test("Strict: a drag whose start only a container holds is an unidentified end (drag_unidentified_end)")
    func strictContainerStart() async throws {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [nil, GestureSample.folder], profile: .strict)
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "drag_unidentified_end")
        #expect(try #require(rig.harness.confirmer.asked.first).reason == Messages.dragUnidentifiedEnd)
    }

    @Test("A right click on an unidentified point opens a menu only: no panel, even in strict")
    func rightClick() async {
        let rig = gestureHarness([.perform(GestureSample.rightClick)], live: [], profile: .strict)
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.actor.performed == [GestureSample.rightClick])
    }

    @Test("⌥-click: Core's alternate_click, with Kit's text and the target's label")
    func optionClick() async throws {
        let rig = gestureHarness([.perform(GestureSample.optionClick)], live: [WebSample.search])
        #expect(await boundedTurn(rig.harness))
        let asked = try #require(rig.harness.confirmer.asked.first)
        #expect(asked.reason == Messages.alternateClick)
        #expect(asked.targetLabel == "Cerca")
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "alternate_click")
        #expect(rig.actor.performed.isEmpty)
    }

    @Test("Four clicks: denied with Kit's text, nothing performed, nobody asked")
    func invalidCount() async {
        let rig = gestureHarness([.perform(GestureSample.fourClicks)], live: [WebSample.search])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.actor.performed.isEmpty)
        #expect(rig.harness.events.denials.map(\.1) == [Messages.invalidClickCount])
    }

    @Test("A hover never asks (strict, nothing identified) and runs as a plain move")
    func hoverNeverAsks() async {
        let rig = gestureHarness([.perform(GestureSample.hover)], live: [], profile: .strict)
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.actor.performed == [GestureSample.hover])
        #expect(rig.actor.pointExpectations.current.isEmpty)
    }

    @Test("A hover in an app that became excluded: not performed, the turn stops")
    func hoverExcluded() async {
        let excludedNow = Locked(false)
        let reader = FakeReader { _ in
            excludedNow.current ? WebSample.snapshot(bundleID: "com.1password.1password", app: "1Password") : WebSample.snapshot()
        }
        let rig = gestureHarness([.call { excludedNow.withLock { $0 = true } }, .perform(GestureSample.hover)], live: [], reader: reader)
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.performed.isEmpty)
        #expect(rig.harness.events.failures.contains(Messages.excludedApp))
    }

    @Test("Relaxed drag between identified ends: no panel, both ends checked by the platform")
    func dragRuns() async {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.folder])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.actor.performed == [GestureSample.drag])
        #expect(rig.actor.pointExpectations.current == [GestureSample.photo])
        #expect(rig.actor.dropExpectations.current == [GestureSample.folder])
    }

    @Test("A drop on the Trash asks with Kit's text naming the drop; the panel names the dragged item")
    func dropOnTrash() async throws {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.trash])
        #expect(await boundedTurn(rig.harness))
        let asked = try #require(rig.harness.confirmer.asked.first)
        #expect(asked.targetLabel == "foto.jpg")
        #expect(asked.reason == Messages.dropOnTrash(on: "«Cestino»"))
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "drop_on_trash")
        #expect(rig.actor.performed.isEmpty)
    }

    @Test("The drop window's title counts: a drop inside a window titled «Cestino» asks")
    func trashWindowTitle() async {
        let rig = gestureHarness(
            [.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.folder], snapshot: WebSample.snapshot(title: "Cestino")
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "drop_on_trash")
        #expect(rig.actor.performed.isEmpty)
    }

    @Test("A drop on an upload zone asks (drop_upload)")
    func dropUpload() async throws {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.upload])
        #expect(await boundedTurn(rig.harness))
        let asked = try #require(rig.harness.confirmer.asked.first)
        #expect(asked.reason == Messages.dropUpload(on: "«Allega file»"))
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "drop_upload")
    }

    @Test("A denial at the drop end wins: nothing asked, nothing performed")
    func denialAtDrop() async {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.emptyTrash])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.actor.performed.isEmpty)
        #expect(rig.harness.events.denials.count == 1)
    }

    @Test("Strict: a drop point nothing identifies asks with drag_unidentified_end and Kit's text")
    func strictUnidentifiedEnd() async throws {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, nil], profile: .strict)
        #expect(await boundedTurn(rig.harness))
        let asked = try #require(rig.harness.confirmer.asked.first)
        #expect(asked.reason == Messages.dragUnidentifiedEnd)
        #expect(rig.harness.journal.details.first??.confirmations.first??.code == "drag_unidentified_end")
    }

    @Test("Relaxed: an unidentified drop point runs (expecting nothing there), except in a terminal")
    func relaxedUnidentifiedEnd() async {
        let plain = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, nil])
        #expect(await boundedTurn(plain.harness))
        #expect(plain.harness.confirmer.asked.isEmpty)
        #expect(plain.actor.dropExpectations.current == [nil])

        let terminal = gestureHarness(
            [.perform(GestureSample.drag)], live: [GestureSample.photo, nil],
            snapshot: WebSample.snapshot(bundleID: "com.example.ops", app: "Terminale Pro")
        )
        #expect(await boundedTurn(terminal.harness))
        #expect(terminal.harness.confirmer.asked.count == 1)
        #expect(terminal.harness.journal.details.first??.confirmations.first??.code == "drag_unidentified_end")
        #expect(terminal.actor.performed.isEmpty)
    }

    @Test("Approved drag on the Trash: re-checked at both ends, then performed with both expectations")
    func approvedDrag() async {
        let rig = gestureHarness(
            [.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.trash, GestureSample.photo, GestureSample.trash],
            confirm: true
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.performed == [GestureSample.drag])
        #expect(rig.actor.dropExpectations.current == [GestureSample.trash])
        #expect(rig.harness.journal.details.first??.confirmations.first??.result == .approved)
    }

    @Test("Approved, then another element at the drop point: refused before the drag, changedAt recheck")
    func dropChangedAfterApproval() async throws {
        let rig = gestureHarness(
            [.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.trash, GestureSample.photo, GestureSample.otherFolder],
            confirm: true
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.actor.performed.isEmpty)
        let entry = try #require(rig.harness.journal.details.first??.confirmations.first ?? nil)
        #expect(entry.result == .changedAfterApproval)
        #expect(entry.changedAt == "recheck")
    }

    @Test("A point gesture after a screenshot checks the app only, like a coordinate click")
    func sameScreen() {
        let before = WebSample.snapshot()
        var focusMoved = WebSample.elements
        focusMoved[1] = element(2, "AXTextField", "Cerca", x: 300, y: 100, width: 200, height: 24, focused: false)
        let after = WebSample.snapshot(elements: focusMoved)
        for action in [GestureSample.double, GestureSample.drag, GestureSample.hover] {
            #expect(TurnRun.sameScreen(before, after, for: action))
            #expect(!TurnRun.dependsOnFocus(action))
        }
    }
}

// MARK: - Texts

@Suite("Pointer gestures — texts for people")
struct GestureTextTests {
    @Test("Confirmation texts for the new reason codes: plain Italian, the drop named when known")
    func reasonTexts() {
        #expect(Messages.gestureReason(code: "drop_on_trash", drop: "«Cestino»") == "Rilasciarlo su «Cestino» lo sposta nel Cestino o lo elimina")
        #expect(Messages.gestureReason(code: "drop_on_trash", drop: nil) == "Rilasciarlo qui lo sposta nel Cestino o lo elimina")
        #expect(Messages.gestureReason(code: "drop_upload", drop: "«Allega file»") == "Rilasciarlo su «Allega file» può caricarlo online: il file lascerebbe il Mac")
        #expect(Messages.gestureReason(code: "drag_unidentified_end", drop: nil) == "Non riconosco con certezza cosa trascino o dove lo rilascio")
        #expect(Messages.gestureReason(code: "drop_target_missing", drop: nil) == "Non so dove verrebbe rilasciato")
        #expect(Messages.gestureReason(code: "alternate_click", drop: nil) == "Il clic con Opzione può eseguire un comando nascosto o scaricare un link")
        #expect(Messages.gestureReason(code: "invalid_click_count", drop: nil) == "Numero di clic non valido: posso fare clic una, due o tre volte")
        #expect(Messages.gestureReason(code: "sensitive_word", drop: nil) == nil)
    }

    @Test("Actions in words: named by label, else by role, else no name; never ids or coordinates")
    func actionWords() {
        let salva = ActionWords.name(label: "Salva", role: "AXButton")
        #expect(ActionWords.describe(GestureSample.double, target: salva) == "doppio clic su «Salva»")
        #expect(ActionWords.describe(GestureSample.rightClick, target: salva) == "clic destro su «Salva»")
        #expect(ActionWords.describe(GestureSample.optionClick, target: salva) == "clic su «Salva» tenendo premuto ⌥")
        #expect(ActionWords.describe(.pointerClick(x: 1, y: 2, button: .left, count: 3, modifiers: []), target: salva) == "triplo clic su «Salva»")
        #expect(ActionWords.describe(.pointerClick(x: 1, y: 2, button: .middle, count: 1, modifiers: []), target: salva) == "clic centrale su «Salva»")
        #expect(ActionWords.describe(GestureSample.hover, target: salva) == "porto il puntatore su «Salva»")
        #expect(ActionWords.describe(GestureSample.drag, target: "«foto.jpg»", drop: "«Cestino»") == "trascino «foto.jpg» su «Cestino»")
        #expect(ActionWords.describe(GestureSample.drag, target: "«foto.jpg»") == "trascino «foto.jpg»")
        #expect(ActionWords.describe(GestureSample.double, target: ActionWords.name(label: "", role: "AXButton")) == "doppio clic su un pulsante")
        #expect(ActionWords.describe(GestureSample.double, target: ActionWords.name(label: nil, role: "AXImage")) == "doppio clic su un'immagine")
        #expect(ActionWords.describe(GestureSample.double, target: nil) == "doppio clic")
        #expect(ActionWords.describe(GestureSample.drag, target: nil) == "trascino")
        #expect(ActionWords.describe(GestureSample.hover, target: nil) == "porto il puntatore")
        #expect(ActionWords.describe(.press(3), target: nil) == "clic")
        #expect(ActionWords.describe(.clickPoint(x: 400, y: 250), target: salva) == "clic su «Salva»")
        #expect(ActionWords.describe(.scroll(.down, amount: 3), target: nil) == "scorro giù di 3")
        #expect(ActionWords.describe(.type(element: 2, text: "segreto"), target: nil, redactingText: true) == "scrivo un testo")
        #expect(ActionWords.sentence(GestureSample.double, target: salva) == "Doppio clic su «Salva»")
        for action in [GestureSample.double, GestureSample.drag, GestureSample.hover, Action.press(3), Action.clickPoint(x: 400, y: 250)] {
            let text = ActionWords.describe(action, target: nil)
            #expect(!text.contains("#") && !text.contains("400") && !text.contains("250") && !text.contains("450"))
        }
    }

    @Test("The CLI's lines: the target named by the event before willPerform, no ids, no coordinates")
    func eventLines() {
        let line = SessionEventText.line(
            for: .willPerform(GestureSample.double, frame: CGRect(x: 388, y: 238, width: 24, height: 24)), mode: .act,
            target: (label: "Salva", role: "AXButton")
        )
        #expect(line == "eseguo: doppio clic su «Salva»")
        #expect(SessionEventText.line(for: .willPerform(.press(3), frame: CGRect(x: 100, y: 10, width: 80, height: 30)), mode: .dryRun)
            == "farei (Guida): clic")
        #expect(SessionEventText.line(for: .performed(GestureSample.hover, .ok), mode: .act, target: (label: nil, role: "AXLink"))
            == "fatto: porto il puntatore su un link")
        #expect(SessionEventText.line(for: .actionTarget(label: "Salva", role: "AXButton"), mode: .act) == "obiettivo: «Salva»")
        #expect(SessionEventText.line(for: .routed(.instant([.scroll(.down, amount: 3)])), mode: .dryRun) == "percorso: comando istantaneo (livello 1): scorro giù di 3")
    }

    @Test("The CLI printer names the element a label route clicks")
    func cliPrinter() async {
        let harness = Harness(collectsEvents: false)
        let lines = Locked<[String]>([])
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let code = await CommandLineTurn.run("clicca Salva", on: harness.session, mode: .dryRun, interrupts: interrupts) { line in
            lines.withLock { $0.append(line) }
        }
        #expect(code == 0)
        #expect(lines.current.contains("farei (Guida): clic su «Salva»"))
        #expect(!lines.current.contains { $0.contains("#3") })
        #expect(!lines.current.contains { $0.hasPrefix("obiettivo:") })
    }

    @Test("The session's note names gestures: a double click, a drag with both ends")
    func memoryLines() {
        let cerca = WebSample.search
        #expect(ActionSummary.entry(for: GestureSample.double, target: cerca)?.line == "doppio clic su «Cerca»")
        #expect(ActionSummary.entry(for: GestureSample.rightClick, target: cerca)?.line == "clic destro su «Cerca»")
        #expect(ActionSummary.entry(for: GestureSample.hover, target: cerca)?.line == "puntatore portato su «Cerca»")
        #expect(ActionSummary.entry(for: GestureSample.drag, target: GestureSample.photo, dropTarget: GestureSample.folder)?.line
            == "trascinato «foto.jpg» su «Documenti»")
        #expect(ActionSummary.entry(for: GestureSample.drag, target: nil)?.line == "trascinamento")
    }

    @Test("A drag's note in the next turn names both ends")
    func dragRemembered() async {
        let rig = gestureHarness([.perform(GestureSample.drag)], live: [GestureSample.photo, GestureSample.folder])
        #expect(await boundedTurn(rig.harness))
        #expect(await boundedTurn(rig.harness))
        #expect(rig.planner.contexts.last??.contains("trascinato «foto.jpg» su «Documenti»") == true)
    }

    @Test("«compito», never «task», in owner-facing texts")
    func compito() {
        let texts = [
            Messages.backgroundUsesAPICredit, Messages.backgroundDryRun("x"), Messages.backgroundBusy, Messages.backgroundFinished("x", "y"),
            Messages.backgroundFailed("x", "y"), Messages.backgroundCancelled, Messages.backgroundContinues, Messages.backgroundEndedEarly,
            Messages.backgroundsCancelled(2), Messages.backgroundsContinue, Messages.backgroundTasks([]), Messages.backgroundTasks(["x", "y"]), Messages.folderAtWork("x"),
            SessionEventText.line(for: .routed(.background("riordina")), mode: .act),
        ]
        for text in texts {
            #expect(!text.lowercased().split { !$0.isLetter }.contains("task"), "\(text)")
        }
        #expect(Messages.backgroundBusy.contains("compiti"))
    }
}

// MARK: - Zoom

@Suite("Pointer gestures — the planner's zoom")
struct PlannerZoomTests {
    @Test("A region capturer: the region at the screenshot's long edge, after a fresh table read")
    func zoomCaptures() async throws {
        let capturer = FakeRegionCapturer(frame: PlannerSample.frame, regionFrame: PlannerSample.frame)
        let region = CGRect(x: 100, y: 100, width: 200, height: 100)
        let rig = gestureHarness([.zoom(region)], live: [], capturer: capturer)
        let readsBefore = rig.harness.reader.calls
        #expect(await boundedTurn(rig.harness))
        #expect(rig.planner.zooms == ["frame"])
        let asked = try #require(capturer.regions.current.first)
        #expect(asked.0 == region)
        #expect(asked.1 == 1_280)
        #expect(rig.harness.reader.calls > readsBefore)
    }

    @Test("A capturer without regions: nil (the planner crops a screenshot instead)")
    func zoomWithoutRegions() async {
        let rig = gestureHarness([.zoom(CGRect(x: 0, y: 0, width: 10, height: 10))], live: [])
        #expect(await boundedTurn(rig.harness))
        #expect(rig.planner.zooms == ["nil"])
    }

    @Test("The same refusals as a screenshot: an excluded app in front ends the turn and nothing is captured")
    func zoomRefused() async {
        let excludedNow = Locked(false)
        let reader = FakeReader { _ in
            excludedNow.current ? WebSample.snapshot(bundleID: "com.1password.1password", app: "1Password") : WebSample.snapshot()
        }
        let capturer = FakeRegionCapturer(frame: PlannerSample.frame, regionFrame: PlannerSample.frame)
        let rig = gestureHarness(
            [.call { excludedNow.withLock { $0 = true } }, .zoom(CGRect(x: 0, y: 0, width: 10, height: 10))], live: [], reader: reader,
            capturer: capturer
        )
        #expect(await boundedTurn(rig.harness))
        #expect(rig.planner.zooms == ["cancelled"])
        #expect(capturer.regions.current.isEmpty)
        #expect(rig.harness.events.failures.contains(Messages.captureExcludedApp("1Password")))
    }
}

// MARK: - Owner takeover

@Suite("Pointer gestures — synthetic gestures never suspend the turn")
struct GestureTakeoverTests {
    @Test("While a drag and a hover run (their events marked synthetic by Platform, so no input reaches Kit), the turn goes on")
    func gesturesDoNotSuspend() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        actor.liveAnswers.withLock { $0 = [GestureSample.photo, GestureSample.folder] }
        let planner = FakePlanner([.perform(GestureSample.drag), .perform(GestureSample.hover)])
        let harness = visionHarness(planner: planner, reader: FakeReader(WebSample.snapshot()), actor: actor, profile: .relaxed)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        let entered = await eventually { actor.entered.isOpen }
        #expect(entered)
        try await Task.sleep(for: .milliseconds(100))
        #expect(harness.session.state == .acting)
        actor.release?.signal()
        let finished = await harness.events.waitForTurns(1)
        if !finished { harness.session.cancel() }
        #expect(await finishes(turn))
        #expect(finished)
        #expect(actor.performed == [GestureSample.drag, GestureSample.hover])
        #expect(!harness.events.spoken.contains(Messages.suspendedByUser))
        #expect(harness.journal.details.first??.ended != "suspended")
    }

    @Test("Real input during a drag still suspends it (the owner's hands win)")
    func realInputSuspends() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        actor.liveAnswers.withLock { $0 = [GestureSample.photo, GestureSample.folder] }
        let planner = FakePlanner([.perform(GestureSample.drag), .perform(GestureSample.hover)])
        let harness = visionHarness(planner: planner, reader: FakeReader(WebSample.snapshot()), actor: actor, profile: .relaxed)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { actor.entered.isOpen })
        harness.input.send(.userActivity)
        let suspended = await harness.events.waitUntil { _ in harness.events.spoken.contains(Messages.suspendedByUser) }
        actor.release?.signal()
        if !(await harness.events.waitForTurns(1)) { harness.session.cancel() }
        #expect(await finishes(turn))
        #expect(suspended)
        #expect(actor.performed == [GestureSample.drag])
    }
}
