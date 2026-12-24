// Instructions still being judged, stops and takeovers, the queued instruction's age bound, a settings change during a turn, and
// the planner report's late words (`undeliveredInstructions`, `stopAfterReply`). Every wait is bounded.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let named = "OnlySky, cerca anche i voli di ritorno"   // .command while a turn runs (named)
private let likely = "cerca anche i voli di ritorno"           // .likelyCommand while a turn runs: the judge decides

/// A turn started in the background; `end` waits for it (bounded) and opens the given latches at the bound.
private final class RunningTurn: @unchecked Sendable {
    private let task: Task<Void, Never>
    let harness: Harness

    init(_ harness: Harness, _ utterance: String = Sample.modelUtterance) {
        self.harness = harness
        task = Task { await harness.session.handle(utterance: utterance) }
    }

    func end(unblocking latches: Latch...) async -> Bool {
        let finished = await turnFinished(task, harness)
        if !finished { latches.forEach { $0.signal() } }
        return finished
    }
}

/// Run k is planner k's (the last one for later runs).
private final class PlannerSequence: VisionPlanning, @unchecked Sendable {
    let planners: [any VisionPlanning]
    private let count = Locked(0)

    init(_ planners: [any VisionPlanning]) {
        self.planners = planners
    }

    func runReport(
        goal: String, host: any PlannerHost, startEscalated: Bool, context: String?, alreadyDone: String?,
        observation: PlannerObservation?, mode: PlannerMode
    ) async -> PlannerReport {
        let index = count.withLock { value -> Int in
            defer { value += 1 }
            return min(value, planners.count - 1)
        }
        return await planners[index].runReport(
            goal: goal, host: host, startEscalated: startEscalated, context: context, alreadyDone: alreadyDone, observation: observation,
            mode: mode
        )
    }
}

/// `base`'s report with the late-words fields Models fills: `undelivered` (by run, from the run's own
/// instruction batches when nil) and `stopAfterReply`.
private final class LateWordsPlanner: VisionPlanning, @unchecked Sendable {
    let base: FakePlanner
    let undelivered: [String]?
    let stopAfterReply: String?

    init(_ base: FakePlanner, undelivered: [String]? = nil, stopAfterReply: String? = nil) {
        self.base = base
        self.undelivered = undelivered
        self.stopAfterReply = stopAfterReply
    }

    func runReport(
        goal: String, host: any PlannerHost, startEscalated: Bool, context: String?, alreadyDone: String?,
        observation: PlannerObservation?, mode: PlannerMode
    ) async -> PlannerReport {
        let batches = base.instructionBatches.count
        let report = await base.runReport(
            goal: goal, host: host, startEscalated: startEscalated, context: context, alreadyDone: alreadyDone, observation: observation,
            mode: mode
        )
        let taken = base.instructionBatches.dropFirst(batches).flatMap { $0 }
        return PlannerReport(
            outcome: report.outcome, ending: report.ending, finalText: report.finalText,
            actionsPerformed: report.actionsPerformed, instructionsReceived: taken.count, modelRequests: report.modelRequests,
            observationRejection: report.observationRejection, pointsShown: report.pointsShown, mode: report.mode,
            undeliveredInstructions: undelivered ?? taken, stopAfterReply: stopAfterReply
        )
    }
}

/// A listening session in act mode whose planner is `planner`; written replies; the judge is held by `hold`.
private func judgedRig(
    _ texts: [String], planner: any VisionPlanning, verdict: AddresseeVerdict = .forAssistant, hold: Latch? = nil,
    pushToTalkText: String = "scorri giù", limits: RunLimits = RunLimits(), mode: ExecutionMode = .act,
    clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)), costMeter: CostMeter = CostMeter()
) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge([verdict], hold: hold)
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: mode, reader: FakeReader(PlannerSample.snapshot()),
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: costMeter,
        clock: clock, pushToTalkText: pushToTalkText, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame),
        limits: limits
    )
    return (rig, judge)
}

/// An act-mode session (no microphone) whose planner is `planner`.
private func lateHarness(_ planner: any VisionPlanning, limits: RunLimits = RunLimits(), costMeter: CostMeter = CostMeter()) -> Harness {
    Harness(
        mode: .act, reader: FakeReader(PlannerSample.snapshot()), limits: limits,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: costMeter,
        capturer: FakeCapturer(frame: PlannerSample.frame)
    )
}

/// The open microphone has nothing waiting or being judged.
private func micIdle(_ rig: ListeningRig) async -> Bool {
    await eventually { rig.session.shared.withLock { !$0.openMic.processing && $0.openMic.backlog.isEmpty } }
}

// MARK: -

@Suite("An instruction still being judged never undoes a stop or a takeover")
struct JudgedInstructionAfterStopTests {
    /// The planner waits (until cancelled or `go`); its turn is the only one unless the instruction leaks.
    private static func waitingPlanner(_ started: Latch, _ go: Latch, steps: [FakePlanner.Step] = []) -> FakePlanner {
        FakePlanner([.call { started.signal(); await go.wait() }] + steps, outcome: .done(summary: "Fatto tutto."))
    }

    /// «cerca anche…» goes to the held judge; `stop` happens; the judge then says «for OnlySky».
    private func interleave(
        pushToTalkText: String = "scorri giù", planner: FakePlanner? = nil, started: Latch = Latch(), go: Latch = Latch(),
        _ stop: (ListeningRig) async -> Void
    ) async throws -> (rig: ListeningRig, planner: FakePlanner) {
        let planner = planner ?? Self.waitingPlanner(started, go)
        let hold = Latch()
        let (rig, judge) = try await judgedRig([likely], planner: planner, hold: hold, pushToTalkText: pushToTalkText)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        await stop(rig)
        #expect(await turn.end(unblocking: go))
        hold.signal()
        #expect(await micIdle(rig))
        // Anything the verdict would start has had time to show up.
        try await Task.sleep(for: .milliseconds(80))
        return (rig, planner)
    }

    private func expectDropped(_ rig: ListeningRig, _ planner: FakePlanner, runs: Int = 1) {
        #expect(planner.runs.count == runs)
        #expect(rig.events.queued.isEmpty)
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(likely, Messages.ignoredTurnOver))
        #expect(!rig.harness.journal.records.contains { $0.utterance == likely })
    }

    @Test("A partial «ferma» while the judge is out: no new turn when it says yes")
    func partialStop() async throws {
        let (rig, planner) = try await interleave { rig in
            rig.listener.sayPartial("ferma", segment: 7)
            _ = await turnsEnded(rig.harness)
        }
        expectDropped(rig, planner)
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
    }

    @Test("The owner takes over (Esc, the mouse) while the judge is out: the task does not come back")
    func takeover() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner(
            [.capture, .perform(PlannerSample.onSalva), .call { started.signal(); await go.wait() }],
            outcome: .done(summary: "Fatto tutto.")
        )
        let (rig, _) = try await interleave(planner: planner, started: started, go: go) { rig in
            rig.harness.advance(seconds: 10)
            rig.harness.input.send(.userActivity)
            _ = await turnsEnded(rig.harness)
        }
        expectDropped(rig, planner)
        #expect(rig.harness.journal.records.first?.error == Messages.suspendedByUser)
    }

    @Test("The menu's «Ferma» while the judge is out")
    func menuStop() async throws {
        let (rig, planner) = try await interleave { rig in
            rig.session.cancel()
            _ = await turnsEnded(rig.harness)
        }
        expectDropped(rig, planner)
    }

    @Test("Push-to-talk «ferma» while the judge is out: the stop turn does not pick the sentence up")
    func pushToTalkStop() async throws {
        let (rig, planner) = try await interleave(pushToTalkText: "ferma") { rig in
            await rig.harness.speak()
            _ = await turnsEnded(rig.harness, 2)
        }
        expectDropped(rig, planner)
        #expect(rig.harness.journal.records.map(\.route) == ["planner", "stop"])
    }

    @Test("A typed command while the judge is out: the new task never receives the old task's words")
    func typedCommand() async throws {
        let started = Latch()
        let go = Latch()
        let first = Self.waitingPlanner(started, go)
        let secondStarted = Latch()
        let secondGo = Latch()
        let second = FakePlanner([.call { secondStarted.signal(); await secondGo.wait() }, .instructions], outcome: .done(summary: "Ok."))
        let hold = Latch()
        let (rig, judge) = try await judgedRig([likely], planner: PlannerSequence([first, second]), hold: hold)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        let typed = RunningTurn(rig.harness, "lascia stare, " + Sample.modelUtterance)
        #expect(await eventually { secondStarted.isOpen })
        #expect(await turn.end(unblocking: go))
        hold.signal()
        #expect(await micIdle(rig))
        secondGo.signal()
        #expect(await typed.end(unblocking: secondGo))
        // The stop and the new task are two turns: the typed command may be over before the second.
        #expect(await turnsEnded(rig.harness, 2))

        #expect(second.instructionBatches == [[]])
        #expect(rig.events.queued.isEmpty)
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(likely, Messages.ignoredTurnOver))
    }

    @Test("The session stops while the judge is out: nothing is queued or started")
    func sessionStop() async throws {
        let (rig, planner) = try await interleave { rig in
            rig.session.stop()
            _ = await turnsEnded(rig.harness)
        }
        #expect(planner.runs.count == 1)
        #expect(rig.events.queued.isEmpty)
    }

    @Test("The turn completes normally while the judge is out: the instruction becomes the next turn, as before")
    func completedTurnPassesItOn() async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let hold = Latch()
        let (rig, judge) = try await judgedRig([likely], planner: planner, hold: hold)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        go.signal()
        #expect(await turn.end(unblocking: go))
        hold.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, likely])
    }

    @Test("The turn fails while the judge is out: not passed on")
    func failedTurnDropsIt() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .failed("Errore di rete."))
        let (rig, _) = try await interleave(planner: planner, started: started, go: go) { _ in go.signal() }
        expectDropped(rig, planner)
    }
}

// MARK: -

@Suite("Queued instructions become the next turn only after a normal ending")
struct QueuedAfterEndingTests {
    private func instructionRig(
        _ planner: any VisionPlanning, limits: RunLimits = RunLimits(), costMeter: CostMeter = CostMeter()
    ) async throws -> ListeningRig {
        try await judgedRig([named], planner: planner, limits: limits, costMeter: costMeter).rig
    }

    @Test("The spend limit: not run; the limit's reply names it; journaled as discarded")
    func limit() async throws {
        let started = Latch()
        let go = Latch()
        let limits = halfDollar
        let meter = CostMeter()
        let planner = FakePlanner(
            [.capture, .perform(PlannerSample.onSalva), .call { started.signal(); await go.wait() }, .spend(sonnetSpend(usd: 0.6)), .request],
            outcome: .done(summary: "Fatto tutto."), meter: meter
        )
        let rig = try await instructionRig(planner, limits: limits, costMeter: meter)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [named] })
        go.signal()
        #expect(await turn.end(unblocking: go))
        try await Task.sleep(for: .milliseconds(80))

        #expect(planner.runs.count == 1)
        let limit = Messages.limit(.spend, limits, performed: 1)
        #expect(rig.events.spoken.last == "\(limit)\n\(Messages.notDone([named]))")
        #expect(rig.harness.journal.records.first?.error == limit)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("The time limit (the watchdog): not run, named")
    func timeLimit() async throws {
        let started = Latch()
        let go = Latch()
        let limits = RunLimits(maxSeconds: 10)
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Fatto."))
        let rig = try await instructionRig(planner, limits: limits)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        rig.harness.advance(seconds: 11)
        #expect(await turn.end(unblocking: go))
        try await Task.sleep(for: .milliseconds(80))

        #expect(planner.runs.count == 1)
        #expect(rig.events.spoken.last?.hasSuffix("\n\(Messages.notDone([named]))") == true)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("An error ending: not run, named after the error")
    func error() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .failed("Errore di rete."))
        let rig = try await instructionRig(planner)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        go.signal()
        #expect(await turn.end(unblocking: go))
        try await Task.sleep(for: .milliseconds(80))

        #expect(planner.runs.count == 1)
        #expect(rig.events.failures == ["Errore di rete."])
        #expect(rig.events.spoken.last == "Errore di rete.\n\(Messages.notDone([named]))")
    }

    // The words are not dropped with a «Non ho fatto»: a correction said while the panel is up («no, scrivi …») must not be lost.
    @Test("A denial with words said while the panel was up: the same turn, with its limits, goes on with them; no new turn, and the refused action is not done")
    func denial() async throws {
        let planner = FakePlanner([.instructions], outcome: .done(summary: "Cerco i voli."))
        let rig = try await ListeningRig.make(
            [named], mode: .act, reader: FakeReader(Sample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            holdConfirmation: true, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = RunningTurn(rig.harness, "clicca Invia")
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [named] })
        rig.harness.confirmer.release?.signal()
        #expect(await turn.end())
        try await Task.sleep(for: .milliseconds(80))

        #expect(planner.runs.count == 1 && planner.instructionBatches == [[named]])
        #expect(rig.harness.journal.records.count == 1)
        #expect(rig.harness.confirmer.asked.count == 1 && rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.planner])
    }

    @Test("The owner's own stop: dropped silently, no «Non ho fatto»")
    func ownerStop() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let rig = try await instructionRig(planner)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        rig.session.cancel()
        #expect(await turn.end(unblocking: never))
        try await Task.sleep(for: .milliseconds(50))

        #expect(planner.runs.count == 1)
        #expect(!rig.events.spoken.contains { $0.contains("Non ho fatto") })
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("The text: each instruction quoted and clipped, the line bounded")
    func notDoneText() {
        #expect(Messages.notDone(["anche in inglese"]) == "Non ho fatto: «anche in inglese»")
        #expect(Messages.notDone(["a", "b"]) == "Non ho fatto: «a», «b»")
        let long = Messages.notDone([String(repeating: "x", count: 400)])
        #expect(long.count <= Messages.notDoneMaxLength)
        #expect(long.contains("…"))
    }
}

// MARK: -

@Suite("«Smettila di ascoltare» switches the microphone off even when its partial stopped the turn")
struct StopListeningAfterPartialStopTests {
    @Test("Its partial «Smettila.» stopped the turn; the final still turns listening off")
    func finalWins() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let (rig, _) = try await judgedRig(["Smettila di ascoltare"], planner: planner)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        rig.listener.sayPartial("Smettila.", segment: 1)
        #expect(await turnsEnded(rig.harness))
        #expect(await turn.end(unblocking: never))
        await rig.hear(0)

        #expect(await eventually { rig.session.shared.withLock { $0.openMic.status } == .off })
        #expect(await eventually { rig.events.spoken.last == Messages.listeningOffBySpeech })
        #expect(rig.harness.journal.records.count == 1)
    }
}

// MARK: -

@Suite("A partial whose sentence Speech discarded")
struct DiscardedPartialTests {
    @Test("At rest: the shown partial goes from the bar (`.partial(\"\")`)")
    func clearsBar() async throws {
        let (rig, _) = try await judgedRig([], planner: FakePlanner())
        rig.listener.sayPartial("Scorri giù", segment: 3)
        #expect(await rig.events.waitUntil { $0.contains(.partial("Scorri giù")) })
        rig.listener.discardPartial(segment: 3)
        #expect(await rig.events.waitUntil { $0.last == .partial("") })
        #expect(rig.session.shared.withLock { $0.openMic.partial } == nil)
    }

    @Test("Its stop already acted: the next final is not swallowed")
    func nextFinalRuns() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let (rig, _) = try await judgedRig(["scorri giù"], planner: planner)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        rig.listener.sayPartial("Stop.", segment: 1)
        #expect(await turnsEnded(rig.harness))
        #expect(await turn.end(unblocking: never))
        rig.listener.discardPartial(segment: 1)
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.partial } == nil })
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, "scorri giù"])
    }

    @Test("A discarded partial for a segment never shown changes nothing")
    func unknownSegment() async throws {
        let (rig, _) = try await judgedRig([], planner: FakePlanner())
        rig.listener.sayPartial("Scorri giù", segment: 3)
        #expect(await rig.events.waitUntil { $0.contains(.partial("Scorri giù")) })
        rig.listener.discardPartial(segment: 9)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!rig.events.all.contains(.partial("")))
        #expect(rig.session.shared.withLock { $0.openMic.partial?.id } == 3)
    }
}

// MARK: - Guidance minors

@Suite("Guida — Esc, words and «fatto» during a wait")
struct GuidanceWaitMinorTests {
    private static let here = CGPoint(x: 400, y: 300)

    @Test("A single Esc during «Tocca a te» ends the guided run: the written reply with «continua», the mark goes")
    func escapeEndsGuide() async throws {
        let planner = FakePlanner([.capture, .point(Self.here, "Clicca qui"), .waitForUser, .capture])
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        // The press's own activity comes first (InputInterpreter), then `escapePressed`.
        harness.input.send(.userActivity)
        harness.input.send(.escapePressed)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.stopped])
        #expect(harness.capturer.captures == 1)
        #expect(harness.events.spoken.last == Messages.guidanceEndedByEscape)
        #expect(harness.events.guidance.contains(.guidanceCleared))
        #expect(harness.events.failures.isEmpty)
        #expect(harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }

    @Test("Esc outside a guided wait changes nothing for the turn (the app closes its reply)")
    func escapeOutsideWait() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.capture, .call { started.signal(); await go.wait() }], outcome: .done(summary: "Ok."))
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await eventually { started.isOpen })
        harness.input.send(.escapePressed)
        try await Task.sleep(for: .milliseconds(30))
        go.signal()
        #expect(await turnFinished(turn, harness))
        #expect(harness.events.spoken.last == "Ok.")
    }

    @Test("An instruction spoken during the wait ends it at once as .acted; the planner gets the words next")
    func instructionEndsWait() async throws {
        let planner = FakePlanner(
            [.capture, .point(Self.here, "Clicca qui"), .waitForUser, .instructions], outcome: .done(summary: "Ok.")
        )
        let rig = try await ListeningRig.make(
            [named], mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = beginTurn(rig.harness)
        #expect(await guidanceWaiting(rig.harness))
        rig.listener.hear(0)
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))

        #expect(planner.waits == [.acted])
        #expect(planner.instructionBatches == [[named]])
        // No settle: the owner did nothing on the screen.
        #expect(rig.harness.settler.waits == 0)
    }

    @Test("«fatto» typed in the command field during the wait: the step, never a new command")
    func typedDone() async throws {
        let planner = FakePlanner([.capture, .point(Self.here, "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Bene."))
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        await harness.session.handle(utterance: "fatto")
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.acted])
        #expect(harness.journal.records.map(\.utterance) == [Sample.modelUtterance])
        #expect(harness.events.spoken.last == "Bene.")
    }

    @Test("«fatto» by push-to-talk during the wait: the step; the talk key no longer cancels the guide")
    func pushToTalkDone() async throws {
        let planner = FakePlanner([.capture, .point(Self.here, "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Bene."))
        let rig = try await ListeningRig.make(
            [], mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            pushToTalkText: "fatto", switchOn: false, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = beginTurn(rig.harness)
        #expect(await guidanceWaiting(rig.harness))
        await rig.harness.speak()
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))

        #expect(planner.waits == [.acted])
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance])
        #expect(rig.harness.journal.records.first?.error == nil)
    }

    @Test("Push-to-talk with another command during the wait still replaces the guide")
    func pushToTalkOtherCommand() async throws {
        let planner = FakePlanner([.capture, .point(Self.here, "Clicca qui"), .waitForUser, .capture])
        let rig = try await ListeningRig.make(
            [], mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            pushToTalkText: "scorri giù", switchOn: false, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = beginTurn(rig.harness)
        #expect(await guidanceWaiting(rig.harness))
        await rig.harness.speak()
        #expect(await turnsEnded(rig.harness, 2))
        #expect(await turnFinished(turn, rig.harness))

        #expect(planner.waits == [.stopped])
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, "scorri giù"])
    }
}

// MARK: - The age bound

@Suite("A queued instruction older than 60 s is never injected")
struct InstructionAgeTests {
    @Test("Taken by the running planner after 61 s: dropped, journaled as discarded")
    func deliveredTooLate() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Ok."))
        let (rig, _) = try await judgedRig([named], planner: planner)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        rig.harness.clock.withLock { $0 += InstructionQueue.maxAge + 1 }
        go.signal()
        #expect(await turn.end(unblocking: go))
        try await Task.sleep(for: .milliseconds(50))

        #expect(planner.instructionBatches == [[]])
        #expect(planner.runs.count == 1)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("Within 60 s it is delivered as before")
    func deliveredInTime() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Ok."))
        let (rig, _) = try await judgedRig([named], planner: planner)
        let turn = RunningTurn(rig.harness)
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        rig.harness.clock.withLock { $0 += InstructionQueue.maxAge - 1 }
        go.signal()
        #expect(await turn.end(unblocking: go))
        #expect(planner.instructionBatches == [[named]])
    }

    @Test("The queue itself: takeNext and deliverAll skip and discard what is too old")
    func queueRule() {
        let start = Date(timeIntervalSince1970: 0)
        var queue = InstructionQueue()
        let addedOld = queue.add("vecchia", heardAt: start, owner: nil)
        let addedNew = queue.add("nuova", heardAt: start.addingTimeInterval(30), owner: nil)
        #expect(addedOld && addedNew)
        let now = start.addingTimeInterval(InstructionQueue.maxAge + 1)
        #expect(queue.takeNext(now: now)?.text == "nuova")
        #expect(queue.items.first?.delivery == .discarded)
        var other = InstructionQueue()
        _ = other.add("vecchia", heardAt: start, owner: nil)
        #expect(other.deliverAll(now: now).isEmpty)
    }
}

// MARK: - Settings change

@Suite("A settings change during a turn ends it with a visible line")
struct SettingsChangeStopTests {
    @Test("stopForSettingsChange: the running turn ends with «Impostazioni cambiate: mi fermo.», then events finish")
    func visibleLine() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let harness = plannerHarness(planner: planner)
        let turn = RunningTurn(harness)
        #expect(await eventually { started.isOpen })
        harness.session.stopForSettingsChange()
        #expect(await turnsEnded(harness))
        #expect(await turn.end(unblocking: never))

        #expect(Session.settingsChangedLine == "Impostazioni cambiate: mi fermo.")
        #expect(harness.events.spoken.last == Session.settingsChangedLine)
        #expect(harness.journal.records.first?.error == Session.settingsChangedLine)
        #expect(harness.events.failures.isEmpty)
        #expect(await eventually { harness.events.ended.isOpen })
    }

    @Test("At rest it is a plain stop")
    func atRest() async {
        let harness = Harness()
        harness.session.stopForSettingsChange()
        #expect(await eventually { harness.events.ended.isOpen })
        #expect(harness.events.spoken.isEmpty)
    }
}

// MARK: - The planner's late words

@Suite("The planner's late words: `stopAfterReply` and `undeliveredInstructions`")
struct PlannerLateWordsTests {
    private static let answer = "La risposta è 42."

    /// A run that acts once, answers, takes the owner's words, then may not ask again: its money is spent.
    private static func answeringPlanner(_ meter: CostMeter, queue: @escaping @Sendable () -> Void) -> FakePlanner {
        FakePlanner(
            [.capture, .perform(PlannerSample.onSalva), .reply([answer]), .call(queue), .instructions, .spend(sonnetSpend(usd: 0.6)), .request],
            outcome: .done(summary: answer), meter: meter, honoursStops: false, ending: .replied, finalText: answer
        )
    }

    @Test("stopAfterReply: the answer is the reply, the limit a second line, the words named; nothing runs after")
    func answerKept() async throws {
        let limits = halfDollar
        let limit = Messages.limit(.spend, limits, performed: 1)
        let session = Locked<Session?>(nil)
        let meter = CostMeter()
        let base = Self.answeringPlanner(meter) { _ = session.current?.queueInstruction("anche in inglese") }
        let planner = LateWordsPlanner(base, stopAfterReply: limit)
        let harness = lateHarness(planner, limits: limits, costMeter: meter)
        session.withLock { $0 = harness.session }
        await harness.run(Sample.modelUtterance)

        #expect(base.instructionBatches == [["anche in inglese"]])
        #expect(harness.events.spoken.last == "\(Self.answer)\n\(limit)\n\(Messages.notDone(["anche in inglese"]))")
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.count == 1)
        #expect(harness.journal.records.first?.error == limit)
        #expect(harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
        // The memory keeps the answer as OnlySky's reply.
        #expect(harness.session.memoryContext(now: harness.clock.current)?.contains(Self.answer) == true)
    }

    @Test("stopAfterReply with no words left: the answer and the note only")
    func answerKeptNoWords() async throws {
        let limits = halfDollar
        let limit = Messages.limit(.spend, limits, performed: 1)
        let meter = CostMeter()
        let base = Self.answeringPlanner(meter) {}
        let harness = lateHarness(LateWordsPlanner(base, undelivered: [], stopAfterReply: limit), limits: limits, costMeter: meter)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken.last == "\(Self.answer)\n\(limit)")
    }

    @Test("Undelivered words after a normal reply become the next turn, as a queued instruction would")
    func normalEndingPassesOn() async throws {
        let session = Locked<Session?>(nil)
        let first = FakePlanner(
            [.call { _ = session.current?.queueInstruction("anche in inglese") }, .instructions], outcome: .done(summary: "Ok.")
        )
        let second = FakePlanner(outcome: .done(summary: "Fatto in inglese."))
        let harness = lateHarness(PlannerSequence([LateWordsPlanner(first), second]))
        session.withLock { $0 = harness.session }
        let turn = RunningTurn(harness)
        #expect(await harness.events.waitForTurns(2))
        #expect(await turn.end())

        #expect(second.runs.map(\.goal) == ["anche in inglese"])
        #expect(harness.journal.details.first??.instructions.map(\.delivery) == [.nextTurn])
    }

    @Test("Undelivered words after an error: not run, named")
    func errorEndingNames() async throws {
        let session = Locked<Session?>(nil)
        let base = FakePlanner(
            [.call { _ = session.current?.queueInstruction("anche in inglese") }, .instructions], outcome: .failed("Errore di rete.")
        )
        let harness = lateHarness(LateWordsPlanner(base))
        session.withLock { $0 = harness.session }
        await harness.run(Sample.modelUtterance)
        try await Task.sleep(for: .milliseconds(50))

        #expect(base.runs.count == 1)
        #expect(harness.events.spoken.last == "Errore di rete.\n\(Messages.notDone(["anche in inglese"]))")
        #expect(harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("Undelivered words after the owner's stop: dropped silently")
    func ownerStopDrops() async throws {
        let session = Locked<Session?>(nil)
        let base = FakePlanner([
            .call { _ = session.current?.queueInstruction("anche in inglese") }, .instructions, .call { session.current?.cancel() },
        ])
        let harness = lateHarness(LateWordsPlanner(base))
        session.withLock { $0 = harness.session }
        await harness.run(Sample.modelUtterance)
        try await Task.sleep(for: .milliseconds(50))

        #expect(base.runs.count == 1)
        #expect(!harness.events.spoken.contains { $0.contains("Non ho fatto") })
        #expect(harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }
}
