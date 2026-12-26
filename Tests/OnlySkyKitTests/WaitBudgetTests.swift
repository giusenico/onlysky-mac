// A run has no limit on its actions. Time and money bound it, waits included.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("As many actions as the task needs")
struct WaitBudgetTests {
    @Test("Two hundred actions of the planner, and the task still ends by itself")
    func plannerActions() async {
        let planner = FakePlanner(
            [.capture] + Array(repeating: .perform(PlannerSample.onSalva), count: 200) + [.request], outcome: .done(summary: "Fatto.")
        )
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.count == 200)
        #expect(harness.events.spoken.last == "Fatto.")
        #expect(harness.journal.details.first??.ended == "done")
    }

    @Test("The executor's plan too")
    func executorActions() async {
        let executor = FakeExecutor(lines: Array(repeating: "press #4", count: 80))
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed.count == 80)
        #expect(harness.journal.records.first?.error == nil)
    }

    @Test("Waits still cost time: the time limit ends a run of waits alone")
    func waitsTakeTime() async {
        let waits = Array(repeating: FakePlanner.Step.perform(.wait(ms: 5_000)), count: 20)
        let limits = RunLimits(maxSeconds: 30)
        let harness = plannerHarness(planner: FakePlanner([.capture] + waits), limits: limits)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken.last == Messages.limit(.time, limits, performed: 0))
    }

    @Test("The live planner goes on for as many rounds as it takes")
    func livePlanner() async throws {
        let rounds = 120
        let http = ScriptedHTTP((0..<rounds).map { index in
            PlannerSSE.calls([
                PlannerSSE.Call(id: "s\(index)", name: "screenshot", input: "{}"),
                PlannerSSE.Call(id: "k\(index)", name: "key", input: #"{"text":"Down"}"#),
            ])
        } + [PlannerSSE.done("Ecco.")])
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: "test-key"), http: http, costMeter: meter)
        let escalation = PlannerEscalation(
            planner: services.planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()),
            displays: { DisplayLayout([PlannerSample.mainDisplay]) }
        )
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: escalation, costMeter: meter,
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        // The first round performs nothing: the model had not seen the screen when it asked. The one that takes over is shown it.
        #expect(harness.actor.performed.count == rounds - 1)
        #expect(harness.events.spoken.last == "Ecco.")
    }
}
