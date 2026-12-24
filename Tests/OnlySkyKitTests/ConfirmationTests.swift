// Confirmations: denial, approval, waiting for the target app to come back to the front.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Confirmation")
struct ConfirmationTests {
    /// "Invia" always needs confirmation (lexical floor), whatever the decider says.
    private let sendUtterance = "clicca Invia"

    @Test("Gate confirm + confirmation denied → no perform, denied event, rest of the plan stops")
    func deniedConfirmation() async {
        let executor = FakeExecutor(lines: ["press #5", "press #3"])
        let harness = Harness(mode: .act, executor: executor, confirm: false)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.confirmer.asked.first?.action == .press(5))
        #expect(harness.confirmer.asked.first?.targetLabel == "Invia")
        #expect(harness.confirmer.asked.first?.appName == Sample.appName)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.0) == [.press(5)])
        #expect(harness.events.all.contains(.state(.awaitingConfirmation)))
        #expect(harness.journal.records.first?.outcomes.first?.hasPrefix("denied") == true)
    }

    @Test("Approved: waits until the original app is frontmost again, re-checks on that fresh read, performs #N against the approved table")
    func approvedWaitsForRefocus() async {
        let original = Sample.snapshot()
        let panel = Sample.snapshot(app: "OnlySky", bundleID: "local.onlysky.app", elements: [], takenAt: 1_500)
        let back = Sample.snapshot(takenAt: 2_000)
        let reader = FakeReader(sequence: [original, panel, panel, back])
        let harness = Harness(mode: .act, reader: reader, confirm: true)
        await harness.run(sendUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [.press(5)])
        // The platform resolves #5 in the table the user approved (that row's retained element).
        #expect(harness.actor.snapshots.first == original)
        #expect(harness.sleeps.current.count == 2)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.all.contains(.performed(.press(5), .ok)))
    }

    @Test("Approved but the original app never comes back → no perform, visible message")
    func approvedNeverRefocused() async {
        let original = Sample.snapshot()
        let other = Sample.snapshot(app: "Finder", bundleID: "com.apple.finder", elements: [], takenAt: 1_500)
        let reader = FakeReader(sequence: [original, other])
        let harness = Harness(mode: .act, reader: reader, confirm: true)
        await harness.run(sendUtterance)

        #expect(harness.actor.performed.isEmpty)
        let failure = harness.events.failures.first ?? ""
        #expect(failure.contains(Sample.appName))
        #expect(failure.contains("primo piano"))
        // Bounded: about 600 ms and at most 3 reads (a quick retry, then the rest of the window), so the
        // approved table stays among the 4 snapshots Platform retains.
        #expect(reader.calls == 4)
        #expect(harness.sleeps.current == [50, 550])
    }

    @Test("The refocus wait is bounded by wall time, not by the number of polls (slow reads)")
    func refocusBoundedByTime() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let original = Sample.snapshot()
        let other = Sample.snapshot(app: "Finder", bundleID: "com.apple.finder", elements: [], takenAt: 1_500)
        // After the first read, every read takes 400 ms of session time.
        let reader = FakeReader { index in
            if index == 0 { return original }
            clock.withLock { $0 = $0.addingTimeInterval(0.4) }
            return other
        }
        let harness = Harness(mode: .act, reader: reader, confirm: true, clock: clock)
        await harness.run(sendUtterance)

        #expect(harness.actor.performed.isEmpty)
        // 0 ms: read (→ 400), sleep 50 (→ 450), read (→ 850 ≥ 600): give up.
        #expect(reader.calls == 3)
        #expect(harness.sleeps.current == [50])
        #expect(harness.events.failures.first?.contains("primo piano") == true)
    }

    // MARK: - Re-gating after the confirmation (the refreshed target)

    @Test("Approved, but the refreshed target is now a secure field with the same role and label → not performed")
    func refreshedTargetBecameSecure() async {
        let original = Sample.snapshot()
        let secure = Sample.snapshot(
            replacing: element(6, "AXTextField", "Nome", x: 10, y: 100, width: 300, height: 24, focused: true, secure: true),
            takenAt: 2_000
        )
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [original, secure]),
            executor: FakeExecutor(lines: ["type \"ciao\""]), confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Approved, but the refreshed target now carries a different dangerous value → not performed")
    func refreshedTargetDangerousValue() async {
        let original = Sample.snapshot()
        let changed = Sample.snapshot(
            replacing: element(8, "AXButton", "Voce 8", x: 10, y: 150, width: 120, height: 24, value: "Elimina tutto"),
            takenAt: 2_000
        )
        let scorer = FakeScorer(risk: 0.9)
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [original, changed]),
            executor: FakeExecutor(lines: ["press #8"]), confirm: true, scorer: scorer
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.first?.reason.contains("rischio") == true)
        #expect(harness.actor.performed.isEmpty)
        let failure = harness.events.failures.first ?? ""
        #expect(failure.contains("elimina"))
        #expect(scorer.received.count == 1)
    }

    @Test("Approved, but the refreshed target now carries a deterministic denial → not performed, denied")
    func refreshedTargetNewDenial() async {
        let original = Sample.snapshot()
        let changed = Sample.snapshot(
            replacing: element(8, "AXButton", "Voce 8", x: 10, y: 150, width: 120, height: 24, value: "Svuota il cestino"),
            takenAt: 2_000
        )
        let scorer = FakeScorer(risk: 0.9)
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [original, changed]),
            executor: FakeExecutor(lines: ["press #8"]), confirm: true, scorer: scorer
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.0) == [.press(8)])
        #expect(scorer.received.count == 1)
    }

    @Test(
        "Approved after the decider's confirmation: a later decider answer cannot undo it (asked once, performed once)",
        arguments: [FakeScorer.Answer.risk(0.85), .fail, .hang]
    )
    func deciderNotAskedAgain(later: FakeScorer.Answer) async {
        let scorer = FakeScorer(answers: [.risk(0.9), later])
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #8"]), confirm: true, scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(scorer.received.count == 1)
        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [.press(8)])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Approved after a deterministic confirmation that still holds on the refreshed target → performed")
    func deterministicConfirmationStillHolds() async {
        let scorer = FakeScorer(answers: [.fail])
        let harness = Harness(mode: .act, confirm: true, scorer: scorer)
        await harness.run(sendUtterance)

        #expect(harness.confirmer.asked.first?.reason.contains("invia") == true)
        #expect(harness.actor.performed == [.press(5)])
        #expect(scorer.received.isEmpty)
    }

    // MARK: - Cancellation right before perform

    @Test("Double Escape during the refocus snapshot read → no perform")
    func cancelDuringRefocusRead() async {
        let box = Locked<Session?>(nil)
        let snapshot = Sample.snapshot()
        let reader = FakeReader { index in
            if index >= 1 { box.current?.cancel() }
            return snapshot
        }
        let harness = Harness(mode: .act, reader: reader, confirm: true)
        box.withLock { $0 = harness.session }
        await harness.run(sendUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.spoken.contains { $0.contains("Interrotto") })   // a reply, not an error
    }

    // MARK: - The grace after an approval

    @Test("User activity after the 750 ms grace, while the approved action runs, does cancel")
    func activityAfterGraceCancels() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(mode: .act, actor: actor, confirm: true)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: sendUtterance) }
        await actor.entered.wait()

        harness.advance(seconds: 1)
        harness.input.send(.userActivity)
        let suspended = await harness.events.waitUntil(timeout: .seconds(1)) { _ in harness.events.spoken.contains { $0.contains("mouse o tastiera") } }
        actor.release?.signal()   // never hang if it regresses
        await turn.value

        #expect(suspended)
    }

    @Test("The grace ends when the approved action returns: activity during the next action cancels")
    func graceDoesNotCarryOver() async throws {
        let actor = FakeActor(holdUntilReleased: true, holdFromCall: 1)
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #5", "press #3", "press #4"]), confirm: true)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()

        // A later action, past the 400 ms that follow any answer (the answering gesture's own key-up) but
        // well within the 750 ms approval grace: that grace ended with the approved action.
        harness.advance(seconds: 0.5)
        harness.input.send(.userActivity)
        let suspended = await harness.events.waitUntil(timeout: .seconds(1)) { _ in harness.events.spoken.contains { $0.contains("mouse o tastiera") } }
        actor.release?.signal()   // never hang if it regresses
        await turn.value

        #expect(suspended)
        #expect(actor.performed == [.press(5), .press(3)])
    }

    @Test("Approved but the target changed while confirming → no perform, denied «elemento cambiato dopo la conferma»")
    func approvedTargetChanged() async {
        let original = Sample.snapshot()
        let changed = Sample.snapshot(replacing: element(5, "AXButton", "Elimina tutto", x: 280, y: 10, width: 80, height: 30), takenAt: 2_000)
        let reader = FakeReader(sequence: [original, changed])
        let harness = Harness(mode: .act, reader: reader, confirm: true)
        await harness.run(sendUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
        #expect(Messages.changedAfterApproval == "elemento cambiato dopo la conferma")
        #expect(harness.journal.records.first?.outcomes.first?.contains(Messages.changedAfterApproval) == true)
    }

    @Test("Real input right after an approval is the approval itself, not the user taking over")
    func activityAfterApprovalIsIgnored() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(mode: .act, actor: actor, confirm: true)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: sendUtterance) }
        await actor.entered.wait()

        harness.input.send(.userActivity)
        try await Task.sleep(for: .milliseconds(50))
        actor.release?.signal()
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(actor.performed == [.press(5)])
        #expect(harness.events.failures.isEmpty)
    }
}
