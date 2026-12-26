// What the menu lists of a session: the background tasks, each with its own way out, and when an alert is due.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyKit

@Suite("The menu's lists")
struct MenuListsTests {
    @Test("Each background task by name and since when; one is stopped and the others go on")
    func tasks() throws {
        let harness = Harness(mode: .act)
        let session = harness.session
        #expect(session.backgroundTasks.isEmpty)
        session.work(on: 2)
        harness.advance(seconds: 240)
        session.work(on: 1)
        let tasks = session.backgroundTasks
        #expect(tasks.map(\.text) == ["compito 0", "compito 1", "compito 0"])
        #expect(Set(tasks.map(\.id)).count == 3)
        #expect(tasks[2].startedAt.timeIntervalSince(tasks[0].startedAt) == 240)
        // Two of the same name: the id tells them apart.
        session.stopBackgroundTask(tasks[2].id)
        #expect(session.backgroundTasks.map(\.id) == [tasks[0].id, tasks[1].id])
        session.stopBackgroundTask(tasks[2].id)
        #expect(session.backgroundTaskCount == 2)
    }

    @Test("The task that is stopped is cancelled, and with the last one the session rests")
    func stopped() async throws {
        let harness = Harness(mode: .act)
        harness.session.work(on: 1)
        let job = try #require(harness.session.shared.withLock { $0.background.first })
        harness.session.shared.withLock { harness.session.transition(&$0, to: .background) }
        harness.session.stopBackgroundTask(job.id)
        #expect(job.isCancelled && harness.session.backgroundTasks.isEmpty)
        #expect(harness.session.shared.withLock { $0.state } == .idle)
    }

    @Test("An alert asked for a time says when; one for an event does not")
    func dates() async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), desk = AlertDesk()
        let escalation = testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: escalation, clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame),
            wiring: desk.wiring(), tuning: AlertDesk.quick
        )
        desk.downloads.withLock { $0 = ["vecchio.pdf"] }
        try harness.session.start(preparingVoice: false)
        await harness.ask("timer di dieci minuti")
        await harness.ask("avvisami quando finisce il download")
        #expect(harness.session.alerts.map { $0.date?.timeIntervalSince(clock.current) } == [600, nil])
    }
}
