// OnlySkyKit — the table an action is judged on, read while the model is still writing the action.
//
// Between the start of a call and its end the model writes for a few tenths of a second, and the table of the app in front takes about as
// long to read. So it is read then (`PlannerHost.actionComing`), once the action before has ended and the screen has settled, and the action
// finds it ready. It is as good as one read by the action itself only if it began at most `gateSnapshotMaxAgeMs` before the action asked,
// nothing was done since, secure input is off and the same app is in front; otherwise it is dropped and the action reads its own. All that
// judges the action comes after, as ever.
import Foundation
import OnlySkyContract

struct TableAhead: Sendable {
    /// nil: there was nothing to read, or it may not be read.
    let reading: Task<UISnapshot?, Never>
    /// When the read began; nil until what was done before has settled.
    let began: LockedState<Date?>
}

extension TurnRun {
    /// An action that lands on the screen is being written.
    func readTableAhead() {
        dropTableAhead()
        guard mode == .act, !ended, !isCancelled, snapshotIsLive, let locator = deps.frontWindow else { return }
        let settling: Task<Bool, Never>?
        switch owedSettle {
        case .skipped: return
        case .running(let task, _): settling = task
        case nil: settling = nil
        }
        let (reader, secureInput, excluded, timing) = (deps.ui, deps.secureInput, excludedBundleIDs, timing)
        let began = LockedState<Date?>(nil)
        tableAhead = TableAhead(reading: Task {
            _ = await settling?.value
            guard !Task.isCancelled, !secureInput.isEnabled, let front = await locator.frontWindow(),
                  !CaptureGuard.isExcluded(front.bundleID, by: excluded) else { return nil }
            began.withLock { $0 = timing.now() }
            return try? await reader.snapshot(maxElements: timing.maxElements)
        }, began: began)
    }

    /// Something is done on the Mac, or the turn is over.
    func dropTableAhead() {
        tableAhead?.reading.cancel()
        tableAhead = nil
    }

    /// The fresh table an action is judged on: the one read ahead if it is still good, or one read now.
    func refreshBeforeAction(failure message: (Error) -> String = Messages.snapshotRefreshFailed) async -> Bool {
        guard let (table, readAt) = await takeTableAhead() else { return await refreshSnapshot(failure: message) }
        snapshot = table
        snapshotReadAt = readAt
        needsFreshSnapshot = false
        return true
    }

    private func takeTableAhead() async -> (UISnapshot, Date)? {
        guard let ahead = tableAhead else { return nil }
        tableAhead = nil
        let oldest = timing.now().addingTimeInterval(-Double(timing.gateSnapshotMaxAgeMs) / 1_000)
        if let began = ahead.began.withLock({ $0 }), began < oldest {
            ahead.reading.cancel()
            return nil
        }
        guard let table = await ahead.reading.value, let began = ahead.began.withLock({ $0 }), !deps.secureInput.isEnabled,
              await deps.frontWindow?.frontWindow()?.bundleID == table.bundleID else { return nil }
        return (table, began)
    }
}
