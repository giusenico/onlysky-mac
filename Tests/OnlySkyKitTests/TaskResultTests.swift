// «Aprilo» right after a background task ended: what it wrote, in front of the owner; and an undo that is stopped half way.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("What a background task left to look at")
struct TaskResultTests {
    private struct Made {
        let home: TestHome
        let launcher = TestLauncher()
        let harness: Harness

        init(_ files: [String] = ["downloads/a.pdf", "downloads/b.jpg", "downloads/c.txt"], undo: (@Sendable (inout FolderRecord, @Sendable () -> Bool) -> FolderUndo)? = nil) throws {
            let home = try TestHome(files)
            self.home = home
            let runner = testRunner(launcher, tasksRoot: home.root.appendingPathComponent("tasks"))
            harness = Harness(mode: .act, confirm: true, escalation: testEscalation(nil, runner: runner), wiring: {
                var folders = home.folders
                if let undo { folders.undo = undo }
                $0.folders = folders
            })
        }

        /// The task `request` runs, writes `files` in its own folder and ends with `line`; the last thing said.
        func ended(_ request: String, writing files: [String] = [], _ line: String = claudeResultLine("Fatto.")) async throws -> String? {
            await harness.run("in background \(request)")
            let folder = try #require(launcher.requests.last).workingDirectory
            for file in files { try Data("x".utf8).write(to: folder.appendingPathComponent(file)) }
            launcher.processes.last?.emit(line)
            launcher.processes.last?.exit(0)
            #expect(await harness.events.waitUntil { $0.last == .state(.idle) })
            return harness.events.spoken.last
        }
    }

    @Test("The end names the file, and «aprilo» opens it with its own app; later its folder is asked for by name")
    func opensFile() async throws {
        let made = try Made()
        #expect(try await made.ended("scrivi un riassunto", writing: ["riassunto.md"]) == "Finito: scrivi un riassunto. Fatto. C'è il file «riassunto.md»: di' «aprilo» per vederlo.")
        await made.harness.run("aprilo")
        #expect(made.home.shown.current == ["open riassunto.md"])
        #expect(made.harness.events.spoken.last == "Ecco «riassunto.md».")
        #expect(made.harness.journal.records.last?.actions == ["open_task_file"] && made.harness.journal.records.last?.outcomes == ["ok"])

        // Anything else was asked meanwhile: «aprilo» is about that.
        await made.harness.run("scorri giù")
        await made.harness.run("aprilo")
        #expect(made.home.shown.current.count == 1)
        await made.harness.run("apri la cartella del compito")
        #expect(made.home.shown.current.last?.hasPrefix("show riassunto.md in ") == true)
        #expect(made.harness.actor.performed == [.scroll(.down, amount: 3)])
    }

    @Test("What does something when opened is never opened, only shown in the Finder", arguments: ["fai.command", "pagina.html", "conto.py", "senza"])
    func neverRuns(_ name: String) async throws {
        let made = try Made()
        _ = try await made.ended("scrivi un programma", writing: [name])
        await made.harness.run("aprilo")
        #expect(made.home.shown.current.count == 1 && made.home.shown.current[0].hasPrefix("show \(name) in "))
        #expect(made.harness.events.spoken.last == "Ti mostro «\(name)» nel Finder.")
    }

    @Test("Several files: their folder; none: «aprilo» is no word about the task")
    func severalOrNone() async throws {
        let made = try Made()
        #expect(try await made.ended("cerca tre ricette", writing: ["b.md", "a.md"]) == "Finito: cerca tre ricette. Fatto. Ci sono 2 file, tra cui «a.md»: di' «aprili» per vederli.")
        await made.harness.run("aprili")
        #expect(made.home.shown.current.count == 1 && made.home.shown.current[0].hasPrefix("show - in "))

        #expect(try await made.ended("fai una somma") == "Finito: fai una somma. Fatto.")
        await made.harness.run("aprilo")
        #expect(made.home.shown.current.count == 1)
        // The one that is named, though another ended since.
        await made.harness.run("apri i file del compito delle ricette")
        #expect(made.home.shown.current.count == 2)
    }

    @Test("A task in a folder of the owner's: that folder, and «annulla» still puts everything back")
    func ownersFolder() async throws {
        let made = try Made()
        _ = try await made.ended("riordina i download", claudePlanLine([("a.pdf", "PDF/a.pdf")]))
        await made.harness.run("mostramelo")
        #expect(made.home.shown.current == ["show - in downloads"])
        await made.harness.run("annulla")
        #expect(made.home.files.contains("downloads/a.pdf"))
    }

    @Test("Five minutes later, or after a task that failed, «aprilo» is about something else")
    func notFresh() async throws {
        let made = try Made()
        _ = try await made.ended("scrivi un riassunto", writing: ["riassunto.md"])
        made.harness.advance(seconds: 301)
        await made.harness.run("aprilo")
        _ = try await made.ended("scrivi un riassunto", writing: ["riassunto.md"])
        _ = try await made.ended("scrivi una poesia", claudeErrorLine("no"))
        await made.harness.run("aprilo")
        #expect(made.home.shown.current.isEmpty)
    }

    @Test("By voice, with no conversation open: taken right after the end, not later")
    func byVoice() async throws {
        let home = try TestHome([])
        let launcher = TestLauncher()
        let rig = try await ListeningRig.make(
            ["Aprilo.", "Aprilo."], mode: .act, escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: home.root.appendingPathComponent("tasks"))), wiring: { $0.folders = home.folders }
        )
        await rig.harness.run("in background scrivi un riassunto")
        let folder = try #require(launcher.requests.first).workingDirectory
        try Data("x".utf8).write(to: folder.appendingPathComponent("riassunto.txt"))
        rig.harness.advance(seconds: 600)
        launcher.processes.first?.emit(claudeResultLine("Fatto."))
        launcher.processes.first?.exit(0)
        #expect(await eventually { rig.session.state == .idle })
        rig.harness.advance(seconds: 60)
        #expect(await rig.hearTurn(0))
        #expect(home.shown.current == ["open riassunto.txt"])
        rig.harness.advance(seconds: 600)
        await rig.hear(1)
        #expect(await eventually { rig.session.state == .idle })
        #expect(home.shown.current.count == 1)
    }

    @Test("In English")
    func english() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let made = try Made()
            await made.harness.run("write a summary in the background")
            try Data("x".utf8).write(to: try #require(made.launcher.requests.last).workingDirectory.appendingPathComponent("summary.md"))
            made.launcher.processes.last?.emit(claudeResultLine("Written."))
            made.launcher.processes.last?.exit(0)
            #expect(await made.harness.events.waitUntil { $0.last == .state(.idle) })
            #expect(made.harness.events.spoken.last == "Done: write a summary. Written. There’s the file “summary.md”: say “open it” to see it.")
            await made.harness.run("open it")
            #expect(made.home.shown.current == ["open summary.md"])
        }
    }

    // MARK: - An undo that is stopped

    @Test("«Ferma» during an undo: what is back stays back, and the next «annulla» does the rest")
    func undoStopped() async throws {
        let entered = Latch()
        let isFirst = Locked(true)
        let made = try Made(undo: { record, isCancelled in
            var steps = 0
            let holds = isFirst.current
            isFirst.withLock { $0 = false }
            return FolderWork.undo(&record, isCancelled: {
                steps += 1
                // After the first file the owner speaks.
                if holds, steps == 2 {
                    entered.signal()
                    while !isCancelled() { usleep(500) }
                }
                return isCancelled()
            }, trash: { try FileManager.default.removeItem(at: $0) })
        })
        _ = try await made.ended("riordina i download", claudePlanLine([("a.pdf", "T/a.pdf"), ("b.jpg", "T/b.jpg"), ("c.txt", "T/c.txt")]))
        let turn = Task { await made.harness.session.handle(utterance: "annulla") }
        await entered.wait()
        await made.harness.session.handle(utterance: "ferma")
        await turn.value
        #expect(made.harness.events.spoken.contains("Mi sono fermato. Un elemento è tornato al suo posto. Di' «annulla» per il resto."))
        #expect(made.home.files == ["downloads/T/a.pdf", "downloads/T/b.jpg", "downloads/c.txt"])

        await made.harness.run("annulla")
        #expect(made.harness.events.spoken.last == "Fatto: ho rimesso tutto com'era.")
        #expect(made.home.files == ["downloads/a.pdf", "downloads/b.jpg", "downloads/c.txt"])
        #expect(made.harness.actor.performed.isEmpty)
    }
}
