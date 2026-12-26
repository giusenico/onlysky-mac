// A brief touch of mouse or keyboard during an action: the task stops at once, as ever, and goes on by itself once the hands have rested,
// nothing was said and the same app is in front. In every other case it waits for «continua».
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("After a brief touch the task goes on by itself")
struct HandsPauseTests {
    private static let window = FrontWindow(bundleID: Sample.bundleID, appName: Sample.appName, frame: CGRect(x: 0, y: 0, width: 520, height: 320))
    private static let otherApp = FrontWindow(bundleID: "com.apple.Notes", appName: "Note", frame: window.frame)

    /// A task whose first action stands still until the owner touches the mouse. `resting`: what happens at each sleep of the session,
    /// that is while it waits for the hands to rest.
    private final class Rig: @unchecked Sendable {
        let harness: Harness
        let planner: FakePlanner
        let actor: FakeActor
        let menu: Locked<Bool>
        private let resting: Locked<(@Sendable (Int) async -> Void)?>
        private var turn: Task<Void, Never>?
        var session: Session { harness.session }
        var events: [SessionEvent] { harness.events.all }
        var goals: [String] { planner.runs.map(\.goal) }
        var replies: [String] { harness.events.spoken.filter { $0 != Messages.plannerStarting } }
        /// How the pause ended for the owner.
        var stays: Bool { events.contains(.voiceNotice(Messages.staysPaused)) }

        init(
            front: FakeFrontWindow = FakeFrontWindow(HandsPauseTests.window), secureInput: SecureInputProbe = SecureInputProbe { false }, isOn: Bool = true,
            utterance: String = Sample.modelUtterance, pointer: (@Sendable () -> CGPoint?)? = nil
        ) async throws {
            let (menu, resting) = (Locked(false), Locked<(@Sendable (Int) async -> Void)?>(nil))
            let actor = FakeActor(holdUntilReleased: true)
            let planner = FakePlanner([.capture, .instructions, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
            harness = Harness(
                mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor,
                escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
                capturer: FakeCapturer(frame: PlannerSample.frame), secureInput: secureInput, frontWindow: front,
                wiring: {
                    if isOn { $0.ownMenuIsInUse = { menu.current } }
                    $0.pointerLocation = pointer
                }, onSleep: { await resting.current?($0) }
            )
            (self.planner, self.actor, self.menu, self.resting) = (planner, actor, menu, resting)
            try harness.session.start()
            let session = harness.session
            turn = Task { await session.handle(utterance: utterance) }
            await actor.entered.wait()
        }

        func whileResting(_ body: @escaping @Sendable (Int) async -> Void) { resting.withLock { $0 = body } }

        /// The touch that suspends the task, whose turn is then over; from now on an action does not stand still.
        func suspend(_ events: InputEvent...) async {
            for event in events.isEmpty ? [.userActivity] : events { harness.input.send(event) }
            #expect(await finishes(turn!))
            actor.release?.signal()
        }

        /// The turn that goes on by itself is over.
        func wentOn() async -> Bool { await harness.events.waitForTurns(2) }

        /// It waits for the owner's word: nothing runs, and «continua» takes it up.
        func waits() -> Bool {
            goals == [Sample.modelUtterance] && session.state == .idle && session.continuesLastTurn("continua", now: harness.clock.current)
        }
    }

    @Test("A second and a half without input: it looks at the screen again and goes on, and the bar says so")
    func goesOn() async throws {
        let rig = try await Rig()
        await rig.suspend()
        #expect(await rig.wentOn())
        #expect(rig.harness.sleeps.current == [1_500])
        #expect(rig.goals == [Sample.modelUtterance, "continua"])
        #expect(rig.planner.contexts.last??.contains(Sample.modelUtterance) == true)
        #expect(rig.planner.alreadyDone.last??.contains(Messages.handsNote) == true)
        #expect(rig.harness.capturer.captures == 2)
        #expect(rig.replies == [Messages.pausedForHands, "Fatto."])
        #expect(rig.events.contains(.aside(Messages.goesOnAfterHands, done: true)) && !rig.stays)
        // What the owner asked for, not a «continua» that nobody said.
        #expect(rig.events.filter { $0 == .heard(Sample.modelUtterance) }.count == 2)
        #expect(rig.harness.journal.details.first??.ended == "suspended")
        // Paused on the bar only until it went on.
        #expect(rig.harness.events.pauses.map { $0 == nil } == [false, true])
    }

    @Test("More input: counted from the last one")
    func fromTheLast() async throws {
        let rig = try await Rig()
        let touches = Locked(0)
        rig.whileResting { [weak rig] _ in
            guard let rig, touches.withLock({ $0 += 1; return $0 }) <= 2 else { return }
            rig.session.receive(.userActivity)
        }
        await rig.suspend()
        #expect(await rig.wentOn())
        #expect(rig.harness.sleeps.current == [1_500, 1_500, 1_500])
    }

    @Test("The pointer still moving is a hand at work, though it suspends nothing: counted from when it stopped")
    func pointerMoves() async throws {
        let looks = Locked(0)
        let rig = try await Rig(pointer: {
            // Moves for a second, then trembles on the trackpad.
            let look = looks.withLock { $0 += 1; return $0 }
            return CGPoint(x: look <= 5 ? CGFloat(look) * 40 : 200 + CGFloat(look % 2), y: 300)
        })
        await rig.suspend()
        #expect(await rig.wentOn())
        #expect(rig.harness.sleeps.current.reduce(0, +) == 2_500)
    }

    @Test("Ten seconds in use: it waits for the owner's word, and says so")
    func keepsUsing() async throws {
        let rig = try await Rig()
        rig.whileResting { [weak rig] _ in rig?.session.receive(.userActivity) }
        await rig.suspend()
        #expect(await eventually { rig.stays })
        #expect(rig.waits())
        #expect(rig.harness.sleeps.current.reduce(0, +) == 10_000)
    }

    @Test("Writing, Esc, the double Esc and a cancel leave it where it is", arguments: [InputEvent.typing, .escapePressed, .doubleEscape])
    func staysSuspended(event: InputEvent) async throws {
        let rig = try await Rig()
        let left = Latch()
        rig.whileResting { [weak rig] _ in
            rig?.session.receive(event)
            left.signal()
        }
        await rig.suspend()
        #expect(await eventually { left.isOpen })
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.waits())
        #expect(rig.stays == (event != .doubleEscape))
        // The Esc that keeps it from going on by itself leaves it on the bar as paused, like writing; the double one is a stop.
        #expect(rig.harness.events.pauses.last.map { $0 == nil } == (event == .doubleEscape))
    }

    @Test("Esc itself is what suspended it: said as ever, and it stays")
    func escape() async throws {
        let rig = try await Rig()
        await rig.suspend(.userActivity, .escapePressed)
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.waits())
        #expect(rig.harness.events.spoken.last == Messages.suspendedByUser || rig.stays)
        // The task waits, on the bar too; another Esc sends that away.
        #expect(rig.harness.events.pauses == [600])
        rig.harness.input.send(.escapePressed)
        #expect(await eventually { rig.harness.events.pauses == [600, nil] })
    }

    @Test("Another app in front, or a password field in use: it waits")
    func elsewhere() async throws {
        let secure = Locked(false)
        for rig in [
            try await Rig(front: FakeFrontWindow(Self.otherApp)), try await Rig(front: FakeFrontWindow(nil)),
            try await Rig(secureInput: SecureInputProbe { secure.current }),
        ] {
            rig.whileResting { _ in secure.withLock { $0 = true } }
            await rig.suspend()
            #expect(await eventually { rig.stays })
            #expect(rig.waits())
            secure.withLock { $0 = false }
        }
    }

    @Test("«Annulla» meanwhile is a stop, never ⌘Z; a new request is a turn of its own")
    func ownerActs() async throws {
        for (text, route) in [("annulla", "stop"), ("lascia stare, scorri giù", "instant")] {
            let rig = try await Rig()
            let done = Latch()
            rig.whileResting { [weak rig] _ in
                guard !done.isOpen, let rig else { return }
                // Past the two seconds after an interruption.
                rig.harness.advance(seconds: 3)
                await rig.session.handle(utterance: text)
                done.signal()
            }
            await rig.suspend()
            #expect(await rig.harness.events.waitForTurns(2))
            #expect(await eventually { done.isOpen })
            try await Task.sleep(for: .milliseconds(30))
            #expect(rig.harness.journal.records.map(\.route) == ["planner", route], "\(text)")
            #expect(rig.goals == [Sample.modelUtterance])
        }
    }

    // MARK: - OnlySky's own menu

    @Test("In OnlySky's menu the hands are not at rest, and what is written there is for the task")
    func writtenInTheMenu() async throws {
        let rig = try await Rig()
        rig.menu.withLock { $0 = true }
        let sleeps = Locked(0)
        rig.whileResting { [weak rig] _ in
            guard let rig, sleeps.withLock({ $0 += 1; return $0 }) == 20 else {
                rig?.session.receive(.typing)
                return
            }
            await rig.session.handle(utterance: "cerca anche i voli di ritorno")
        }
        await rig.suspend()
        #expect(await rig.wentOn())
        #expect(rig.goals == [Sample.modelUtterance, "continua"])
        #expect(rig.planner.instructionBatches.last == ["cerca anche i voli di ritorno"])
        #expect(!rig.stays)
    }

    @Test("Closed with nothing written, the menu was a brief touch like others; «aspetta» written there leaves the task where it is")
    func menuClosed() async throws {
        let rig = try await Rig()
        rig.menu.withLock { $0 = true }
        rig.whileResting { [weak rig] _ in rig?.menu.withLock { $0 = false } }
        await rig.suspend()
        #expect(await rig.wentOn())

        let other = try await Rig()
        other.menu.withLock { $0 = true }
        let written = Latch()
        other.whileResting { [weak other] _ in
            guard !written.isOpen else { return }
            await other?.session.handle(utterance: "aspetta")
            written.signal()
        }
        await other.suspend()
        #expect(await eventually { other.stays })
        #expect(other.waits())
    }

    // MARK: - What stays as it was

    @Test("Where nobody tells of OnlySky's menu (the command line) it waits for «continua», with today's words")
    func off() async throws {
        let rig = try await Rig(isOn: false)
        await rig.suspend()
        #expect(rig.replies == [Messages.suspendedByUser])
        #expect(rig.harness.sleeps.current.isEmpty && rig.waits())
    }

    @Test("A single command is not taken up again")
    func singleCommand() async throws {
        let rig = try await Rig(utterance: "scorri giù")
        await rig.suspend()
        #expect(rig.replies == [Messages.suspendedByUser])
        #expect(rig.goals.isEmpty && rig.harness.sleeps.current.isEmpty)
        // Nothing is left of the pause: «annulla», later, is ⌘Z as ever.
        rig.harness.advance(seconds: 2.5)
        await rig.harness.run("annulla")
        #expect(rig.harness.events.routes.last == .instant([.key(KeyChord(modifiers: [.cmd], key: "z"))]))
    }
}

@Suite("After a brief touch: what is said")
struct HandsPauseSpeechTests {
    @Test("Anything said meanwhile, for OnlySky or not, leaves the task to the owner's word", arguments: ["ho finito il caffè", "OnlySky, aspetta"])
    func said(text: String) async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let resting = Locked<(@Sendable () async -> Void)?>(nil)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let window = FrontWindow(bundleID: Sample.bundleID, appName: Sample.appName, frame: CGRect(x: 0, y: 0, width: 520, height: 320))
        let rig = try await ListeningRig.make(
            [text], mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: FakeFrontWindow(window), wiring: { $0.ownMenuIsInUse = { false } },
            onSleep: { if $0 == 1_500 { await resting.current?() } }
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        resting.withLock { $0 = { await rig.hear(0) } }
        session.receive(.userActivity)
        #expect(await finishes(turn))
        actor.release?.signal()
        #expect(await eventually { rig.events.all.contains(.voiceNotice(Messages.staysPaused)) })
        #expect(planner.runs.count == 1)
        #expect(session.continuesLastTurn("continua", now: rig.harness.clock.current))
    }
}
