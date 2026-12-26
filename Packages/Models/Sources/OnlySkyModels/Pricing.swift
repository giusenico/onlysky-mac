// OnlySkyModels — what a request cost, from its usage. Prices in USD per million tokens, from
// https://platform.claude.com/docs/en/about-claude/pricing (December 2026; Opus 5.6 and Sonnet 5.6 cost the same as 5.5). Cache writes cost
// 1.25× input when they last 5 minutes and 2× when they last an hour.
import Foundation
import OnlySkyContract
import Synchronization

public enum Pricing {
    struct Rates: Equatable {
        let input: Double
        let cacheWrite: Double
        let cacheWriteHour: Double
        let cacheRead: Double
        let output: Double
    }

    /// Claude Haiku 5.5 is priced by prompt length: above 100,000 prompt tokens (input + cache reads +
    /// cache writes) the whole request pays the higher prices.
    static let haikuLongPromptThreshold = 100_000.0

    static let haiku = Rates(input: 0.10, cacheWrite: 0.125, cacheWriteHour: 0.20, cacheRead: 0.01, output: 0.50)
    static let haikuLongPrompt = Rates(input: 0.50, cacheWrite: 0.625, cacheWriteHour: 1, cacheRead: 0.05, output: 2.50)
    static let sonnet = Rates(input: 2, cacheWrite: 2.50, cacheWriteHour: 4, cacheRead: 0.10, output: 10)
    static let opus = Rates(input: 4, cacheWrite: 5, cacheWriteHour: 8, cacheRead: 0.20, output: 20)
    static let fable = Rates(input: 8, cacheWrite: 10, cacheWriteHour: 16, cacheRead: 0.20, output: 40)

    public static func usd(for usage: Usage) -> Double {
        // The counts are the server's: added as Double, where no sum traps, and one below zero is none.
        func count(_ tokens: Int) -> Double { Double(max(0, tokens)) }
        let (input, output) = (count(usage.inputTokens), count(usage.outputTokens))
        let (cacheRead, cacheWrite) = (count(usage.cacheReadTokens), count(usage.cacheWriteTokens))
        let hour = min(count(usage.cacheWriteHourTokens), cacheWrite)
        let rates = rates(for: usage.model, promptTokens: input + cacheRead + cacheWrite)
        let written = (cacheWrite - hour) * rates.cacheWrite + hour * rates.cacheWriteHour
        return (input * rates.input + cacheRead * rates.cacheRead + written + output * rates.output) / 1_000_000
    }

    /// An unknown model is priced as the most expensive known one, so spend is never under-counted.
    static func rates(for model: String, promptTokens: Double) -> Rates {
        switch model {
        case "claude-haiku-5-5": promptTokens > haikuLongPromptThreshold ? haikuLongPrompt : haiku
        case "claude-sonnet-5-6", "claude-sonnet-5-5": sonnet
        case "claude-opus-5-6", "claude-opus-5-5": opus
        default: fable // claude-fable-5-2 and anything unknown
        }
    }
}

/// Running total of spend, overall and per model. Thread-safe.
public final class CostMeter: UsageReporting {
    private struct State {
        var total: Double = 0
        var byModel: [String: Double] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    public func record(_ usage: Usage) {
        let cost = Pricing.usd(for: usage)
        state.withLock {
            $0.total += cost
            $0.byModel[usage.model, default: 0] += cost
        }
    }

    public var totalUSD: Double {
        state.withLock { $0.total }
    }

    public var totalUSDByModel: [String: Double] {
        state.withLock { $0.byModel }
    }
}
