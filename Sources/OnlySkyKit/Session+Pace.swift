// OnlySkyKit — «vai più veloce», «vai più piano»: how fast OnlySky itself moves (`PacePhrases`), taken as `Session+OwnWords` says. The app does it
// (`SessionEvent.pace`): only the pointer's way to a target changes, never a check nor a wait for the screen.
import OnlySkyCore

extension Session {
    /// False: it is about something else.
    func changesPace(_ text: String) -> Bool {
        guard let command = paceCommand(text) else { return false }
        emit(.pace(command))
        return true
    }

    /// While something plays for the owner (a video, a game: the running task, or the latest one) or the page scrolls by itself, «vai più
    /// veloce» is about that.
    func paceCommand(_ text: String) -> PaceCommand? {
        guard let command = PacePhrases.command(text) else { return nil }
        if PacePhrases.namesItself(text) { return command }
        if isScrollingSteadily { return nil }
        let now = timing.now()
        let tasks = shared.withLock { state in
            let latest = state.memory.latestTask(now: now)
            return [state.runningGoal, latest?.utterance].compactMap { $0 } + (latest?.instructions ?? [])
        }
        return tasks.contains(where: PacePhrases.isAboutSomethingThatPlays) ? nil : command
    }
}
