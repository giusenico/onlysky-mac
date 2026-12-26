// Kit's own bound on a confirmation: unanswered for 120 s (the session's clock) it counts as denied,
// whatever the confirmer does (the app's panel closes by itself a little earlier, the command-line prompt never).
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Confirmation time bound")
struct ConfirmationTimeoutTests {
    @Test("Unanswered for 120 s → denied with a readable note; nothing performed; the run's time limit did not fire")
    func unansweredConfirmationIsDenied() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        // «Invia» (#5) always needs confirmation (lexical floor).
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]), clock: clock, holdConfirmation: true)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await harness.confirmer.entered.wait()

        clock.withLock { $0 = $0.addingTimeInterval(119) }
        try? await Task.sleep(for: .milliseconds(30))   // many polls
        #expect(harness.session.state == .awaitingConfirmation)

        clock.withLock { $0 = $0.addingTimeInterval(2) }
        let ended = await eventually { harness.session.state != .awaitingConfirmation }
        #expect(ended)
        if !ended { harness.confirmer.release?.signal() }   // unblock so the test fails instead of hanging
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(harness.actor.performed.isEmpty)
        let denial = harness.events.denials.first
        #expect(denial?.0 == .press(5))
        #expect(denial?.1 == Messages.notConfirmed(Messages.confirmationTimedOut))
        #expect(!harness.events.failures.contains { $0.hasPrefix("Il tempo per un compito") })
    }

    @Test("Answered in time → the bound does nothing")
    func answeredInTime() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]), confirm: true, clock: clock, holdConfirmation: true)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await harness.confirmer.entered.wait()
        clock.withLock { $0 = $0.addingTimeInterval(100) }
        try? await Task.sleep(for: .milliseconds(20))
        harness.confirmer.release?.signal()
        await turn.value

        #expect(harness.actor.performed == [.press(5)])
        #expect(harness.events.denials.isEmpty)
    }

    @Test("The panel closed with nobody there → said and journaled as no answer, never as the owner's no")
    func panelUnanswered() async {
        let gated = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]), confirm: true)
        gated.confirmer.isAway.withLock { $0 = true }
        await gated.run(Sample.modelUtterance)
        #expect(gated.actor.performed.isEmpty)
        #expect(gated.events.denials.map(\.1) == [Messages.notConfirmed(Messages.confirmationTimedOut)])
        #expect(gated.journal.details.first??.confirmations.first??.result == .timeout)

        let planner = FakePlanner([.confirm("Invio la mail?")])
        let asking = visionHarness(planner: planner, confirm: true)
        asking.confirmer.isAway.withLock { $0 = true }
        await asking.run(Sample.modelUtterance)
        #expect(planner.confirmations == [.timedOut])
        #expect(asking.events.skips.contains(Messages.plannerNotConfirmed(timedOut: true)))
        #expect(asking.journal.details.first??.confirmations.first??.result == .timeout)
    }

    @Test("The bound is the session's timing (120 s by default)")
    func defaultBound() {
        #expect(SessionTiming().confirmationTimeoutMs == 120_000)
    }
}

@Suite("Latency marks")
struct LatencyMarkTests {
    @Test("Planner route: the first planner response marks the first token (also a done with no tool call)")
    func plannerMarksFirstToken() async {
        // A capture, then a stop: only the capture can mark (a stop is not a planner response Kit reports).
        let capturing = plannerHarness(planner: FakePlanner([.capture], outcome: .stopped("Mi fermo.")))
        await capturing.run(Sample.modelUtterance)
        #expect(capturing.journal.records.first?.marks["firstToken"] != nil)

        let acting = plannerHarness(planner: FakePlanner([.perform(.scroll(.down, amount: 2))], outcome: .stopped("Mi fermo.")))
        await acting.run(Sample.modelUtterance)
        #expect(acting.journal.records.first?.marks["firstToken"] != nil)

        let answering = plannerHarness(planner: FakePlanner([], outcome: .done(summary: "Fatto.")))
        await answering.run(Sample.modelUtterance)
        #expect(answering.journal.records.first?.marks["firstToken"] != nil)
    }

    @Test("No request, no first token: the planner refused before starting, or no key")
    func noRequestNoMark() async {
        let noKey = plannerHarness(planner: nil)
        await noKey.run(Sample.modelUtterance)
        #expect(noKey.journal.records.first?.marks["firstToken"] == nil)

        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: PlannerSample.elements)
        let refused = plannerHarness(planner: FakePlanner([.capture]), reader: FakeReader(excluded))
        await refused.run(Sample.modelUtterance)
        #expect(refused.journal.records.first?.marks["firstToken"] == nil)
    }
}

@Suite("Exclusions: one matching rule")
struct ExclusionRuleTests {
    @Test("The planner's capture refusal matches as the safety policy does", arguments: [
        "com.1password.1password", "COM.1PASSWORD.1PASSWORD.helper", "local.onlysky.app", "Local.OnlySky.App.Settings",
        "com.1password.1password2", "com.apple.TextEdit", "",
    ])
    func sameAsPolicy(_ bundleID: String) {
        let policy = SafetyPolicy.default
        #expect(CaptureGuard.isExcluded(bundleID, by: policy.excludedBundleIDs) == policy.isExcluded(bundleID: bundleID))
    }

    @Test("With the default policy the planner never captures OnlySky's own window")
    func ownWindowRefused() async {
        let own = Sample.snapshot(app: "OnlySky", bundleID: "local.onlysky.app", elements: PlannerSample.elements)
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let harness = plannerHarness(planner: FakePlanner([.capture]), reader: FakeReader(own), capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 0)
        #expect(harness.events.failures.first?.contains("app esclusa") == true)
    }
}
