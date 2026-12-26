// A window of OnlySky itself in front (its settings, its bar) does not end a running task. The task waits, at most
// 20 s, until another app is in front, says so once, and then reads everything again. Nothing of OnlySky's window is captured, sent
// or acted on, and any other excluded app ends the task as before.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let told = "Aspetto: c'è una finestra di OnlySky davanti. Chiudila e vado avanti."
private let timeUp = "C'è ancora una finestra di OnlySky davanti: mi fermo. Chiudila e ripeti la richiesta."

/// The app in front, with OnlySky's window over it from table read `comesAt` (counted from 0: the turn's own is 0, the first
/// screenshot's 1) for `staysMs` of the session's clock.
private final class Front: @unchecked Sendable {
    let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
    let app: Locked<String>
    let came = Locked<Date?>(nil)
    let comesAt: Int
    let staysMs: Int
    let ownID: String
    let elements: [UIElement]

    init(
        comesAt: Int, staysMs: Int = 1_000, app: String = "com.apple.TextEdit", ownID: String = "local.onlysky.app",
        elements: [UIElement] = PlannerSample.elements
    ) {
        (self.comesAt, self.staysMs, self.app, self.ownID, self.elements) = (comesAt, staysMs, Locked(app), ownID, elements)
    }

    func table(_ index: Int) -> UISnapshot {
        if index == comesAt { came.withLock { $0 = clock.current } }
        if let since = came.current, clock.current.timeIntervalSince(since) * 1_000 < Double(staysMs) {
            return Sample.snapshot(app: "OnlySky", bundleID: ownID, elements: [element(3, "AXTextField", "Chiave API", x: 200, y: 200, width: 60, height: 30)])
        }
        return PlannerSample.snapshot(app: app.current, bundleID: app.current, elements: elements)
    }
}

@Suite("A window of OnlySky itself in front")
struct OwnWindowTests {
    private static let steps: [FakePlanner.Step] = [.capture, .perform(PlannerSample.onSalva), .capture]

    private func harness(
        _ front: Front, _ planner: FakePlanner, mode: ExecutionMode = .act, actor: FakeActor = FakeActor(), executor: (any ActionLineStreaming)? = nil,
        confirm: Bool = false, limits: RunLimits = RunLimits(), secureInput: SecureInputProbe = SecureInputProbe { false },
        heldSleeps: HeldSleeps? = nil, onSleep: (@Sendable (Int) async -> Void)? = nil
    ) -> Harness {
        Harness(
            mode: mode, reader: FakeReader { front.table($0) }, actor: actor, executor: executor, confirm: confirm,
            gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)), limits: limits,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: front.clock,
            capturer: FakeCapturer(frame: PlannerSample.frame), secureInput: secureInput, heldSleeps: heldSleeps, onSleep: onSleep
        )
    }

    private func waited(_ harness: Harness) -> Int { harness.sleeps.current.reduce(0, +) }

    // MARK: - It goes away

    @Test("Before a screenshot, the first or a later one: waited for, said once, then the task goes on", arguments: [1, 3], [ExecutionMode.act, .dryRun])
    func beforeCapture(comesAt: Int, mode: ExecutionMode) async {
        let planner = FakePlanner(Self.steps, outcome: .done(summary: "Fatto."))
        let harness = harness(Front(comesAt: comesAt), planner, mode: mode)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(harness.events.asides.allSatisfy { $0.done })
        #expect(harness.capturer.captures == 2)
        #expect(harness.actor.performed == (mode == .act ? [PlannerSample.onSalva] : []))
        #expect(waited(harness) == 1_000)
        #expect(harness.events.spoken.last == "Fatto.")
    }

    @Test("Before an action, on a point or on the focus: done on the app under it, once it is back in front", arguments: [
        PlannerSample.onSalva, .key(KeyChord(modifiers: [], key: "down")),
    ])
    func beforeAction(action: Action) async {
        let planner = FakePlanner([.capture, .perform(action)], outcome: .done(summary: "Fatto."))
        let harness = harness(Front(comesAt: 2), planner)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(harness.actor.performed == [action])
        // The actor checks the app against the table read after the wait.
        #expect(harness.actor.snapshots.map { $0?.bundleID } == ["com.apple.TextEdit"])
        #expect(planner.results == [.performed(.ok)])
    }

    @Test("Its helpers count as OnlySky, and each time it comes is a new wait")
    func helpersAndTwice() async {
        let front = Front(comesAt: 1, ownID: "Local.OnlySky.App.Settings")
        let again: FakePlanner.Step = .call { front.came.withLock { $0 = front.clock.current } }
        let planner = FakePlanner([.capture, again, .capture], outcome: .done(summary: "Fatto."))
        let harness = harness(front, planner)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.asides.map(\.text) == [told, told])
        #expect(harness.capturer.captures == 2)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The time waited is not the turn's")
    func notTheTurnsTime() async {
        let planner = FakePlanner(Self.steps, outcome: .done(summary: "Fatto."))
        let harness = harness(Front(comesAt: 1, staysMs: 15_000), planner, limits: RunLimits(maxSeconds: 5))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken.last == "Fatto.")
        #expect(harness.actor.performed == [PlannerSample.onSalva])
    }

    @Test("An executor's action too, on a point of its plan where it reads the table again")
    func executor() async {
        let front = Front(comesAt: 1, elements: Sample.elements)
        let harness = harness(front, FakePlanner([]), executor: FakeExecutor(lines: ["press #1\n", "press #4\n"]))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(harness.actor.performed == [.press(1), .press(4)])
    }

    // MARK: - The owner closes it

    @Test("The click that closes it does not suspend the turn; an action chosen before it is not done, and the planner looks again")
    func closedByHand() async throws {
        let kept = Locked<Harness?>(nil)
        let front = Front(comesAt: 2, staysMs: 60_000)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let harness = harness(front, planner, onSleep: { _ in
            guard front.came.current != nil, let harness = kept.current else { return }
            front.came.withLock { $0 = nil }
            harness.input.send(.userActivity)
            _ = await eventually(timeout: .seconds(1)) { harness.session.shared.withLock { ($0.ownerHands?.inputs ?? 0) > 0 } }
        })
        kept.withLock { $0 = harness }
        try harness.session.start()
        await harness.run(Sample.modelUtterance)
        kept.withLock { $0 = nil }
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(planner.results == [.performed(.staleTarget), .performed(.ok)])
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(harness.journal.records.first?.error == nil)
    }

    @Test("Words accepted while an action waits come before it; after an approval they void it, whatever they say", arguments: [false, true])
    func words(approved: Bool) async {
        let kept = Locked<Session?>(nil)
        let (front, said) = (Front(comesAt: approved ? 4 : 2), Locked(false))
        let confirm: [FakePlanner.Step] = approved ? [.confirmAt("Elimino il file", CGPoint(x: 130, y: 115))] : []
        let action = approved ? PlannerSample.onElimina : PlannerSample.onSalva
        let planner = FakePlanner([.capture] + confirm + [.perform(action), .instructions], outcome: .done(summary: "Ok."))
        let harness = harness(front, planner, confirm: true, onSleep: { _ in
            guard front.came.current != nil, said.withLock({ said in defer { said = true }; return !said }) else { return }
            _ = kept.current?.queueInstruction("E aprimi il calendario.")
        })
        kept.withLock { $0 = harness.session }
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(planner.results == [.ownerSpoke])
        #expect(planner.instructionBatches == [["E aprimi il calendario."]])
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.confirmer.asked.count == (approved ? 1 : 0))
    }

    @Test("Another app is in front when it goes: an action chosen for the first one is not done there")
    func anotherAppBehind() async {
        let front = Front(comesAt: 3)
        // The second action: no screenshot since the first, so only this rule sees the change.
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .perform(.key(KeyChord(modifiers: [], key: "down"))), .capture], outcome: .done(summary: "Ok."))
        let harness = harness(front, planner, onSleep: { _ in if front.came.current != nil { front.app.withLock { $0 = "com.apple.mail" } } })
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(planner.results == [.performed(.ok), .performed(.staleTarget)])
        #expect(harness.events.failures.isEmpty)
    }

    // MARK: - It ends

    @Test("Still there after 20 s: the turn ends and says what to do", arguments: [1, 2])
    func timedOut(comesAt: Int) async {
        let planner = FakePlanner(Self.steps)
        let harness = harness(Front(comesAt: comesAt, staysMs: .max), planner)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [timeUp])
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(waited(harness) == 20_000)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.capturer.captures == comesAt - 1)
        #expect(harness.journal.records.first?.error == timeUp)
        #expect(!"\(harness.journal.records)\(harness.journal.details)".contains("Chiave API"))
    }

    @Test("Another excluded app ends it at once, before or after OnlySky's window", arguments: [0, 1_000])
    func otherExcludedApp(staysMs: Int) async {
        let front = Front(comesAt: 1, staysMs: staysMs)
        let start = Locked(true)
        let planner = FakePlanner(Self.steps)
        let harness = Harness(
            mode: .act,
            reader: FakeReader { index in
                if index == 1 { start.withLock { $0 = false } }
                if !start.current { front.app.withLock { $0 = "com.1password.1password" } }
                return front.table(index)
            },
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: front.clock,
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.captureExcludedApp("com.1password.1password")])
        #expect(harness.events.asides.count == (staysMs == 0 ? 0 : 1))
        #expect(waited(harness) == staysMs)
        #expect(harness.capturer.captures == 0)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Secure input that comes on meanwhile ends it: Esc could not reach OnlySky", arguments: [1, 2])
    func secureInput(comesAt: Int) async {
        let front = Front(comesAt: comesAt, staysMs: .max)
        let harness = harness(front, FakePlanner(Self.steps), secureInput: SecureInputProbe {
            front.came.current.map { front.clock.current.timeIntervalSince($0) >= 1 } ?? false
        })
        await harness.run(Sample.modelUtterance)
        #expect(waited(harness) == 1_000)
        #expect(harness.events.spoken.last == (comesAt == 1 ? Messages.secureInputMidRun(guided: false) : Messages.secureInputOn))
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.capturer.captures == comesAt - 1)
    }

    enum Stop: CaseIterable { case cancel, escape, doubleEscape }

    @Test("A stop or Esc ends the wait at once", arguments: [1, 2], Stop.allCases)
    func stopped(comesAt: Int, stop: Stop) async throws {
        let held = HeldSleeps(atLeast: 200)
        let planner = FakePlanner(Self.steps)
        let harness = harness(Front(comesAt: comesAt, staysMs: .max), planner, heldSleeps: held)
        let session = harness.session
        try session.start()
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { held.started.isOpen })
        switch stop {
        case .cancel: session.cancel()
        case .escape: harness.input.send(.escapePressed)
        case .doubleEscape: harness.input.send(.doubleEscape)
        }
        #expect(await finishes(turn))
        #expect(held.cancelled == 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.capturer.captures == comesAt - 1)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("A turn that starts with OnlySky in front ends as before")
    func startsThere() async {
        let harness = harness(Front(comesAt: 0), FakePlanner(Self.steps))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.excludedApp])
        #expect(harness.events.asides.isEmpty)
        #expect(waited(harness) == 0)
    }

    // MARK: - Opening an app

    @Test("OnlySky's window over the app the planner has just opened: the open is done when it goes", arguments: [(1_000, true), (Int.max, false)])
    func overTheOpenedApp(staysMs: Int, goes: Bool) async {
        // Reads: the turn's, the screenshot's, then the first one after the open (an open reads no table of its own).
        let front = Front(comesAt: .max, staysMs: staysMs)
        let actor = FakeActor(resolving: { action, _ in
            if case .open = action {
                front.app.withLock { $0 = "org.mozilla.firefox" }
                front.came.withLock { $0 = front.clock.current }
            }
            return .ok
        })
        let planner = FakePlanner([.capture, .perform(.open(app: "Firefox")), .capture], outcome: .done(summary: "Fatto."))
        let harness = harness(front, planner, actor: actor)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(harness.capturer.captures == (goes ? 2 : 1))
        #expect(harness.events.failures == (goes ? [] : [timeUp]))
        #expect(planner.results.first == (goes ? .performed(.ok) : .stopped(timeUp)))
    }

    @Test("In a web search, over the new tab whose cursor was not seen yet: nothing is typed blindly, the planner goes on")
    func webSearch() async {
        let newTab = Action.key(KeyChord(modifiers: [.cmd], key: "t"))
        let front = Front(comesAt: .max)
        let actor = FakeActor(resolving: { action, _ in
            if case .open = action { front.app.withLock { $0 = "org.mozilla.firefox" } }
            if action == newTab { front.came.withLock { $0 = front.clock.current } }
            return .ok
        })
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let harness = harness(front, planner, actor: actor)
        await harness.run("cerca su Google voli per Roma")
        #expect(harness.events.asides.map(\.text) == [told])
        #expect(harness.actor.performed == [.open(app: "Firefox"), newTab])
        #expect(planner.runs.map(\.goal) == ["cerca su Google voli per Roma"])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("After the time is up «continua» resumes nothing, so the message asks for the request again")
    func notResumable() async {
        let harness = harness(Front(comesAt: 1, staysMs: .max), FakePlanner(Self.steps))
        await harness.run(Sample.modelUtterance)
        #expect(!harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }
    @Test("While the owner writes in OnlySky's field no other app is opened over it: the keyboard would go there")
    func opensNothingOverTheField() async {
        let actor = FakeActor(), field = Locked(true), openedMeanwhile = Locked<Bool?>(nil), slept = Locked(0)
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor, wiring: { $0.ownMenuIsInUse = { field.current } },
            onSleep: { _ in
                guard slept.withLock({ $0 += 1; return $0 }) == 3 else { return }
                openedMeanwhile.withLock { $0 = !actor.performed.isEmpty }
                field.withLock { $0 = false }
            }
        )
        await harness.run("apri Safari")
        #expect(openedMeanwhile.current == false)
        #expect(actor.performed == [.open(app: "Safari")])
        #expect(harness.events.asides.map(\.text) == [told])
    }
}
