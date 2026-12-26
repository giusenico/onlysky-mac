// The Mac is used by voice, which macOS does not count: the display is kept on while a task runs or a question waits for a click, and
// let go at every ending.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// What the session asked of the display.
private final class FakeDisplay: Sendable {
    /// How many times somebody was said to be at the Mac.
    let arrivals = Locked(0)
    /// The holds there are now, and there have been.
    let held = Locked(0)
    let holds = Locked(0)

    func wire(_ dependencies: inout SessionDependencies) {
        dependencies.ownerIsHere = { self.arrivals.withLock { $0 += 1 } }
        dependencies.keepDisplayOn = {
            self.holds.withLock { $0 += 1 }
            self.held.withLock { $0 += 1 }
            return { self.held.withLock { $0 -= 1 } }
        }
    }
}

private func withPlanner(_ planner: FakePlanner) -> PlannerEscalation {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

@Suite("The display during a task")
struct DisplayAwakeTests {
    enum Ending: String, CaseIterable, Sendable {
        case done, failed, timeLimit, cancelled, doubleEscape, hands, otherCommand, sessionStopped
    }

    @Test("Kept on while the task runs, let go however it ends", arguments: Ending.allCases)
    func endings(ending: Ending) async throws {
        let display = FakeDisplay()
        let actor = FakeActor(holdUntilReleased: true)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: ending == .failed ? .failed("Errore di rete.") : .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor, escalation: withPlanner(planner),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { display.wire(&$0) }
        )
        try harness.session.start(preparingVoice: false)
        let task = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        #expect(display.held.current == 1 && display.arrivals.current == 1)
        switch ending {
        case .done, .failed: actor.release?.signal()
        case .timeLimit: harness.advance(seconds: 310)
        case .cancelled: harness.session.cancel()
        case .doubleEscape: harness.input.send(.doubleEscape)
        case .hands: harness.input.send(.userActivity)
        case .otherCommand: await harness.session.handle(utterance: "annulla")
        case .sessionStopped: harness.session.stop()
        }
        await task.value
        #expect(await eventually { display.held.current == 0 })
        #expect(display.holds.current == (ending == .otherCommand ? 2 : 1))
    }

    @Test("Kept on while an approval waits, let go once it is answered")
    func approval() async {
        let display = FakeDisplay()
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: withPlanner(FakePlanner([.capture, .perform(PlannerSample.onElimina)])),
            capturer: FakeCapturer(frame: PlannerSample.frame), holdConfirmation: true, wiring: { display.wire(&$0) }
        )
        let task = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await harness.confirmer.entered.wait()
        #expect(display.held.current == 1)
        // As long as the panel may wait for a click.
        harness.advance(seconds: 110)
        await Task.yield()
        #expect(display.held.current == 1 && harness.session.state == .awaitingConfirmation)
        harness.confirmer.release?.signal()
        await task.value
        #expect(display.held.current == 0)
    }

    @Test("A question that no task asks, too", arguments: [true, false])
    func question(isAnswered: Bool) async throws {
        let display = FakeDisplay()
        let rig = try await ListeningRig.make(
            ["OnlySky, ricorda che per la posta uso Outlook."], mode: .act, holdConfirmation: true, spokenReplies: false,
            wiring: {
                $0.ownerPreferences = OwnerPreferences([]) { _ in }
                display.wire(&$0)
            }
        )
        rig.listener.hear(0)
        await rig.harness.confirmer.entered.wait()
        #expect(display.held.current == 1 && display.arrivals.current == 0)
        if !isAnswered { rig.harness.input.send(.doubleEscape) }
        rig.harness.confirmer.release?.signal()
        #expect(await eventually { display.held.current == 0 })
    }

    @Test("Nobody is said to be there for a sentence overheard, on a locked Mac, or by what an alert starts")
    func nobodyThere() async throws {
        let display = FakeDisplay()
        let rig = try await ListeningRig.make(["ieri sera abbiamo mangiato benissimo", "apri Safari"], mode: .act, wiring: { display.wire(&$0) })
        rig.listener.hear(0)
        #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
        #expect(display.arrivals.current == 0 && display.holds.current == 0)
        #expect(await rig.hearTurn(1))
        #expect(display.arrivals.current == 1 && display.holds.current == 1)

        let atNight = FakeDisplay()
        let locked = Harness(mode: .act, screenIsLocked: { true }, wiring: { atNight.wire(&$0) })
        await locked.run("scorri giù")
        #expect(atNight.arrivals.current == 0)

        let (alone, desk) = (FakeDisplay(), AlertDesk())
        let planner = FakePlanner([.perform(PlannerSample.onSalva)])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: withPlanner(planner), capturer: FakeCapturer(frame: PlannerSample.frame),
            wiring: desk.wiring(judge: nil, more: { alone.wire(&$0) }), tuning: { AlertDesk.quick(&$0) }
        )
        try harness.session.start(preparingVoice: false)
        // Set at once, without a turn: the owner is there all the same.
        await harness.session.handle(utterance: "quando si chiude Mail salva il documento")
        #expect(alone.arrivals.current == 1 && alone.holds.current == 0)
        desk.quit(AlertDesk.mail)
        #expect(await harness.events.waitForTurns(1))
        #expect(await eventually { alone.holds.current == 1 && alone.held.current == 0 })
        #expect(alone.arrivals.current == 1)
    }

    @Test("The numbers over the controls, asked for by voice: somebody is there, with no turn and nothing held; taken away, too")
    func numbers() async throws {
        let (display, screen) = (FakeDisplay(), NumbersScreen(numbered))
        let rig = try await ListeningRig.make(["mostra i numeri", "togli i numeri"], mode: .act, frontWindow: screen, wiring: {
            $0.ui = screen
            display.wire(&$0)
        })
        rig.listener.hear(0)
        #expect(await eventually { rig.events.numbersUp == [5] && display.arrivals.current == 1 })
        rig.listener.hear(1)
        #expect(await eventually { rig.events.numbersUp == [5, 0] && display.arrivals.current == 2 })
        #expect(display.holds.current == 0)
    }

    @Test("A long task ends with an answer: somebody is there again, once, to read it; not after a short one, nor when the owner stops it",
          arguments: [(59.0, false, 1), (61, false, 2), (61, true, 1)])
    func longTask(seconds: Double, isStopped: Bool, arrivals: Int) async throws {
        let display = FakeDisplay()
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor,
            escalation: withPlanner(FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { display.wire(&$0) }
        )
        try harness.session.start(preparingVoice: false)
        let task = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        harness.advance(seconds: seconds)
        if isStopped { harness.session.cancel() } else { actor.release?.signal() }
        await task.value
        #expect(await eventually { display.held.current == 0 })
        #expect(display.arrivals.current == arrivals)
    }

    enum Dark: CaseIterable, Sendable { case idle, locked, closed }

    @Test("An alert goes off with the display off: it comes on for the line; not on a locked Mac, nor on a closed one", arguments: Dark.allCases)
    func alertInTheDark(dark: Dark) async throws {
        let (display, desk, isOn, hints) = (FakeDisplay(), AlertDesk(), Locked(true), ScreenHints())
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            wiring: desk.wiring {
                $0.screenIsOn = { isOn.current }
                $0.lidIsClosed = { dark == .closed }
                $0.screenMayHaveChanged = { hints.stream() }
                $0.ownerIsHere = {
                    display.arrivals.withLock { $0 += 1 }
                    isOn.withLock { $0 = true }
                    hints.send()
                }
            }, tuning: { AlertDesk.quick(&$0) }
        )
        try harness.session.start(preparingVoice: false)
        await harness.ask("timer di dieci minuti")
        let line = "Timer di 10 minuti finito."
        #expect(display.arrivals.current == 1)
        isOn.withLock { $0 = false }
        if dark == .locked { desk.isLocked.withLock { $0 = true } }
        harness.advance(seconds: 601)
        #expect(await eventually { harness.session.alerts.isEmpty })
        if dark != .idle {
            #expect(await desk.looksAgain(\.lockLooks))
            #expect(display.arrivals.current == 1 && harness.events.told.last != line)
            // Opened, or unlocked: it is there.
            isOn.withLock { $0 = true }
            desk.isLocked.withLock { $0 = false }
            hints.send()
        }
        #expect(await eventually { harness.events.told.last == line })
        #expect(display.arrivals.current == (dark == .idle ? 2 : 1))
    }
}
