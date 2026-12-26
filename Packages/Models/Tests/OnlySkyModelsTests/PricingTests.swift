import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Pricing and cost meter")
struct PricingTests {
    private func usage(_ model: String, input: Int = 0, read: Int = 0, write: Int = 0, output: Int = 0) -> Usage {
        Usage(model: model, inputTokens: input, cacheReadTokens: read, cacheWriteTokens: write, outputTokens: output)
    }

    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-12 }

    // Prices per million tokens from https://platform.claude.com/docs/en/about-claude/pricing (December 2026).

    @Test("Haiku 5.5 up to 100k prompt tokens, computed by hand")
    func haiku() {
        // 1,000 × $0.10 + 2,000 × $0.01 + 500 × $0.125 + 100 × $0.50 = $232.5 per million = $0.0002325
        let cost = Pricing.usd(for: usage("claude-haiku-5-5", input: 1_000, read: 2_000, write: 500, output: 100))
        #expect(close(cost, 0.0002325))
    }

    @Test("Haiku 5.5 above 100k prompt tokens (cache reads and writes count) pays the higher prices")
    func haikuLongPrompt() {
        // prompt = 90,000 + 20,000 + 0 = 110,000 > 100,000
        // 90,000 × $0.50 + 20,000 × $0.05 + 1,000 × $2.50 = 45,000 + 1,000 + 2,500 = $48,500 per million
        let cost = Pricing.usd(for: usage("claude-haiku-5-5", input: 90_000, read: 20_000, output: 1_000))
        #expect(close(cost, 0.0485))
    }

    @Test("exactly 100,000 prompt tokens is still the lower price")
    func haikuThreshold() {
        let cost = Pricing.usd(for: usage("claude-haiku-5-5", input: 100_000))
        #expect(close(cost, 0.01))
    }

    @Test("Sonnet and Opus 5.5 and 5.6, Fable 5.2")
    func otherModels() {
        // Sonnet: 10,000 × $2 + 50,000 × $0.10 + 2,000 × $2.50 + 500 × $10 = 20,000 + 5,000 + 5,000 + 5,000
        #expect(close(Pricing.usd(for: usage("claude-sonnet-5-5", input: 10_000, read: 50_000, write: 2_000, output: 500)), 0.035))
        #expect(close(Pricing.usd(for: usage("claude-sonnet-5-6", input: 10_000, read: 50_000, write: 2_000, output: 500)), 0.035))
        // Opus: 10,000 × $4 + 50,000 × $0.20 + 2,000 × $5 + 500 × $20 = 40,000 + 10,000 + 10,000 + 10,000
        #expect(close(Pricing.usd(for: usage("claude-opus-5-5", input: 10_000, read: 50_000, write: 2_000, output: 500)), 0.07))
        #expect(close(Pricing.usd(for: usage("claude-opus-5-6", input: 10_000, read: 50_000, write: 2_000, output: 500)), 0.07))
        // Fable: 10,000 × $8 + 50,000 × $0.20 + 2,000 × $10 + 500 × $40 = 80,000 + 10,000 + 20,000 + 20,000
        #expect(close(Pricing.usd(for: usage("claude-fable-5-2", input: 10_000, read: 50_000, write: 2_000, output: 500)), 0.13))
    }

    @Test("what is written to the cache for an hour costs twice the input; what is written for 5 minutes, 1.25 times")
    func hourWrites() {
        func cost(_ model: String, write: Int, hour: Int) -> Double {
            Pricing.usd(for: Usage(model: model, inputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: write, cacheWriteHourTokens: hour, outputTokens: 0))
        }
        // 6,000 × $4 + 2,000 × $2.50 = 24,000 + 5,000
        #expect(close(cost("claude-sonnet-5-6", write: 8_000, hour: 6_000), 0.029))
        #expect(close(cost("claude-opus-5-6", write: 8_000, hour: 6_000), 0.058))
        #expect(close(cost("claude-haiku-5-5", write: 10_000, hour: 10_000), 0.002))
        #expect(close(cost("claude-haiku-5-5", write: 200_000, hour: 200_000), 0.2))
        #expect(close(cost("claude-fable-5-2", write: 1_000, hour: 1_000), 0.016))
        // Never more of them than were written.
        #expect(cost("claude-sonnet-5-6", write: 1_000, hour: .max) == cost("claude-sonnet-5-6", write: 1_000, hour: 1_000))
        #expect(cost("claude-sonnet-5-6", write: 1_000, hour: -5) == cost("claude-sonnet-5-6", write: 1_000, hour: 0))
    }

    @Test("an unknown model is priced as the most expensive known model")
    func unknownModel() {
        let known = Pricing.usd(for: usage("claude-fable-5-2", input: 1_234, read: 5_678, write: 90, output: 321))
        let unknown = Pricing.usd(for: usage("claude-something-new", input: 1_234, read: 5_678, write: 90, output: 321))
        #expect(unknown == known)
        #expect(unknown > 0)
    }

    @Test("zero usage costs nothing")
    func zero() {
        #expect(Pricing.usd(for: usage("claude-haiku-5-5")) == 0)
    }

    @Test("cost meter totals and per-model totals")
    func meter() {
        let meter = CostMeter()
        meter.record(usage("claude-haiku-5-5", input: 1_000, read: 2_000, write: 500, output: 100))
        meter.record(usage("claude-sonnet-5-5", input: 10_000, read: 50_000, write: 2_000, output: 500))
        meter.record(usage("claude-haiku-5-5", input: 1_000, read: 2_000, write: 500, output: 100))
        #expect(close(meter.totalUSD, 0.035 + 2 * 0.0002325))
        #expect(close(meter.totalUSDByModel["claude-haiku-5-5"] ?? -1, 2 * 0.0002325))
        #expect(close(meter.totalUSDByModel["claude-sonnet-5-5"] ?? -1, 0.035))
    }

    @Test("cost meter is safe under concurrent recording")
    func meterConcurrent() async {
        let meter = CostMeter()
        let one = usage("claude-sonnet-5-5", input: 1_000_000)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<1_000 { group.addTask { meter.record(one) } }
        }
        #expect(close(meter.totalUSD, 2_000))
        #expect(close(meter.totalUSDByModel["claude-sonnet-5-5"] ?? -1, 2_000))
    }
}
