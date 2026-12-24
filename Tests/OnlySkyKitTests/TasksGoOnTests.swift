// Tasks that must not end with nothing done: a click refused twice, an app that is not on the Mac, a plan that only opened the app
// or the search field.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Tasks go on")
struct TasksGoOnTests {
    // MARK: A click refused

    @Test("Refused three times in a row, the planner takes another way and the task goes on")
    func refusedThenDone() async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .perform(PlannerSample.onSalva), .perform(PlannerSample.onSalva), .perform(FocusSample.returnKey)])
        let actor = FakeActor { action, _ in action == PlannerSample.onSalva ? .staleTarget : .ok }
        let harness = plannerHarness(planner: planner, actor: actor)
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.staleTarget), .performed(.staleTarget), .performed(.staleTarget), .performed(.ok)])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The fourth in a row ends the turn; one done in between starts the count again")
    func refusedToTheEnd() async {
        let refused = FakePlanner(Array(repeating: .perform(PlannerSample.onSalva), count: 5))
        let harness = plannerHarness(planner: refused, actor: FakeActor { _, _ in .staleTarget })
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed.count == TurnRun.maxRefusedInARow)
        #expect(harness.events.failures == [Messages.staleTwice])

        let mixed = FakePlanner(Array(repeating: .perform(PlannerSample.onSalva), count: 8))
        let other = plannerHarness(planner: mixed, actor: FakeActor { _, index in index % 3 == 2 ? .ok : .staleTarget })
        await other.run(Sample.modelUtterance)
        #expect(other.actor.performed.count == 8)
        #expect(other.events.failures.isEmpty)
    }

    // MARK: No such app

    private static func missing(_ name: String) -> FakeActor {
        FakeActor { action, _ in action == .open(app: name) ? MissingApp.outcome(name) : .ok }
    }

    @Test("«Aprimi Zefiro», no app of that name: the planner goes on in the same turn, and is told")
    func missingApp() async throws {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner, actor: Self.missing("Zefiro"))
        await harness.run("Aprimi Zefiro")

        #expect(planner.runs.map(\.goal) == ["Aprimi Zefiro"])
        let told = try #require(planner.alreadyDone.first ?? nil)
        #expect(told.contains("Zefiro") && told.contains("non c'è un'app"))
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.count == 1)
        #expect(harness.journal.records.first?.outcomes == ["failed: app non trovata: Zefiro"])
    }

    @Test("…with no planner, with another failure or in dry-run it is as before")
    func missingAppNoPlanner() async {
        let alone = plannerHarness(planner: nil, actor: Self.missing("Zefiro"))
        await alone.run("Aprimi Zefiro")
        #expect(alone.events.failures == [Messages.actionFailed("app non trovata: Zefiro")])

        let planner = FakePlanner([.capture])
        let broken = plannerHarness(planner: planner, actor: FakeActor { _, _ in .failed("impossibile aprire: Zefiro") })
        await broken.run("Aprimi Zefiro")
        #expect(planner.runs.isEmpty)
        #expect(broken.events.failures == [Messages.actionFailed("impossibile aprire: Zefiro")])
    }

    @Test("In front of an excluded app nothing goes to a model, not even then")
    func missingAppBehindExcluded() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner, reader: FakeReader(TwoApps.excluded()), actor: Self.missing("Zefiro"))
        await harness.run("Aprimi Zefiro")
        #expect(planner.runs.isEmpty)
        #expect(harness.events.failures == [Messages.actionFailed("app non trovata: Zefiro")])
    }

    @Test("The executor's `open` of a missing app too")
    func executorMissingApp() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner, reader: FakeReader(Sample.snapshot()), actor: Self.missing("Zefiro"), executor: FakeExecutor(lines: ["open \"Zefiro\"", "done"]))
        await harness.run(Sample.modelUtterance)
        #expect(planner.runs.count == 1)
        #expect(harness.events.failures.isEmpty)
    }

    // MARK: Plans that stop short

    private func run(_ request: String, plan: [String], planner: FakePlanner? = FakePlanner([.capture])) async -> (Harness, FakePlanner?) {
        let harness = plannerHarness(planner: planner, reader: FakeReader(Self.table), executor: FakeExecutor(lines: plan))
        await harness.run(request)
        return (harness, planner)
    }

    static let table = Sample.snapshot(replacing: element(4, "AXTextField", "Cerca o inizia una nuova chat", x: 190, y: 10, width: 80, height: 30), takenAt: 1_000)

    @Test("Only the app was opened, or the search field touched: the planner does the rest", arguments: [
        ("Mi trovi su Firefox Zefiro", ["open \"Firefox\"", "wait 1000", "done"]), ("Cerca Paolo Rossi", ["press #4", "done"]),
        ("Cerca Paolo Rossi", ["click #4"]),
    ])
    func leftShort(request: String, plan: [String]) async throws {
        let (harness, planner) = await run(request, plan: plan)
        #expect(planner?.runs.map(\.goal) == [request])
        let told = try #require(planner?.alreadyDone.first ?? nil)
        #expect(told.hasSuffix(Messages.restLeftToPlanner))
        #expect(harness.journal.records.count == 1)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("A plan that did what was asked, or said something, ends there", arguments: [
        ("Cerca Paolo Rossi", ["type #4 \"Paolo Rossi\"", "key return", "done"]), ("Cerca Paolo Rossi", ["press #3", "done"]),
        ("Mi fai partire un attimo Firefox", ["open \"Firefox\"", "done"]), ("Mi trovi su Firefox Zefiro", ["open \"Firefox\"", "ask \"Quale sito?\""]),
        ("Clicca sul campo di ricerca in alto", ["press #4", "done"]),
    ])
    func complete(request: String, plan: [String]) async {
        let (_, planner) = await run(request, plan: plan)
        #expect(planner?.runs.isEmpty == true)
    }

    @Test("With no planner the plan ends where it ended, without an error")
    func shortWithoutPlanner() async {
        let (harness, _) = await run("Mi trovi su Firefox Zefiro", plan: ["open \"Firefox\"", "done"], planner: nil)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.count == 1)
    }

    // MARK: The next sentence

    private static let next = "Prendi il secondo risultato"

    /// «Scorri giù», then `second` by `voice`: how often the judge, who says no, was asked, and what ran.
    private func afterActing(
        _ second: String, voice: FakeVoices.Voice, secondsLater: Double = 10, mode: ExecutionMode = .act
    ) async throws -> (asked: Int, ran: [String]) {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make(
            ["scorri giù", second], judge: judge, mode: mode, escalation: testEscalation(FakePlanner([], outcome: .done(summary: "Ecco.")), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), voices: FakeVoices([.owner, voice])
        )
        #expect(await rig.hearTurn(0))
        #expect(!rig.session.inConversation(now: rig.harness.clock.current))
        rig.harness.advance(seconds: secondsLater)
        await rig.hear(1)
        // It ran, or was let go.
        #expect(await eventually { rig.harness.journal.records.count == 2 || !rig.events.ignoredSpeech.isEmpty })
        return (judge.calls.count, rig.harness.journal.records.map(\.utterance))
    }

    @Test("After a turn that acted without a word, the owner's next clear order needs no judge; it lasts 45 s")
    func ownersNextStep() async throws {
        let soon = try await afterActing(Self.next, voice: .owner)
        #expect(soon.asked == 0)
        #expect(soon.ran == ["scorri giù", Self.next])
        let late = try await afterActing(Self.next, voice: .owner, secondsLater: 46)
        #expect(late.asked == 1)
        #expect(late.ran == ["scorri giù"])
    }

    @Test("…in another voice, or when it sends or deletes, or after nothing was done, it is judged as ever")
    func othersNextStep() async throws {
        for result in [
            try await afterActing(Self.next, voice: .other(1)), try await afterActing(Self.next, voice: .unsure(leansToOwner: true)),
            try await afterActing("Cancella tutto", voice: .owner), try await afterActing(Self.next, voice: .owner, mode: .dryRun),
        ] {
            #expect(result.asked == 1)
            #expect(result.ran == ["scorri giù"])
        }
    }

    @Test("The journal says how long the judge took, only when it was asked")
    func judgeTime() async throws {
        let rig = try await ListeningRig.make(["Cerca un regalo su Amazon", "scorri giù"], judge: FakeJudge([.forAssistant]))
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        let details = rig.harness.journal.details.compactMap(\.self)
        #expect(details.map { $0.judgeMs != nil } == [true, false])
    }

    @Test("The journal says how long the sentence had been silent when it was taken as over; not of one cut while still being said")
    func closingSilence() async throws {
        let rig = try await ListeningRig.make(["scorri giù", "scorri su"])
        rig.listener.hear(0, closingSilence: 0.512)
        #expect(await rig.events.waitForTurns(1))
        rig.listener.hear(1)
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.journal.details.compactMap(\.self).map(\.closingSilenceMs) == [512, nil])
    }
}
