// OnlySkyAppCore — the texts of the settings «Risposte» (replies are written on screen; spoken only if the
// owner asks, which is slower) and «Conferme» (Core's `SafetyProfile`: important actions only, or doubtful
// cases too).
import OnlySkyContract
import OnlySkyCore

public enum RepliesTexts {
    public static var sectionTitle: String { tr("Risposte", "Replies") }
    public static var spokenToggle: String { tr("Leggi le risposte ad alta voce", "Read replies aloud") }

    /// The line under the toggle. Off, the speaking voice is not needed (speech recognition is unaffected), but for the alerts if they are spoken.
    public static func status(spoken: Bool, alerts: Bool) -> String {
        if spoken {
            return tr(
                "Le risposte compaiono scritte e vengono anche lette ad alta voce (più lento).",
                "Replies appear on screen and are also read aloud (slower)."
            )
        }
        return alerts
            ? tr(
                "Le risposte compaiono scritte sullo schermo. A voce ti dice solo gli avvisi, se il Mac non è muto e nessuno parla.",
                "Replies appear in writing on the screen. Only alerts are spoken, unless the Mac is muted or somebody speaks."
            )
            : tr("Le risposte compaiono scritte sullo schermo.", "Replies appear in writing on the screen.")
    }
}

public enum ConfirmationTexts {
    public static var sectionTitle: String { tr("Conferme", "Approvals") }
    public static var soundToggle: String { tr("Un suono quando serve il tuo clic o scatta un avviso", "A sound when your click is needed or an alert goes off") }
    public static var alertVoiceToggle: String { tr("Gli avvisi anche a voce", "Speak alerts too") }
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
