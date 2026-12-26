// OnlySkyKit — «spostati in alto a destra», «scrivi più grande»: where OnlySky writes and how big (`BarPhrases`), and «continua a leggere»
// (`ReadOnPhrases`), taken as `Session+OwnWords` says. The app does it (`SessionEvent.bar`, `.readOn`).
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

    /// The same for the rest of a reply cut on the bar.
    func readsOn(_ text: String) -> Bool {
        guard asksToReadOn(text) else { return false }
        emit(.readOn)
        return true
    }

    func asksToReadOn(_ text: String) -> Bool { ReadOnPhrases.asks(text) && deps.replyIsCut?() == true }
}
