// An order the judge takes for chat runs all the same, a click is not asked twice, the time limit counts from the last words, two waits
// in a row do not both last to the end.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func rig(
    _ texts: [String], planner: FakePlanner = FakePlanner(outcome: .done(summary: "Fatto.")), verdicts: [AddresseeVerdict],
    responder: FakeResponder? = FakeResponder([.text("Volentieri!")]), confirm: Bool = false, holdConfirmation: Bool = false
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: FakeJudge(verdicts), mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        holdConfirmation: holdConfirmation, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder
    )
}

@Suite("An order is no chat")
struct OrderIsNoChatTests {
    @Test("«Gioca tu a carte al posto mio»: the judge calls it talk, the sentence is an order all the same")
    func orderRuns() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let rig = try await rig(["Gioca tu a carte al posto mio."], planner: planner, verdicts: [.conversation])
        await rig.hear(0)
        #expect(await rig.events.waitForTurns(1))
        #expect(planner.runs.map(\.goal) == ["Gioca tu a carte al posto mio."])
    }

    @Test("Talk stays talk", arguments: ["Raccontami una barzelletta.", "Cosa ne pensi della montagna?"])
    func talkStaysTalk(text: String) async throws {
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let rig = try await rig([text], planner: planner, verdicts: [.conversation])
        await rig.hear(0)
        #expect(await rig.events.waitForTurns(1))
        #expect(planner.runs.isEmpty)
    }

    @Test("With people talking to each other the judge's word stands")
    func peopleTalking() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let rig = try await rig(["Gioca tu a carte al posto mio."], planner: planner, verdicts: [.conversation])
        rig.session.notePeopleTalking()
        await rig.hear(0)
        #expect(await rig.events.waitForTurns(1))
        #expect(planner.runs.isEmpty)
    }

    @Test("What cannot be answered in words and is no question goes to the task that runs, not after it")
    func forTheTask() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let said = "Cioè, tipo dei disegni e delle frecce per capire."
        let rig = try await rig([said], planner: planner, verdicts: [.conversation], responder: FakeResponder([.needsMac]))
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [said] })
        go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches.first == [said])
        #expect(!rig.events.asides.map(\.text).contains(Messages.needsMacSoon))
    }
}

@Suite("«Invia pure» while the panel is up")
struct ApprovalInWordsTests {
    @Test("Neither an approval nor another instruction: the owner is told where to click, and one click is enough", arguments: ["Invia pure.", "Sì, invialo", "Procedi"])
    func oneClick(text: String) async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina), .instructions], outcome: .done(summary: "Ok."))
        let rig = try await rig([text], planner: planner, verdicts: [.forAssistant], confirm: true, holdConfirmation: true)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        #expect(await rig.hearIgnored(0))
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(text, Messages.ignoredDuringConfirmation)])
        #expect(rig.events.queued.isEmpty)
        #expect(rig.harness.confirmer.asked.count == 1)
        rig.harness.confirmer.release?.signal()
        #expect(await finishes(turn))
        #expect(rig.harness.confirmer.asked.count == 1)
    }

    @Test("What says more is still an instruction")
    func more() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina), .instructions], outcome: .done(summary: "Ok."))
        let rig = try await rig(["OnlySky, cerca anche i voli"], planner: planner, verdicts: [.forAssistant], confirm: true, holdConfirmation: true)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued.count == 1 })
        rig.harness.confirmer.release?.signal()
        #expect(await finishes(turn))
    }
}

@Suite("The time limit counts from the owner's last words")
struct TimeSinceLastWordsTests {
    private func run(saying words: String?) async throws -> (rig: ListeningRig, planner: FakePlanner) {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .call { started.signal(); await go.wait() }, .instructions, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto.")
        )
        let rig = try await ListeningRig.make(
            words.map { [$0] } ?? [], mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: clock,
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        rig.harness.advance(seconds: 200)
        if words != nil {
            await rig.hear(0)
            #expect(await eventually { rig.events.queued.count == 1 })
        }
        rig.harness.advance(seconds: 200)
        go.signal()
        #expect(await finishes(turn))
        return (rig, planner)
    }

    @Test("An instruction at 200 seconds: at 400 the task still runs")
    func renewed() async throws {
        let (rig, _) = try await run(saying: "OnlySky, velocizza questa partita")
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.journal.details.first??.ended == "done")
    }

    @Test("Nothing said: over at the limit, as before")
    func notRenewed() async throws {
        let (rig, _) = try await run(saying: nil)
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.events.spoken.contains(Messages.limit(.time, RunLimits(), performed: 0)))
    }
}

@Suite("Two waits in a row")
struct TwoWaitsTests {
    private let clock = Locked(Date(timeIntervalSince1970: 1_000_000))

    private func waits(_ lines: [String], change: ScreenChange = .changedAndSettled) async -> [FakeScreen.Wait] {
        let screen = FakeScreen(clock: clock, change: change)
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: lines), clock: clock, screen: screen)
        await harness.run(Sample.modelUtterance)
        return screen.waits.filter { if case .settle = $0 { false } else { true } }
    }

    @Test("The second, written before the model saw what the first had found, only waits for the screen to be still")
    func second() async {
        #expect(await waits(["wait 5000", "wait 4000"]) == [.change(5_000), .still(800, 4_000)])
    }

    @Test("Nothing had changed, or something was done in between: a wait like any other")
    func ordinary() async {
        #expect(await waits(["wait 5000", "wait 4000"], change: .unchanged) == [.change(5_000), .change(4_000)])
        #expect(await waits(["wait 5000", "press #4", "wait 4000"]) == [.change(5_000), .change(4_000)])
    }

    @Test("Once the model has looked at the screen, what it waits for is something new")
    func afterALook() async {
        let screen = FakeScreen(clock: clock)
        let planner = FakePlanner([.capture, .perform(.wait(ms: 5_000)), .capture, .perform(.wait(ms: 5_000))], outcome: .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: clock,
            capturer: FakeCapturer(frame: PlannerSample.frame), screen: screen
        )
        await harness.run(Sample.modelUtterance)
        #expect(screen.waits.filter { $0 == .change(5_000) }.count == 2)
    }
}
