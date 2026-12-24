// OnlySkyCore — per-run caps: 300 s by default. The number of actions has none (a game or a long text is many small ones), nor has the spend unless one is given (a small one ends long tasks half-way; the month has its own cap).
import Foundation

public struct RunLimits: Sendable, Equatable {
    public let maxSeconds: TimeInterval
    /// Nil: no limit.
    public let maxUSD: Double?

    public init(maxSeconds: TimeInterval = 300, maxUSD: Double? = nil) {
        self.maxSeconds = maxSeconds
        self.maxUSD = maxUSD
    }
}

public enum LimitBreach: Equatable, Sendable {
    case time, spend
}

/// Counts one run against its limits. Ask `breach` *before* an action: when it reports one, that action must not run.
public struct RunBudget: Sendable {
    public let limits: RunLimits
    public let startedAt: Date
    public private(set) var spentUSD = 0.0

    /// Spend comparisons tolerate floating-point dust (fifty $0.01 calls are $0.50, not a breach).
    private static let spendTolerance = 1e-9

    public init(limits: RunLimits, now: Date) {
        self.limits = limits
        self.startedAt = now
    }

    /// Negative, NaN or infinite amounts are ignored.
    public mutating func recordSpend(_ usd: Double) {
        guard usd.isFinite, usd > 0 else { return }
        spentUSD += usd
    }

    /// The first exceeded limit, checked in the order time, spend; nil while within all of them.
    /// Limits are inclusive: exactly 300 s is still within.
    public func breach(now: Date) -> LimitBreach? {
        if now.timeIntervalSince(startedAt) > limits.maxSeconds { return .time }
        if let cap = limits.maxUSD, spentUSD > cap + Self.spendTolerance { return .spend }
        return nil
    }
}
