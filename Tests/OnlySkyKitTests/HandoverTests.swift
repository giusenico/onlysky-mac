// A settings change replaces the session: its background tasks end in the next one, with the folders approved and what «annulla» puts back.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("What a settings change keeps of the background tasks")
struct HandoverTests {
    static let request = "in background riordina i download"

    /// The same folders and the same Claude Code, whatever session is there.
    private struct Made {
        let home: TestHome
        let launcher = TestLauncher()

        init(_ files: [String] = ["downloads/a.pdf", "downloads/b.jpg"]) throws { home = try TestHome(files) }

        func harness(_ mode: ExecutionMode = .act) -> Harness {
            let runner = testRunner(launcher, tasksRoot: home.root.appendingPathComponent("tasks"))
            return Harness(mode: mode, confirm: true, escalation: testEscalation(nil, runner: runner), wiring: { [home] in $0.folders = home.folders })
        }

        /// As `SessionCoordinator` does.
        func replaced(_ old: Harness, by mode: ExecutionMode = .act) -> Harness {
            let work = old.session.handOver(to: mode)
            old.session.stopForSettingsChange()
            let next = harness(mode)
            next.session.keep(work)
            return next
        }
    }

    @Test("A running task goes on in the next session, which tells its end and rests again; the old one says nothing of it")
    func taskGoesOn() async throws {
        let made = try Made()
        let old = made.harness()
        await old.run("in background scrivi un riassunto")
        let next = made.replaced(old)
        let process = try #require(made.launcher.processes.first)
        #expect(process.terminateCount == 0)
        #expect(!old.session.hasBackgroundTask && next.session.hasBackgroundTask && next.session.state == .background)

        process.emit(claudeResultLine("Riassunto scritto."))
        process.exit(0)
        #expect(await next.events.waitUntil { $0.last == .state(.idle) })
        #expect(next.events.spoken == ["Finito: scrivi un riassunto. Riassunto scritto."])
        #expect(!old.events.spoken.contains { $0.hasPrefix("Finito") } && old.events.skips.isEmpty)
        #expect(next.journal.records.map(\.route) == ["background-end"])
        #expect(!old.journal.records.contains { $0.route == "background-end" })
    }

    @Test("What a task wrote opens in the next session too")
    func resultsGoOn() async throws {
        let made = try Made()
        let old = made.harness()
        await old.run("in background scrivi un riassunto")
        let request = try #require(made.launcher.requests.first)
        try Data("x".utf8).write(to: request.workingDirectory.appendingPathComponent("riassunto.md"))
        made.launcher.processes.first?.emit(claudeResultLine("Fatto."))
        made.launcher.processes.first?.exit(0)
        #expect(await old.events.waitUntil { $0.last == .state(.idle) })
        let next = made.replaced(old)
        await next.run("aprilo")
        #expect(made.home.shown.current == ["open riassunto.md"])
    }

    @Test("What ends between one session and the next is told by the next")
    func endedMeanwhile() async throws {
        let made = try Made()
        let old = made.harness()
        await old.run(Self.request)
        let work = old.session.handOver(to: .act)
        old.session.stopForSettingsChange()
        let process = try #require(made.launcher.processes.first)
        process.emit(claudePlanLine([("a.pdf", "PDF/a.pdf")]))
        process.exit(0)
        // Carried out all the same: the owner asked for it.
        #expect(await eventually { made.home.files == ["downloads/PDF/a.pdf", "downloads/b.jpg"] })
        let next = made.harness()
        next.session.keep(work)
        #expect(await next.events.waitUntil { $0.last == .state(.idle) })
        #expect(next.events.spoken.first?.hasPrefix("Finito: riordina i download. Ho spostato o rinominato un elemento") == true)
        await next.run("annulla")
        #expect(made.home.files == ["downloads/a.pdf", "downloads/b.jpg"])
    }

    @Test("In the next session it is stopped like any other, and counts among those at work")
    func stoppedInTheNext() async throws {
        let made = try Made()
        let old = made.harness()
        await old.run(Self.request)
        let next = made.replaced(old)
        await next.run(Self.request)
        #expect(next.events.spoken.last == "Ho già un compito in corso nella cartella Download: aspetta che finisca o di' «ferma il compito».")
        next.session.cancel()
        #expect(await eventually { made.launcher.processes.first?.terminateCount == 1 })
        #expect(await eventually { next.session.state == .idle && !next.session.hasBackgroundTask })
        #expect(await next.events.waitUntil { _ in next.events.skips == [Messages.backgroundCancelled] })
    }

    @Test("A folder approved is not asked about again, and what was done there is still put back")
    func foldersAndUndo() async throws {
        let made = try Made()
        let old = made.harness()
        await old.run(Self.request)
        made.launcher.processes.last?.emit(claudePlanLine([("a.pdf", "PDF/a.pdf")]))
        made.launcher.processes.last?.exit(0)
        #expect(await eventually { old.session.canUndoFolderWork && old.session.state == .idle })

        let next = made.replaced(old)
        #expect(next.session.state == .idle)
        await next.run("annulla")
        #expect(next.events.spoken.last == "Fatto: ho rimesso tutto com'era.")
        #expect(made.home.files == ["downloads/a.pdf", "downloads/b.jpg"])
        await next.run(Self.request)
        #expect(made.launcher.requests.count == 2 && next.confirmer.asked.isEmpty)
        made.launcher.processes.last?.exit(0)
    }

    @Test("Guide ends the tasks, as it could not have started them, and puts nothing back; back in Act, «annulla» still does")
    func guide() async throws {
        let made = try Made()
        let old = made.harness()
        await old.run(Self.request)
        made.launcher.processes.last?.emit(claudePlanLine([("a.pdf", "PDF/a.pdf")]))
        made.launcher.processes.last?.exit(0)
        #expect(await eventually { old.session.canUndoFolderWork && old.session.state == .idle })
        await old.run("in background scrivi un riassunto")

        let work = old.session.handOver(to: .dryRun)
        #expect(old.session.hasBackgroundTask)
        old.session.stopForSettingsChange()
        #expect(await eventually { made.launcher.processes.last?.terminateCount == 1 })
        let guide = made.harness(.dryRun)
        guide.session.keep(work)
        #expect(!guide.session.hasBackgroundTask && guide.session.state == .idle)
        await guide.run("annulla")
        #expect(made.home.files == ["downloads/PDF/a.pdf", "downloads/b.jpg"])

        let act = made.replaced(guide)
        await act.run("annulla")
        #expect(made.home.files == ["downloads/a.pdf", "downloads/b.jpg"])
    }
}
