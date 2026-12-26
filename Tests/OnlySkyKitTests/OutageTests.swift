// Claude cannot be reached in the middle of a task: what the owner reads while it is tried again, and when it is given up.
// The tries themselves: `PlannerOutageTests` (Models).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Claude out of reach during a task")
struct OutageTests {
    @Test("Said once beside the task, which goes on")
    func said() async {
        let harness = plannerHarness(planner: FakePlanner([.capture, .away(true), .away(false), .perform(PlannerSample.onSalva)]))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.all.count { $0 == .aside(Messages.modelAway, done: true) } == 1)
        #expect(harness.actor.performed == [PlannerSample.onSalva] && harness.events.spoken.last == "Fatto.")
    }

    @Test("Given up: a written reply with the reason, and «continua» takes it up")
    func givenUp() async {
        let why = "Errore di rete: non riesco a raggiungere Claude."
        let harness = plannerHarness(planner: FakePlanner([.capture, .perform(PlannerSample.onSalva), .away(true)], outcome: .failed(why), ending: .unreachable))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken.last == "\(why) 1 azione eseguita. Di' «continua» per riprendere.")
        #expect(harness.events.failures.isEmpty && harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }

    @Test("The time limit that falls meanwhile says that Claude was not answering", arguments: [true, false])
    func limit(isAway: Bool) async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let hang = Latch()
        let planner = FakePlanner([
            .capture, .away(true), .away(isAway),
            .call {
                clock.withLock { $0 += 310 }
                await hang.wait()
            },
        ], honoursStops: false)
        let harness = plannerHarness(planner: planner, clock: clock)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        if await !eventually({ planner.ended.isOpen }) { hang.signal() }
        await turn.value
        _ = await harness.events.waitForTurns(1)
        let line = harness.events.spoken.last ?? ""
        #expect(line == Messages.limit(.time, RunLimits(), performed: 0, modelAway: isAway))
        #expect(line.contains("Claude non rispondeva") == isAway && line.contains("«continua»"))
    }
}
