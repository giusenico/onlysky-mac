// The alerts that only a look at the screen can tell, several at once: which one is looked at, with which app in front, and what a look that got no
// answer is worth. The rest is in `AlertRulesTests`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Alerts that need a look at the screen")
struct ScreenAlertTests {
    private static let mailbox = PlannerAlert(.screen("la casella è piena", app: "Mail")), film = PlannerAlert(.screen("il film è finito", app: nil))

    private func make(_ alerts: [PlannerAlert], _ desk: AlertDesk, _ judge: FakeScreenJudge) async throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(FakePlanner(alerts.map(FakePlanner.Step.setAlert)), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: ChangingScreen(), wiring: desk.wiring(judge: judge), tuning: AlertDesk.quick
        )
        try harness.session.start(preparingVoice: false)
        await harness.run("avvisami quando la casella è piena e quando il film è finito")
        #expect(harness.session.alerts.count == alerts.count)
        return harness
    }

    private func putInFront(_ app: OpenApp, on desk: AlertDesk) { desk.front.withLock { $0 = FrontWindow(bundleID: app.bundleID, appName: app.name, frame: .zero) } }

    @Test("One whose app is closed, or behind, does not hold up the others", arguments: [true, false])
    func others(isOpen: Bool) async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(false)
        let harness = try await make([Self.mailbox, Self.film], desk, judge)
        if !isOpen { desk.quit(AlertDesk.mail) }
        #expect(await eventually { judge.questions == ["il film è finito"] })
        harness.advance(seconds: 100)
        #expect(await eventually { judge.questions == ["il film è finito", "il film è finito"] })
    }

    @Test("Setting one says that the screen will be looked at, and by whom; any other alert does not")
    func says() {
        func line(_ check: AlertCheck, _ purpose: AlertPurpose = .tell) -> String { Messages.alertSet(check, purpose: purpose, timesLeft: nil, now: Date(timeIntervalSince1970: 0)) }
        let film = AlertCheck.screen("il film è finito", app: nil)
        #expect(line(film) == "Ti avviso quando succede questo: «il film è finito» (guardo ogni tanto lo schermo tramite Claude).")
        #expect(line(film, .act).hasPrefix("Quando succede questo: «il film è finito» (guardo ogni tanto lo schermo tramite Claude) faccio"))
        #expect(AppLanguage.$forced.withValue(.english) { line(film) }.hasSuffix(" (I look at the screen now and then through Claude)."))
        #expect(!line(.downloadFinishes(named: nil)).contains("Claude"))
    }

    @Test("With its app in front it is looked at, and each has its turn")
    func turns() async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(false)
        putInFront(AlertDesk.mail, on: desk)
        let harness = try await make([Self.mailbox, Self.film], desk, judge)
        #expect(await eventually { Set(judge.questions) == ["la casella è piena", "il film è finito"] })
        harness.advance(seconds: 100)
        #expect(await eventually { judge.questions.count == 4 })
        #expect(judge.questions.count { $0 == "il film è finito" } == 2)
    }

    @Test("Only open is not enough: nothing is asked until it is in front")
    func inFront() async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(false)
        _ = try await make([Self.mailbox], desk, judge)
        #expect(await desk.looksAgain(\.lockLooks) && judge.questions.isEmpty)
        putInFront(AlertDesk.mail, on: desk)
        #expect(await eventually { judge.questions == ["la casella è piena"] })
    }

    @Test("A look with no answer is not the first: a yes after it may have been so all along, and that is said")
    func unanswered() async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(nil)
        let harness = try await make([Self.film], desk, judge)
        #expect(await eventually { judge.questions.count == 1 })
        judge.answer.withLock { $0 = true }
        harness.advance(seconds: 100)
        #expect(await eventually { harness.events.told.last?.hasPrefix("Mi sembra già così") == true })
        #expect(harness.session.alerts.isEmpty && judge.questions.count == 2)
    }
}
