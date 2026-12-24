// OnlySkyKit — the `wait` action: nothing is performed, the screen is watched, and the owner's words end it.
//
// It lasts as long as the screen needs, when the settler can tell (`ScreenChangeWaiting`): until it changed and settled. A second one
// right after it was asked for before anyone knew what the first had found: only that the screen is still, for a little longer.
// Never more than was asked, and all of it when no frame can be read (or none may be: secure input on). The time
// limit bounds it, and the planner's own bound on rounds that only wait.
//
// On the planner's route the planner races the wait against `PlannerHost.waitForInstruction()` and cancels the
// task running it when it took words. That cancels the wait only, never the turn: every check on the way of a
// `wait` therefore reads the turn's own cancellation (`TurnControl`, always set first by a real stop) and not
// `Task.isCancelled`. On the other routes Kit races it itself (`untilWords`).
import Foundation
import OnlySkyContract
import OnlySkyCore

extension TurnRun {
    static func isWait(_ action: Action) -> Bool {
        if case .wait = action { return true }
        return false
    }

    /// The turn is over for `action`. A `wait` whose task was cancelled because the owner spoke is not.
    func isCancelled(for action: Action) -> Bool {
        Self.isWait(action) ? control.isCancelled : isCancelled
    }

    func wait(_ action: Action, milliseconds: Int) async -> StepResult {
        resetTypedRun()
        session.emit(.willPerform(action, frame: nil))
        guard mode == .act else {
            recorder.append(action, outcome: "dryRun")
            return .proceed
        }
        let bounded = min(max(milliseconds, 0), timing.maxWaitMs)
        let cut: Bool
        if inSessionEscalation {
            await waitOnScreen(bounded)
            cut = Task.isCancelled
        } else {
            cut = await untilWords { [self] in await waitOnScreen(bounded) }
        }
        guard !control.isCancelled else { return .stop }
        if cut { waitsCut += 1 }
        session.emit(.performed(action, .ok))
        recorder.append(action, outcome: .ok)
        return .proceed
    }

    private static let secondWaitStillMs = 800

    private func waitOnScreen(_ milliseconds: Int) async {
        // What the last action itself is still changing is not what is waited for.
        await finishSettling()
        guard let screen = deps.settler as? any ScreenChangeWaiting, !deps.secureInput.isEnabled else {
            await timing.sleep(milliseconds)
            return
        }
        let start = timing.now()
        let change = waitSawChange
            ? await screen.waitForStillness(ms: min(Self.secondWaitStillMs, milliseconds), timeoutMs: milliseconds)
            : await screen.waitForChange(timeoutMs: milliseconds)
        waitSawChange = change == .changedAndSettled
        guard change == .unavailable else { return }
        // The frames could not be read: what is left of the time.
        let left = milliseconds - elapsedMs(since: start)
        if left > 0, !Task.isCancelled { await timing.sleep(left) }
    }

    /// Runs `work` until it ends or the running turn could take new words: its task is then cancelled (it must
    /// end promptly). True when the words came first.
    private func untilWords(_ work: @escaping @Sendable () async -> Void) async -> Bool {
        let session = self.session
        let control = self.control
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await work()
                return false
            }
            group.addTask {
                await session.waitForInstruction(for: control)
                return !Task.isCancelled
            }
            let cut = await group.next() ?? false
            group.cancelAll()
            return cut
        }
    }
}
