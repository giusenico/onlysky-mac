import Foundation
import Testing
@testable import OnlySkyCore

private let t0 = Date(timeIntervalSince1970: 1_000_000)

@Suite("RunLimits and RunBudget")
struct LimitsTests {
    @Test("default limits: 300 s, no spend limit")
    func defaults() {
        let limits = RunLimits()
        #expect(limits.maxSeconds == 300)
        #expect(limits.maxUSD == nil)
        var budget = RunBudget(limits: limits, now: t0)
        budget.recordSpend(50)
        #expect(budget.breach(now: t0) == nil)
        #expect(budget.spentUSD == 50)
    }

    @Test("time: exactly 300 s is fine, beyond breaches")
    func time() {
        let budget = RunBudget(limits: RunLimits(), now: t0)
        #expect(budget.breach(now: t0.addingTimeInterval(299.9)) == nil)
        #expect(budget.breach(now: t0.addingTimeInterval(300)) == nil)
        #expect(budget.breach(now: t0.addingTimeInterval(300.001)) == .time)
    }

    @Test("spend: exactly $0.50 is fine, beyond breaches; spends accumulate")
    func spend() {
        var budget = RunBudget(limits: RunLimits(maxUSD: 0.50), now: t0)
        budget.recordSpend(0.25)
        budget.recordSpend(0.25)
        #expect(budget.breach(now: t0) == nil)
        #expect(abs(budget.spentUSD - 0.50) < 1e-12)
        budget.recordSpend(0.0001)
        #expect(budget.breach(now: t0) == .spend)
    }

    @Test("many small spends that add up to the limit do not breach through rounding")
    func spendRounding() {
        var budget = RunBudget(limits: RunLimits(maxUSD: 0.50), now: t0)
        for _ in 0..<50 { budget.recordSpend(0.01) }
        #expect(budget.breach(now: t0) == nil)
    }

    @Test("negative, NaN and infinite spends are ignored")
    func badSpends() {
        var budget = RunBudget(limits: RunLimits(), now: t0)
        budget.recordSpend(-5)
        budget.recordSpend(.nan)
        budget.recordSpend(.infinity)
        #expect(budget.spentUSD == 0)
        #expect(budget.breach(now: t0) == nil)
    }

    @Test("a clock that goes backwards does not breach time")
    func clockBackwards() {
        let budget = RunBudget(limits: RunLimits(), now: t0)
        #expect(budget.breach(now: t0.addingTimeInterval(-3_600)) == nil)
    }

    @Test("when both limits are exceeded, time is reported first")
    func priority() {
        var timeAndSpend = RunBudget(limits: RunLimits(maxSeconds: 1, maxUSD: 0.01), now: t0)
        timeAndSpend.recordSpend(1)
        #expect(timeAndSpend.breach(now: t0.addingTimeInterval(5)) == .time)
        #expect(timeAndSpend.breach(now: t0) == .spend)
    }

    @Test("custom limits")
    func custom() {
        var budget = RunBudget(limits: RunLimits(maxSeconds: 10, maxUSD: 0.05), now: t0)
        budget.recordSpend(0.05)
        #expect(budget.breach(now: t0.addingTimeInterval(10)) == nil)
        budget.recordSpend(0.01)
        #expect(budget.breach(now: t0) == .spend)
        #expect(budget.limits.maxUSD == 0.05)
        #expect(budget.startedAt == t0)
    }
}
