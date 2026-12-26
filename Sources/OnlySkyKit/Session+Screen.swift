// OnlySkyKit — the display and the lock, as they come and go: macOS says so, nobody asks it every moment.
import Foundation

extension Session {
    /// Off, or behind the lock: nobody can read what is on it, and there is nothing to look at.
    var screenIsDark: Bool { deps.screenIsOn?() == false || deps.screenIsLocked?() == true }

    /// From `start` to `stop`.
    func followScreen() -> Task<Void, Never>? {
        guard let changes = deps.screenMayHaveChanged?() else { return nil }
        return Task { [weak self] in
            for await _ in changes { self?.screenMayHaveChanged() }
        }
    }

    /// Another app is in front, or the screen has come back or gone.
    private func screenMayHaveChanged() {
        shared.withLock { state in
            state.openMic.watch?.wake()
            if !state.alerts.unread.isEmpty || state.alerts.shown != nil || !state.alerts.due.isEmpty { state.alerts.nap?.wake() }
        }
    }

    /// The display went off because nobody touched the Mac: it comes on for something that has to be seen. Never on a locked Mac, nor on
    /// a closed one.
    func lightScreen() {
        guard deps.screenIsOn?() == false, deps.screenIsLocked?() != true, deps.lidIsClosed?() != true else { return }
        deps.ownerIsHere?()
    }
}
