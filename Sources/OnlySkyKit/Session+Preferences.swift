// OnlySkyKit — «ricorda che per la posta uso Outlook», «cosa ti ricordi di me?», «dimentica tutto»: the owner's lasting preferences (`OwnerPreferences`),
// changed and heard in words (`PreferencePhrases`). Taken as `Session+OwnWords` says; a voice known not to be the owner's changes and hears nothing.
import Foundation
import OnlySkyCore
import OnlySkyModels

extension Session {
    var preferences: [String] { deps.ownerPreferences?.lines ?? [] }

    /// Nil when there is no list to keep them in, too.
    func preferenceCommand(_ text: String) -> PreferenceCommand? {
        guard let store = deps.ownerPreferences, let command = PreferencePhrases.command(text) else { return nil }
        guard shared.withLock({ Self.turnRunning($0) }) else { return command }
        // During a task «tieni presente che il cliente è francese» is for it, and «dimentica tutto» may be about it: only what names the owner is not.
        return switch command {
        case .remember: PreferencePhrases.isForWhatIsDone(text) ? nil : command
        case .forgetAll: store.lines.isEmpty || !PreferencePhrases.namesTheOwner(text) ? nil : command
        case .recall, .forget: command
        }
    }

    func changesPreferences(_ text: String) -> Bool {
        guard let store = deps.ownerPreferences, let command = preferenceCommand(text) else { return false }
        let line = switch command {
        case .remember(let line) where PreferencePhrases.dropsConfirmations(line): Messages.confirmationsStay
        case .remember(let line):
            switch store.add(line) {
            case .added: Messages.remembered(line, whileRunning: shared.withLock { Self.turnRunning($0) })
            case .full: Messages.preferencesFull
            case .tooLong: Messages.preferenceTooLong
            }
        case .recall: store.lines.isEmpty ? Messages.nothingRemembered : Messages.allRemembered(store.lines)
        case .forget(let subject):
            switch store.forget(about: subject) {
            case []: Messages.nothingToForget
            case let gone: Messages.forgotten(gone)
            }
        // Told one by one: there is no other way back from words that may have meant something else.
        case .forgetAll:
            switch store.forgetAll() {
            case []: Messages.nothingRemembered
            case let gone: Messages.forgotten(gone)
            }
        }
        emit(.aside(line, done: true))
        say(line)
        openConversationWindow()
        return true
    }

    /// One of `preferences` may say which app `text` needs («apri la posta»): a model that knows them picks it, if there is one.
    func leavesAppToModel(_ text: String, _ preferences: [String]) -> Bool {
        guard !preferences.isEmpty, canPlan else { return false }
        return PreferencePhrases.mayPickApp(for: text, in: preferences, browser: deps.defaultBrowser?())
    }
}
