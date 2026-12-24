// `onlysky run`'s turn, driven by `CommandLineTurn`: it prints until the turn (and a background task it
// started) is over, stops the session (killing the task's process group) on an interrupt before
// returning, and returns a non-zero code when the turn or the background task failed. Interrupts come
// from an injected stream: no real signal is ever sent.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Command-line turn")
struct CommandLineTurnTests {
    static let request = "in background riordina i download"

    private func backgroundHarness(_ launcher: TestLauncher, root: URL, mode: ExecutionMode = .act) -> Harness {
        Harness(mode: mode, escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: root)), collectsEvents: false)
    }

    private func run(
        _ utterance: String, on harness: Harness, mode: ExecutionMode, interrupts: AsyncStream<Void>, lines: Locked<[String]>,
        children: ChildProcessGroups = .none
    ) async -> Int32 {
        await CommandLineTurn.run(utterance, on: harness.session, mode: mode, interrupts: interrupts, children: children) { line in
            lines.withLock { $0.append(line) }
        }
    }

    /// One fake child group (4242), alive for its first `aliveChecks` probes; records when it was listed.
    private final class FakeGroups: @unchecked Sendable {
        let listedWhileTaskRan = Locked<[Bool]>([])
        let probes = Locked(0)
        let aliveChecks: Int

        init(aliveChecks: Int) {
            self.aliveChecks = aliveChecks
        }

        func groups(for session: Session) -> ChildProcessGroups {
            ChildProcessGroups(
                list: { [weak session] in
                    self.listedWhileTaskRan.withLock { $0.append(session?.hasBackgroundTask ?? false) }
                    return [4242]
                },
                isAlive: { group in
                    guard group == 4242 else { return false }
                    return self.probes.withLock { count in
                        count += 1
                        return count <= self.aliveChecks
                    }
                }
            )
        }
    }

    private func interruptBackground(_ groups: FakeGroups) async throws -> (code: Int32, harness: Harness, process: TestProcess) {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        let (interrupts, signal) = AsyncStream.makeStream(of: Void.self)
        let children = groups.groups(for: harness.session)
        let running = Task { await run(Self.request, on: harness, mode: .act, interrupts: interrupts, lines: Locked([]), children: children) }
        #expect(await eventually { launcher.processes.count == 1 && harness.session.state == .background })
        let process = try #require(launcher.processes.first)
        signal.yield()
        return (await running.value, harness, process)
    }

    @Test("After an interrupt the command waits for the child process groups (listed before the stop) to end")
    func interruptWaitsForProcessGroups() async throws {
        let groups = FakeGroups(aliveChecks: 3)
        let (code, harness, process) = try await interruptBackground(groups)

        #expect(code == CommandLineTurn.interruptedExitCode)
        #expect(process.terminateCount == 1)
        #expect(groups.listedWhileTaskRan.current == [true])
        #expect(groups.probes.current == 4)
        let waited = harness.sleeps.current.reduce(0, +)
        #expect(waited > 0 && waited < 6_000)
    }

    @Test("A group that never ends is waited for up to the runner's SIGKILL fallback plus one second, then the command returns")
    func interruptWaitIsBounded() async throws {
        let groups = FakeGroups(aliveChecks: .max)
        let (code, harness, _) = try await interruptBackground(groups)

        #expect(code == CommandLineTurn.interruptedExitCode)
        #expect(CommandLineTurn.processGroupGraceSeconds == 6)
        let waited = harness.sleeps.current.reduce(0, +)
        #expect(waited >= 6_000 && waited <= 6_200)
    }

    @Test("Without an interrupt the child groups are neither listed nor waited for")
    func noInterruptNoWait() async {
        let groups = FakeGroups(aliveChecks: .max)
        let harness = Harness(collectsEvents: false)
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let code = await run("scorri giù", on: harness, mode: .dryRun, interrupts: interrupts, lines: Locked([]), children: groups.groups(for: harness.session))

        #expect(code == 0)
        #expect(groups.listedWhileTaskRan.current.isEmpty)
        #expect(groups.probes.current == 0)
    }

    @Test("An instant turn prints its lines and returns 0")
    func instantTurn() async {
        let harness = Harness(collectsEvents: false)
        let lines = Locked<[String]>([])
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let code = await run("scorri giù", on: harness, mode: .dryRun, interrupts: interrupts, lines: lines)

        #expect(code == 0)
        #expect(lines.current.contains("farei (Guida): scorro giù di 3"))
        #expect(lines.current.last?.hasPrefix("fine turno") == true)
    }

    @Test("A turn that fails returns 1")
    func failedTurn() async {
        let harness = Harness(mode: .act, collectsEvents: false)
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let code = await run(Sample.modelUtterance, on: harness, mode: .act, interrupts: interrupts, lines: Locked([]))

        #expect(code == 1)
    }

    @Test("A background task started by the turn is waited for: its result is printed and 0 returned")
    func waitsForBackgroundResult() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        let lines = Locked<[String]>([])
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let running = Task { await run(Self.request, on: harness, mode: .act, interrupts: interrupts, lines: lines) }

        #expect(await eventually { launcher.processes.count == 1 && harness.session.state == .background })
        let process = try #require(launcher.processes.first)
        process.emit(claudeResultLine("Ho riordinato 12 file."))
        process.exit(0)

        #expect(await running.value == 0)
        #expect(lines.current.contains { $0.contains("Ho riordinato 12 file.") })
        #expect(process.terminateCount == 0)
    }

    @Test("A background task that fails makes the command return 1")
    func backgroundFailureReturnsOne() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let running = Task { await run(Self.request, on: harness, mode: .act, interrupts: interrupts, lines: Locked([])) }

        #expect(await eventually { launcher.processes.count == 1 && harness.session.state == .background })
        let process = try #require(launcher.processes.first)
        process.emit(claudeErrorLine("permesso negato"))
        process.exit(1)

        #expect(await running.value == 1)
    }

    @Test("An interrupt during the background wait stops the session: the process is terminated before the command returns")
    func interruptKillsTaskBeforeReturning() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = backgroundHarness(launcher, root: root)
        let (interrupts, signal) = AsyncStream.makeStream(of: Void.self)
        let returned = Locked(false)
        let running = Task {
            let code = await run(Self.request, on: harness, mode: .act, interrupts: interrupts, lines: Locked([]))
            returned.withLock { $0 = true }
            return code
        }

        #expect(await eventually { launcher.processes.count == 1 && harness.session.state == .background })
        let process = try #require(launcher.processes.first)
        signal.yield()
        let stoppedByInterrupt = await eventually { returned.current }
        #expect(stoppedByInterrupt)
        if !stoppedByInterrupt { process.exit(0) }   // unblock so the test fails instead of hanging
        let code = await running.value

        #expect(code == CommandLineTurn.interruptedExitCode)
        #expect(process.terminateCount == 1)
        #expect(!harness.session.hasBackgroundTask)
    }

    @Test("An interrupt during a running turn stops it and returns the interrupted code")
    func interruptDuringTurn() async {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(mode: .act, actor: actor, collectsEvents: false)
        let (interrupts, signal) = AsyncStream.makeStream(of: Void.self)
        let returned = Locked(false)
        let running = Task {
            let code = await run("scorri giù", on: harness, mode: .act, interrupts: interrupts, lines: Locked([]))
            returned.withLock { $0 = true }
            return code
        }
        await actor.entered.wait()
        signal.yield()
        let stoppedByInterrupt = await eventually { returned.current }
        #expect(stoppedByInterrupt)
        if !stoppedByInterrupt { actor.release?.signal() }   // unblock so the test fails instead of hanging

        #expect(await running.value == CommandLineTurn.interruptedExitCode)
    }
}
