// A `wait` ends when the screen is ready, a key after «apri … in Safari» goes to the app opened,
// and a finished question is closed early.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func planning(_ steps: [FakePlanner.Step]) -> (FakePlanner, PlannerEscalation) {
    let planner = FakePlanner([.capture] + steps, outcome: .done(summary: "Fatto."))
    return (planner, testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())))
}

@Suite("`wait` looks at the screen")
struct ScreenWaitTests {
    private func run(_ milliseconds: Int, on screen: FakeScreen, clock: Locked<Date>, secure: Bool = false) async -> Harness {
        let harness = Harness(
            mode: .act, executor: FakeExecutor(lines: ["wait \(milliseconds)"]), clock: clock,
            secureInput: SecureInputProbe { secure }, screen: screen
        )
        await harness.run(Sample.modelUtterance)
        #expect(harness.journal.records.first?.outcomes == ["ok"])
        return harness
    }

    private let clock = Locked(Date(timeIntervalSince1970: 1_000_000))

    @Test("Over when the screen changed and settled, or at the requested time, however short", arguments: [300, 2_000, 4_000], [
        ScreenChange.changedAndSettled, .stillChanging, .unchanged,
    ])
    func untilItChanges(milliseconds: Int, change: ScreenChange) async {
        let screen = FakeScreen(clock: clock, change: change)
        let harness = await run(milliseconds, on: screen, clock: clock)
        #expect(screen.waits == [.change(milliseconds)])
        #expect(harness.sleeps.current.isEmpty)
    }

    @Test("Never more than the longest wait")
    func bounded() async {
        let screen = FakeScreen(clock: clock)
        _ = await run(60_000, on: screen, clock: clock)
        #expect(screen.waits == [.change(5_000)])
    }

    @Test("Frames that cannot be read: the rest of the requested time")
    func unavailable() async {
        let blind = FakeScreen(clock: clock, takesMs: 0, change: .unavailable)
        #expect(await run(4_000, on: blind, clock: clock).sleeps.current == [4_000])
        let blindLater = FakeScreen(clock: clock, takesMs: 250, change: .unavailable)
        #expect(await run(1_000, on: blindLater, clock: clock).sleeps.current == [750])
    }

    @Test("Secure input on: no frame is read, the time is simply waited")
    func secureInput() async {
        let screen = FakeScreen(clock: clock)
        #expect(await run(4_000, on: screen, clock: clock, secure: true).sleeps.current == [4_000])
        #expect(screen.waits.isEmpty)
    }

    @Test("The owner's words and a stop still end it at once", arguments: ["OnlySky, cerca anche i voli", "ferma"])
    func cut(text: String) async throws {
        let screen = FakeScreen(clock: clock, hold: Latch())
        let (planner, escalation) = planning([.racedWait(4_000), .perform(PlannerSample.onSalva)])
        let rig = try await ListeningRig.make(
            [text], mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: escalation, clock: clock,
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), screen: screen
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { screen.waiting.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(rig.harness.sleeps.current.isEmpty)
        #expect(planner.results.first == (text == "ferma" ? .stopped(Messages.stoppedByVoice) : .performed(.ok)))
        #expect(rig.harness.actor.performed == (text == "ferma" ? [] : [PlannerSample.onSalva]))
    }
}

@Suite("A key after opening an app goes to that app")
struct OpenThenKeyTests {
    private static func table(_ name: String, _ bundleID: String) -> UISnapshot {
        Sample.snapshot(app: name, bundleID: bundleID, elements: [], takenAt: 1_000)
    }
    private static let safari = table("Safari", "com.apple.Safari")
    private static let before = Sample.snapshot()

    @Test("«Apri una nuova scheda in Safari»: ⌘T only once Safari is in front")
    func waits() async throws {
        // Safari takes a few reads to come to the front.
        let reader = FakeReader(sequence: [Self.before, Self.before, Self.before, Self.before, Self.safari])
        let harness = Harness(mode: .act, reader: reader)
        await harness.run("Apri una nuova scheda in Safari")
        #expect(harness.actor.performed.count == 2)
        #expect(harness.actor.performed.first == .open(app: "Safari"))
        #expect(harness.actor.snapshots.last??.bundleID == "com.apple.Safari")
        #expect(harness.journal.records.first?.error == nil)
        #expect(harness.settler.waits >= 2)
    }

    @Test("It never comes to the front: no key is sent anywhere")
    func neverFrontmost() async throws {
        let harness = Harness(mode: .act, reader: FakeReader(Self.before))
        await harness.run("Apri una nuova scheda in Safari")
        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(harness.events.failures == [Messages.actionFailed(Messages.openedAppNotFrontmost("Safari"))])
    }

    @Test("Opening alone waits for nothing more")
    func openAlone() async throws {
        let reader = FakeReader(Self.before)
        let harness = Harness(mode: .act, reader: reader)
        await harness.run("Apri Safari")
        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(harness.events.failures.isEmpty)
        #expect(reader.calls == 1)
    }
}

@Suite("A finished question closes early")
struct FinishedQuestionTests {
    @Test("Only a stable question of at least three words for OnlySky closes early: a full stop may be a pause", arguments: [
        ("OnlySky, cosa ne pensi?", true, true),
        ("OnlySky, cosa ne pensi?", false, false),
        ("OnlySky, cosa?", true, false),
        ("Cerca i voli per Parigi.", true, false),
        ("Cerca i voli!", true, false),
        ("Cerca i voli per Parigi", true, false),
        ("Cerca i voli...", true, false),
        ("Scorri giù.", true, true), // the instant grammar's own early close
        ("E allora lui mi ha detto di no.", true, false),
    ])
    func table(text: String, stable: Bool, closes: Bool) async throws {
        let rig = try await ListeningRig.make([text], mode: .act, reader: FakeReader(PlannerSample.snapshot()), spokenReplies: false)
        rig.listener.sayPartial(text, segment: 4, stable: stable)
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.partial?.text } == text })
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.listener.partialCalls.contains(.closeEarly(4)) == closes)
    }

    @Test("Up to 20 sentences a minute reach the addressee judge")
    func judgeLimit() {
        #expect(SessionTiming.live.addresseeJudgeCallsPerMinute == 20)
    }
}
