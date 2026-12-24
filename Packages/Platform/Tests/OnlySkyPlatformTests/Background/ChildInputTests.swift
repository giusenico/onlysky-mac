// What a child gets on its standard input. These tests start `/bin/cat`, `/bin/sleep` and `/usr/bin/true`, nothing else.
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("System launcher: the child's standard input", .timeLimit(.minutes(1)))
struct ChildInputTests {
    /// Several times what a pipe holds (64 KB): the writer has to wait for a reader.
    private static let long = (0..<4000).map { "riga \($0) è fatta di una cinquantina di caratteri circa" }.joined(separator: "\n")

    private func launch(_ path: String, _ arguments: [String] = [], input: Data?) throws -> any LaunchedProcess {
        try SystemProcessLauncher().launch(ProcessLaunchRequest(
            executable: URL(fileURLWithPath: path), arguments: arguments, environment: [:],
            workingDirectory: URL(fileURLWithPath: "/"), standardInput: input
        ))
    }

    private func output(of child: any LaunchedProcess) async -> String {
        var lines: [String] = []
        for await line in child.lines { lines.append(line) }
        return lines.joined(separator: "\n")
    }

    /// `cat` ends only when nobody holds the write end any more: not OnlySky, not `cat` itself.
    @Test("the whole text arrives, then its end", arguments: ["ciao, è tutto qui", long])
    func text(_ text: String) async throws {
        let child = try launch("/bin/cat", input: Data(text.utf8))
        #expect(await output(of: child) == text)
        #expect(await child.waitForExit() == 0)
    }

    @Test("no text, or an empty one: the input is empty, not left open", arguments: [nil, Data()])
    func nothing(_ input: Data?) async throws {
        let child = try launch("/bin/cat", input: input)
        #expect(await output(of: child).isEmpty)
        #expect(await child.waitForExit() == 0)
    }

    /// Without `F_SETNOSIGPIPE` the signal ends the whole test process here.
    @Test("a child that exits without reading does not take OnlySky with it")
    func exitsWithoutReading() async throws {
        let descriptors = Self.openDescriptors()
        for _ in 0..<20 {
            let child = try launch("/usr/bin/true", input: Data(Self.long.utf8))
            #expect(await child.waitForExit() == 0)
            #expect(await output(of: child).isEmpty)
        }
        // The write ends are closed too (other tests open a few files of their own meanwhile).
        #expect(await eventually { Self.openDescriptors() < descriptors + 20 })
    }

    @Test("a child that never reads holds nobody up, and can be ended")
    func neverReads() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let child = try launch("/bin/sleep", ["30"], input: Data(Self.long.utf8))
        #expect(ProcessInfo.processInfo.systemUptime - started < 5)
        child.terminate()
        #expect(await child.waitForExit() == 128 + SIGTERM)
    }

    private static func openDescriptors() -> Int {
        (0..<getdtablesize()).reduce(0) { $0 + (fcntl($1, F_GETFD) == -1 ? 0 : 1) }
    }
}
