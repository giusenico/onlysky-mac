// Every planner action is judged on the screen as it is when it runs, not as the model saw it: a dialog
// that appears while the model thinks must not receive the planner's `key return`. Kit compares the table
// read at screenshot time with the one read right before the action (frontmost app, focused element) and
// answers "stale" instead of performing when they differ.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

enum FocusSample {
    static let returnKey = Action.key(KeyChord(modifiers: [], key: "return"))

    /// The planner table with the focus moved to a new destructive default button.
    static var dialog: UISnapshot {
        var elements = PlannerSample.elements.map { item in
            element(item.id, item.role, item.label, x: item.frame.minX, y: item.frame.minY,
                    width: item.frame.width, height: item.frame.height, focused: false)
        }
        elements.append(element(9, "AXButton", "Elimina tutto", x: 300, y: 250, width: 120, height: 30, focused: true))
        return PlannerSample.snapshot(elements: elements, takenAt: 3_000)
    }

    /// Same app, same focus, one more element: a fresh table that changed nothing that matters.
    static var sameFocus: UISnapshot {
        PlannerSample.snapshot(elements: PlannerSample.elements + [element(9, "AXStaticText", "Pronto", x: 10, y: 700, width: 80, height: 20)], takenAt: 3_000)
    }
}

@Suite("Planner actions on a fresh screen")
struct PlannerFreshnessTests {
    /// The planner table with the focused field «Cerca» (300,100 200×24) moved and resized.
    static func cercaShifted(dx: Double = 0, dy: Double = 0, dw: Double = 0, dh: Double = 0, label: String = "Cerca", role: String = "AXTextField") -> UISnapshot {
        let elements = PlannerSample.elements.map { item in
            item.id == 2
                ? element(2, role, label, x: 300 + dx, y: 100 + dy, width: 200 + dw, height: 24 + dh, focused: true)
                : item
        }
        return PlannerSample.snapshot(elements: elements, takenAt: 3_000)
    }

    @Test("The focused element's frame within 8 pt (origin and size) is the same screen; beyond 8 pt it is not", arguments: [
        (0.0, 0.0, 0.0, 0.0, true), (8.0, 0.0, 0.0, 0.0, true), (0.0, -8.0, 0.0, 0.0, true), (0.0, 0.0, 8.0, -8.0, true),
        (5.0, 5.0, 5.0, 5.0, true), (8.5, 0.0, 0.0, 0.0, false), (0.0, 9.0, 0.0, 0.0, false), (0.0, 0.0, -9.0, 0.0, false),
        (0.0, 0.0, 0.0, 12.0, false),
    ])
    func frameTolerance(dx: Double, dy: Double, dw: Double, dh: Double, same: Bool) {
        #expect(TurnRun.sameScreen(PlannerSample.snapshot(), Self.cercaShifted(dx: dx, dy: dy, dw: dw, dh: dh), for: FocusSample.returnKey) == same)
    }

    @Test("Role and label of the focused element still compare exactly (for `key return`); the app too")
    func roleAndLabelExact() {
        #expect(!TurnRun.sameScreen(PlannerSample.snapshot(), Self.cercaShifted(label: "Cerca in tutto"), for: FocusSample.returnKey))
        #expect(!TurnRun.sameScreen(PlannerSample.snapshot(), Self.cercaShifted(role: "AXSearchField"), for: FocusSample.returnKey))
        let other = Sample.snapshot(app: "Terminale", bundleID: "com.apple.Terminal", elements: PlannerSample.elements)
        #expect(!TurnRun.sameScreen(PlannerSample.snapshot(), other, for: FocusSample.returnKey))
    }

    @Test("A layout still settling (the focused field moved 4 pt) → the action runs, no stale")
    func settlingLayoutIsNotStale() async {
        let settled = Self.cercaShifted(dx: 4, dy: 3)
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), settled])
        let planner = FakePlanner([.capture, .perform(.scroll(.down, amount: 2))])
        let harness = plannerHarness(planner: planner, reader: reader)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.scroll(.down, amount: 2)])
        #expect(planner.results == [.performed(.ok)])
        #expect(harness.events.skips.isEmpty)
    }

    @Test("The focus moved between the screenshot and `key return` → nothing performed, the planner is told stale")
    func focusChangedIsStale() async {
        // Reads: the turn's table, the one at screenshot time, the one right before the key.
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), FocusSample.dialog])
        let planner = FakePlanner([.capture, .perform(FocusSample.returnKey)])
        let harness = plannerHarness(planner: planner, reader: reader, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results == [.performed(.staleTarget)])
        #expect(harness.events.skips == [Messages.screenChangedSinceScreenshot])
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The frontmost app changed between the screenshot and the action → stale, nothing performed")
    func appChangedIsStale() async {
        let other = Sample.snapshot(app: "Terminale", bundleID: "com.apple.Terminal", elements: PlannerSample.elements, takenAt: 3_000)
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), other])
        let planner = FakePlanner([.capture, .perform(.scroll(.down, amount: 2))])
        let harness = plannerHarness(planner: planner, reader: reader)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results == [.performed(.staleTarget)])
    }

    @Test("Same app and focus → performed, gated and performed against the table read right before it")
    func sameFocusPerformedOnFreshTable() async {
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), FocusSample.sameFocus])
        let planner = FakePlanner([.capture, .perform(FocusSample.returnKey)])
        let harness = plannerHarness(planner: planner, reader: reader, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [FocusSample.returnKey])
        #expect(harness.actor.snapshots == [FocusSample.sameFocus])
        #expect(planner.results == [.performed(.ok)])
    }

    @Test("The fourth mismatch in a row stops the turn with a readable message")
    func fourthMismatchStops() async {
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), FocusSample.dialog])
        let planner = FakePlanner([.capture, .perform(FocusSample.returnKey), .perform(FocusSample.returnKey), .perform(FocusSample.returnKey), .perform(FocusSample.returnKey)], honoursStops: false)
        let harness = plannerHarness(planner: planner, reader: reader, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results.count == 4 && planner.results.dropLast().allSatisfy { $0 == .performed(.staleTarget) })
        if case .stopped = planner.results.last {} else { Issue.record("expected .stopped, got \(planner.results)") }
        #expect(harness.events.failures == [Messages.screenChangedTwice])
    }

    @Test("A new screenshot after a stale answer makes the next action judged against it")
    func newScreenshotResetsTheReference() async {
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), FocusSample.dialog])
        let planner = FakePlanner([.capture, .perform(FocusSample.returnKey), .capture, .perform(.scroll(.down, amount: 2))])
        let harness = plannerHarness(planner: planner, reader: reader, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.staleTarget), .performed(.ok)])
        #expect(harness.actor.performed == [.scroll(.down, amount: 2)])
    }

    @Test("Within a batch, a change caused by the planner's own action is expected: the next action still runs")
    func ownActionChangeIsExpected() async {
        // After the click on «Salva» the focus moves (the click did it).
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), PlannerSample.snapshot(takenAt: 2_500), FocusSample.dialog])
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .perform(.scroll(.down, amount: 2))])
        let harness = plannerHarness(planner: planner, reader: reader, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [PlannerSample.onSalva, .scroll(.down, amount: 2)])
        #expect(planner.results == [.performed(.ok), .performed(.ok)])
    }

    @Test("Approved, but the re-check asks for a different confirmation → the planner gets denied, no visible error")
    func changedAfterApprovalIsDeniedToPlanner() async {
        let changed = PlannerSample.snapshot(elements: PlannerSample.elements.map { item in
            item.id == 4 ? element(4, "AXButton", "Salva", x: 200, y: 200, width: 80, height: 30, value: "Elimina tutto") : item
        }, takenAt: 4_000)
        // Reads: turn, screenshot, before the click, the refocus poll after the approval.
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), PlannerSample.snapshot(takenAt: 3_000), changed])
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let harness = plannerHarness(planner: planner, reader: reader, confirm: true, scorer: FakeScorer(risk: 0.9))
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed.isEmpty)
        guard case .denied(let reason) = planner.results.first else {
            Issue.record("expected .denied, got \(planner.results)")
            return
        }
        #expect(reason.contains("Dopo la conferma"))
        #expect(harness.events.denials.count == 1)
        #expect(harness.events.failures.isEmpty)
    }
}
