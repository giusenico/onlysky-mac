// The owner's hands during a `wait`. Real input while nothing but a `wait` runs no longer ends the
// turn: the next action on the Mac first needs a second without any. Everything else suspends the turn as before.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("The owner's hands during a wait")
struct OwnerHandsTests {
    private static let wait = FakePlanner.Step.perform(.wait(ms: 5_000))
    private static let suspended = "Sospeso: hai usato mouse o tastiera. Di' «continua» per riprendere."

    /// A turn whose first `wait` stands still until the test lets it end.
    private struct Rig {
        let harness: Harness
        let planner: FakePlanner
        let screen: FakeScreen
        let release: Latch
        let turn: Task<Void, Never>

        /// Real input, seen by the session before this returns.
        func touch() async {
            let before = harness.session.shared.withLock { $0.ownerHands?.inputs ?? 0 }
            harness.input.send(.userActivity)
            _ = await eventually(timeout: .seconds(1)) { harness.session.shared.withLock { ($0.ownerHands?.inputs ?? 0) > before } }
        }

        func finish() async -> Bool {
            release.signal()
            return await finishes(turn)
        }
    }

    private func start(
        _ steps: [FakePlanner.Step], executor: [String]? = nil, actor: FakeActor = FakeActor(), confirm: Bool = false,
        holdConfirmation: Bool = false, outcome: PlannerOutcome = .done(summary: "Fatto."), onSleep: (@Sendable (Int) async -> Void)? = nil,
        waits: Bool = true
    ) async throws -> Rig {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let release = Latch()
        let screen = FakeScreen(clock: clock, hold: release)
        let planner = FakePlanner([.capture] + steps, outcome: outcome)
        let harness = Harness(
            mode: .act, reader: FakeReader(executor == nil ? PlannerSample.snapshot() : Sample.snapshot()), actor: actor,
            executor: executor.map { FakeExecutor([$0.map(Chunk.text), [.text("press #4")]]) }, confirm: confirm,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), holdConfirmation: holdConfirmation, screen: screen, onSleep: onSleep
        )
        try harness.session.start()
        let session = harness.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        if waits { #expect(await eventually { screen.waiting.isOpen }) }
        return Rig(harness: harness, planner: planner, screen: screen, release: release, turn: turn)
    }

    @Test("Input during the wait: the turn goes on, and its next action waits for a second of quiet")
    func goesOn() async throws {
        let rig = try await start([Self.wait, .capture, .perform(PlannerSample.onSalva)])
        await rig.touch()
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.events.spoken.last == "Fatto.")
        // The wait took 100 ms after the input: 900 are left of the second.
        #expect(rig.harness.sleeps.current == [900])
        #expect(rig.harness.capturer.captures == 2)
    }

    @Test("No input: nothing is waited for")
    func noInput() async throws {
        let rig = try await start([Self.wait, .perform(PlannerSample.onSalva)])
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.sleeps.current.isEmpty)
    }

    @Test("Long quiet already when the action comes: nothing more is waited for")
    func quietAlready() async throws {
        let clockStep = Locked<(@Sendable () -> Void)?>(nil)
        let rig = try await start([Self.wait, .capture, .call { clockStep.current?() }, .perform(PlannerSample.onSalva)])
        let harness = rig.harness
        clockStep.withLock { $0 = { harness.advance(seconds: 3) } }
        await rig.touch()
        #expect(await rig.finish())
        #expect(harness.sleeps.current.isEmpty)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
    }

    @Test("Still between the wait and the next action (the model is thinking): noted, not a stop")
    func whileTheModelThinks() async throws {
        let (thinking, go) = (Latch(), Latch())
        let rig = try await start([Self.wait, .call { thinking.signal(); await go.wait() }, .capture, .perform(PlannerSample.onSalva)])
        rig.release.signal()
        #expect(await eventually { thinking.isOpen })
        await rig.touch()
        go.signal()
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.sleeps.current == [1_000])
    }

    @Test("What was chosen on the screen before the input is not done: the planner looks again first", arguments: [
        PlannerSample.onSalva, .key(KeyChord(modifiers: [], key: "return")), .type(element: nil, text: "ciao"), .scroll(.down, amount: 2),
    ])
    func staleChoice(action: Action) async throws {
        let rig = try await start([Self.wait, .perform(action), .capture, Self.wait, .perform(.scroll(.up, amount: 1))])
        await rig.touch()
        #expect(await rig.finish())
        #expect(rig.planner.results == [.performed(.ok), .performed(.staleTarget), .performed(.ok), .performed(.ok)])
        #expect(rig.harness.actor.performed == [.scroll(.up, amount: 1)])
    }

    @Test("Again and again, it is never «the screen changed twice»: the hands are the owner's")
    func staleTwice() async throws {
        let touch = Locked<(@Sendable () async -> Void)?>(nil)
        let again = FakePlanner.Step.call { await touch.current?() }
        let rig = try await start([
            Self.wait, .perform(PlannerSample.onSalva), .capture, Self.wait, again, .perform(PlannerSample.onSalva), .capture,
            .perform(PlannerSample.onSalva),
        ])
        touch.withLock { $0 = { await rig.touch() } }
        await rig.touch()
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.events.spoken.last == "Fatto.")
    }

    @Test("Ten seconds without a second of quiet: the turn ends, resumable, and nothing more is done")
    func neverQuiet() async throws {
        let touch = Locked<(@Sendable () async -> Void)?>(nil)
        let rig = try await start([Self.wait, .capture, .perform(PlannerSample.onSalva)], onSleep: { _ in await touch.current?() })
        touch.withLock { $0 = { await rig.touch() } }
        await rig.touch()
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.events.spoken.last == Self.suspended)
        #expect(rig.harness.events.failures.isEmpty)
        #expect(rig.harness.journal.details.first??.ended == "suspended")
        #expect(rig.harness.sleeps.current.reduce(0, +) == 10_000)
        #expect(rig.harness.session.continuesLastTurn("continua", now: rig.harness.clock.current))
    }

    @Test("Opening an app needs the quiet too, but was not chosen on the screen")
    func open() async throws {
        let rig = try await start([Self.wait, .perform(.open(app: "TextEdit"))])
        await rig.touch()
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed == [.open(app: "TextEdit")])
        #expect(rig.harness.sleeps.current.first == 900)
    }

    @Test("The executor's plan: quiet first, then planned again on the screen as it is")
    func executor() async throws {
        let rig = try await start([], executor: ["wait 5000", "press #3"])
        await rig.touch()
        #expect(await rig.finish())
        // Its first plan chose «Salva» before the input; the second, asked after it, «Indietro».
        #expect(rig.harness.actor.performed == [.press(4)])
        #expect(rig.harness.sleeps.current == [900])
    }

    // MARK: - What stays as it was

    @Test("Input during the action after the wait ends the turn at once")
    func duringTheNextAction() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let rig = try await start([Self.wait, .capture, .perform(PlannerSample.onSalva), .perform(PlannerSample.onSalva)], actor: actor)
        rig.release.signal()
        await actor.entered.wait()
        rig.harness.input.send(.userActivity)
        // The actor lets go only because the turn was cancelled: nobody releases it.
        #expect(await finishes(rig.turn))
        #expect(actor.performed.count == 1)
        #expect(rig.harness.events.spoken.last == Self.suspended)
    }

    @Test("A single Esc during the wait ends the turn at once", arguments: [
        [InputEvent.userActivity, .escapePressed],
        // Within 250 ms of other input the tap reports the press alone.
        [.escapePressed],
    ])
    func escape(events: [InputEvent]) async throws {
        let rig = try await start([Self.wait, .perform(PlannerSample.onSalva)])
        events.forEach(rig.harness.input.send)
        #expect(await finishes(rig.turn))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.events.spoken.last == Self.suspended)
        #expect(rig.harness.events.all.contains(.escapePressed))
        rig.release.signal()
    }

    @Test("The double Esc during the wait stops everything, as before")
    func doubleEscape() async throws {
        let rig = try await start([Self.wait, .perform(PlannerSample.onSalva)])
        rig.harness.input.send(.doubleEscape)
        #expect(await finishes(rig.turn))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.events.spoken.last == Messages.cancelled)
        #expect(!rig.harness.session.continuesLastTurn("continua", now: rig.harness.clock.current))
        rig.release.signal()
    }

    @Test("Esc alone, with no wait running, does nothing by itself: the same press's activity does")
    func escapeOutsideAWait() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let rig = try await start([.perform(PlannerSample.onSalva)], actor: actor, waits: false)
        await actor.entered.wait()
        rig.harness.input.send(.escapePressed)
        #expect(await rig.harness.events.waitUntil { $0.contains(.escapePressed) })
        try await Task.sleep(for: .milliseconds(20))
        actor.release?.signal()
        #expect(await finishes(rig.turn))
        #expect(rig.harness.events.spoken.last == "Fatto.")
    }

    @Test("The panel: the keys that answer it are not the owner taking over, and the approved action follows at once")
    func confirmation() async throws {
        let rig = try await start(
            [Self.wait, .capture, .confirmAt("Elimino il file", CGPoint(x: 130, y: 115)), .perform(PlannerSample.onElimina)],
            confirm: true, holdConfirmation: true
        )
        rig.release.signal()
        await rig.harness.confirmer.entered.wait()
        #expect(await eventually { rig.harness.session.state == .awaitingConfirmation })
        rig.harness.input.send(.userActivity)
        try await Task.sleep(for: .milliseconds(20))
        rig.harness.confirmer.release?.signal()
        #expect(await finishes(rig.turn))
        #expect(rig.harness.actor.performed == [PlannerSample.onElimina])
        #expect(rig.harness.sleeps.current.isEmpty)
    }

    @Test("The grace after an answer holds during a wait: neither a stop nor a reason to wait")
    func answerGrace() async throws {
        let rig = try await start([.perform(PlannerSample.onElimina), Self.wait, .capture, .perform(PlannerSample.onSalva)], confirm: false)
        // Denied 100 ms ago at most: the answering key comes up now.
        rig.harness.input.send(.userActivity)
        rig.harness.input.send(.escapePressed)
        #expect(await rig.harness.events.waitUntil { $0.contains(.escapePressed) })
        try await Task.sleep(for: .milliseconds(20))
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.sleeps.current.isEmpty)
    }

    @Test("A guided run: a wait in it changes nothing, the owner's input is still the step it asked for")
    func guided() async throws {
        let planner = FakePlanner([.capture, .perform(.wait(ms: 1_000)), .waitForUser], outcome: .done(summary: "Bene."))
        let harness = Harness(
            mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        try harness.session.start()
        let session = harness.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await harness.events.waitUntil { $0.contains(.guidanceWaiting(true)) })
        harness.input.send(.userActivity)
        try await Task.sleep(for: .milliseconds(20))
        harness.advance(seconds: 1)
        #expect(await finishes(turn))
        #expect(planner.waits == [.acted])
        #expect(harness.events.spoken.last == "Bene.")
    }

    @Test("What was said for the turn is still dropped when the hands end it")
    func instructionsDropped() async throws {
        let request = "OnlySky, cerca anche i voli"
        let touch = Locked<(@Sendable () async -> Void)?>(nil)
        let rig = try await start([Self.wait, .capture, .perform(PlannerSample.onSalva)], onSleep: { _ in await touch.current?() })
        let session = rig.harness.session
        touch.withLock { $0 = { await rig.touch() } }
        await rig.touch()
        session.offerInstruction(request, ticket: session.instructionTicket())
        #expect(await rig.finish())
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.count == 1)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }
}

@Suite("A turn the owner's hands ended can be resumed")
struct ResumedAfterHandsTests {
    @Test("«continua» goes to the planner with what was done; «annulla» and the rest are as before")
    func resumed() async throws {
        let actor = FakeActor(holdUntilReleased: true, holdFromCall: 0)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let harness = plannerHarness(planner: planner, actor: actor)
        try harness.session.start()
        let session = harness.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        harness.input.send(.userActivity)
        #expect(await finishes(turn))
        actor.release?.signal()
        #expect(harness.events.spoken.last == Messages.suspendedByUser)
        #expect(session.continuesLastTurn("continua", now: harness.clock.current))
        #expect(!session.continuesLastTurn("scorri giù", now: harness.clock.current))

        await harness.run("continua")
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, "continua"])
        #expect(planner.contexts.last??.contains(Sample.modelUtterance) == true)
    }
}
