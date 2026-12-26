// A long task that ends on a limit is not the end of the talk with it: what the owner says next is heard as an answer.
import Foundation
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("After a task that did not finish")
struct LongTaskTests {
    private func harness(_ steps: [FakePlanner.Step], limits: RunLimits = RunLimits(), meter: CostMeter = CostMeter()) -> Harness {
        let planner = FakePlanner([.capture] + steps, outcome: .done(summary: "Fatto."), meter: meter)
        return Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), limits: limits,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            costMeter: meter, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
    }

    @Test("Stopped by a limit: the conversation is open, as after a reply")
    func afterALimit() async {
        let harness = harness([.spend(sonnetSpend(usd: 0.6)), .request], limits: halfDollar)
        await harness.run(Sample.modelUtterance)
        #expect(harness.journal.records.first?.error?.contains("per un compito") == true)
        #expect(harness.session.inConversation(now: harness.clock.current))
    }

    @Test("What a task costs does not stop it")
    func costly() async {
        let harness = harness([.spend(sonnetSpend(usd: 3)), .request, .perform(PlannerSample.onSalva)])
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(harness.journal.records.first?.error == nil)
        #expect(!harness.events.spoken.contains { $0.contains("per un compito") })
    }

    @Test("Stopped by the owner: it is not")
    func afterAStop() async {
        let entered = Latch()
        let release = Latch()
        let harness = harness([.call { entered.signal(); await release.wait() }])
        defer { release.signal() }
        let turn = beginTurn(harness)
        #expect(await eventually { entered.isOpen })
        harness.session.cancel()
        #expect(await turnFinished(turn, harness))
        #expect(!harness.session.inConversation(now: harness.clock.current))
    }
}
