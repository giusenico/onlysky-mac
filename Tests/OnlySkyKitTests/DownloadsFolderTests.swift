// The first alert that waits for a download: macOS asks the owner for the folder, once, on its own panel (`Session+DownloadsFolder`).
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

@Suite("macOS asks for the Downloads folder")
struct DownloadsFolderTests {
    private static let words = "quando finisce il download avvisami"
    private static let asking = Messages.askingForDownloads

    @Test("Yes: the alert is set with no model, and it is not asked again")
    func yes() async throws {
        let desk = AlertDesk(), planner = FakePlanner([]), harness = try make(desk, planner)
        desk.downloadsAnswer.withLock { $0 = .some(["film.mp4.crdownload"]) }
        await harness.ask(Self.words)
        #expect(await eventually { desk.panels.current == 1 } && harness.events.told == [Self.asking] && harness.session.alerts.isEmpty)
        desk.answered.signal()
        #expect(await eventually { harness.session.alerts.count == 1 })
        #expect(await eventually { harness.events.told.last == "Ti avviso quando finisce il download." })
        desk.downloads.withLock { $0 = ["film.mp4"] }
        #expect(await eventually { harness.events.told.last == "Il download è finito." })
        #expect(planner.runs.isEmpty && desk.panels.current == 1)
    }

    @Test("No: the planner looks for another way, now and the next time")
    func no() async throws {
        let desk = AlertDesk(), planner = FakePlanner([.setAlert(PlannerAlert(.downloadFinishes(nil)))]), harness = try make(desk, planner)
        desk.downloadsAnswer.withLock { $0 = .some(nil) }
        await harness.ask(Self.words)
        desk.answered.signal()
        #expect(await harness.events.waitForTurns(1))
        #expect(planner.alertAnswers == [.refused(.downloadsClosed)] && harness.session.alertWords(Self.words) == nil && desk.panels.current == 1)
    }

    @Test("Asked for in a task: the click on the panel does not suspend it")
    func inTurn() async throws {
        let desk = AlertDesk(), planner = FakePlanner([.setAlert(PlannerAlert(.downloadFinishes("film")))]), harness = try make(desk, planner)
        desk.downloadsAnswer.withLock { $0 = .some(["film.mp4.crdownload"]) }
        let session = harness.session
        let turn = Task { await session.handle(utterance: "quando finisce il download del film avvisami") }
        #expect(await eventually { desk.panels.current == 1 })
        harness.input.send(.userActivity)
        desk.answered.signal()
        await turn.value
        #expect(planner.alertAnswers == [.set(line: "Ti avviso quando finisce il download di «film».", isAlreadySo: false)])
        #expect(harness.session.shared.withLock { $0.activityGrace == nil })
    }

    @Test("Stopped while macOS waits for the answer: nothing is set when it comes")
    func stopped() async throws {
        let desk = AlertDesk(), planner = FakePlanner([]), harness = try make(desk, planner)
        desk.downloadsAnswer.withLock { $0 = .some(["film.mp4.crdownload"]) }
        await harness.ask(Self.words)
        #expect(await eventually { desk.panels.current == 1 })
        harness.session.removeAllAlerts()
        desk.answered.signal()
        #expect(await eventually { desk.downloads.current != nil })
        await harness.ask("timer di un'ora")
        #expect(harness.session.alerts.count == 1 && planner.runs.isEmpty)
    }
}
