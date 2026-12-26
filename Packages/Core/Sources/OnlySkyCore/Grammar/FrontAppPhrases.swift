// OnlySkyCore — what is asked of the app in front, and is certain only once that app is known: its window to be closed, a new mail in Mail, a
// new note in Notes. In any other app the planner sees to it.
//
// They are looked for only with the screen read (`Router`): so they are never plain, and what is said of a real window goes past the judge,
// politely or not (`OpenMicRoomOrders`), but for a plain order in the owner's own voice while they talk with OnlySky.
import OnlySkyContract

public enum FrontAppPhrases {
    /// `utterance`, whole, on `snapshot`; nil when it is about something else, or not certain here.
    static func actions(_ utterance: String, in snapshot: UISnapshot) -> [Action]? {
        guard let command = command(utterance) else { return nil }
        switch command {
        case .closeWindow: return [WindowButton.close.action]
        case .newMail: return SafetyPolicy.matches(snapshot.bundleID, anyOf: ["com.apple.mail"]) ? newOne : nil
        case .newNote: return SafetyPolicy.matches(snapshot.bundleID, anyOf: ["com.apple.Notes"]) ? newOne : nil
        case .previousApp: return nil
        }
    }

    /// «Torna all'app di prima»: which one that is, only the session knows.
    public static func asksForPreviousApp(_ utterance: String) -> Bool { command(utterance) == .previousApp }

    private enum Command { case closeWindow, newMail, newNote, previousApp }

    private static let newOne: [Action] = [.key(KeyChord(modifiers: [.cmd], key: "n"))]
    private static let longest = 14

    private static func command(_ utterance: String) -> Command? {
        let words = TextNormalizer.words(utterance)
        guard (2...longest).contains(words.count) else { return nil }
        let bare = BoardPhrases.withoutCourtesy(words)
        // «Nuova mail?» asks whether there is any; «puoi creare una nuova mail?» asks for one.
        if utterance.contains("?"), bare == words { return nil }
        return phrases[words.joined(separator: " ")] ?? phrases[bare.joined(separator: " ")]
    }

    private static let phrases: [String: Command] = {
        var table: [String: Command] = [:]
        func add(_ command: Command, _ lists: [String]...) {
            for phrase in lists.dropFirst().reduce(lists.first ?? [], { EnglishSpeech.each($0, $1) }) { table[TextNormalizer.words(phrase).joined(separator: " ")] = command }
        }
        add(.closeWindow, ["chiudi", "chiudimi", "chiudere", "chiudermi"], ["la finestra", "questa finestra", "la finestra attiva", "la finestra davanti", "finestra"])
        add(.closeWindow, ["close"], ["the window", "this window", "the front window", "the current window", "window", "my window"])

        let previous = ["di prima", "precedente"]
        add(.previousApp, ["torna", "tornare", "vai", "passa", "ritorna"], ["all'app", "all'applicazione", "alla app"], previous)
        add(.previousApp, ["riapri", "rimetti davanti", "riporta davanti", "torna su", "mostrami", ""], ["l'app", "l'applicazione"], previous)
        add(.previousApp, ["app", "applicazione"], ["precedente"])
        add(.previousApp, ["go", "go back", "switch", "switch back", "get back", "take me back", "return", "back"], ["to"], ["the previous app", "the last app", "the previous application", "the app I was in", "the app I was using", "the app from before"])
        add(.previousApp, ["previous app", "the previous app"])

        // «Apri nuova mail», "open new mail": perhaps the one that has just come. With «una» it is one to write.
        add(.newMail, ["apri una", "aprimi una", "aprire una"], ["nuova mail", "nuova email", "nuova e-mail"])
        add(.newMail, ["open a"], ["new email", "new e-mail", "new mail", "new message"])
        add(.newNote, ["apri una nuova nota", "aprimi una nuova nota", "open a new note"])
        let make = ["", "crea", "creami", "fai", "fammi", "inizia", "comincia", "creare", "iniziare", "scrivi", "scrivere"]
        add(.newMail, make, ["una", ""], ["nuova mail", "nuova email", "nuova e-mail"])
        add(.newMail, make, ["un", ""], ["nuovo messaggio"])
        add(.newNote, make, ["una", ""], ["nuova nota"])
        let makeInEnglish = ["", "create", "make", "make me", "start", "write", "compose"]
        add(.newMail, makeInEnglish, ["a", ""], ["new email", "new e-mail", "new mail", "new message"])
        add(.newNote, makeInEnglish, ["a", ""], ["new note"])
        return table
    }()
}
