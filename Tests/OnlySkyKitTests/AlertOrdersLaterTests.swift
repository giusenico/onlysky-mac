// «Gira la pagina fra dieci minuti»: the Mac sets it with no model and does nothing now; when its time comes the order is judged as if said then.
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("An order for later, said the Italian way")
struct AlertOrdersLaterTests {
    @Test("Set alone, nothing done now; then what needs a click still asks for it", arguments: ["gira la pagina fra dieci minuti", "fra dieci minuti, gira la pagina"])
    func asksThen(_ said: String) async throws {
        let planner = FakePlanner([.perform(PlannerSample.onElimina)])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: FakeActor(), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
        try harness.session.start(preparingVoice: false)
        await harness.ask(said)
        #expect(harness.session.alerts.count == 1 && planner.runs.isEmpty && harness.actor.performed.isEmpty && harness.confirmer.asked.isEmpty)
        harness.advance(seconds: 601)
        #expect(await eventually { harness.confirmer.asked.count == 1 && planner.runs.count == 1 })
        #expect(harness.actor.performed.isEmpty)
    }
}
