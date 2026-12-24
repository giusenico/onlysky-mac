// OnlySkyKit — the session's side of the monthly spend cap (`MonthlySpend.swift`).
//
// At the end of every turn (a cancelled one included) and when the session stops, the session writes what
// its cost meter gained since its last write: the meter prices every response of the executor, the risk
// scorer and the planner, so one source feeds the ledger and nothing is counted twice. Spend that arrives
// after its turn ended (a scorer request outliving its timeout) is written at the next turn's end or at
// `stop()`.
// Background tasks use the user's Claude Code login (plan), not API credit: they never reach the meter and
// are not counted. A turn that spent nothing (instant commands, label matches, dry-run without a key)
// writes nothing.
//
// At 100% of the cap, or with a ledger that cannot be read or written, the executor and the planner are
// refused with a readable message, and the risk scorer is not asked: an action it would score gets the
// gate's own "decider unavailable" confirmation (fail-safe). Instant commands and label matches keep working.
import Foundation
import OnlySkyContract
import OnlySkyModels
import OnlySkyCore

extension Session {
    /// This month's API spend against the monthly cap (the current turn's spend included); nil when the
    /// session keeps no ledger. Reads a small file: call it when the figure is shown, not in a tight loop.
    public var monthlySpend: MonthlySpend? {
        guard let ledger = deps.monthlyLedger else { return nil }
        let stored = ledger.spend(capUSD: deps.monthlyCapUSD)
        guard stored.unreadable == nil else { return stored }
        return MonthlySpend(month: stored.month, spentUSD: stored.spentUSD + unrecordedSpend, capUSD: stored.capUSD)
    }

    /// Why model-backed routes are refused right now (the cap is reached, or the ledger cannot be read or
    /// written), as a readable message; nil when they may run.
    func monthlyRefusal() -> String? {
        guard let spend = monthlySpend, let refusal = spend.refusal else { return nil }
        guard spend.unreadable != nil, unrecordedSpend > 0 else { return refusal }
        // What could not be written is still to write: tried again now, so that nothing is refused once there is room.
        if let warning = recordMonthlySpend() { emit(.spoke(warning)) }
        return monthlySpend?.refusal
    }

    /// Writes the meter's gain since the last write. Returns the one-time 80% warning when this write
    /// crossed it. A failed write keeps the amount pending: the next turn's end tries again.
    func recordMonthlySpend() -> String? {
        guard let ledger = deps.monthlyLedger else { return nil }
        let meter = deps.costMeter
        let delta = shared.withLock { state -> Double in
            let total = meter.totalUSD
            defer { state.recordedSpend = total }
            return total - state.recordedSpend
        }
        guard delta > 0 else { return nil }
        guard let update = ledger.add(delta, capUSD: deps.monthlyCapUSD) else {
            shared.withLock { $0.recordedSpend -= delta }
            return nil
        }
        return update.warn ? Messages.monthlyWarning(spentUSD: update.spend.spentUSD, capUSD: update.spend.capUSD) : nil
    }

    /// At `stop()`: writes what the meter gained since the last turn's end (usage that arrived late). A
    /// warning crossed here is still shown, without voice: the session is ending.
    func flushMonthlySpend() {
        if let warning = recordMonthlySpend() { emit(.spoke(warning)) }
    }

    private var unrecordedSpend: Double {
        let meter = deps.costMeter
        return shared.withLock { max(0, meter.totalUSD - $0.recordedSpend) }
    }
}

extension LiveComposition {
    /// This month's figure in the live ledger (Application Support), for commands that run outside a
    /// session (`onlysky bench`, `onlysky doctor`). `refusal` says whether a model request may go out.
    public static func liveMonthlySpend(capUSD: Double) -> MonthlySpend {
        MonthlyLedger.live.spend(capUSD: capUSD)
    }

    /// Adds spend made outside a session (`onlysky bench`) to the live ledger. Returns the one-time 80%
    /// warning when this crossed it, or the failure when the ledger could not be written; else nil.
    public static func recordLiveMonthlySpend(_ usd: Double, capUSD: Double) -> String? {
        MonthlyLedger.live.recordOutsideSession(usd, capUSD: capUSD)
    }
}

/// Stands in for the risk scorer once the month is over its cap: every score fails, so the gate asks for
/// confirmation ("decider non disponibile") instead of spending.
struct MonthlyCapScorer: RiskScoring {
    struct Refused: Error {}

    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double {
        throw Refused()
    }
}

extension Session {
    /// The requests ended since this was last asked, for the line about to be written: each is in one line only.
    func takeRequests() -> [RequestReport] {
        let log = deps.requestLog
        return shared.withLock { state in
            let done = log.count
            defer { state.journaledRequests = done }
            return Array(log.since(state.journaledRequests).prefix(done - state.journaledRequests))
        }
    }
}
