// OnlySkyKit — the alerts outlive a settings change (`Session+Alerts`), as the live board does: the session that ends hands them over to the one that
// takes its place. In memory only. What the new settings forbid does not go on, and that is said.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The alerts of a session that is ending, for the next one alone.
struct KeptAlerts: Sendable {
    let standing: [StandingAlert]
    let due: [(alert: StandingAlert, since: Date)]
    let unread: [String]
    let shown: [String]
    let lastID: Int
    let lastInput: Date?
}

extension Session {
    /// Under the lock: every alert there is, no longer this session's (`handOver(to:)`). Nil: none.
    func handOverAlerts(_ state: inout Shared) -> KeptAlerts? {
        let alerts = state.alerts
        guard !state.stopped, !alerts.isEmpty else { return nil }
        (state.alerts.standing, state.alerts.due, state.alerts.unread, state.alerts.shown) = ([], [], [], nil)
        // Who changes the settings is there.
        endRing(&state)
        alertsChanged(&state)
        return KeptAlerts(standing: alerts.standing, due: alerts.due, unread: alerts.unread, shown: alerts.shown?.lines ?? [], lastID: alerts.lastID, lastInput: alerts.lastInput)
    }

    /// Goes on waiting for what the session before was waiting for, but for what may not be done or looked at any more.
    func keepAlerts(_ kept: KeptAlerts) {
        guard deps.keepsAlerts else { return }
        let lost = kept.standing.filter { !mayKeep($0) } + kept.due.map(\.alert).filter { !mayKeep($0) }
        shared.withLock { state in
            guard !state.stopped else { return }
            state.alerts.standing = kept.standing.filter(mayKeep)
            state.alerts.due = kept.due.filter { mayKeep($0.alert) }
            state.alerts.unread = kept.unread
            // Who changed the settings may not have read it: it stays until their next sign.
            if !kept.shown.isEmpty { state.alerts.shown = ShownLines(lines: kept.shown, signs: state.alerts.signs, at: timing.now()) }
            state.alerts.lastID = kept.lastID
            state.alerts.lastInput = kept.lastInput
            alertsChanged(&state)
        }
        if !lost.isEmpty { emit(.aside(Messages.alertsLostToSettings(lost.map { $0.line(now: timing.now()) }), done: true)) }
    }

    private func mayKeep(_ alert: StandingAlert) -> Bool {
        if alert.acts, mode != .act { return false }
        if case .screen = alert.check, deps.screenJudge == nil { return false }
        return alert.check.app.map { !CaptureGuard.isExcluded($0.bundleID, by: neverLookedAt) } ?? true
    }
}
