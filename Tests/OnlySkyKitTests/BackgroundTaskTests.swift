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

    @Test("Three at once, each announced with what was asked; a fourth is refused in one line and starts nothing")
    func threeAtOnce() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        await harness.run(Self.request)
        await harness.run("in background scrivi un riassunto")
        await harness.run("in background confronta i due preventivi")
        await harness.run("in background traduci la lettera")

        #expect(launcher.requests.count == 3)
        #expect(harness.events.spoken.last == "Ho già 3 compiti in corso: aspetta che ne finisca uno, o fermane uno, per esempio «ferma il compito delle ricette».")
        #expect(harness.session.state == .background)

        launcher.processes[1].emit(claudeResultLine("Riassunto scritto."))
        launcher.processes[1].exit(0)
        #expect(await harness.events.waitUntil { _ in harness.events.spoken.contains("Finito: scrivi un riassunto. Riassunto scritto.") })
        #expect(harness.session.state == .background)

        // There is room again.
        #expect(await eventually { harness.session.shared.withLock { $0.background.count } == 2 })
        await harness.run("in background traduci la lettera")
        #expect(launcher.requests.count == 4)

        launcher.processes[0].emit(claudeErrorLine("permesso negato"))
        launcher.processes[0].exit(1)
        #expect(await harness.events.waitUntil { _ in harness.events.spoken.contains { $0.hasPrefix("Non riuscito: riordina i download.") && $0.contains("permesso negato") } })
        #expect(harness.session.hasBackgroundTask)
        for process in launcher.processes[2...] {
            process.emit(claudeResultLine("Fatto."))
            process.exit(0)
        }
        #expect(await harness.events.waitUntil { $0.last == .state(.idle) })
        #expect(!harness.session.hasBackgroundTask)
        #expect(harness.events.spoken.contains("Finito: confronta i due preventivi. Fatto."))
        #expect(harness.events.spoken.contains("Finito: traduci la lettera. Fatto."))
    }

    @Test("In English too: the end says what was asked, the fourth is refused")
    func threeAtOnceInEnglish() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let launcher = TestLauncher()
            let root = makeTasksRoot()
            defer { removeTasksRoot(root) }
            let harness = backgroundHarness(launcher, root: root)
            for task in ["write a summary", "compare the two quotes", "translate the letter", "plan the trip"] { await harness.run("in the background \(task)") }
            #expect(launcher.requests.count == 3)
            #expect(harness.events.spoken.last == "I already have 3 tasks running: wait for one to finish, or stop one, for example “stop the recipe task”.")
            launcher.processes[0].emit(claudeResultLine("Written."))
            #expect(await harness.events.waitUntil { _ in harness.events.spoken.contains("Done: write a summary. Written.") })
            launcher.processes.forEach { $0.exit(0) }
        }
    }

    enum StopOfAll: String, CaseIterable {
        case stop, cancel, doubleEscape, word, allWord
    }

    @Test("stop(), cancel(), double Escape and the stop words end all of them", arguments: StopOfAll.allCases)
    func endingsCancelAll(_ ending: StopOfAll) async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        try harness.session.start()
        await harness.run(Self.request)
        await harness.run("in background scrivi un riassunto")
        await harness.run("in background confronta i due preventivi")

        switch ending {
        case .stop: harness.session.stop()
        case .cancel: harness.session.cancel()
        case .doubleEscape: harness.input.send(.doubleEscape)
        case .word: await harness.run("ferma")
        case .allWord: await harness.run("ferma tutto")
        }

        #expect(await eventually { launcher.processes.count == 3 && launcher.processes.allSatisfy { $0.terminateCount == 1 } })
        #expect(await eventually { harness.session.state == .idle && !harness.session.hasBackgroundTask })
        if ending != .stop { #expect(await harness.events.waitUntil { _ in harness.events.skips.contains("Ho fermato i 3 compiti in background.") }) }
        #expect(!harness.events.spoken.contains { $0.hasPrefix("Finito") || $0.hasPrefix("Non riuscito") })
    }

    @Test("While a turn runs, «ferma tutto» ends the background tasks too")
    func stopEverythingDuringTurn() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let actor = FakeActor(holdUntilReleased: true)
        let harness = backgroundHarness(launcher, root: root, actor: actor)
        await harness.run(Self.request)
        await harness.run("in background scrivi un riassunto")
        let running = Task { await harness.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        await harness.session.handle(utterance: "ferma tutto")
        await running.value

        #expect(await eventually { launcher.processes.allSatisfy { $0.terminateCount == 1 } })
        #expect(!harness.session.hasBackgroundTask)
        #expect(harness.events.spoken.last == "Ho fermato i 2 compiti in background.")
    }

    @Test("The same by voice, when the first word already stopped the turn")
    func stopEverythingByVoice() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let actor = FakeActor(holdUntilReleased: true)
        let rig = try await ListeningRig.make(["Ferma tutto."], mode: .act, actor: actor, escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: root)))
        await rig.harness.run(Self.request)
        let running = Task { await rig.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        rig.listener.sayPartial("Ferma", segment: 1)
        await running.value
        #expect(await rig.events.waitUntil { _ in rig.events.spoken.contains(Messages.backgroundContinues) })
        #expect(launcher.processes.first?.terminateCount == 0)
        await rig.hear(0)
        #expect(await eventually { launcher.processes.first?.terminateCount == 1 && rig.session.state == .idle })
        #expect(await rig.events.waitUntil { _ in rig.events.skips.contains(Messages.backgroundCancelled) })
    }

    @Test("«Che compiti hai in corso?»: answered at once with what was asked, and no turn")
    func whatIsRunning() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        func answers(_ reply: String, to question: String = "che compiti hai in corso?") async -> Bool {
            await harness.session.handle(utterance: question)
            return await harness.events.waitUntil { $0.last == .aside(reply, done: true) }
        }
        #expect(await answers("Non ho compiti in corso."))
        await harness.run(Self.request)
        #expect(await answers("Ho un compito in corso: riordina i download."))
        await harness.run("in background scrivi un riassunto")
        #expect(await answers("Ho 2 compiti in corso: riordina i download; scrivi un riassunto."))
        await AppLanguage.$forced.withValue(.english) {
            #expect(await answers("I have 2 tasks running: riordina i download; scrivi un riassunto.", to: "what tasks are running?"))
        }

        #expect(harness.journal.records.count == 2)
        #expect(harness.session.state == .background)
        launcher.processes.forEach { $0.exit(0) }
    }

    @Test("How far they are: how long each has been running")
    func howFar() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(TestLauncher(), root: root)
        await harness.run(Self.request)
        harness.advance(seconds: 200)
        await harness.run("in background scrivi un riassunto")
        await harness.session.handle(utterance: "a che punto sono i compiti?")
        #expect(await harness.events.waitUntil { $0.last == .aside("Ho 2 compiti in corso: riordina i download (da 3 minuti); scrivi un riassunto.", done: true) })
        harness.session.cancel()
    }

    @Test("«Ferma il compito delle ricette»: that one only, at once and with no turn; not surely one of them, none")
    func stopOne() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        func answers(_ reply: String, to words: String) async -> Bool {
            await harness.session.handle(utterance: words)
            return await harness.events.waitUntil { $0.contains(.aside(reply, done: true)) }
        }
        #expect(await answers("Non ho compiti in corso.", to: "ferma i compiti"))
        await harness.run("in background cerca tre ricette vegane")
        await harness.run("in background scrivi un riassunto")
        let running = "Dimmi quale, per esempio «ferma il compito delle ricette». Ho 2 compiti in corso: cerca tre ricette vegane; scrivi un riassunto."
        #expect(await answers(running, to: "ferma il compito"))
        #expect(await answers(running, to: "ferma il compito dei viaggi"))
        #expect(launcher.processes.allSatisfy { $0.terminateCount == 0 })

        #expect(await answers("Ho fermato il compito: cerca tre ricette vegane", to: "ferma il compito delle ricette"))
        #expect(await eventually { launcher.processes[0].terminateCount == 1 })
        #expect(launcher.processes[1].terminateCount == 0 && harness.session.hasBackgroundTask && harness.session.state == .background)
        // The only one left needs no name.
        #expect(await answers("Ho fermato il compito: scrivi un riassunto", to: "ferma il compito in background"))
        #expect(await eventually { launcher.processes[1].terminateCount == 1 })
        #expect(harness.session.state == .idle && !harness.session.hasBackgroundTask)
        #expect(harness.journal.records.filter { $0.route != "background-end" }.count == 2)
        #expect(await eventually { harness.journal.details.compactMap { $0?.task?.result } == [.cancelled, .cancelled] })
    }

    @Test("\"Stop the background tasks\": all of them, and the turn in front goes on")
    func stopAllBehind() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let actor = FakeActor(holdUntilReleased: true)
        let harness = backgroundHarness(launcher, root: root, actor: actor)
        await harness.run(Self.request)
        await harness.run("in background scrivi un riassunto")
        let running = Task { await harness.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        await harness.session.handle(utterance: "stop the background tasks")
        #expect(await eventually { launcher.processes.allSatisfy { $0.terminateCount == 1 } })
        #expect(await harness.events.waitUntil { $0.contains(.aside("Ho fermato i 2 compiti in background.", done: true)) })
        // "Stop the task" is the one in front, when there is one.
        await harness.session.handle(utterance: "stop the task")
        await running.value
        #expect(harness.session.state == .idle)
    }

    @Test("By voice: taken with no conversation open when it is about a running one; with none, or another, it may be for somebody else")
    func stopOneByVoice() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let rig = try await ListeningRig.make(
            ["Ferma il compito di matematica.", "Ferma il compito delle ricette.", "Ferma i compiti."], mode: .act, escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: root))
        )
        await rig.harness.run("in background cerca tre ricette")
        rig.harness.advance(seconds: 600)
        #expect(await rig.hearIgnored(0))
        #expect(launcher.processes[0].terminateCount == 0)
        await rig.hear(1)
        #expect(await eventually { launcher.processes[0].terminateCount == 1 && rig.session.state == .idle })
        rig.harness.advance(seconds: 600)
        #expect(await rig.hearIgnored(2))
    }

    @Test("By voice while a turn runs, when «ferma» already stopped it: the one it names stops too")
    func stopOneAfterItsStop() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let actor = FakeActor(holdUntilReleased: true)
        let rig = try await ListeningRig.make(["Ferma il compito delle ricette."], mode: .act, actor: actor, escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: root)))
        await rig.harness.run("in background cerca tre ricette")
        await rig.harness.run("in background scrivi un riassunto")
        let running = Task { await rig.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        rig.listener.sayPartial("Ferma", segment: 1)
        await running.value
        await rig.hear(0)
        #expect(await eventually { launcher.processes[0].terminateCount == 1 })
        #expect(launcher.processes[1].terminateCount == 0 && rig.session.hasBackgroundTask)
        rig.session.cancel()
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
        let launch = await harness.session.launchBackground(BackgroundWork(task: "riordina i download"), start: {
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
        #expect(Messages.backgroundContinues == "Il compito in background continua: per fermarlo di' ancora «ferma».")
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
