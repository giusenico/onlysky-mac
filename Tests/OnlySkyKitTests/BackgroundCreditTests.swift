// L10: a background task whose Claude Code bills an API key (its init line reports `apiKeySource`) is
// cancelled at once with one message; the runner's budget flag is 10 $. L8: a background result arriving
// while the microphone is open is shown, not spoken.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Background tasks: credit and the open microphone")
struct BackgroundCreditTests {
    static let request = "in background riordina i download"
    static let apiKeyInit = #"{"type":"system","subtype":"init","session_id":"s1","apiKeySource":"ANTHROPIC_API_KEY"}"#
    static let planInit = #"{"type":"system","subtype":"init","session_id":"s1","apiKeySource":"none"}"#

    private func harness(_ launcher: TestLauncher, root: URL, transcriber: FakeTranscriber = FakeTranscriber()) -> Harness {
        Harness(mode: .act, transcriber: transcriber, escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: root)))
    }

    @Test("API-key billing reported → task cancelled, process terminated, the message once (shown and spoken)")
    func apiKeyBillingCancels() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = harness(launcher, root: root)
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)
        process.emit(Self.apiKeyInit)

        #expect(await eventually { process.terminateCount >= 1 })
        #expect(await eventually { harness.session.state == .idle && !harness.session.hasBackgroundTask })
        process.emit(claudeResultLine("fatto"))     // anything after it is ignored
        process.exit(0)
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.events.spoken.filter { $0 == Messages.backgroundUsesAPICredit }.count == 1)
        #expect(await eventually { harness.speaker.spoken.contains(Messages.backgroundUsesAPICredit) })
        #expect(!harness.events.spoken.contains { $0.contains("fatto") })
        #expect(Messages.backgroundUsesAPICredit.hasPrefix("Il tuo Claude Code sta usando credito API invece dell'abbonamento"))
    }

    @Test("Plan login (apiKeySource none) → the task runs and reports normally")
    func planLoginRuns() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = harness(launcher, root: root)
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)
        process.emit(Self.planInit)
        process.emit(claudeResultLine("Download riordinati."))
        process.exit(0)

        #expect(await eventually { harness.session.state == .idle })
        // The state flips before the event log's consumer records the report: wait for it (bounded).
        #expect(await eventually { harness.events.spoken.contains { $0.contains("Download riordinati.") } })
        #expect(process.terminateCount == 0)
        #expect(!harness.events.spoken.contains(Messages.backgroundUsesAPICredit))
    }

    @Test("The task's budget reached (error_max_budget_usd) → the runner's message relayed with its text intact")
    func budgetLimitRelayed() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = harness(launcher, root: root)
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)
        process.emit(Self.planInit)
        process.emit(#"{"type":"result","subtype":"error_max_budget_usd","is_error":true,"session_id":"s1","total_cost_usd":10.02}"#)
        process.exit(1)

        let budget = "Claude Code si è fermato: raggiunto il limite di spesa del compito."
        #expect(await eventually { harness.events.spoken.contains(Messages.backgroundFailed("riordina i download", budget)) })
        #expect(Messages.backgroundFailed("riordina i download", budget).hasSuffix(budget))
        #expect(harness.events.spoken.filter { $0.contains(budget) }.count == 1)
    }

    @Test("The live runner asks Claude Code for a 10 $ budget")
    func runnerBudget() async throws {
        #expect(LiveComposition.backgroundBudgetUSD == 10.0)
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let runner = LiveComposition.makeBackgroundRunner(
            locator: { URL(fileURLWithPath: "/Users/test/.local/bin/claude") }, tasksRoot: root, launcher: launcher,
            environment: ["HOME": "/Users/test", "PATH": "/usr/bin:/bin"]
        )
        let updates = runner.run(task: "riordina i download")
        var iterator = updates.makeAsyncIterator()
        _ = await iterator.next()
        let arguments = try #require(launcher.requests.first?.arguments)
        let flag = try #require(arguments.firstIndex(of: "--max-budget-usd"))
        #expect(Double(arguments[flag + 1]) == 10.0)
        launcher.processes.first?.exit(0)
    }

    @Test("A background result while the microphone is open: shown, never spoken (now or later)")
    func resultWhileListening() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = harness(launcher, root: root)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        await harness.run(Self.request)
        let process = try #require(launcher.processes.first)
        #expect(await eventually { harness.speaker.spoken.count == 1 })   // «Avvio in background…»

        harness.input.send(.talkDown)
        #expect(await eventually { harness.session.state == .listening })
        process.emit(claudeResultLine("Download riordinati."))
        process.exit(0)
        #expect(await harness.events.waitUntil { events in events.contains { if case .spoke(let text) = $0 { return text.contains("riordinati") } else { return false } } })
        harness.input.send(.talkCancelled)
        try await Task.sleep(for: .milliseconds(100))

        #expect(!harness.speaker.spoken.contains { $0.contains("riordinati") })
    }
}
