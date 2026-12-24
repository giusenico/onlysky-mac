// Background tasks (level 6) wired into the session: the turn ends right after the launch,
// the session keeps the task, announces how it ended, and cancels it on stop(), cancel() and double
// Escape. The real `ClaudeCodeRunner` runs over `TestLauncher`: nothing is ever launched.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Background tasks")
struct BackgroundTaskTests {
    static let request = "in background riordina i download"

    private func backgroundHarness(
        _ launcher: TestLauncher, root: URL, binary: URL? = URL(fileURLWithPath: "/Users/test/.local/bin/claude"),
        actor: FakeActor = FakeActor()
    ) -> Harness {
        let runner = testRunner(launcher, tasksRoot: root, binary: binary)
        return Harness(mode: .act, actor: actor, escalation: testEscalation(nil, runner: runner))
    }

    @Test("Launch: the turn ends at once in the background state, with a spoken start")
    func launchAnnouncesAndEndsTurn() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)

        #expect(harness.events.routes == [.background("riordina i download")])
        #expect(harness.events.states.contains(.background))
        #expect(harness.events.spoken == ["Avvio in background: riordina i download"])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.session.state == .background)
        #expect(harness.journal.records.count == 1)
        #expect(launcher.requests.count == 1)
        // On the standard input: any program of the Mac may read another's arguments.
        let given = String(data: launcher.requests.first?.standardInput ?? Data(), encoding: .utf8)
        #expect(given?.contains("<task>\nriordina i download\n</task>") == true)
        #expect(launcher.requests.first?.arguments.joined().contains("riordina") == false)
        #expect(await eventually { harness.speaker.spoken.contains("Avvio in background: riordina i download") })

        let process = try #require(launcher.processes.first)
        process.exit(0)
    }

    @Test("Finish: the result is spoken (about 200 characters at most) and the session goes back to idle")
    func finishAnnouncesResult() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)

        let long = "Ho riordinato 12 file. " + String(repeating: "x", count: 400)
        process.emit(claudeResultLine(long))
        process.exit(0)

        #expect(await harness.events.waitUntil { $0.contains(.state(.idle)) })
        let result = try #require(harness.events.spoken.last)
        #expect(result.contains("Ho riordinato 12 file."))
        #expect(result.count <= 240)
        #expect(harness.session.state == .idle)
        #expect(harness.events.states.last == .idle)
    }

    @Test("A failed task is announced too, and the session goes back to idle")
    func failureAnnounced() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)

        process.emit(claudeErrorLine("permesso negato"))
        process.exit(1)

        #expect(await harness.events.waitUntil { $0.contains(.state(.idle)) })
        #expect(harness.events.spoken.last?.contains("permesso negato") == true)
        #expect(harness.session.state == .idle)
    }

    @Test("A second request while one runs → readable error, nothing new launched, the first keeps running")
    func oneAtATime() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        await harness.run("in background scrivi un riassunto")

        #expect(launcher.requests.count == 1)
        #expect(harness.events.failures.count == 1)
        #expect(harness.events.failures.first?.contains("compito in background è già in corso") == true)
        #expect(harness.session.state == .background)
        let process = try #require(launcher.processes.first)
        #expect(process.terminateCount == 0)
        process.exit(0)
    }

    @Test("Other turns while it runs do not cancel it; the state comes back to background after them")
    func otherTurnsKeepIt() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        await harness.run("scorri giù")

        let process = try #require(launcher.processes.first)
        #expect(process.terminateCount == 0)
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(harness.session.state == .background)
        process.exit(0)
    }

    enum Ending: String, CaseIterable {
        case stop, cancel, doubleEscape
    }

    @Test("stop(), cancel() and double Escape terminate the running task", arguments: Ending.allCases)
    func endingsCancelTask(_ ending: Ending) async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        try harness.session.start()
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)

        switch ending {
        case .stop: harness.session.stop()
        case .cancel: harness.session.cancel()
        case .doubleEscape: harness.input.send(.doubleEscape)
        }

        #expect(await eventually { process.terminateCount == 1 })
        #expect(await eventually { harness.session.state == .idle })
        // The task ended by cancellation: no result is announced afterwards.
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.events.spoken == ["Avvio in background: riordina i download"])
    }

    @Test("A turn cancelled while it reserves the slot launches nothing and frees the slot")
    func cancelledAfterReservation() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        let started = Locked(false)
        let launch = await harness.session.launchBackground({
            started.withLock { $0 = true }
            return AsyncStream { $0.finish() }
        }, isCancelled: { true }, onStarted: {})

        #expect(launch == .failed(Messages.cancelled))
        #expect(!started.current)
        #expect(!harness.session.hasBackgroundTask)
        // The slot is free: the next request launches.
        await harness.run(Self.request)
        #expect(launcher.requests.count == 1)
        try #require(launcher.processes.first).exit(0)
    }

    @Test("hasBackgroundTask is true while a task runs (during other turns too) and false once it ended")
    func hasBackgroundTask() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        #expect(!harness.session.hasBackgroundTask)
        await harness.run(Self.request)
        #expect(harness.session.hasBackgroundTask)

        try #require(launcher.processes.first).exit(0)
        #expect(await eventually { !harness.session.hasBackgroundTask })
    }

    @Test("A session released while its task runs cancels the task (the turn keeps no reference to the session)")
    func releasedSessionCancelsTask() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        weak var released: Session?
        do {
            let harness = backgroundHarness(launcher, root: root)
            await harness.run(Self.request)
            released = harness.session
            #expect(harness.session.hasBackgroundTask)
        }
        let process = try #require(launcher.processes.first)
        #expect(await eventually { released == nil })
        #expect(await eventually { process.terminateCount == 1 })
    }

    @Test("While only a background task runs, «ferma» cancels it and says so")
    func stopWordCancelsBackground() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        await harness.run("ferma")

        let process = try #require(launcher.processes.first)
        #expect(await eventually { process.terminateCount == 1 })
        #expect(harness.events.spoken.contains(Messages.backgroundCancelled))
        #expect(harness.events.skips.contains(Messages.backgroundCancelled))
        #expect(await eventually { harness.session.state == .idle })
    }

    @Test("While a turn runs, «ferma» stops that turn only: the background task keeps running")
    func stopWordDuringTurnKeepsBackground() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let actor = FakeActor(holdUntilReleased: true)
        let harness = backgroundHarness(launcher, root: root, actor: actor)
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)
        let running = Task { await harness.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        await harness.session.handle(utterance: "ferma")
        await running.value

        #expect(harness.events.records.dropFirst().first?.error == Messages.stoppedByVoice)
        #expect(process.terminateCount == 0)
        #expect(harness.session.hasBackgroundTask)
        #expect(!harness.events.skips.contains(Messages.backgroundCancelled))
        #expect(harness.events.spoken.filter { $0 == Messages.backgroundContinues }.count == 1)
        #expect(await eventually { harness.speaker.spoken.contains(Messages.backgroundContinues) })
        #expect(Messages.backgroundContinues == "Il compito in background continua. Di' \"ferma\" di nuovo o premi due volte Esc per fermarlo.")
        process.exit(0)
    }

    @Test("«ferma» during a turn with no background task says nothing about one")
    func stopWordDuringTurnWithoutBackground() async {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(mode: .act, actor: actor)
        let running = Task { await harness.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        await harness.session.handle(utterance: "ferma")
        await running.value

        #expect(!harness.events.spoken.contains(Messages.backgroundContinues))
    }

    @Test("While only a background task runs, «annulla» is still Undo (⌘Z) and the task keeps running")
    func undoKeepsBackground() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        await harness.run("annulla")

        let process = try #require(launcher.processes.first)
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [.cmd], key: "z"))])
        #expect(process.terminateCount == 0)
        #expect(harness.session.hasBackgroundTask)
        process.exit(0)
    }

    @Test("Claude Code missing → a readable error; nothing launched, never in the background state")
    func missingBinaryFails() async {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root, binary: nil)
        await harness.run(Self.request)

        #expect(harness.events.failures.count == 1)
        #expect(harness.events.failures.first?.contains("Claude Code non è installato") == true)
        #expect(launcher.requests.isEmpty)
        #expect(!harness.events.states.contains(.background))
        #expect(harness.session.state == .idle)
        #expect(harness.events.spoken.isEmpty)
    }
}
