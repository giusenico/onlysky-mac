// L5: macOS secure keyboard input on (a password field, Terminal's Secure Keyboard Entry) → the double
// Escape could not reach OnlySky, so nothing acts: one line, shown and spoken, and the turn ends.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Secure keyboard input")
struct SecureInputTests {
    static let on = SecureInputProbe { true }

    @Test("Act mode, secure input on: no input action, no decider call, one line shown and spoken")
    func refusedBeforeTheFirstAction() async {
        let scorer = FakeScorer(risk: 0.0)
        let harness = Harness(mode: .act, scorer: scorer, secureInput: Self.on)
        await harness.run("scorri giù")

        #expect(harness.actor.performed.isEmpty)
        #expect(scorer.received.isEmpty)
        #expect(harness.events.spoken == [Messages.secureInputOn])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.first?.error == Messages.secureInputOn)
        #expect(await eventually { harness.speaker.spoken == [Messages.secureInputOn] })
        #expect(Messages.secureInputOn == "Inserimento sicuro attivo (campo password o Terminale protetto): non agisco finché non lo disattivi")
    }

    @Test("«apri Safari» and dry-run are not input actions on the frontmost app: unaffected")
    func openAndDryRunUnaffected() async {
        let acting = Harness(mode: .act, secureInput: Self.on)
        await acting.run("apri Safari")
        #expect(acting.actor.performed == [.open(app: "Safari")])

        let dry = Harness(mode: .dryRun, secureInput: Self.on)
        await dry.run("scorri giù")
        #expect(dry.events.willPerform == [.scroll(.down, amount: 3)])
        #expect(!dry.events.spoken.contains(Messages.secureInputOn))
    }

    @Test("The actor refuses mid-turn (secure input turned on meanwhile) → the same line, not a generic failure")
    func actorRefusalMidTurn() async {
        let actor = FakeActor { action, _ in
            action == .press(4) ? .failed(SecureInputProbe.refusalMessage) : .ok
        }
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #3", "press #4", "press #5"]))
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3), .press(4)])
        #expect(harness.events.spoken == [Messages.secureInputOn])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.first?.error == Messages.secureInputOn)
    }

    @Test("Planner route, secure input on: no screenshot, no request, the same line")
    func plannerRefused() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: capturer, secureInput: Self.on
        )
        await harness.run(Sample.modelUtterance)

        #expect(planner.runs.isEmpty)
        #expect(capturer.captures == 0)
        #expect(harness.events.spoken == [Messages.secureInputOn])
        #expect(harness.actor.performed.isEmpty)
    }
}
