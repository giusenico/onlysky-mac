// «Ogni volta che…»: an alert that stays after it goes off (`Session.takeFired`), at most twenty times and never twice within ten seconds.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func make(_ desk: AlertDesk, _ planner: FakePlanner = FakePlanner([])) throws -> Harness {
    let harness = Harness(
        mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        capturer: FakeCapturer(frame: PlannerSample.frame), wiring: desk.wiring(), tuning: AlertDesk.quick
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

@Suite("Alerts that go off every time")
struct RepeatingAlertsTests {
    private static let zoom = OpenApp(name: "Zoom", bundleID: "us.zoom.xos")

    @Test("Told every time, until it is removed; the list says how many times are left")
    func tells() async throws {
        let desk = AlertDesk(), harness = try make(desk)
        await harness.ask("avvisami ogni volta che si apre Zoom")
        #expect(harness.events.told == ["Ti avviso ogni volta che si apre Zoom (fino a 20 volte)."])
        for time in 1...3 {
            desk.open(Self.zoom)
            #expect(await eventually { harness.events.told.count == 1 + time })
            desk.quit(Self.zoom)
            harness.advance(seconds: 11)
            #expect(await desk.looksAgain())
        }
        #expect(harness.events.told.last == "Si è aperta l'app Zoom.")
        #expect(harness.session.alerts.map(\.text) == ["Ti avviso ogni volta che si apre Zoom (fino a 17 volte)."])
        await harness.ask("annulla l'avviso")
        #expect(harness.session.alerts.isEmpty)
    }

    @Test("Never twice within ten seconds; what has changed meanwhile is told after")
    func rests() async throws {
        let desk = AlertDesk(), harness = try make(desk)
        await harness.ask("avvisami ogni volta che si chiude Mail")
        desk.quit(AlertDesk.mail)
        #expect(await eventually { harness.events.told.count == 2 })
        desk.open(AlertDesk.mail)
        #expect(await desk.looksAgain())
        desk.quit(AlertDesk.mail)
        #expect(await desk.looksAgain() && harness.events.told.count == 2)
        desk.open(AlertDesk.mail)
        harness.advance(seconds: 11)
        #expect(await desk.looksAgain())
        desk.quit(AlertDesk.mail)
        #expect(await eventually { harness.events.told.count == 3 })
    }

    @Test("Done every time, in the owner's words, once for each; after the twentieth it ends, and that is said")
    func acts() async throws {
        let desk = AlertDesk(), harness = try make(desk)
        let words = "ogni volta che si apre Zoom apri Safari"
        await harness.ask(words)
        #expect(harness.session.alerts.map(\.text) == [words + " (fino a 20 volte)"])
        for time in 1...20 {
            desk.open(Self.zoom)
            #expect(await harness.events.waitForTurns(time))
            desk.quit(Self.zoom)
            harness.advance(seconds: 11)
            if time < 20 { #expect(await desk.looksAgain()) }
        }
        #expect(harness.session.alerts.isEmpty && harness.actor.performed.count == 20)
        #expect(await eventually { harness.events.told.last?.hasPrefix("Da adesso non lo aspetto più: ") == true })
    }

    @Test("Removed while what it asked for still waits: that is not done either")
    func removedWhileDue() async throws {
        let desk = AlertDesk(), harness = try make(desk)
        await harness.ask("ogni volta che si apre Zoom apri Safari")
        desk.isLocked.withLock { $0 = true }
        desk.open(Self.zoom)
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.due.count == 1 } })
        await harness.ask("togli tutti gli avvisi")
        desk.isLocked.withLock { $0 = false }
        #expect(harness.session.shared.withLock { $0.alerts.isEmpty || $0.alerts.due.isEmpty } && harness.events.records.isEmpty)
    }

    @Test("Asked through the planner too: it is the owner who said «ogni volta»; days later it still stands")
    func byPlanner() async throws {
        let desk = AlertDesk()
        let harness = try make(desk, FakePlanner([.setAlert(PlannerAlert(.textAppears("Build succeeded", app: "Terminale")))]))
        await harness.run("ogni volta che finisce la build avvisami")
        #expect(harness.events.told == ["Ti avviso ogni volta che in Terminale compare «Build succeeded» (fino a 20 volte)."])
        harness.advance(seconds: 3 * 86_400)
        #expect(await desk.looksAgain(\.lockLooks) && harness.session.alerts.count == 1)
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.events.told.count == 2 })
        #expect(harness.session.alerts.count == 1)
    }

    @Test("In English")
    func english() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let harness = try make(AlertDesk())
            await harness.ask("every time Mail closes let me know")
            #expect(harness.events.told == ["I’ll tell you every time Mail closes (up to 20 times)."])
        }
    }
}
