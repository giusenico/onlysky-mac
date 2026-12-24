// In act mode the settle after an action compares captured frames: not while secure keyboard input is on. A stop heard while an
// approval panel is up ends the turn as denied/stopped, never as approved, whether it came as a final or as a partial.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("No settle frames under secure input in act mode")
struct ActSettleSecureInputTests {
    @Test("Secure input came on with the action (a click into a password field): performed, no settle sampled")
    func noSettleUnderSecureInput() async {
        // Off for the check before the action, on from the next look (right after the action).
        let looks = Locked(0)
        let probe = SecureInputProbe { looks.withLock { count in count += 1; return count > 1 } }
        let settler = FakeSettler()
        let harness = Harness(mode: .act, secureInput: probe, settlerOverride: settler)
        await harness.run("scorri giù")
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(settler.waits == 0)
    }

    @Test("Secure input off: the settle runs as before")
    func settleWhenOff() async {
        let settler = FakeSettler()
        let harness = Harness(mode: .act, settlerOverride: settler)
        await harness.run("scorri giù")
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(settler.waits == 1)
    }
}

/// A planner run that presses «Elimina» (always asks), the panel held until released; the open microphone on.
private func panelRig(_ texts: [String], planner: FakePlanner) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        holdConfirmation: true, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
    )
}

@Suite("A stop while a panel is up is a denial, never an approval")
struct StopDuringPanelTests {
    @Test("A final «ferma» while the panel is up: the turn stops, nothing runs, never approved")
    func finalStop() async throws {
        let planner = FakePlanner([.perform(.press(1)), .perform(.press(4))])
        let rig = try await panelRig(["ferma"], planner: planner)
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        await rig.hear(0)
        #expect(await turnsEnded(rig.harness))
        // The owner's ⌘↩ after the stop changes nothing.
        rig.harness.confirmer.release?.signal()
        #expect(await turnFinished(turn, rig.harness))
        // The panel was up; the press it asked about never ran, nor anything after it, and nothing in the
        // journal reads as approved (a panel cancelled before its action ran leaves no confirmation entry).
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.harness.actor.performed.isEmpty)
        let results = rig.harness.journal.details.compactMap { $0 }.flatMap { $0.confirmations.compactMap { $0?.result } }
        #expect(!results.contains(.approved))
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
    }

    @Test("A partial «ferma» while the panel is up: the same — cancelled, nothing runs, never approved")
    func partialStop() async throws {
        let planner = FakePlanner([.perform(.press(1)), .perform(.press(4))])
        let rig = try await panelRig([], planner: planner)
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        rig.listener.sayPartial("ferma", segment: 1)
        #expect(await turnsEnded(rig.harness))
        rig.harness.confirmer.release?.signal()
        #expect(await turnFinished(turn, rig.harness))
        // The panel was up; the press it asked about never ran, nor anything after it, and nothing in the
        // journal reads as approved (a panel cancelled before its action ran leaves no confirmation entry).
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.harness.actor.performed.isEmpty)
        let results = rig.harness.journal.details.compactMap { $0 }.flatMap { $0.confirmations.compactMap { $0?.result } }
        #expect(!results.contains(.approved))
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
    }
}
