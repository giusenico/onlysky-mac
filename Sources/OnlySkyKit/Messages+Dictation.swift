// OnlySkyKit — what is said of a dictation that goes on (`Session+DictationMode`).
import OnlySkyContract
import OnlySkyCore

extension Messages {
    static var dictationBegun: String {
        tr("Scrivo quello che dici. Per finire: «fine dettatura».", "I’m typing what you say. To finish: “stop dictating”.")
    }
    static var dictationNotOn: String { tr("Non sto scrivendo sotto dettatura.", "I’m not taking dictation.") }
    static var dictationLater: String {
        tr("Finisco questo: poi ridimmi «inizia a dettare».", "Let me finish this: then say “start dictating” again.")
    }
    static var dictationOnlyActs: String {
        tr("In Guida non scrivo al posto tuo: per dettare passa ad Azione.", "In Guide mode I don’t type for you: to dictate, switch to Act.")
    }

    static func dictationRefused(_ refusal: DictationRefusal, app: String) -> String {
        switch refusal {
        case .excludedApp: tr("In \(app) non scrivo: è tra le app escluse.", "I don’t type in \(app): it’s one of the excluded apps.")
        case .password: tr("Qui si scrive una password: non scrivo sotto dettatura.", "This is a password field: I don’t take dictation here.")
        case .terminal: tr("In un terminale non scrivo sotto dettatura: ogni riga è un comando.", "I don’t take dictation in a terminal: every line is a command.")
        case .launcher: tr("In \(app) non scrivo sotto dettatura: quello che si scrive viene eseguito.", "I don’t take dictation in \(app): what is typed there is run.")
        case .noField: tr("Prima metti il cursore dove vuoi scrivere.", "First put the cursor where you want to write.")
        }
    }
    static func dictationRefused(_ reason: String) -> String {
        tr("Qui non scrivo sotto dettatura: \(reason).", "I don’t take dictation here: \(reason).")
    }

    /// Nil: whatever ended it says so.
    static func dictationEnded(_ why: DictationEnd) -> String? {
        let cause: String
        switch why {
        case .stopped: return nil
        case .said: return tr("Dettatura finita.", "Dictation over.")
        case .silence: cause = tr("non ti sento da due minuti", "I haven’t heard you for two minutes")
        case .anotherApp(let app): cause = app.isEmpty ? tr("davanti c'è un'altra app", "another app is in front") : tr("davanti ora c'è \(app)", "\(app) is in front now")
        case .anotherField: cause = tr("il cursore non è più dov'era", "the cursor is no longer where it was")
        case .refused(.excludedApp, let app): cause = tr("\(app) è tra le app escluse", "\(app) is one of the excluded apps")
        case .refused(.terminal, _), .refused(.launcher, _): cause = tr("qui quello che si scrive viene eseguito", "what is typed here is run")
        case .refused(.noField, _): cause = tr("il cursore non è in un testo", "the cursor is not in a text")
        case .refused(.password, _), .password: cause = tr("qui si scrive una password", "this is a password field")
        case .locked: cause = tr("il Mac è bloccato", "the Mac is locked")
        case .unreadable: cause = tr("non riesco a leggere dov'è il cursore", "I can’t read where the cursor is")
        case .noMicrophone: cause = tr("il microfono non è disponibile", "the microphone isn’t available")
        case .settings: cause = tr("hai cambiato le impostazioni", "you changed the settings")
        // A sentence of its own, or a few words of cause.
        case .failed(let reason) where reason.hasSuffix("."): return tr("Dettatura finita. ", "Dictation over. ") + reason
        case .failed(let reason): cause = reason
        }
        return tr("Dettatura finita: \(cause).", "Dictation over: \(cause).")
    }

    static var dictationOneLine: String { tr("Questo campo ha una riga sola: non vado a capo.", "This field has one line: no line breaks here.") }
    static var dictationNoLineBreak: String {
        tr("Qui non vado a capo: non so quale tasto lo fa senza inviare.", "No line break here: I can’t tell which key makes one without sending.")
    }
    static var dictationNotRemoved: String {
        tr("Non lo tolgo: non sono sicuro di quello che c'è prima del cursore.", "I’m not removing it: I’m not sure what’s before the cursor.")
    }
    static var dictationNothingToDelete: String { tr("Non c'è altro di dettato da togliere.", "There’s nothing more of the dictation to remove.") }
    static func dictationNotWritten(_ reason: String) -> String { tr("Questa frase non la scrivo: \(reason).", "I’m not typing that sentence: \(reason).") }
}
