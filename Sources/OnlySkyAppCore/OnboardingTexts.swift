// OnlySkyAppCore — the words of the first window, which a stranger reads before knowing anything of OnlySky (the modes' lines are in
// `ModeTexts`, the permissions' in `PermissionRow`, the key's in `SettingsTexts`).
import OnlySkyContract

public enum OnboardingTexts {
    public static var windowTitle: String { tr("OnlySky — permessi e voce", "OnlySky — Permissions and Voice") }
    static var welcome: String { tr("Benvenuto in OnlySky", "Welcome to OnlySky") }
    static var permissions: String { tr("Permessi", "Permissions") }
    static var permissionsNote: String {
        tr(
            "Lo stato si aggiorna da solo. I permessi vanno concessi a OnlySky.app; il tasto per parlare si attiva appena c'è l'Accessibilità.",
            "This list updates by itself. In System Settings, turn on the switch next to OnlySky. The talk key works as soon as Accessibility is on."
        )
    }
    static var voice: String { tr("Voce", "Voice") }
    static var apiKey: String { tr("Chiave API (facoltativa)", "API key (optional)") }
    static var tryIt: String {
        tr(
            "Apri il menu di OnlySky nella barra dei menu, scrivi «scorri giù» e premi Invio: la barra in basso mostra cosa farebbe, senza toccare nulla.",
            "Click the cloud in the menu bar, type “scroll down”, and press Return. The bar at the bottom of the screen shows what it would do, without touching anything."
        )
    }
    static var close: String { tr("Chiudi", "Close") }

    static var voiceToDownload: String {
        tr(
            "Il riconoscimento vocale gira sul Mac. Il modello va scaricato una volta sola (circa 480 MB); fino ad allora puoi scrivere dal menu di OnlySky.",
            "Speech recognition runs on your Mac. Its model is a one-time download of about 480\u{00A0}MB; until then, you can type in the OnlySky menu."
        )
    }
    static var voicePreparing: String {
        tr(
            "Scarico e preparo il modello vocale… (la prima volta può richiedere qualche minuto)",
            "Downloading and setting up the speech model… (the first time can take a few minutes)"
        )
    }
    static var voiceReady: String {
        tr(
            "Voce pronta: tieni premuto il tasto per parlare e di' «cosa posso dire?», o attiva l'ascolto continuo dal menu.",
            "Voice is ready: hold down the talk key and say “what can I say?”, or turn on continuous listening in the menu."
        )
    }
    static var retry: String { tr("Riprova", "Try Again") }
}
