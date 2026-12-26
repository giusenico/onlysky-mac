// OnlySkyKit — what is said about the numbers over the controls (`Session+Numbers`, `Session+NumberPages`).
import OnlySkyContract

extension Messages {
    static var numbersKept: String { tr("I numeri restano: di' «nascondi i numeri» per toglierli.", "The numbers stay: say “hide numbers” to remove them.") }
    static var numbersWhenDone: String { tr("Finisco, poi mostro i numeri.", "Let me finish, then I’ll show the numbers.") }
    static var numbersSecureInput: String {
        tr("Niente numeri: c'è un campo password attivo.", "No numbers: a password field is active.")
    }
    static var numbersOwnWindow: String { tr("Niente numeri sulla mia finestra.", "No numbers on my own window.") }
    static var numbersExcludedApp: String { tr("Niente numeri qui: questa app è esclusa.", "No numbers here: this app is excluded.") }
    static var noNumbers: String { tr("Qui non trovo niente da premere.", "I can’t find anything to press here.") }
    static func noSuchNumber(_ number: Int) -> String { tr("Non c'è il numero \(number).", "There’s no number \(number).") }
    static var numbersJustChanged: String { tr("I numeri sono appena cambiati: ridimmi quale.", "The numbers have just changed: tell me again.") }
    static var numberGone: String { tr("Quello che hai scelto non c'è più: ecco i numeri nuovi.", "What you chose is gone: here are the new numbers.") }
    static var moreNumbers: String { tr("Ce ne sono altri: di' «altri numeri».", "There are more: say “more numbers”.") }
    static var noMoreNumbers: String { tr("Non ce ne sono altri.", "There are no more.") }
    static var firstNumbers: String { tr("Sono già i primi.", "These are the first ones.") }
}
