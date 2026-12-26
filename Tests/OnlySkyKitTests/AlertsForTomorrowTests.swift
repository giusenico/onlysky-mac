// «Domani alle nove…»: set for tomorrow whoever sets it, the Mac or the planner, and the owner is told that it is lost if OnlySky is quit.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Alerts for tomorrow")
struct AlertsForTomorrowTests {
    private static let lost = "se lo chiudi, si perde."

    private func make(_ planner: FakePlanner = FakePlanner([])) throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
        try harness.session.start(preparingVoice: false)
        return harness
    }

    /// How many days from now, and the hour.
    private func date(in harness: Harness) throws -> (days: Int, hour: Int) {
        let date = try #require(harness.session.shared.withLock { $0.alerts.standing.first?.date }), calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: harness.clock.current), to: calendar.startOfDay(for: date)).day
        return (try #require(days), calendar.component(.hour, from: date))
    }

    @Test("Set by the Mac alone, and it says that it goes with OnlySky", arguments: ["domani alle 23 apri Spotify", "tomorrow at 23 open Spotify", "svegliami domani alle 23"])
    func plain(_ said: String) async throws {
        let planner = FakePlanner([]), harness = try make(planner)
        await harness.ask(said)
        #expect(try date(in: harness) == (1, 23) && planner.runs.isEmpty)
        #expect(harness.events.told.last?.hasSuffix(Self.lost) == true && harness.session.alerts.first?.text.contains(Self.lost) == false)
    }

    @Test("The planner's: the day it gives, and tomorrow when the owner said tomorrow, whatever it gives", arguments: [
        ("ricordami domani alle 23 di chiamare Anna, se non richiama", false, 1), ("ricordami domani alle 23 di chiamare Anna, se non richiama", true, 1), ("ricordami di chiamare Anna alle 23, se non richiama", false, 0),
        ("ricordami alle 23 di preparare la riunione di domani, se si fa", false, 0),
    ])
    func planned(_ said: String, _ isTomorrow: Bool, _ days: Int) async throws {
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.at(hour: 23, minute: 0, isTomorrow: isTomorrow)))]))
        await harness.run(said)
        #expect(try date(in: harness) == (days, 23))
        #expect(harness.events.told.first?.hasSuffix(Self.lost) == (days == 1))
    }

    @Test("Nor does a number of seconds make tomorrow today")
    func seconds() async throws {
        let planner = FakePlanner([.setAlert(PlannerAlert(.after(seconds: 600)))]), harness = try make(planner)
        await harness.run("ricordami domani di chiamare Anna")
        #expect(planner.alertAnswers == [.refused(.notToday)] && harness.session.alerts.isEmpty)
    }

    @Test("Tonight's says nothing of it")
    func tonight() async throws {
        let harness = try make()
        await harness.ask("stasera alle 8 abbassa il volume")
        #expect(try date(in: harness) == (0, 20) && harness.events.told.last?.contains(Self.lost) == false)
    }
}
