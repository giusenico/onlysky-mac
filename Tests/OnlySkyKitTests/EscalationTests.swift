// What takes over a turn: routes it handles, and its actions going through Kit's own pipeline. Actions that find the screen changed: `RefusedClickTests`, `UndoneFailureTests`.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Escalation hook")
struct EscalationTests {
    @Test("The planner route goes to the hook; its actions pass the gate and the dry-run rules")
    func plannerRouteUsesHook() async {
        let sparse = Sample.snapshot(elements: Array(Sample.elements.prefix(2)))
        let hook = FakeEscalation(performing: [.scroll(.down, amount: 2), .type(element: 2, text: "x")])
        let harness = Harness(mode: .dryRun, reader: FakeReader(sparse), escalation: hook)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.all.contains(.routed(.planner)))
        #expect(hook.received.first?.route == .planner)
        #expect(hook.received.first?.snapshot == sparse)
        #expect(harness.events.willPerform == [.scroll(.down, amount: 2)])
        #expect(harness.events.denials.count == 1)
        #expect(hook.results.first == .performed(.ok))
        if case .denied = hook.results.last {} else { Issue.record("a denied action must come back as .denied") }
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("An escalate line hands over to the hook with route .executor")
    func escalateLineUsesHook() async {
        let hook = FakeEscalation(performing: [])
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["escalate", "press #3"]), escalation: hook)
        await harness.run(Sample.modelUtterance)

        #expect(hook.received.first?.route == .executor)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("After the hook returns, the perform it was given is inert")
    func performInertAfterReturn() async {
        let kept = Locked<ScriptedEscalation.Perform?>(nil)
        let hook = ScriptedEscalation { perform in kept.withLock { $0 = perform } }
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["escalate"]), escalation: hook)
        await harness.run(Sample.modelUtterance)
        let eventsAfterTurn = harness.events.all.count

        let late = await kept.current?(.press(3))
        if case .stopped = late {} else { Issue.record("a late call must come back as .stopped, got \(String(describing: late))") }
        #expect(harness.actor.performed.isEmpty)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(harness.events.all.count == eventsAfterTurn)
    }

    @Test("Concurrent calls into the hook's perform are serialised")
    func concurrentCallsSerialised() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let hook = ScriptedEscalation { perform in
            async let first = perform(.press(3))
            async let second = perform(.press(4))
            _ = await (first, second)
        }
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: ["escalate"]), escalation: hook)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        try await Task.sleep(for: .milliseconds(50))
        #expect(actor.performed.count == 1)

        actor.release?.signal()
        await turn.value
        _ = await harness.events.waitForTurns(1)
        #expect(actor.performed.count == 2)
        #expect(actor.maxConcurrent == 1)
    }
}
