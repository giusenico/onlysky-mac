// «Quando finisce il download» with nothing being downloaded: said at once, and half an hour for one to begin rather than four hours of silence.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("An alert for a download that has not begun")
struct DownloadAlertTests {
    private static let line = "Ti avviso quando finisce il download. Adesso non mi sembra che ci sia un download in corso: aspetto il prossimo, per mezz'ora al massimo."

    private func make(_ desk: AlertDesk, _ planner: FakePlanner = FakePlanner([])) throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: desk.wiring(), tuning: AlertDesk.quick
        )
        desk.downloads.withLock { $0 = ["vecchio.pdf"] }
        try harness.session.start(preparingVoice: false)
        return harness
    }

    @Test("Said by whoever sets it; after half an hour with none it ends, and that is written", arguments: [true, false])
    func none(byPlanner: Bool) async throws {
        let planner = FakePlanner(byPlanner ? [.setAlert(PlannerAlert(.downloadFinishes(nil)))] : []), harness = try make(AlertDesk(), planner)
        await harness.ask(byPlanner ? "avvisami quando ha finito di scaricare tutto" : "avvisami quando finisce il download")
        #expect(await eventually { harness.events.told.last == Self.line } && harness.session.alerts.count == 1)
        harness.advance(seconds: 1_700)
        #expect(harness.session.alerts.count == 1)
        harness.advance(seconds: 101)
        #expect(await eventually { harness.events.told.last?.hasPrefix("Non è successo, e non aspetto più") == true })
        #expect(harness.session.alerts.isEmpty)
    }

    @Test("One that begins within that time is waited for as long as any other")
    func begins() async throws {
        let desk = AlertDesk(), harness = try make(desk)
        await harness.ask("avvisami quando finisce il download")
        harness.advance(seconds: 1_000)
        desk.downloads.withLock { $0 = ["vecchio.pdf", "film.mp4.crdownload"] }
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.standing.first?.awaitsDownload } == false })
        harness.advance(seconds: 7_200)
        #expect(await desk.looksAgain(\.downloadLooks) && harness.session.alerts.count == 1)
        desk.downloads.withLock { $0 = ["vecchio.pdf", "film.mp4"] }
        #expect(await eventually { harness.events.told.last == "Il download è finito." })
    }

    @Test("«Ogni volta che finisce un download» needs none now")
    func everyTime() async throws {
        let harness = try make(AlertDesk())
        await harness.ask("avvisami ogni volta che finisce il download")
        #expect(harness.events.told.last?.contains("non mi sembra") == false)
        harness.advance(seconds: 3_600)
        #expect(harness.session.alerts.count == 1)
    }
}
