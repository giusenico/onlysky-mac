// OnlySkyAppCore — the two modes as the owner reads them. «Guida» (internally `.dryRun`): OnlySky points
// where to click and explains, and touches nothing. «Azione» (`.act`): it moves the real pointer, clicks and types. Only the
// visible names changed («dry-run» → «Guida», «agisci» → «Azione»); preference keys and stored values did
// not. Here: the menu's titles, the one-time explanation before «Azione», and the onboarding's lines.
import Foundation
import OnlySkyContract

public enum ModeTexts {
    /// The status menu's radio items (the settings' Guida option is the same line).
    public static func menuTitle(_ mode: ExecutionMode) -> String {
        switch mode {
        case .dryRun: return "Guida — indica dove cliccare, non tocca nulla"
        case .act: return "Azione — muove il puntatore, clicca e scrive davvero"
        }
    }

    // The one-time explanation before the first switch to «Azione».
    public static let explanationTitle = "Passare ad «Azione»?"
    public static let explanationBody = """
        In modalità «Azione» OnlySky usa il Mac al tuo posto: muove il tuo puntatore, clicca, scrive e preme tasti nell'app in primo piano.

        • Le azioni rischiose (inviare, pagare, eliminare, chiudere senza salvare…) chiedono sempre conferma \
        in una finestra separata: un tuo clic approva, Esc annulla. La voce non approva mai.
        • Esc due volte ferma tutto. Un tuo clic o un tuo tasto sospende il compito; muovere il mouse no.
        • Puoi cambiare idea mentre lavora: «lascia stare, apri Spotify».
        • Le app escluse (gestori di password, Accesso Portachiavi, OnlySky stesso) non vengono mai toccate.
        • Al prossimo avvio torna in Guida, a meno che tu non scelga «Ricorda» nelle impostazioni.
        """
    public static let stayButton = "Resta in Guida"
    public static let activateButton = "Attiva «Azione»"

    // Onboarding.
    public static let onboardingIntro =
        "Parla o scrivi a OnlySky: per chiedergli qualcosa, fare due chiacchiere o fargli usare il Mac. Puoi cambiare idea mentre lavora. "
        + "Si parte in Guida: indica dove cliccare, senza toccare nulla. In Azione muove il tuo puntatore, clicca e scrive."
    public static let onboardingTryTitle = "Prova in Guida"
}
