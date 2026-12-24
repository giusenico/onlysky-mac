// A failure that did nothing does not end the task; a locked Mac takes no orders.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("A failure that did nothing", .timeLimit(.minutes(1)))
struct UndoneFailureTests {
    private static let message = "impossibile verificare cosa c'è sopra #4: azione annullata"

    /// Every action but Return fails; `undone`: having done nothing.
    private func actor(undone: Bool) -> FakeActor {
        let actor = FakeActor { action, _ in action == FocusSample.returnKey ? .ok : .failed(Self.message) }
        actor.didNothing.withLock { $0 = undone }
        return actor
    }

    @Test("The planner is told and takes another way; any other failure still ends the task")
    func planner() async {
        let steps: [FakePlanner.Step] = [.capture, .perform(PlannerSample.onSalva), .perform(FocusSample.returnKey)]
        let goesOn = plannerHarness(planner: FakePlanner(steps), actor: actor(undone: true))
        await goesOn.run(Sample.modelUtterance)
        #expect(goesOn.actor.performed == [PlannerSample.onSalva, FocusSample.returnKey])
        #expect(goesOn.events.failures.isEmpty)

        let ends = plannerHarness(planner: FakePlanner(steps), actor: actor(undone: false))
        await ends.run(Sample.modelUtterance)
        #expect(ends.actor.performed == [PlannerSample.onSalva])
        #expect(ends.events.failures == [Messages.actionFailed(Self.message)])
    }

    @Test("So many in a row end it, as with refusals")
    func bounded() async {
        let planner = FakePlanner(Array(repeating: .perform(PlannerSample.onSalva), count: 6))
        let harness = plannerHarness(planner: planner, actor: actor(undone: true))
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed.count == TurnRun.maxRefusedInARow)
        #expect(harness.events.failures == [Messages.actionFailed(Self.message)])
    }

    @Test("A label's click and the executor's plan leave the rest to the planner, which is told; with none they fail", arguments: [true, false])
    func otherRoutes(hasPlanner: Bool) async throws {
        for executor in [nil, FakeExecutor(lines: ["press #4", "done"])] {
            let planner = FakePlanner([.capture])
            let harness = plannerHarness(
                planner: hasPlanner ? planner : nil, reader: FakeReader(executor == nil ? PlannerSample.snapshot() : Sample.snapshot()),
                actor: actor(undone: true), executor: executor
            )
            await harness.run(executor == nil ? "premi Salva" : Sample.modelUtterance)
            #expect(harness.actor.performed.count == 1)
            #expect(harness.events.failures == (hasPlanner ? [] : [Messages.actionFailed(Self.message)]))
            guard hasPlanner else { continue }
            #expect(planner.runs.count == 1)
            #expect(try #require(planner.alreadyDone.first ?? nil).contains("impossibile verificare"))
        }
    }

    @Test("The executor's plan refused twice: the planner, which sees the screen, goes on")
    func staleTwice() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(
            planner: planner, reader: FakeReader(Sample.snapshot()), actor: FakeActor { _, _ in .staleTarget }, executor: FakeExecutor(lines: ["press #4", "done"])
        )
        await harness.run(Sample.modelUtterance)
        #expect(planner.runs.count == 1)
        #expect(harness.events.failures.isEmpty)
    }
}

@Suite("A locked Mac takes no orders", .timeLimit(.minutes(1)))
struct LockedScreenTests {
    @Test("Heard while locked: nothing runs; unlocked, the same words do")
    func locked() async throws {
        let locked = Locked(true)
        let rig = try await ListeningRig.make(["apri Safari", "apri Safari"], mode: .act, spokenReplies: false, screenIsLocked: { locked.current })
        rig.listener.sayPartial("apri Safari", segment: 1, covers: true)
        #expect(await rig.hearIgnored(0))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.session.takeLetGo() == ["locked": 1])
        locked.withLock { $0 = false }
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.actor.performed == [.open(app: "Safari")])
    }

    @Test("A task that is running can still be stopped by voice")
    func stop() async throws {
        let locked = Locked(false)
        let release = FakeActor(holdUntilReleased: true)
        let rig = try await ListeningRig.make(["apri Safari", "ferma"], mode: .act, actor: release, spokenReplies: false, screenIsLocked: { locked.current })
        rig.listener.hear(0)
        await release.entered.wait()
        locked.withLock { $0 = true }
        rig.listener.hear(1)
        #expect(await eventually { rig.events.records.contains { $0.route == "stop" } || rig.harness.journal.records.contains { $0.route == "stop" } })
        release.release?.signal()
    }
}
