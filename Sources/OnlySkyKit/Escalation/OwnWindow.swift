// OnlySkyKit — OnlySky's own window in front of a running task (its settings, its bar opened for a moment).
//
// OnlySky is never read for a model, captured or acted on, like every excluded app; but it is the owner's own doing and it goes away.
// So where a task finds it in front, before a planner's screenshot, before an action, after opening an app, the task waits until
// another app is there, at most `SessionTiming.ownWindowTimeoutMs`, with one line on the bar. The time is not the turn's (the
// watchdog is paused, as for a confirmation). Then the caller reads everything again. Any other excluded app ends the task at once,
// and so does a task that starts with OnlySky in front (`TurnRun.runInExcludedApp`).
//
// No app is activated and no window moved. The table read while waiting only tells which app is in front; it goes nowhere. The owner
// closes the window with the mouse or a key: that input is noted, as during a `wait` (`OwnerHands`), and does not suspend the turn.
// A stop, a stop word, Esc, or secure input coming on (Esc could not reach OnlySky) ends the wait at once.
import Foundation
import OnlySkyContract

/// How a wait for another app ended.
enum OwnWindowWait: Equatable, Sendable {
    /// OnlySky is no longer in front (or the table could not be read, which the caller's own read tells): read again.
    case anotherApp
    case secureInput
    case timedOut
    /// The turn was cancelled.
    case over
}

extension TurnRun {
    /// `table` is of OnlySky itself, helpers included.
    static func isOwnWindow(_ table: UISnapshot) -> Bool {
        CaptureGuard.isExcluded(table.bundleID, by: [CaptureGuard.ownBundleID])
    }

    /// The latest table shows OnlySky itself in front.
    var isBehindOwnWindow: Bool { snapshotIsLive && Self.isOwnWindow(snapshot) }

    /// The owner writes in OnlySky's field or menu, which leave the other app in front: what is typed now would land there.
    var ownFieldIsOpen: Bool { mode == .act && deps.ownMenuIsInUse?() == true }

    func waitForAnotherApp() async -> OwnWindowWait {
        guard !isCancelled else { return .over }
        guard !deps.secureInput.isEnabled else { return .secureInput }
        // From here on Esc ends the turn (it does only in a turn that acts) and the owner's other input does not.
        session.letHandsWork(for: control)
        session.setState(.acting, for: control)
        session.emit(.aside(Messages.behindOwnWindow, done: true))
        watchdog.pause()
        defer { watchdog.resume() }
        let start = timing.now()
        while true {
            let left = timing.ownWindowTimeoutMs - elapsedMs(since: start)
            guard left > 0 else { return .timedOut }
            await timing.sleep(min(max(1, timing.ownWindowPollMs), left))
            guard !isCancelled else { return .over }
            guard !deps.secureInput.isEnabled else { return .secureInput }
            let table = try? await deps.ui.snapshot(maxElements: timing.maxElements)
            guard !isCancelled else { return .over }
            guard let table, Self.isOwnWindow(table) || ownFieldIsOpen else { return .anotherApp }
        }
    }

    /// Before `action`, with OnlySky in front in the table just read: waits, then does again what comes before an action (the owner's
    /// hands, the words accepted meanwhile) and reads the table again. nil: go on, with every check on the new table. `app`: the app
    /// the action was planned for; if another one is in front now, it is not done there.
    func waitOutOwnWindow(before action: Action, plannedFor app: String?, approved: Bool) async -> StepResult? {
        repeat {
            switch await waitForAnotherApp() {
            case .anotherApp: break
            case .over: return .stop
            case .secureInput:
                recordSkipped(action, .secureInput, Messages.secureInputOn)
                return stopForSecureInput()
            case .timedOut:
                recordSkipped(action, .excludedApp, Messages.ownWindowStillInFront)
                return stop(Messages.ownWindowStillInFront)
            }
            guard case .quiet = await restHands(before: action), !isCancelled(for: action) else { return .stop }
            if chosenBeforeHands(action) { return .stale }
            if await heldForWords(action, waitedForHands: true, approved: approved) { return .ownerSpoke }
            guard !isCancelled(for: action), await refreshSnapshot(), !isCancelled(for: action) else { return .stop }
        } while isBehindOwnWindow || ownFieldIsOpen
        guard let app, snapshot.bundleID != app, !isExcludedApp(snapshot) else { return nil }
        session.emit(.skipped(Messages.screenChangedSinceScreenshot))
        recorder.append(action, outcome: .staleTarget)
        noteReason(.screenChangedSinceScreenshot, Messages.screenChangedSinceScreenshot)
        staleFromScreenChange = true
        return .stale
    }
}
