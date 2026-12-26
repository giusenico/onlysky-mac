// Per-run caps: time, spend (from the cost meter's delta).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Run limits")
struct LimitsTests {
    @Test("The number of actions has no cap of its own: 150 of them all run")
    func noStepsCap() async {
        let executor = FakeExecutor(lines: Array(repeating: "scroll down 1", count: 150))
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.count == 150)
        #expect(!harness.events.spoken.contains { $0.contains("per un compito") })
        #expect(harness.journal.records.first?.actions.count == 150)
        #expect(harness.journal.records.first?.error == nil)
    }

    @Test("Spend comes from the cost meter delta of this turn: an expensive model reply stops before acting")
    func spendCap() async {
        let meter = CostMeter()
        // Spend before the turn does not count against it.
        meter.record(Usage(model: "claude-haiku-5-5", inputTokens: 2_000_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0))
        let expensive = Usage(model: "claude-haiku-5-5", inputTokens: 1_000_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)
        let executor = FakeExecutor([[.usage(expensive), .text("press #3")]], costMeter: meter)
        let harness = Harness(mode: .act, executor: executor, limits: RunLimits(maxUSD: 0.10), costMeter: meter)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.spoken.contains { $0.contains("spesa") })
        let cost = harness.journal.records.first?.costUSD ?? 0
        #expect(abs(cost - Pricing.usd(for: expensive)) < 1e-9)
    }

    @Test("A stale target with the turn's spend already at the cap → no re-plan request, the limit message")
    func noReplanAtSpendCap() async {
        let meter = CostMeter()
        let usage = Usage(model: "claude-haiku-5-5", inputTokens: 100_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)
        // Exactly at the cap: the press itself may run (not over it), but no further request may go out.
        let limits = RunLimits(maxUSD: Pricing.usd(for: usage))
        let executor = FakeExecutor([[.usage(usage), .text("press #3")]], costMeter: meter)
        let actor = FakeActor { _, _ in .staleTarget }
        let harness = Harness(mode: .act, actor: actor, executor: executor, limits: limits, costMeter: meter)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3)])
        #expect(executor.calls == 1)
        // The stale press performed nothing.
        #expect(harness.events.spoken.last == Messages.limit(.spend, limits, performed: 0))
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Spend before the turn does not count")
    func earlierSpendIgnored() async {
        let meter = CostMeter()
        meter.record(Usage(model: "claude-haiku-5-5", inputTokens: 2_000_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0))
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #3"]), limits: RunLimits(maxUSD: 0.10), costMeter: meter)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.journal.records.first?.costUSD == 0)
    }

    @Test("Time cap: an action after 300 s, the default, does not run")
    func timeCap() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        // The first action takes 301 s of session time.
        let actor = FakeActor { _, _ in
            clock.withLock { $0 = $0.addingTimeInterval(301) }
            return .ok
        }
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #3", "press #4"]), clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3)])
        #expect(harness.events.spoken.contains { $0.contains("per un compito è finito (5 minuti)") })
    }
}
