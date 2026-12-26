// A Mac that slept past the time of an alert: what was to be done then is not done hours later, but told; what was to be told is told, with its own time.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Alerts that the Mac slept through")
struct AlertsAfterSleepTests {
    private func make(_ planner: FakePlanner = FakePlanner([])) throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
        try harness.session.start(preparingVoice: false)
        return harness
    }

    private func time(after seconds: Double, in harness: Harness) -> String {
        (harness.clock.current + seconds).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Session.ownerLocale(system: .current)))
    }

    @Test("Hours late it is not done, and that is said; a few minutes late it is", arguments: [(3 * 3_600.0, false), (840, true)])
    func acts(_ asleep: Double, _ isDone: Bool) async throws {
        let harness = try make(), due = time(after: 600, in: harness)
        await harness.ask("fra dieci minuti apri Safari")
        harness.advance(seconds: asleep)
        if isDone {
            #expect(await eventually { harness.actor.performed == [.open(app: "Safari")] })
        } else {
            #expect(await eventually { harness.events.told.last == "Alle \(due) non ho potuto fare quello che mi avevi chiesto: «fra dieci minuti apri Safari». Dimmelo di nuovo se serve ancora." })
            #expect(harness.actor.performed.isEmpty)
        }
        #expect(harness.session.alerts.isEmpty)
    }

    @Test("What was to be told is told all the same, with the time it was for", arguments: [
        ("timer di dieci minuti", "Timer di 10 minuti finito alle "), ("fra dieci minuti ricordami di chiamare Anna", "Promemoria delle "), ("svegliami fra dieci minuti", "La sveglia era per le "), ("avvisami fra dieci minuti", "Sono le "),
    ])
    func told(_ said: String, _ opening: String) async throws {
        let harness = try make(), due = time(after: 600, in: harness)
        await harness.ask(said)
        harness.advance(seconds: 3 * 3_600)
        #expect(await eventually { harness.events.told.count == 2 })
        let line = try #require(harness.events.told.last)
        #expect(line.hasPrefix(opening) && line.contains(due) && line.contains(time(after: 0, in: harness)), "\(line)")
        #expect(!said.contains("Anna") || line.hasSuffix(": chiamare Anna."))
    }
}
