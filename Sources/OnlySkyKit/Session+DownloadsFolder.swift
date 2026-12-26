// OnlySkyKit — the first alert that waits for a download (`Session+Alerts`): macOS asks the owner whether OnlySky may look into the folder, once, on a
// panel of its own that only their click answers. Whatever they answer is macOS's to remember: a no leaves the ways that need no folder.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension Session {
    /// The folder is closed only because nobody has asked for it yet.
    var mayAskForDownloads: Bool {
        deps.askForDownloads != nil && !shared.withLock { $0.alerts.hasAskedForDownloads } && deps.downloads?() == nil && deps.downloadsAreUndecided?() == true
    }

    /// Asks, and waits for the answer: false when it was not to be asked, or `isOver` before they answered.
    @discardableResult
    func askForDownloads(until isOver: @escaping @Sendable () -> Bool) async -> Bool {
        guard mayAskForDownloads, let ask = deps.askForDownloads else { return false }
        let isFirst = shared.withLock { state in
            defer { state.alerts.hasAskedForDownloads = true }
            return !state.alerts.hasAskedForDownloads
        }
        guard isFirst else { return false }
        emit(.aside(Messages.askingForDownloads, done: true))
        let hasAnswered = LockedState(false)
        Task {
            await ask()
            hasAnswered.withLock { $0 = true }
        }
        // Their click may never come: a stop does not wait for it.
        while !hasAnswered.withLock({ $0 }) {
            guard !isOver() else { return false }
            try? await Task.sleep(for: .milliseconds(timing.watchdogPollMs))
        }
        return !isOver()
    }

    /// An alert set with no turn: once they have answered, the same words again, for the Mac if it may look and for the planner if not.
    func setAfterAskingForDownloads(_ words: String) {
        let stops = shared.withLock { $0.alerts.removals }
        Task { [weak self] in
            guard await self?.askForDownloads(until: { [weak self] in self?.shared.withLock { $0.stopped || $0.alerts.removals != stops } ?? true }) == true else { return }
            await self?.handle(utterance: words)
        }
    }

    /// In a turn: the click on the system's panel is the answer, not the owner taking the mouse back.
    func askForDownloads(for control: TurnControl) async {
        guard mayAskForDownloads else { return }
        shared.withLock { $0.activityGrace = (control, .distantFuture) }
        await askForDownloads(until: { [weak self] in control.isCancelled || self?.shared.withLock { $0.stopped } ?? true })
        endActivityGrace(for: control)
    }
}
