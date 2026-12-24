import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("Claude Code background runner (fake launcher only)")
struct ClaudeCodeRunnerTests {
    @Test("a run: started (task folder), progress, finished; one launch of the located binary, no shell")
    func happyPath() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [
            StreamLine.initEvent,
            StreamLine.assistantText("Leggo la pagina."),
            StreamLine.assistantToolUse("WebFetch"),
            StreamLine.toolResult,
            StreamLine.success("Ho salvato il riassunto in riassunto.md."),
        ], exitCode: 0))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "riassumi la pagina"))

        let request = try #require(launcher.requests.first)
        #expect(launcher.requests.count == 1)
        #expect(request.executable == fakeClaude)
        #expect(request.arguments == ClaudeCodeInvocation.arguments())
        #expect(updates == [
            .init(kind: .started, text: request.workingDirectory.path),
            .init(kind: .progress, text: "Leggo la pagina."),
            .init(kind: .progress, text: "Uso lo strumento WebFetch"),
            .init(kind: .finished, text: "Ho salvato il riassunto in riassunto.md."),
        ])
    }

    @Test("the owner's words reach Claude Code on its standard input, never as an argument or a variable, which `ps` shows to every account")
    func taskOnStandardInput() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("ok")]))
        _ = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "scrivi al dottor Bianchi"))
        let request = try #require(launcher.requests.first)
        #expect(!request.arguments.contains { $0.contains("Bianchi") })
        #expect(!request.environment.values.contains { $0.contains("Bianchi") })
        let input = String(decoding: try #require(request.standardInput), as: UTF8.self)
        #expect(input.contains("<task>\nscrivi al dottor Bianchi\n</task>"))
    }

    @Test("the runner passes its budget to --max-budget-usd; an API-key credential source reaches the stream")
    func budgetAndCredentialSource() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let initLine = #"{"type":"system","subtype":"init","session_id":"s1","apiKeySource":"ANTHROPIC_API_KEY"}"#
        let launcher = FakeLauncher(ProcessScript(lines: [initLine, StreamLine.success("ok")], exitCode: 0))
        let runner = ClaudeCodeRunner(
            locator: { fakeClaude }, tasksRoot: root, launcher: launcher, environment: safeEnvironment,
            maxBudgetUSD: 5, sleep: neverSleep
        )
        let updates = await collectUpdates(runner.run(task: "x"))
        let request = try #require(launcher.requests.first)
        let index = try #require(request.arguments.firstIndex(of: "--max-budget-usd"))
        #expect(request.arguments[index + 1] == "5.00")
        #expect(updates.map(\.kind) == [.started, .progress, .finished])
        #expect(updates.compactMap(\.apiKeySource) == ["ANTHROPIC_API_KEY"])
        #expect(ClaudeCodeRunner.defaultMaxBudgetUSD == 2.0)
    }

    @Test("the child environment has no *_API_KEY, *_TOKEN, ANTHROPIC_* or CLAUDE_*_KEY variable")
    func environmentWithoutKeys() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("ok")]))
        let parent = safeEnvironment.merging([
            "ANTHROPIC_API_KEY": "sk-ant-api03-secret", "OPENAI_API_KEY": "secret", "GITHUB_TOKEN": "secret",
            "CLAUDE_CODE_OAUTH_TOKEN": "secret", "CLAUDE_SESSION_KEY": "secret", "LC_SECRET_TOKEN": "secret",
        ]) { _, new in new }
        _ = await collectUpdates(makeRunner(launcher, tasksRoot: root, environment: parent).run(task: "x"))
        let environment = try #require(launcher.requests.first?.environment)
        #expect(environment == safeEnvironment)
        for name in environment.keys {
            #expect(!name.hasSuffix("_API_KEY") && !name.hasSuffix("_TOKEN") && !name.hasPrefix("ANTHROPIC_"))
            #expect(!(name.hasPrefix("CLAUDE_") && name.hasSuffix("_KEY")))
        }
    }

    @Test("the working directory is a new folder under tasksRoot, mode 0700; every run gets its own")
    func workingDirectory() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("ok")]))
        let runner = makeRunner(launcher, tasksRoot: root)
        _ = await collectUpdates(runner.run(task: "uno"))
        _ = await collectUpdates(runner.run(task: "due"))

        let directories = launcher.requests.map(\.workingDirectory)
        #expect(directories.count == 2)
        #expect(Set(directories).count == 2)
        for directory in directories {
            #expect(directory.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL)
            #expect(UUID(uuidString: directory.lastPathComponent) != nil)
            var isDirectory: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) && isDirectory.boolValue)
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        }
        let rootAttributes = try FileManager.default.attributesOfItem(atPath: root.path)
        #expect((rootAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    }

    @Test("the default tasks root is ~/Library/Application Support/OnlySky/tasks")
    func defaultRoot() {
        let path = ClaudeCodeRunner.defaultTasksRoot.path
        #expect(path.hasSuffix("/Library/Application Support/OnlySky/tasks"))
        #expect(ClaudeCodeRunner.defaultTimeLimit == 30 * 60)
    }

    @Test("missing claude binary → failed with a readable message; nothing launched, no folder created")
    func missingBinary() async {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher()
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root, binary: nil).run(task: "x"))
        #expect(updates.count == 1)
        #expect(updates.first?.kind == .failed)
        #expect(updates.first?.text.contains("Claude Code") == true)
        #expect(launcher.requests.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test("a launch error → failed")
    func launchFailure() async {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(failure: LaunchFailure())
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "x"))
        #expect(updates.map(\.kind) == [.failed])
    }

    @Test("malformed lines are skipped; the run still finishes")
    func malformedSkipped() async {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [
            "not json", "{", "", "[1]", #"{"type":"assistant","message":42}"#,
            StreamLine.assistantText("Fatto il primo passo."),
            "\u{1B}[31mcolour noise",
            StreamLine.success("Finito."),
        ]))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .progress, .finished])
        #expect(updates.last?.text == "Finito.")
    }

    @Test("exactly one terminal update: lines after the result and the exit status are ignored")
    func singleTerminal() async {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [
            StreamLine.success("Primo."), StreamLine.assistantText("dopo"), StreamLine.success("Secondo."),
        ], exitCode: 1))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .finished])
        #expect(updates.last?.text == "Primo.")
    }

    @Test("exit without a result → failed with the exit status")
    func exitWithoutResult() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.assistantText("Inizio.")], exitCode: 1))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .progress, .failed])
        #expect(try #require(updates.last).text.contains("1"))
    }

    @Test("an error result → failed")
    func errorResult() async {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.successWithError("Not logged in · Please run /login")], exitCode: 1))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .failed])
    }

    @Test("cancel() terminates the child (process group) and ends the stream with failed")
    func cancel() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [], exitCode: nil))
        let runner = makeRunner(launcher, tasksRoot: root)
        var iterator = runner.run(task: "lungo").makeAsyncIterator()
        let started = await iterator.next()
        #expect(started?.kind == .started)

        runner.cancel()
        var rest: [BackgroundTaskUpdate] = []
        while let update = await iterator.next() { rest.append(update) }
        #expect(rest == [.init(kind: .failed, text: "Attività annullata.")])
        let process = try #require(launcher.processes.first)
        #expect(process.terminateCount == 1)
    }

    @Test("cancel() with nothing running does nothing")
    func cancelIdle() {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        makeRunner(FakeLauncher(), tasksRoot: root).cancel()
    }

    @Test("the consumer going away terminates the child")
    func consumerCancelled() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [], exitCode: nil))
        let stream = makeRunner(launcher, tasksRoot: root).run(task: "lungo")
        let consumer = Task { await collectUpdates(stream) }
        #expect(await eventually { launcher.processes.count == 1 })
        consumer.cancel()
        _ = await consumer.value
        let process = try #require(launcher.processes.first)
        #expect(await eventually { process.terminateCount >= 1 })
    }

    @Test("the 30-minute limit (injected clock) terminates the child and fails the run")
    func timeLimit() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.assistantText("Lavoro…")], exitCode: nil))
        let clock = ManualClock()
        let runner = makeRunner(launcher, tasksRoot: root, sleep: clock.sleep)
        var iterator = runner.run(task: "lungo").makeAsyncIterator()
        #expect(await iterator.next()?.kind == .started)
        #expect(await iterator.next()?.kind == .progress)
        #expect(await eventually { clock.requestedDurations == [1800] })

        clock.fire(1800)
        var rest: [BackgroundTaskUpdate] = []
        while let update = await iterator.next() { rest.append(update) }
        #expect(rest.map(\.kind) == [.failed])
        #expect(rest.first?.text.contains("30 minuti") == true)
        #expect(try #require(launcher.processes.first).terminateCount == 1)
    }

    @Test("the watchdog stops when the run ends: a finished run is never failed later")
    func watchdogCancelled() async {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let clock = ManualClock()
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("ok")]))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root, sleep: clock.sleep).run(task: "x"))
        // The child exited: neither the time limit nor the exit grace is still waiting.
        #expect(await eventually { !clock.isWaiting(1800) && !clock.isWaiting(10) })
        clock.fire(1800)
        clock.fire(10)
        #expect(updates.map(\.kind) == [.started, .finished])
        #expect(launcher.processes.first?.terminateCount == 0)
    }

    // MARK: - A child that keeps running after its result

    @Test("result line and no exit, then cancel(): the child is still terminated, once")
    func cancelAfterResult() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("Fatto.")], exitCode: nil))
        let runner = makeRunner(launcher, tasksRoot: root)
        let updates = await collectUpdates(runner.run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .finished])
        let process = try #require(launcher.processes.first)
        #expect(process.terminateCount == 0)

        runner.cancel()
        #expect(await eventually { process.terminateCount == 1 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(process.terminateCount == 1)
    }

    @Test("result line and no exit: after the 10 s grace (injected clock) the child is terminated")
    func graceAfterResult() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let clock = ManualClock()
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("Fatto.")], exitCode: nil))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root, sleep: clock.sleep).run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .finished])
        let process = try #require(launcher.processes.first)
        #expect(await eventually { clock.isWaiting(10) })
        #expect(process.terminateCount == 0)

        clock.fire(10)
        #expect(await eventually { process.terminateCount == 1 })
        #expect(ClaudeCodeRunner.exitGrace == 10)
    }

    @Test("leader exits but stdout stays open: after the 2 s grace the group is signalled and the read end closed; the run leaves active", arguments: [
        [StreamLine.initEvent], [StreamLine.initEvent, StreamLine.success("Fatto.")],
    ])
    func leaderExitWithoutEOF(lines: [String]) async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let clock = ManualClock()
        let launcher = FakeLauncher(ProcessScript(lines: lines, exitCode: nil))
        let runner = makeRunner(launcher, tasksRoot: root, sleep: clock.sleep)
        let collector = Task { await collectUpdates(runner.run(task: "x")) }
        #expect(await eventually { launcher.processes.count == 1 })
        let process = try #require(launcher.processes.first)
        #expect(runner.activeCount == 1)

        process.exitKeepingOutput(0)
        #expect(await eventually { clock.isWaiting(ClaudeCodeRunner.outputGrace) })
        #expect(process.terminateAfterExitCount == 0)
        clock.fire(ClaudeCodeRunner.outputGrace)

        let left = await eventually { runner.activeCount == 0 }
        #expect(left)
        if !left { collector.cancel() } // never hang the suite
        let updates = await collector.value
        #expect(updates.first?.kind == .started)
        #expect(updates.last?.kind == (lines.count == 2 ? .finished : .failed))
        #expect(process.terminateAfterExitCount == 1)
        #expect(ClaudeCodeRunner.outputGrace == 2)
    }

    @Test("normal path: stdout ends, then the leader exits; nothing is signalled, the grace never fires, the run leaves active")
    func normalExitNoSignal() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let clock = ManualClock()
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.initEvent, StreamLine.success("Fatto.")], exitCode: 0))
        let runner = makeRunner(launcher, tasksRoot: root, sleep: clock.sleep)
        let updates = await collectUpdates(runner.run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .finished])
        let process = try #require(launcher.processes.first)
        #expect(await eventually { runner.activeCount == 0 })
        #expect(await eventually { !clock.isWaiting(ClaudeCodeRunner.outputGrace) })
        #expect(process.terminateCount == 0)
        #expect(process.terminateAfterExitCount == 0)
    }

    @Test("result line and no exit: the 30-minute watchdog still terminates the child")
    func watchdogAfterResult() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let clock = ManualClock()
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("Fatto.")], exitCode: nil))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root, sleep: clock.sleep).run(task: "x"))
        #expect(updates.map(\.kind) == [.started, .finished]) // no second terminal update
        let process = try #require(launcher.processes.first)
        #expect(await eventually { clock.isWaiting(1800) })

        clock.fire(1800)
        #expect(await eventually { process.terminateCount == 1 })
    }
}
