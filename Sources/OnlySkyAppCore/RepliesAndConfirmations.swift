// OnlySkyAppCore — the texts of the settings «Risposte» (replies are written on screen; spoken only if the
// owner asks, which is slower) and «Conferme» (Core's `SafetyProfile`: important actions only, or doubtful
// cases too).
import OnlySkyContract
import OnlySkyCore

public enum RepliesTexts {
    public static var sectionTitle: String { tr("Risposte", "Replies") }
    public static var spokenToggle: String { tr("Leggi le risposte ad alta voce", "Read replies aloud") }

    /// The line under the toggle. Off, the speaking voice is not needed (speech recognition is unaffected).
    public static func status(spoken: Bool) -> String {
        spoken
            ? tr(
                "Le risposte compaiono scritte e vengono anche lette ad alta voce (più lento).",
                "Replies appear on screen and are also read aloud (slower)."
            )
            : tr("Le risposte compaiono scritte in basso sullo schermo.", "Replies appear in writing at the bottom of the screen.")
    }
}

public enum ConfirmationTexts {
    public static var sectionTitle: String { tr("Conferme", "Confirmations") }
}

extension SafetyProfile {
    public var title: String {
        switch self {
        case .relaxed: return tr("Solo azioni importanti", "Important actions only")
        case .strict: return tr("Chiedi anche nei casi dubbi", "Ask when in doubt, too")
        }
    }

    /// What is asked, in one plain line.
    public var explanation: String {
        switch self {
        case .relaxed: return tr(
            "Chiede conferma per pagamenti, invio di messaggi, eliminazioni, permessi, app sensibili e il Terminale.",
            "Asks before paying, sending messages, deleting, granting permissions, and acting in sensitive apps or Terminal."
        )
        case .strict: return tr(
            "Chiede anche per pulsanti sconosciuti, contenuti incollati, indirizzi che non hai detto e scorciatoie.",
            "Also asks about unknown buttons, pasted content, addresses you didn’t mention, and shortcuts."
        )
        }
    }
}
