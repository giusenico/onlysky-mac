// Whole turns with the interface in English: said in English, told in English, and gone on with in English.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("English: whole turns")
struct EnglishTurnsTests {
    /// What the turns of `harness` told the owner and wrote in the journal, but the owner's and the models' own words.
    private func told(_ harness: Harness) -> [String] {
        harness.events.all.map { SessionEventText.line(for: $0, mode: .act) }
            + harness.journal.records.flatMap { record in record.outcomes + [record.error].compactMap(\.self) }
    }

    @Test("Instant commands, a click by label, the missing key, the empty transcript")
    func withoutModels() async {
        await AppLanguage.$forced.withValue(.english) {
            let table = Sample.snapshot(title: "Document", elements: [element(1, "AXButton", "Save", x: 0, y: 0, width: 80, height: 30)])
            let harness = Harness(mode: .act, reader: FakeReader(table), executor: nil)
            for said in ["scroll down", "open Safari", "click Save", "stop", "sort these rows by colour"] { await harness.run(said) }
            #expect(harness.actor.performed == [.scroll(.down, amount: 3), .open(app: "Safari"), .press(1)])
            #expect(harness.events.failures == [Messages.plannerNeeded] || harness.events.failures == [Messages.missingKey])
            for line in told(harness) { #expect(ItalianLeft.found(in: line).isEmpty, "\(line)") }
        }
    }

    @Test("A limit, then “continue”: the planner goes on with the task, told of it in English")
    func goesOn() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
            let planner = FakePlanner([.capture, .call { clock.withLock { $0 = $0.addingTimeInterval(310) } }, .capture])
            let harness = plannerHarness(planner: planner, reader: FakeReader(Sample.snapshot(title: "x", elements: [element(1, "AXButton", "Save", x: 0, y: 0, width: 80, height: 30)])), clock: clock)
            await harness.run("What is there to do here?")
            #expect(harness.events.spoken.last == "The time for one task is up (5 minutes): I’m stopping, nothing was done. Say “continue” to go on.")
            await harness.run("carry on")
            #expect(harness.events.routes == [.planner, .planner])
            let context = try #require(planner.contexts.last ?? nil)
            #expect(context.contains("“What is there to do here?”") && ItalianLeft.found(in: context).isEmpty, "\(context)")
            for line in told(harness) { #expect(ItalianLeft.found(in: line).isEmpty, "\(line)") }
        }
    }

    @Test("What a route says without a key follows a change of language made after the session was composed")
    func missingKey() async {
        let harness = Harness(mode: .act, models: LiveComposition.modelServices(secrets: FakeSecrets(value: nil), costMeter: CostMeter()))
        harness.session.drawOnBoard()
        inEnglish { harness.session.drawOnBoard() }
        #expect(await eventually { harness.events.failures.count == 2 })
        #expect(harness.events.failures.map { ItalianLeft.found(in: $0).isEmpty } == [false, true])
    }

    @Test("“Open it” after a turn is about that turn, as «aprilo»")
    func leansOnTheLastTurn() async {
        let planner = FakePlanner([], outcome: .done(summary: "Opened."))
        let harness = Harness(
            mode: .act, executor: FakeExecutor([[.text("press #3")], [.text("done")]]),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        #expect(planner.runs.isEmpty)
        await harness.run("Great, open it")
        #expect(planner.runs.map(\.goal) == ["Great, open it"])
    }

    @Test("The date the responder reads is written as the Mac does, when that is the interface's language")
    func date() {
        let british = Locale(identifier: "en_GB"), italian = Locale(identifier: "it_CH")
        inEnglish {
            #expect(Session.ownerLocale(system: british) == british)
            #expect(Session.ownerLocale(system: italian) == AppLanguage.english.locale)
        }
        #expect(Session.ownerLocale(system: italian) == italian)
        #expect(Session.ownerLocale(system: british) == AppLanguage.italian.locale)
    }
}
