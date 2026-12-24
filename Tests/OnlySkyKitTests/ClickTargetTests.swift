// A coordinate click whose point the element table cannot pin down is an unknown point: the user decides,
// whatever a decider would score. The table omits unlabeled controls and stops at `maxElements` rows, so a
// hit on a container (a cell, a row, a group…) or on a full table may land on a control nobody judged.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

enum CellSample {
    /// #1 a labeled cell (an unlabeled trash icon inside it is not in the table), #2 a labeled button,
    /// #3 the list around them.
    static let elements = [
        element(1, "AXCell", "Fattura marzo", x: 100, y: 100, width: 300, height: 30),
        element(2, "AXButton", "Apri", x: 420, y: 100, width: 60, height: 30),
        element(3, "AXList", "Documenti", x: 0, y: 0, width: 600, height: 400),
    ]

    static let insideCell = Action.clickPoint(x: 380, y: 115)
    static let onButton = Action.clickPoint(x: 450, y: 115)
}

@Suite("Coordinate click targets")
struct ClickTargetTests {
    @Test("A click inside a labeled cell asks for confirmation even with a decider scoring 0, saying what is known")
    func clickInsideCell() async {
        let scorer = FakeScorer(risk: 0.0)
        let planner = FakePlanner([.capture, .perform(CellSample.insideCell)])
        let harness = plannerHarness(planner: planner, reader: FakeReader(PlannerSample.snapshot(elements: CellSample.elements)), scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.reason) == ["clic in un punto dentro \"Fattura marzo\" (cella) — elemento non identificato"])
        #expect(scorer.received.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Approved, the cell click runs: the re-check after approval applies the same rule")
    func approvedCellClickRuns() async {
        let planner = FakePlanner([.capture, .perform(CellSample.insideCell)])
        let harness = plannerHarness(planner: planner, reader: FakeReader(PlannerSample.snapshot(elements: CellSample.elements)), confirm: true)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [CellSample.insideCell])
    }

    @Test("A click on a labeled button goes through the normal gate (the decider judges it, no confirmation)")
    func clickOnButton() async {
        let scorer = FakeScorer(risk: 0.0)
        let planner = FakePlanner([.capture, .perform(CellSample.onButton)])
        let harness = plannerHarness(planner: planner, reader: FakeReader(PlannerSample.snapshot(elements: CellSample.elements)), scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(scorer.received.map(\.target?.label) == ["Apri"])
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.actor.performed == [CellSample.onButton])
    }

    /// The cell sample plus rows up to `maxElements` (150): a full table.
    private static var fullTable: [UIElement] {
        var rows = CellSample.elements
        for id in 4...150 {
            rows.append(element(id, "AXStaticText", "Riga \(id)", x: 700, y: Double(id * 5), width: 100, height: 4))
        }
        return rows
    }

    @Test("A full table and a click on a labeled button → the normal gate (Platform refuses hidden controls under a leaf)")
    func fullTableLeafNormalGate() async {
        let scorer = FakeScorer(risk: 0.0)
        let planner = FakePlanner([.capture, .perform(CellSample.onButton)])
        let harness = plannerHarness(planner: planner, reader: FakeReader(PlannerSample.snapshot(elements: Self.fullTable)), scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(scorer.received.map(\.target?.label) == ["Apri"])
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.actor.performed == [CellSample.onButton])
    }

    @Test("A full table and a click on no element → confirmation, with the same text as in a table that is not full")
    func fullTableNoHitNeedsConfirmation() async {
        let scorer = FakeScorer(risk: 0.0)
        let nowhere = Action.clickPoint(x: 1_000, y: 780)
        let planner = FakePlanner([.capture, .perform(nowhere)])
        let harness = plannerHarness(planner: planner, reader: FakeReader(PlannerSample.snapshot(elements: Self.fullTable)), scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.reason) == [Messages.unknownElementAtPoint])
        #expect(scorer.received.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("The unknown-point text does not depend on how full the table is (the re-check after approval cannot flip)")
    func unknownPointTextIgnoresFullness() async {
        let short = plannerHarness(planner: FakePlanner([.capture, .perform(CellSample.insideCell)]),
                                   reader: FakeReader(PlannerSample.snapshot(elements: CellSample.elements)))
        let full = plannerHarness(planner: FakePlanner([.capture, .perform(CellSample.insideCell)]),
                                  reader: FakeReader(PlannerSample.snapshot(elements: Self.fullTable)))
        await short.run(Sample.modelUtterance)
        await full.run(Sample.modelUtterance)

        #expect(short.confirmer.asked.map(\.reason) == ["clic in un punto dentro \"Fattura marzo\" (cella) — elemento non identificato"])
        #expect(full.confirmer.asked.map(\.reason) == short.confirmer.asked.map(\.reason))
    }

    @Test("Approved with a table that filled up meanwhile: the re-check gives the same text, the click runs")
    func approvalSurvivesRowCountChange() async {
        // Reads: turn, screenshot, before the click (short table), the refocus read after the approval (full).
        let reader = FakeReader(sequence: [
            PlannerSample.snapshot(elements: CellSample.elements), PlannerSample.snapshot(elements: CellSample.elements, takenAt: 2_000),
            PlannerSample.snapshot(elements: CellSample.elements, takenAt: 3_000), PlannerSample.snapshot(elements: Self.fullTable, takenAt: 4_000),
        ])
        let planner = FakePlanner([.capture, .perform(CellSample.insideCell)])
        let harness = plannerHarness(planner: planner, reader: reader, confirm: true)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [CellSample.insideCell])
    }

    @Test("A click x y after the executor's hand-over follows the same rule (a point only inside the window group)")
    func hookClickInsideGroup() async {
        let scorer = FakeScorer(risk: 0.0)
        let hook = FakeEscalation(performing: [.clickPoint(x: 700, y: 500)])
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["escalate"]), scorer: scorer, escalation: hook)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.reason) == ["clic in un punto dentro \"Contenuto\" (gruppo) — elemento non identificato"])
        #expect(scorer.received.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }

    // MARK: - The frame shown on the approval panel (C1)

    @Test("An unknown point → a 44×44 pt square centred on it (no element, or a container)")
    func unknownPointFrame() async {
        let nowhere = plannerHarness(planner: FakePlanner([.capture, .perform(PlannerSample.nowhere)]))
        let cell = plannerHarness(planner: FakePlanner([.capture, .perform(CellSample.insideCell)]),
                                  reader: FakeReader(PlannerSample.snapshot(elements: CellSample.elements)))
        await nowhere.run(Sample.modelUtterance)
        await cell.run(Sample.modelUtterance)

        #expect(nowhere.confirmer.asked.map(\.targetFrame) == [CGRect(x: 878, y: 578, width: 44, height: 44)])
        #expect(cell.confirmer.asked.map(\.targetFrame) == [CGRect(x: 358, y: 93, width: 44, height: 44)])
    }

    @Test("A click on an identified element → that element's frame")
    func hitElementFrame() async {
        // «Elimina» needs confirmation (lexical floor).
        let harness = plannerHarness(planner: FakePlanner([.capture, .perform(PlannerSample.onElimina)]))
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.targetFrame) == [CGRect(x: 100, y: 100, width: 80, height: 30)])
    }

    @Test("A #N action → the target element's frame")
    func elementActionFrame() async {
        // «Invia» (#5) needs confirmation (lexical floor).
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]))
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.targetFrame) == [CGRect(x: 280, y: 10, width: 80, height: 30)])
    }

    @Test("Leaf roles are judged as themselves; containers and unknown roles are not", arguments: [
        ("AXButton", true), ("AXLink", true), ("AXCheckBox", true), ("AXRadioButton", true), ("AXMenuItem", true),
        ("AXMenuButton", true), ("AXPopUpButton", true), ("AXTextField", true), ("AXTextArea", true),
        ("AXStaticText", true), ("AXImage", true), ("AXTab", true), ("AXSlider", true), ("AXDisclosureTriangle", true),
        ("AXComboBox", true), ("AXCell", false), ("AXRow", false), ("AXGroup", false), ("AXOutline", false),
        ("AXTable", false), ("AXList", false), ("AXScrollArea", false), ("AXWebArea", false), ("AXToolbar", false),
        ("AXSplitGroup", false), ("AXTabGroup", false), ("AXLayoutArea", false), ("AXWindow", false), ("AXSomethingNew", false),
    ])
    func leafRoles(_ role: String, _ leaf: Bool) {
        #expect(ClickTarget.isLeaf(role: role) == leaf)
    }
}
