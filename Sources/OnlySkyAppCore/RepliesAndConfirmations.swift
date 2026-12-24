// OnlySkyAppCore — the texts of the settings «Risposte» (replies are written on screen; spoken only if the
// owner asks, which is slower) and «Conferme» (Core's `SafetyProfile`: important actions only, or doubtful
// cases too).
import OnlySkyCore

public enum RepliesTexts {
    public static let sectionTitle = "Risposte"
    public static let spokenToggle = "Leggi le risposte ad alta voce"

    /// The line under the toggle. Off, the speaking voice is not needed (speech recognition is unaffected).
    public static func status(spoken: Bool) -> String {
        spoken
            ? "Le risposte compaiono scritte e vengono anche lette ad alta voce (più lento)."
            : "Le risposte compaiono scritte in basso sullo schermo."
    }
}

public enum ConfirmationTexts {
    public static let sectionTitle = "Conferme"
}

extension SafetyProfile {
    public var title: String {
        switch self {
        case .relaxed: return "Solo azioni importanti"
        case .strict: return "Chiedi anche nei casi dubbi"
        }
    }

    /// What is asked, in one plain line.
    public var explanation: String {
        switch self {
        case .relaxed: return "Chiede conferma per pagamenti, invio di messaggi, eliminazioni, permessi, app sensibili e il Terminale."
        case .strict: return "Chiede anche per pulsanti sconosciuti, contenuti incollati, indirizzi che non hai detto e scorciatoie."
        }
    }
}
