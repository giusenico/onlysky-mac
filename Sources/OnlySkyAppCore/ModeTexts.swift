// OnlySkyAppCore — the two modes as the owner reads them. «Guida» / “Guide” (internally `.dryRun`): OnlySky points
// where to click and explains, and touches nothing. «Azione» / “Act” (`.act`): it moves the real pointer, clicks and types. Only the
// visible names changed («dry-run» → «Guida», «agisci» → «Azione»); preference keys and stored values did
// not. Here: the menu's titles, the one-time explanation before «Azione», and the onboarding's lines.
import Foundation
import OnlySkyContract

public enum ModeTexts {
    /// The status menu's radio items (the settings' Guida option is the same line).
    public static func menuTitle(_ mode: ExecutionMode) -> String {
        switch mode {
        case .dryRun: return tr("Guida — indica dove cliccare, non tocca nulla", "Guide — shows where to click, touches nothing")
        case .act: return tr("Azione — muove il puntatore, clicca e scrive davvero", "Act — moves your pointer, clicks, and types")
        }
    }

    // The one-time explanation before the first switch to «Azione».
    public static var explanationTitle: String { tr("Passare ad «Azione»?", "Switch to Act?") }
    public static var explanationBody: String {
        tr(
            """
            In modalità «Azione» OnlySky usa il Mac al tuo posto: muove il tuo puntatore, clicca, scrive e preme tasti nell'app in primo piano.

            • Le azioni rischiose (inviare, pagare, eliminare, chiudere senza salvare…) chiedono sempre conferma \
            in una finestra separata: un tuo clic approva, Esc annulla. La voce non approva mai.
            • Esc due volte ferma tutto. Un tuo clic o un tuo tasto sospende il compito; muovere il mouse no.
            • Puoi cambiare idea mentre lavora: «lascia stare, apri Spotify».
            • Le app escluse (gestori di password, Accesso Portachiavi, OnlySky stesso) non vengono mai toccate.
            • Al prossimo avvio torna in Guida, a meno che tu non scelga «Ricorda» nelle impostazioni.
            """,
            """
            In Act, OnlySky uses the Mac for you: it moves your pointer, clicks, types, and presses keys in the app in front.

            • Risky actions (sending, paying, deleting, closing without saving…) always ask for confirmation \
            in a separate window: your click approves, Esc cancels. Your voice never approves.
            • Press Esc twice to stop everything. If you click or type, the task pauses; moving the mouse doesn’t pause it.
            • You can change your mind while it works: “never mind, open Spotify”.
            • Excluded apps (password managers, Keychain Access, OnlySky itself) are never touched.
            • The next time you open OnlySky it’s back in Guide, unless you choose “Remember” in Settings.
            """
        )
    }
    public static var stayButton: String { tr("Resta in Guida", "Stay in Guide") }
    public static var activateButton: String { tr("Attiva «Azione»", "Turn On Act") }

    // Onboarding.
    public static var onboardingIntro: String {
        tr(
            "Parla o scrivi a OnlySky: per chiedergli qualcosa, fare due chiacchiere o fargli usare il Mac. Puoi cambiare idea mentre lavora. "
                + "Si parte in Guida: indica dove cliccare, senza toccare nulla. In Azione muove il tuo puntatore, clicca e scrive.",
            "OnlySky is an assistant for your Mac. Talk to it or type: ask a question, have a chat, or tell it what to do on the Mac. You can change your "
                + "mind while it works. It starts in Guide mode: it shows you where to click and touches nothing. In Act mode, it moves your pointer, clicks, and types."
        )
    }
    public static var onboardingTryTitle: String { tr("Prova in Guida", "Try it in Guide") }
}
