// Secure keyboard input (a password field, Terminal's Secure Keyboard Entry) protects what is on the screen while
// the owner types a secret, not only the keys: no screen capture is taken under it, in act mode or in a guide
// («Guida»). Up front a guide is refused like an act-mode turn; during a run, secure input coming on before a
// screenshot, a zoom, the first screen or while a guide waits for the owner's step ends the run with a written
// reply and the «continua» hint, and nothing more is captured. An excluded app in front is refused the same way.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// Secure input the test turns on.
private final class SecureSwitch: @unchecked Sendable {
    private let isOn = Locked(false)
    var probe: SecureInputProbe { SecureInputProbe { [isOn] in isOn.current } }
    func turnOn() { isOn.withLock { $0 = true } }
}

/// Off at the first look (the up-front refusal), on from the second.
private func onFromSecondLook() -> SecureInputProbe {
    let looks = Locked(0)
    return SecureInputProbe {
        looks.withLock { count in
            count += 1
            return count > 1
        }
    }
}

private func secureHarness(
    _ planner: FakePlanner, mode: ExecutionMode, probe: SecureInputProbe, reader: FakeReader = FakeReader(PlannerSample.snapshot()),
    capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame), settler: FakeSettler = FakeSettler(), observations: Bool = false
) throws -> Harness {
    let harness = Harness(
        mode: mode, reader: reader, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        capturer: capturer, secureInput: probe, plannerObservations: observations, settlerOverride: settler
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

private let here = CGPoint(x: 400, y: 300)
private let guideStop = Messages.secureInputMidRun(guided: true)
private let actStop = Messages.secureInputMidRun(guided: false)

@Suite("Secure input — a guide is refused like an act-mode turn: it would capture the screen")
struct SecureInputGuideRefusalTests {
    @Test("Guida, secure input on: refused up front — no screenshot, no request, one line saying OnlySky does not look")
    func guideRefused() async throws {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture], outcome: .done(summary: "Apri Impostazioni."))
        let harness = try secureHarness(planner, mode: .dryRun, probe: SecureInputTests.on, capturer: capturer, observations: true)
        await harness.run(Sample.modelUtterance)

        #expect(planner.runs.isEmpty)
        #expect(capturer.captures == 0)
        #expect(harness.events.spoken == [Messages.secureInputNoLook])
        #expect(harness.events.guidance.isEmpty)
        #expect(harness.journal.records.first?.error == Messages.secureInputNoLook)
        #expect(await eventually { harness.speaker.spoken == [Messages.secureInputNoLook] })
    }

    @Test("Act mode with the first screen on: refused up front, nothing captured (as before)")
    func actRefusedWithObservations() async throws {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture])
        let harness = try secureHarness(planner, mode: .act, probe: SecureInputTests.on, capturer: capturer, observations: true)
        await harness.run(Sample.modelUtterance)

        #expect(planner.runs.isEmpty)
        #expect(capturer.captures == 0)
        #expect(harness.events.spoken == [Messages.secureInputOn])
    }

    @Test("The texts: the same family as act mode's line; mid-run, a written reply with the «continua» hint")
    func texts() {
        #expect(Messages.secureInputNoLook
            == "Inserimento sicuro attivo (campo password o Terminale protetto): non guardo lo schermo finché non lo disattivi")
        #expect(Messages.secureInputStop
            == "Mi fermo: stai scrivendo in un campo protetto (password o Terminale protetto) e lì non guardo lo schermo.")
        #expect(actStop == "\(Messages.secureInputStop) Di' «continua» per riprendere.")
        #expect(guideStop == "Guida: \(Messages.secureInputStop) Di' «continua» per riprendere.")
    }
}

@Suite("Secure input — coming on during a guided run: nothing more is captured, the run ends with a written reply")
struct SecureInputDuringGuideTests {
    @Test("While OnlySky waits for the owner's step: the wait ends at once — no settle, no screenshot, the mark goes")
    func whileWaiting() async throws {
        let secure = SecureSwitch()
        let settler = FakeSettler()
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(
            [.capture, .point(here, "Scrivi la password qui"), .waitForUser, .capture], outcome: .done(summary: "Bene.")
        )
        let harness = try secureHarness(planner, mode: .dryRun, probe: secure.probe, capturer: capturer, settler: settler)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        #expect(capturer.captures == 1)
        secure.turnOn()
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.stopped])
        #expect(capturer.captures == 1)
        #expect(settler.waits == 0)
        #expect(harness.events.spoken.last == guideStop)
        #expect(Array(harness.events.guidance.suffix(2)) == [.guidanceWaiting(false), .guidanceCleared])
        #expect(harness.journal.records.first?.error == guideStop)
        #expect(harness.journal.details.first??.ended == "stopped")
        #expect(await eventually { harness.speaker.spoken.contains(guideStop) })
    }

    @Test("The owner clicks into a protected field: the step is not settled (no frame compared), the run ends")
    func afterTheOwnersClick() async throws {
        let secure = SecureSwitch()
        let settler = FakeSettler()
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture, .point(here, "Clicca su Password"), .waitForUser, .capture], outcome: .done(summary: "Bene."))
        let harness = try secureHarness(planner, mode: .dryRun, probe: secure.probe, capturer: capturer, settler: settler)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        secure.turnOn()
        harness.advance(seconds: Double(SessionTiming.live.guidanceQuietMs) / 1_000 + 0.05)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.stopped])
        #expect(settler.waits == 0)
        #expect(capturer.captures == 1)
        #expect(harness.events.spoken.last == guideStop)
    }

    @Test("Before the guide's next screenshot: not taken, the same reply")
    func beforeTheNextCapture() async throws {
        let secure = SecureSwitch()
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture, .call { secure.turnOn() }, .capture], outcome: .done(summary: "Bene."))
        let harness = try secureHarness(planner, mode: .dryRun, probe: secure.probe, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 1)
        #expect(harness.events.spoken.last == guideStop)
        #expect(!harness.events.spoken.contains("Bene."))
    }

    @Test("Before the guide's first screen (it came on right after the up-front check): nothing captured")
    func beforeTheFirstScreen() async throws {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Bene."))
        let harness = try secureHarness(planner, mode: .dryRun, probe: onFromSecondLook(), capturer: capturer, observations: true)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.events.spoken.last == guideStop)
    }

    @Test("Guida, an excluded app on the first screen's fresh read: nothing captured, the planner never runs")
    func guideExcludedFirstScreen() async throws {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: PlannerSample.elements)
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Bene."))
        let harness = try secureHarness(
            planner, mode: .dryRun, probe: SecureInputProbe { false }, reader: FakeReader(sequence: [PlannerSample.snapshot(), excluded]),
            capturer: capturer, observations: true
        )
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.journal.records.first?.error != nil)
    }
}

@Suite("Secure input — act mode: neither the first screen nor a screenshot or a zoom is captured under it")
struct SecureInputDuringActTests {
    @Test("Before the first screen (it came on right after the up-front check): nothing captured, the planner never runs")
    func beforeTheFirstScreen() async throws {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Ok."))
        let harness = try secureHarness(planner, mode: .act, probe: onFromSecondLook(), capturer: capturer, observations: true)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.events.spoken.last == actStop)
        #expect(harness.journal.records.first?.error == actStop)
    }

    @Test("Before a screenshot during the run: not taken, a written reply with the «continua» hint")
    func beforeAScreenshot() async throws {
        let secure = SecureSwitch()
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture, .call { secure.turnOn() }, .capture], outcome: .done(summary: "Ok."))
        let harness = try secureHarness(planner, mode: .act, probe: secure.probe, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 1)
        #expect(harness.events.spoken.last == actStop)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Before a zoom: no region captured (the planner's zoom is cancelled), the same reply")
    func beforeAZoom() async throws {
        let secure = SecureSwitch()
        let capturer = FakeRegionCapturer(frame: PlannerSample.frame, regionFrame: PlannerSample.frame)
        let planner = FakePlanner([.call { secure.turnOn() }, .zoom(CGRect(x: 0, y: 0, width: 100, height: 100))], outcome: .done(summary: "Ok."))
        let harness = try secureHarness(planner, mode: .act, probe: secure.probe, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(planner.zooms == ["cancelled"])
        #expect(capturer.regions.current.isEmpty)
        #expect(capturer.captures == 0)
        #expect(harness.events.spoken.last == actStop)
    }
}
