// L2: the gate's context carries the labels around the target (what contains the click point or the
// target) and the window's static texts (≤ 60, ≤ 200 characters each), on every route.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Gate context: containers and window texts")
struct GateContextTests {
    /// Sample table plus a link card «Account di Mario» around «Salva» (#3) and two static texts.
    static let table: UISnapshot = {
        var elements = Sample.elements
        elements.append(element(21, "AXLink", "Account di Mario", x: 90, y: 0, width: 300, height: 50))
        elements.append(element(22, "AXStaticText", "Documento salvato alle 10:00", x: 400, y: 300, width: 200, height: 20))
        elements.append(element(23, "AXStaticText", "   ", x: 400, y: 330, width: 200, height: 20))
        elements.append(element(24, "AXStaticText", String(repeating: "z", count: 300), x: 400, y: 360, width: 200, height: 20))
        return Sample.snapshot(elements: elements)
    }()

    static let texts = ["Documento salvato alle 10:00", String(repeating: "z", count: 200)]

    @Test("Containers of a #N target and of a click point; the target itself excluded")
    func containers() {
        let salva = Self.table.element(3)
        #expect(TurnRun.containerLabels(for: .press(3), target: salva, in: Self.table) == ["Account di Mario"])
        let point = TurnRun.containerLabels(for: .clickPoint(x: 140, y: 25), target: salva, in: Self.table)
        #expect(point == ["Account di Mario"])
        #expect(TurnRun.containerLabels(for: .clickPoint(x: 700, y: 550), target: Self.table.element(7), in: Self.table).isEmpty)
        #expect(TurnRun.containerLabels(for: .scroll(.down, amount: 1), target: nil, in: Self.table).isEmpty)
    }

    @Test("Window texts: static texts only, blank ones left out, 200 characters each, at most 60")
    func windowTexts() {
        #expect(TurnRun.windowTexts(in: Self.table) == Self.texts)
        let many = Sample.snapshot(elements: (1...80).map { element($0, "AXStaticText", "riga \($0)", x: 0, y: Double($0), width: 10, height: 1) })
        let texts = TurnRun.windowTexts(in: many)
        #expect(texts.count == 60)
        #expect(texts.first == "riga 1" && texts.last == "riga 60")
    }

    private func expectContext(_ call: FakeScorer.Call?, containers: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(call?.context?.windowTexts == Self.texts, sourceLocation: sourceLocation)
        #expect(call?.context?.containerLabels == containers, sourceLocation: sourceLocation)
    }

    @Test("Element route («clicca Salva») passes both")
    func elementRoute() async {
        let scorer = FakeScorer(risk: 0.0)
        let harness = Harness(mode: .act, reader: FakeReader(Self.table), scorer: scorer)
        await harness.run("clicca Salva")
        expectContext(scorer.received.first, containers: ["Account di Mario"])
    }

    @Test("Instant route («premi invio», the focused field) passes both")
    func instantRoute() async {
        let scorer = FakeScorer(risk: 0.0)
        let harness = Harness(mode: .act, reader: FakeReader(Self.table), scorer: scorer)
        await harness.run("premi invio")
        expectContext(scorer.received.first, containers: [])
    }

    @Test("Executor route (press #3) passes both")
    func executorRoute() async {
        let scorer = FakeScorer(risk: 0.0)
        let harness = Harness(mode: .act, reader: FakeReader(Self.table), executor: FakeExecutor(lines: ["press #3"]), scorer: scorer)
        await harness.run(Sample.modelUtterance)
        expectContext(scorer.received.first, containers: ["Account di Mario"])
    }

    @Test("Planner route (a click on an identified leaf) passes both")
    func plannerRoute() async {
        let scorer = FakeScorer(risk: 0.0)
        var elements = PlannerSample.elements
        elements.append(element(30, "AXStaticText", "Documento salvato alle 10:00", x: 900, y: 700, width: 200, height: 20))
        elements.append(element(31, "AXLink", "Scheda Salva", x: 190, y: 190, width: 120, height: 50))
        let table = PlannerSample.snapshot(elements: elements)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let harness = Harness(
            mode: .act, reader: FakeReader(table), scorer: scorer,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        let call = scorer.received.first
        #expect(call?.context?.windowTexts == ["Documento salvato alle 10:00"])
        #expect(call?.context?.containerLabels == ["Scheda Salva"])
    }
}
