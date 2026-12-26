// The run's time limit holds while a model request is in flight: a watchdog cancels the turn at start +
// maxSeconds (session clock), except while the confirmation panel is up — that time does not count.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// An executor whose request moves the session clock past the limit and then never answers.
final class HangingExecutor: ActionLineStreaming, @unchecked Sendable {
    private let clock: Locked<Date>
    private let seconds: Double
    let terminated = Latch()

    init(clock: Locked<Date>, advancing seconds: Double) {
        self.clock = clock
        self.seconds = seconds
    }

    func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error> {
        clock.withLock { $0 = $0.addingTimeInterval(seconds) }
        let terminated = self.terminated
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { _ in terminated.signal() }
        }
    }
}

@Suite("Turn watchdog")
struct TurnWatchdogTests {
    static let limitMessage = "Il tempo per un compito è finito (5 minuti): mi fermo, nessuna azione eseguita. Di' «continua» per riprendere."

    @Test("A planner request hanging past 300 s → the turn is cancelled with the limit message; nothing runs afterwards")
    func plannerRequestHangs() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let hang = Latch()
        let planner = FakePlanner([
            .capture,
            .call {
                clock.withLock { $0 = $0.addingTimeInterval(310) }
                await hang.wait()          // a request that never answers; returns only when cancelled
            },
            .perform(PlannerSample.onSalva),
        ], honoursStops: false)
        let harness = plannerHarness(planner: planner, clock: clock)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }

        let ended = await eventually(timeout: .seconds(3)) { planner.ended.isOpen }
        if !ended { hang.signal() }        // no watchdog: unblock so the test fails instead of hanging
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(ended)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.spoken.last == Self.limitMessage)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.first?.error == Self.limitMessage)
    }

    @Test("An executor request hanging past 300 s → the turn is cancelled with the limit message")
    func executorRequestHangs() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let executor = HangingExecutor(clock: clock, advancing: 310)
        let harness = Harness(mode: .act, executor: executor, clock: clock)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }

        let ended = await eventually(timeout: .seconds(3)) { executor.terminated.isOpen }
        if !ended { harness.session.cancel() }   // no watchdog: unblock so the test fails instead of hanging
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(ended)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.spoken.last == Self.limitMessage)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Time spent with the confirmation panel up does not count: no cancellation while it waits, nor in the limit checks of the next actions")
    func confirmationPausesTheWatchdog() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        // A 60 s run limit; the panel stays up 100 s (under Kit's own 120 s bound on a confirmation). After
        // the approved click, a scroll: its step check must not count those 100 s.
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina), .perform(.scroll(.down, amount: 2))])
        let harness = plannerHarness(planner: planner, confirm: true, limits: RunLimits(maxSeconds: 60), clock: clock, holdConfirmation: true)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await harness.confirmer.entered.wait()

        clock.withLock { $0 = $0.addingTimeInterval(100) }
        try? await Task.sleep(for: .milliseconds(40))   // many watchdog polls
        #expect(harness.session.state == .awaitingConfirmation)
        #expect(harness.events.failures.isEmpty)

        harness.confirmer.release?.signal()
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(harness.actor.performed == [PlannerSample.onElimina, .scroll(.down, amount: 2)])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.spoken == [plannerStart, "Fatto."])
    }

    @Test("The time the Mac slept does not count, with the panel up or not; the rest does")
    func asleep() async {
        let (clock, slept) = (Locked(Date(timeIntervalSince1970: 1_000_000)), Locked(500.0))
        let watchdog = TurnWatchdog(clock: { clock.current }, asleep: { slept.current })
        let start = watchdog.now()
        let expired = Latch()
        watchdog.start(from: start, limitSeconds: 300, pollMs: 1) { expired.signal() }
        defer { watchdog.stop() }
        func pass(_ seconds: Double, asleep: Bool = false) {
            if asleep { slept.withLock { $0 += seconds } }
            clock.withLock { $0 += seconds }
        }
        pass(10)
        pass(3_600, asleep: true)
        #expect(watchdog.now().timeIntervalSince(start) == 10)
        watchdog.pause()
        pass(20)
        pass(3_600, asleep: true)
        watchdog.resume()
        #expect(watchdog.now().timeIntervalSince(start) == 10 && !expired.isOpen)
        pass(291)
        #expect(await eventually { expired.isOpen })
    }

    @Test("The Mac's own count of the time asleep stands still while it is awake")
    func secondsAsleep() {
        // Two clocks, read one after the other: on a busy Mac they differ by that much.
        let first = TurnWatchdog.secondsAsleep()
        #expect(first >= 0 && abs(TurnWatchdog.secondsAsleep() - first) < 1)
    }

    @Test("The watchdog ends with its turn: later clock moves cancel nothing")
    func watchdogEndsWithTurn() async {
        let harness = Harness(mode: .act)
        await harness.run("scorri giù")
        let count = harness.events.all.count
        harness.advance(seconds: 500)
        try? await Task.sleep(for: .milliseconds(30))

        #expect(harness.events.all.count == count)
        #expect(harness.events.failures.isEmpty)
    }
}
