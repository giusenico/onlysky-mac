// The monthly spend cap: a ledger per calendar month, fed by each turn's cost meter delta
// (executor, decider and planner share the meter), a one-time warning at 80%, and at 100% the model routes
// refused while instant commands and label clicks keep working. Temporary folders, fixed calendar.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Monthly spend cap")
struct MonthlySpendTests {
    static let december = utcDate(2026, 12, 15)

    private func spendingHarness(
        _ directory: URL, clock: Locked<Date>, usd: Double, cap: Double? = nil, lines: [String] = ["done"]
    ) -> (Harness, SpendingExecutor) {
        let meter = CostMeter()
        let executor = SpendingExecutor(meter: meter, usd: usd, lines: lines)
        let harness = Harness(
            mode: .act, executor: executor, costMeter: meter, clock: clock,
            monthlyLedger: testLedger(directory, clock: clock), monthlyCapUSD: cap
        )
        return (harness, executor)
    }

    @Test("Spend accumulates across sessions (one file per month, shared by every session)")
    func accumulatesAcrossSessions() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let (first, _) = spendingHarness(directory, clock: clock, usd: 0.30)
        let (second, _) = spendingHarness(directory, clock: clock, usd: 0.20)
        await first.run(Sample.modelUtterance)
        await second.run(Sample.modelUtterance)

        let spend = first.session.monthlySpend
        #expect(spend?.month == "2026-12")
        #expect(same(spend?.spentUSD, 0.50))
        #expect(spend?.capUSD == MonthlySpend.defaultCapUSD)
        #expect(spend?.unreadable == nil)
        #expect(same(second.session.monthlySpend?.spentUSD, 0.50))
        #expect(MonthlySpend.defaultCapUSD == 100)
    }

    @Test("A new month starts from zero; the previous month's file is kept")
    func monthRollover() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 11, 30, hour: 23))
        let (harness, _) = spendingHarness(directory, clock: clock, usd: 0.40)
        await harness.run(Sample.modelUtterance, advancingAfter: 0)
        #expect(same(harness.session.monthlySpend?.spentUSD, 0.40))

        clock.withLock { $0 = utcDate(2026, 12, 1, hour: 1) }
        #expect(harness.session.monthlySpend?.month == "2026-12")
        #expect(harness.session.monthlySpend?.spentUSD == 0)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("2026-11.json").path))
    }

    @Test("At 80% of the cap one visible and spoken warning, once per month (also across sessions)")
    func warningOnceAt80() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let meter = CostMeter()
        let executor = SpendingExecutor(meter: meter, usd: 0.30)
        let harness = Harness(
            mode: .act, executor: executor, limits: RunLimits(maxUSD: 5), costMeter: meter, clock: clock,
            monthlyLedger: testLedger(directory, clock: clock), monthlyCapUSD: 1
        )
        await harness.run(Sample.modelUtterance)   // 0.30
        await harness.run(Sample.modelUtterance)   // 0.60
        #expect(!harness.events.spoken.contains { $0.contains("80%") })
        await harness.run(Sample.modelUtterance)   // 0.90 → warning
        await harness.run(Sample.modelUtterance)   // 1.20 → no second warning
        let warnings = harness.events.spoken.filter { $0.contains("80%") }
        #expect(warnings == [Messages.monthlyWarning(spentUSD: 0.90, capUSD: 1)])
        #expect(await eventually { harness.speaker.spoken.filter { $0.contains("80%") }.count == 1 })

        let (other, _) = spendingHarness(directory, clock: clock, usd: 0.01, cap: 1)
        await other.run("scorri giù")
        #expect(!other.events.spoken.contains { $0.contains("80%") })
    }

    @Test("At 100% the executor and the planner are refused with a readable message; instant commands still work")
    func capReachedRefusesModelRoutes() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let ledger = testLedger(directory, clock: clock)
        _ = ledger.add(1.00, capUSD: 1)
        let (harness, executor) = spendingHarness(directory, clock: clock, usd: 0.10, cap: 1)

        await harness.run(Sample.modelUtterance)
        #expect(executor.requests == 0)
        #expect(harness.events.failures == [Messages.monthlyCapReached(spentUSD: 1.00, capUSD: 1)])
        #expect(Messages.monthlyCapReached(spentUSD: 1.00, capUSD: 1).contains("tetto mensile"))

        await harness.run("scorri giù")
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(same(harness.session.monthlySpend?.spentUSD, 1.00))

        let planner = FakePlanner([.capture])
        let planning = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            clock: clock, monthlyLedger: testLedger(directory, clock: clock), monthlyCapUSD: 1
        )
        await planning.run(Sample.modelUtterance)
        #expect(planning.events.routes == [.planner])
        #expect(planner.runs.isEmpty)
        #expect(planning.events.failures == [Messages.monthlyCapReached(spentUSD: 1.00, capUSD: 1)])
    }

    @Test("The running turn's spend counts before it is written: an executor `escalate` over the cap does not start the planner")
    func pendingSpendCounts() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        _ = testLedger(directory, clock: clock).add(0.95, capUSD: 1)
        let meter = CostMeter()
        let planner = FakePlanner([.capture])
        let harness = Harness(
            mode: .act, executor: SpendingExecutor(meter: meter, usd: 0.10, lines: ["escalate"]),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            costMeter: meter, clock: clock, monthlyLedger: testLedger(directory, clock: clock), monthlyCapUSD: 1
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.executor])
        #expect(planner.runs.isEmpty)
        #expect(harness.events.failures == [Messages.monthlyCapReached(spentUSD: 1.05, capUSD: 1)])
        #expect(same(harness.session.monthlySpend?.spentUSD, 1.05))
    }

    @Test("At 100% the decider is not asked: a label click that it would score needs confirmation instead")
    func capReachedScorerUnavailable() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        _ = testLedger(directory, clock: clock).add(2.00, capUSD: 1)
        let scorer = FakeScorer(risk: 0.0)
        let harness = Harness(mode: .act, scorer: scorer, clock: clock, monthlyLedger: testLedger(directory, clock: clock), monthlyCapUSD: 1)
        await harness.run("clicca Salva")

        #expect(scorer.received.isEmpty)
        #expect(harness.confirmer.asked.map(\.reason) == ["controllo del rischio non disponibile"])
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("A corrupted ledger is not reset: model routes are refused with a readable message, the file is kept")
    func corruptedLedger() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("2026-12.json")
        try Data("{ non è json".utf8).write(to: file)
        let clock = Locked(Self.december)
        let (harness, executor) = spendingHarness(directory, clock: clock, usd: 0.10)

        let unreadable = try #require(harness.session.monthlySpend?.unreadable)
        #expect(unreadable.contains("2026-12.json"))
        await harness.run(Sample.modelUtterance)
        #expect(executor.requests == 0)
        #expect(harness.events.failures.first?.contains("registro della spesa mensile") == true)
        await harness.run("scorri giù")
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(try String(contentsOf: file, encoding: .utf8) == "{ non è json")
    }

    @Test("A ledger that could not be written is tried again before the next request: the first one after the disk is freed goes through")
    func writeHeals() async throws {
        // A folder that cannot be made, for now.
        let parent = makeUsageDirectory()
        defer { removeUsageDirectory(parent) }
        let directory = parent.appendingPathComponent("ledger")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path) }
        let clock = Locked(Self.december)
        let (harness, executor) = spendingHarness(directory, clock: clock, usd: 0.30)
        await harness.run(Sample.modelUtterance)
        #expect(harness.session.monthlyRefusal() != nil && executor.requests == 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
        #expect(harness.session.monthlyRefusal() == nil)
        #expect(same(testLedger(directory, clock: clock).spend(capUSD: 100).spentUSD, 0.30))
    }

    @Test("Concurrent writers in one process (two ledgers, two sessions) lose no spend")
    func concurrentWriters() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let first = testLedger(directory, clock: clock)
        let second = testLedger(directory, clock: clock)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<100 {
                let ledger = index.isMultiple(of: 2) ? first : second
                group.addTask { _ = ledger.add(0.01, capUSD: 100) }
            }
        }
        #expect(same(first.spend(capUSD: 100).spentUSD, 1.00))

        let (one, _) = spendingHarness(directory, clock: clock, usd: 0.25)
        let (two, _) = spendingHarness(directory, clock: clock, usd: 0.25)
        async let a: Void = one.run(Sample.modelUtterance)
        async let b: Void = two.run(Sample.modelUtterance)
        _ = await (a, b)
        #expect(same(one.session.monthlySpend?.spentUSD, 1.50))
    }

    @Test("Files are private: directory 0700, month file 0600, no temporary files left")
    func filePermissions() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let (harness, _) = spendingHarness(directory, clock: clock, usd: 0.10)
        await harness.run(Sample.modelUtterance)

        let manager = FileManager.default
        let directoryMode = try manager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int
        let fileMode = try manager.attributesOfItem(atPath: directory.appendingPathComponent("2026-12.json").path)[.posixPermissions] as? Int
        #expect(directoryMode == 0o700)
        #expect(fileMode == 0o600)
        let names = try manager.contentsOfDirectory(atPath: directory.path).filter { !$0.hasPrefix(".lock") }
        #expect(names == ["2026-12.json"])
    }

    @Test("Dry-run without a key makes no request and records nothing")
    func dryRunWithoutKeyRecordsNothing() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let harness = Harness(clock: clock, monthlyLedger: testLedger(directory, clock: clock))
        await harness.run(Sample.modelUtterance)
        await harness.run("scorri giù")

        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("2026-12.json").path))
        #expect(harness.session.monthlySpend?.spentUSD == 0)
    }

    @Test("Without a ledger (tests, custom compositions) there is no monthly figure")
    func noLedger() {
        #expect(Harness().session.monthlySpend == nil)
    }
}
