// The owner drops the running task for another one («lascia stare, apri Spotify»). Words said on the
// executor route: `ExecutorHandOverTests`.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let change = "OnlySky, lascia stare, apri Spotify"
private let doubtfulChange = "Lascia stare, apri Spotify"
private let doubtfulSearch = "Lascia stare, cerca invece i voli per Parigi"
private let openSpotify = Action.open(app: "Spotify")

/// A task whose planner stands at `started` until `go`, after writing part of its reply live.
private struct Standing {
    let started = Latch()
    let go = Latch()

    func planner(outcome: PlannerOutcome = .done(summary: "Fatto.")) -> FakePlanner {
        let (started, go) = (started, go)
        return FakePlanner(
            [.capture, .reply(["Sto cercando"]), .call { started.signal(); await go.wait() }, .instructions, .perform(PlannerSample.onSalva)],
            outcome: outcome
        )
    }
}

private func rig(
    _ texts: [String], planner: any VisionPlanning, verdict: AddresseeVerdict = .forAssistant, judgeHold: Latch? = nil,
    actor: FakeActor = FakeActor(), executor: (any ActionLineStreaming)? = nil, confirm: Bool = false, holdConfirmation: Bool = false,
    responder: FakeResponder? = nil
) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge([verdict], hold: judgeHold)
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: FakeReader(executor == nil ? PlannerSample.snapshot() : Sample.snapshot()), executor: executor,
        actor: actor, confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        holdConfirmation: holdConfirmation, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder
    )
    return (rig, judge)
}

private func start(_ rig: ListeningRig) -> Task<Void, Never> {
    let session = rig.session
    return Task { await session.handle(utterance: Sample.modelUtterance) }
}

@Suite("A new request takes the place of the running task")
struct ReplacementTests {
    @Test("The task ends as changed by the owner, neither an error nor «Sospeso»; the new request runs at once")
    func replaced() async throws {
        let task = Standing()
        let planner = task.planner()
        let (rig, judge) = try await rig([change], planner: planner)
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))

        #expect(judge.calls.isEmpty) // addressed by name
        #expect(rig.events.heard == [Sample.modelUtterance, "apri Spotify"])
        #expect(rig.harness.actor.performed == [openSpotify])
        #expect(rig.events.failures.isEmpty)
        #expect(rig.events.spoken == [Messages.plannerStarting])
        #expect(rig.events.liveReplies == ["Sto cercando", ""])
        #expect(rig.events.queued.isEmpty)
        #expect(planner.instructionBatches.isEmpty)
        let records = rig.harness.journal.records
        #expect(records.map(\.utterance) == [Sample.modelUtterance, "apri Spotify"])
        #expect(records.map(\.error) == [nil, nil])
        #expect(rig.harness.journal.details.first??.ended == "changed")
        // «apri Spotify» says nothing: an action, no words.
        #expect(rig.harness.journal.details.last??.firstWordsMs == nil)
        task.go.signal()
    }

    @Test("Doubtful words: only the judge's clear «not for the assistant» or «talk» leaves the task alone", arguments: [
        (AddresseeVerdict.forAssistant, true), (.conversation, false), (.notForAssistant, false), (.unknown, true),
    ])
    func judged(verdict: AddresseeVerdict, changes: Bool) async throws {
        let task = Standing()
        let (rig, judge) = try await rig([doubtfulChange], planner: task.planner(), verdict: verdict, responder: FakeResponder([.text("Ok!")]))
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        if changes {
            #expect(await rig.events.waitForTurns(2))
            #expect(rig.harness.actor.performed == [openSpotify])
        } else {
            #expect(await eventually { !rig.events.ignoredSpeech.isEmpty || rig.events.asides.last?.done == true })
            #expect(rig.events.records.isEmpty)
            task.go.signal()
            #expect(await finishes(turn))
            #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        }
        task.go.signal()
        #expect(await finishes(turn))
    }

    @Test("A correction of the task stays an instruction for it")
    func correction() async throws {
        let task = Standing()
        let planner = task.planner()
        let (rig, _) = try await rig(["OnlySky, no aspetta, chiudi quella"], planner: planner)
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued.count == 1 })
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches.map(\.count) == [1])
        #expect(rig.events.heard == [Sample.modelUtterance])
    }

    @Test("An approval panel that is up closes as not approved: nothing it asked for runs")
    func duringConfirmation() async throws {
        let planner = FakePlanner([.capture, .confirm("Invio la mail"), .perform(PlannerSample.onSalva)], outcome: .done(summary: "Inviata."))
        // The panel would answer yes: closing it must never count as that.
        let (rig, _) = try await rig([change], planner: planner, confirm: true, holdConfirmation: true)
        let turn = start(rig)
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        rig.harness.confirmer.release?.signal()

        #expect(planner.confirmations == [.stopped])
        #expect(rig.harness.actor.performed == [openSpotify])
        #expect(rig.harness.journal.records.first?.outcomes == ["cancelled"])
        #expect(!rig.session.isConfirmationPending)
    }

    @Test("The same for an action's own confirmation")
    func duringActionConfirmation() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina)], outcome: .done(summary: "Eliminato."))
        let (rig, _) = try await rig([change], planner: planner, confirm: true, holdConfirmation: true)
        let turn = start(rig)
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        rig.harness.confirmer.release?.signal()
        #expect(rig.harness.actor.performed == [openSpotify])
        #expect(rig.events.failures.isEmpty)
    }

    @Test("A stop while the change is being judged: nothing starts again", arguments: [true, false])
    func stopWhileJudged(byEscape: Bool) async throws {
        let task = Standing()
        let verdict = Latch()
        let (rig, judge) = try await rig([doubtfulChange], planner: task.planner(), judgeHold: verdict)
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        if byEscape { rig.harness.input.send(.doubleEscape) } else { rig.session.cancel() }
        #expect(await finishes(turn))
        verdict.signal()
        if !byEscape {
            #expect(await eventually { rig.events.ignoredSpeech == [Messages.ignoredSpeech(doubtfulChange, Messages.ignoredTurnOver)] })
        }
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.count == 1)
        #expect(rig.harness.journal.records.first?.error == Messages.cancelled)
    }

    @Test("A stop after the change was accepted, while the old action is still ending, stops the new request too")
    func stopBeforeItStarts() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        // An action that ignores the cancellation until released: the new request waits for it.
        let stubborn = Latch()
        let planner = FakePlanner(
            [.capture, .call { await Task.detached { await stubborn.wait() }.value }, .perform(PlannerSample.onSalva)],
            outcome: .done(summary: "Fatto.")
        )
        let (rig, _) = try await rig([change], planner: planner, actor: actor)
        let turn = start(rig)
        #expect(await eventually { rig.harness.capturer.captures == 1 })
        rig.listener.hear(0)
        #expect(await eventually { rig.session.shared.withLock { $0.runningGoal } == "apri Spotify" })
        rig.session.cancel()
        stubborn.signal()
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.last?.error == Messages.cancelled)
        actor.release?.signal()
    }

    @Test("A request for the planner gets the session's memory: what was going on and that it was dropped")
    func memory() async throws {
        let task = Standing()
        let planner = task.planner()
        let (rig, _) = try await rig(["OnlySky, lascia stare, cerca invece i voli per Parigi"], planner: planner)
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await eventually { planner.runs.count == 2 })
        task.go.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.last?.goal == "cerca invece i voli per Parigi")
        let note = try #require(planner.contexts.last ?? nil)
        #expect(note.contains(Sample.modelUtterance))
        #expect(note.contains(Messages.changedByOwner))
    }

    @Test("The task ended normally while the change was being judged: the new request runs, on its own")
    func taskEndedMeanwhile() async throws {
        let task = Standing()
        let verdict = Latch()
        let (rig, judge) = try await rig([doubtfulChange], planner: task.planner(), judgeHold: verdict)
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        task.go.signal()
        #expect(await finishes(turn))
        verdict.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva, openSpotify])
    }

    @Test("It takes the place of a reply being written beside the task too, and of the instructions waiting")
    func dropsTheRest() async throws {
        let task = Standing()
        let responder = FakeResponder([.text("Allora…"), .hold(Latch())])
        let planner = task.planner()
        let (rig, _) = try await rig(
            ["OnlySky, come stai?", "OnlySky, scrivi anche a Marco", change], planner: planner, responder: responder
        )
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.count == 1 })
        await rig.hear(1)
        #expect(await eventually { rig.events.queued.count == 1 })
        await rig.hear(2)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(await eventually { responder.cancelled == 1 && rig.events.asides.last?.text == "" })
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.events.heard == [Sample.modelUtterance, "apri Spotify"])
        #expect(planner.instructionBatches.isEmpty)
        task.go.signal()
    }
}

@Suite("The first words of a change of mind already stopped the task")
struct ReplacementAfterPartialTests {
    /// «Lascia stare» is a stop word: heard while the sentence is still being spoken, it stops the task at once.
    private func stopped(
        _ texts: [String], planner: FakePlanner, verdict: AddresseeVerdict = .forAssistant, judgeHold: Latch? = nil, task: Standing
    ) async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let (rig, judge) = try await rig(texts, planner: planner, verdict: verdict, judgeHold: judgeHold)
        let turn = start(rig)
        #expect(await eventually { task.started.isOpen })
        rig.listener.sayPartial("Lascia stare", segment: 1)
        #expect(await finishes(turn))
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        return (rig, judge)
    }

    @Test("The request that follows still runs, with the memory of what was dropped")
    func runs() async throws {
        let task = Standing()
        let planner = task.planner()
        let (rig, judge) = try await stopped(["Lascia stare, cerca invece i voli per Parigi"], planner: planner, task: task)
        #expect(await eventually { rig.session.memoryContext(now: rig.harness.clock.current) == nil })
        rig.listener.hear(0)
        #expect(await eventually { planner.runs.count == 2 })
        task.go.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(judge.calls.count == 1)
        #expect(planner.runs.last?.goal == "cerca invece i voli per Parigi")
        #expect(planner.contexts.last??.contains(Sample.modelUtterance) == true)
    }

    @Test("Not for the assistant: the task stays stopped, nothing runs")
    func notForAssistant() async throws {
        let task = Standing()
        let (rig, judge) = try await stopped([doubtfulSearch], planner: task.planner(), verdict: .notForAssistant, task: task)
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 && rig.events.ignoredSpeech.count == 1 })
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.count == 1)
    }

    @Test("The stop word alone starts nothing")
    func stopAlone() async throws {
        let task = Standing()
        let (rig, judge) = try await stopped(["Lascia stare."], planner: task.planner(), task: task)
        await rig.hear(0)
        try await Task.sleep(for: .milliseconds(30))
        #expect(judge.calls.isEmpty)
        #expect(rig.harness.journal.records.count == 1)
        #expect(rig.session.memoryContext(now: rig.harness.clock.current) == nil)
    }

    @Test("Another stop while it is being judged: nothing runs")
    func stoppedAgain() async throws {
        let task = Standing()
        let verdict = Latch()
        let (rig, judge) = try await stopped([doubtfulSearch], planner: task.planner(), judgeHold: verdict, task: task)
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        rig.session.cancel()
        verdict.signal()
        #expect(await eventually { rig.events.ignoredSpeech == [Messages.ignoredSpeech(doubtfulSearch, Messages.ignoredTurnOver)] })
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.count == 1)
    }
}

@Suite("The executor route with nothing said")
struct ExecutorAloneTests {
    @Test("A plan already at its end is simply done")
    func finishedPlan() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let executor = FakeExecutor(lines: ["press #1\n", "done\n"])
        let (rig, _) = try await rig([], planner: FakePlanner(outcome: .done(summary: "Ok.")), actor: actor, executor: executor)
        let turn = start(rig)
        #expect(await eventually { actor.entered.isOpen })
        actor.release?.signal()
        #expect(await finishes(turn))
        #expect(rig.harness.journal.details.first??.ended == nil)
    }
}
