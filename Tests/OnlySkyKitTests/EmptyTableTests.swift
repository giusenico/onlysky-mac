// An empty element table is not the end of a planner's turn. It is read again for up to 6 s; still
// empty, the window server says whose window is in front and where, and the planner goes on by screenshot.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("An app whose elements cannot be read yet, or at all")
struct EmptyTableTests {
    private static let code = "com.microsoft.VSCode"
    private static let empty = PlannerSample.snapshot(app: "Visual Studio Code", bundleID: code, elements: [])
    private static let filled = PlannerSample.snapshot(app: "Visual Studio Code", bundleID: code)
    private static let onMain = CGRect(x: 0, y: 25, width: 1_200, height: 700)
    private static let told = "Un attimo: aspetto che «Visual Studio Code» sia pronta."

    private static func window(_ bundleID: String = code, _ name: String = "Visual Studio Code", frame: CGRect = onMain) -> FrontWindow {
        FrontWindow(bundleID: bundleID, appName: name, frame: frame)
    }

    private func harness(
        _ planner: FakePlanner, reader: FakeReader, front: FakeFrontWindow? = nil, mode: ExecutionMode = .act, gate: SafetyGate? = nil,
        confirm: Bool = false, secureInput: SecureInputProbe = SecureInputProbe { false }, heldSleeps: HeldSleeps? = nil,
        limits: RunLimits = RunLimits(), observations: Bool = false
    ) -> Harness {
        Harness(
            mode: mode, reader: reader, confirm: confirm, gate: gate, limits: limits,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), secureInput: secureInput, plannerObservations: observations,
            heldSleeps: heldSleeps, frontWindow: front
        )
    }

    private func waited(_ harness: Harness) -> Int { harness.sleeps.current.reduce(0, +) }

    @Test("Still starting: read again until it answers, said once on the bar, then as always", arguments: [true, false])
    func stillStarting(observations: Bool) async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let reader = FakeReader(sequence: Array(repeating: Self.empty, count: 5) + [Self.filled])
        let front = FakeFrontWindow(Self.window())
        let harness = harness(planner, reader: reader, front: front, observations: observations)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == [Self.told])
        #expect(harness.events.asides.allSatisfy { $0.done })
        // The turn's own read, then four more with a pause between them.
        #expect(waited(harness) == 1_000)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        // Asked once, whether there is a window at all: the table answered.
        #expect(front.calls == 1)
    }

    @Test("Ready at the first new read: nothing is said")
    func readyAtOnce() async {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Fatto."))
        let harness = harness(planner, reader: FakeReader(sequence: [Self.empty, Self.filled]))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.asides.isEmpty)
        #expect(harness.capturer.captures == 1)
    }

    @Test("Never readable, its window on the main display: on by screenshot after 6 s, waited for once", arguments: [ExecutionMode.act, .dryRun])
    func byScreenshot(mode: ExecutionMode) async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .capture, .capture], outcome: .done(summary: "Fatto."))
        let front = FakeFrontWindow(Self.window())
        // The relaxed profile, the owner's: it lets a click on a point nothing identifies through.
        let relaxed = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
        let harness = harness(planner, reader: FakeReader(Self.empty), front: front, mode: mode, gate: relaxed)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures.isEmpty)
        #expect(waited(harness) == 6_000)
        #expect(harness.events.asides.map(\.text) == [Self.told])
        #expect(harness.capturer.captures == 3)
        // The window is looked up again before every screenshot, as the table was.
        #expect(front.calls >= 3)
        #expect(harness.actor.performed == (mode == .act ? [PlannerSample.onSalva] : []))
    }

    @Test("By screenshot too: never an excluded app, one nobody can name, or a window off the main display", arguments: [
        (Self.window("com.1password.1password", "1Password"), Messages.captureExcludedApp("1Password")),
        (Self.window("com.1password.1password.helper", "1Password"), Messages.captureExcludedApp("1Password")),
        (Self.window("local.onlysky.app", "OnlySky"), Messages.captureExcludedApp("OnlySky")),
        (Self.window("", "Senza nome"), Messages.captureExcludedApp("Senza nome")),
        (Self.window(" ", ""), Messages.captureExcludedApp("")),
        (Self.window(frame: CGRect(x: 1_300, y: 0, width: 900, height: 700)), Messages.windowOffMainDisplay),
        (Self.window(frame: .zero), Messages.windowOffMainDisplay),
    ])
    func refused(front: FrontWindow, message: String) async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let harness = harness(planner, reader: FakeReader(Self.empty), front: FakeFrontWindow(front))
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures == [message])
        #expect(planner.runs.isEmpty)
        #expect(harness.capturer.captures == 0)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("The window is checked before every screenshot, not only the first")
    func refusedLater() async {
        let planner = FakePlanner([.capture, .capture, .perform(PlannerSample.onSalva)], honoursStops: false)
        // Before the start (is there a window, then which), then before each screenshot.
        let front = FakeFrontWindow(Self.window(), Self.window(), Self.window(), Self.window("com.apple.Passwords", "Password"))
        let harness = harness(planner, reader: FakeReader(Self.empty), front: front)
        await harness.run(Sample.modelUtterance)
        #expect(harness.capturer.captures == 1)
        #expect(harness.events.failures == [Messages.captureExcludedApp("Password")])
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("An excluded app that comes to the front meanwhile ends it at once")
    func excludedMeanwhile() async {
        let vault = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password")
        let planner = FakePlanner([.capture])
        let harness = harness(planner, reader: FakeReader(sequence: [Self.empty, Self.empty, vault]), front: FakeFrontWindow(Self.window()))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.captureExcludedApp("1Password")])
        #expect(planner.runs.isEmpty)
        #expect(harness.capturer.captures == 0)
        #expect(waited(harness) == 250)
    }

    @Test("Secure input that comes on meanwhile ends it: nothing is captured")
    func secureInputMeanwhile() async {
        let secure = Locked(false)
        let reader = FakeReader { index in
            if index == 3 { secure.withLock { $0 = true } }
            return Self.empty
        }
        let planner = FakePlanner([.capture])
        let harness = harness(planner, reader: reader, front: FakeFrontWindow(Self.window()), secureInput: SecureInputProbe { secure.current })
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken.last == Messages.secureInputMidRun(guided: false))
        #expect(harness.capturer.captures == 0)
        #expect(planner.runs.isEmpty)
    }

    @Test("A stop while it waits ends the turn")
    func cancelled() async {
        let held = HeldSleeps(atLeast: 200)
        let planner = FakePlanner([.capture])
        let harness = harness(planner, reader: FakeReader(Self.empty), front: FakeFrontWindow(Self.window()), heldSleeps: held)
        let session = harness.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { held.started.isOpen })
        session.cancel()
        #expect(await finishes(turn))
        #expect(held.cancelled == 1)
        #expect(planner.runs.isEmpty)
        #expect(harness.capturer.captures == 0)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The turn's time limit holds while it waits")
    func timeLimit() async {
        let limits = RunLimits(maxSeconds: 2)
        let planner = FakePlanner([.capture], honoursStops: false)
        let harness = harness(planner, reader: FakeReader(Self.empty), front: FakeFrontWindow(Self.window()), limits: limits)
        await harness.run(Sample.modelUtterance)
        #expect(harness.capturer.captures == 0)
        #expect(harness.events.spoken.last == Messages.limit(.time, limits, performed: 0))
    }

    @Test("An app the planner has just opened is waited for in the same way")
    func openedByThePlanner() async {
        let planner = FakePlanner(
            [.capture, .perform(.open(app: "Visual Studio Code")), .capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto.")
        )
        let opened = Locked<Int?>(nil)
        let actor = FakeActor()
        let reader = FakeReader { index in
            guard actor.performed.contains(.open(app: "Visual Studio Code")) else { return PlannerSample.snapshot() }
            let first = opened.withLock { value -> Int in
                if value == nil { value = index }
                return value!
            }
            return index - first < 6 ? Self.empty : Self.filled
        }
        let harness = Harness(
            mode: .act, reader: reader, actor: actor,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: FakeFrontWindow(Self.window())
        )
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == [Self.told])
        #expect(actor.performed == [.open(app: "Visual Studio Code"), PlannerSample.onSalva])
    }

    @Test("An app just opened that never fills its table (Meteo): on by screenshot, and the click lands in it")
    func openedAndNeverReadable() async {
        let click = Action.clickPoint(x: 300, y: 300)
        let planner = FakePlanner([.capture, .perform(.open(app: "Meteo")), .capture, .perform(click)], outcome: .done(summary: "A Roma 14 gradi."))
        let actor = FakeActor()
        let weather = PlannerSample.snapshot(app: "Meteo", bundleID: "com.apple.weather", elements: [])
        let reader = FakeReader { _ in actor.performed.contains(.open(app: "Meteo")) ? weather : PlannerSample.snapshot() }
        let harness = Harness(
            mode: .act, reader: reader, actor: actor, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: FakeFrontWindow(Self.window("com.apple.weather", "Meteo"))
        )
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == ["Un attimo: aspetto che «Meteo» sia pronta."])
        #expect(harness.capturer.captures == 2)
        #expect(actor.performed == [.open(app: "Meteo"), click])
        #expect(actor.snapshots.last??.bundleID == "com.apple.weather")
        #expect(harness.events.spoken.last == "A Roma 14 gradi.")
    }

    @Test("A click on a point nothing identifies is judged as before: the strict profile asks")
    func gateUnchanged() async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ok."))
        let strict = SafetyGate(policy: SafetyPolicy(profile: .strict))
        let harness = harness(planner, reader: FakeReader(Self.empty), front: FakeFrontWindow(Self.window()), gate: strict, confirm: false)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed.isEmpty)
    }
}
