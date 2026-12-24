// OnlySkyKit — «spostati in alto a destra», «scrivi più grande»: where OnlySky writes and how big (`BarPhrases`), taken as `Session+OwnWords`
// says. The app does it (`SessionEvent.bar`).
import OnlySkyCore

extension Session {
    /// Typed, or said with the talk key: the owner's, at once. False: it is about something else.
    func movesBar(_ text: String) -> Bool {
        if clearsDrawings(text) { return true }
        let commands = BarPhrases.commands(text)
        guard !commands.isEmpty else { return false }
        emit(.bar(commands))
        return true
    }
}
