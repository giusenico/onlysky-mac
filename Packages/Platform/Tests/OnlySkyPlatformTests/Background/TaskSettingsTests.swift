// What the owner wants left alone is named in the settings of the task: `ps` shows the arguments of every program to every account on the Mac, so the names
// go in a file that only the owner can read, and that does not outlive the task.
import Darwin
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("The names of what a task leaves alone")
struct TaskSettingsTests {
    private static let leaving = FolderExceptions(paths: [["Cartelle cliniche"]], endings: ["pdf"])

    private static func settings(_ request: ProcessLaunchRequest) -> [String] {
        request.arguments.indices.dropLast().filter { request.arguments[$0] == "--settings" }.map { request.arguments[$0 + 1] }
    }

    private static func mode(_ path: String) -> Int? { (try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int }

    @Test("they are in no argument and no variable, but in a file of the owner's alone, there as long as the task runs")
    func file() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.initEvent], exitCode: nil))
        let runner = makeRunner(launcher, tasksRoot: root)
        let updates = Task { await collectUpdates(runner.run(task: "riordina", in: root.deletingLastPathComponent(), leaving: Self.leaving)) }
        while launcher.processes.isEmpty { await Task.yield() }
        let request = try #require(launcher.requests.first)
        #expect(!(request.arguments + request.environment.values).contains { $0.contains("cliniche") || $0.contains("*.pdf") })
        #expect(String(decoding: try #require(request.standardInput), as: UTF8.self).contains("Cartelle cliniche"))
        let paths = Self.settings(request), path = try #require(paths.first)
        #expect(paths.count == 1 && path.hasPrefix(root.deletingLastPathComponent().path + "/"))
        let text = try String(contentsOfFile: path, encoding: .utf8)
        #expect(text == ReaderReach.settings(leaving: Self.leaving) && text.contains("Read(./Cartelle cliniche/**)") && text.contains("Read(~/.*)"))
        #expect(Self.mode(path) == 0o600 && Self.mode((path as NSString).deletingLastPathComponent) == 0o700)
        // Nothing else of the invocation is another.
        #expect(request.arguments.map { $0 == path ? ReaderReach.settings() : $0 } == ClaudeCodeInvocation.folderArguments())
        launcher.processes.first?.exit(1)
        _ = await updates.value
        while runner.activeCount > 0 { await Task.yield() }
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test("with no way to write the file nothing is started: never without the refusals, never with the names")
    func failure() async throws {
        let root = makeTasksRoot(), base = root.deletingLastPathComponent()
        defer { removeTasksRoot(root) }
        try Data().write(to: base)
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.success("ok")]))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "riordina", in: base, leaving: Self.leaving))
        #expect(launcher.requests.isEmpty && updates.map(\.kind) == [.failed])
    }

    @Test("not started: the file does not stay")
    func notStarted() async throws {
        let root = makeTasksRoot(), base = root.deletingLastPathComponent()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(failure: LaunchFailure())
        _ = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "riordina", in: base, leaving: Self.leaving))
        let path = try #require(launcher.requests.first.flatMap { Self.settings($0).first })
        #expect(path.hasPrefix(base.path + "/") && !FileManager.default.fileExists(atPath: path))
    }

    @Test("left by a crash it goes at the next start; that of an OnlySky still running stays")
    func swept() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [StreamLine.initEvent], exitCode: nil))
        let runner = makeRunner(launcher, tasksRoot: root)
        let updates = Task { await collectUpdates(runner.run(task: "riordina", in: root.deletingLastPathComponent(), leaving: Self.leaving)) }
        while launcher.processes.isEmpty { await Task.yield() }
        let mine = URL(fileURLWithPath: try #require(launcher.requests.first.flatMap { Self.settings($0).first }))
        // Of a process that has ended, and of one that nobody can be.
        let gone = Process()
        gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try gone.run()
        gone.waitUntilExit()
        let folder = mine.deletingLastPathComponent()
        let left = ["\(gone.processIdentifier)-a.json", "x.json"].map { folder.appendingPathComponent($0) }
        for file in left { try Data("{}".utf8).write(to: file) }
        _ = makeRunner(FakeLauncher(), tasksRoot: root)
        #expect(!left.contains { FileManager.default.fileExists(atPath: $0.path) } && FileManager.default.fileExists(atPath: mine.path))
        launcher.processes.first?.exit(1)
        _ = await updates.value
    }
}
