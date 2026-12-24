// OnlySkyAppCore — every word the app says about the owner's voice. What Kit says (on the bar, or why a sentence was refused)
// is Kit's.
import Foundation
import OnlySkyContract
import OnlySkyKit

public enum OwnerVoiceTexts {
    // Impostazioni › Voce › La tua voce
    public static var section: String { tr("La tua voce", "Your voice") }
    public static var purpose: String {
        tr("OnlySky può imparare la tua voce e, se vuoi, ascoltare solo te.", "OnlySky can learn your voice and, if you like, listen only to you.")
    }
    public static var convenience: String {
        tr(
            "È una comodità, non una serratura: una registrazione può ingannarla. L'impronta resta su questo Mac.",
            "It’s a convenience, not a lock: a recording can fool it. Your voiceprint stays on this Mac."
        )
    }
    public static var download: String { tr("Scarica il riconoscitore", "Download the Voice Recognizer") }
    public static var retry: String { tr("Riprova", "Try Again") }
    public static var cancel: String { tr("Annulla", "Cancel") }
    public static var learn: String { tr("Impara la mia voce…", "Learn My Voice…") }
    public static var learnTitle: String { tr("Non conosco ancora la tua voce", "I don’t know your voice yet") }
    public static var learnCaption: String {
        tr("Cinque frasi da leggere ad alta voce, in un posto tranquillo.", "Five sentences to read aloud, somewhere quiet.")
    }
    public static var learnAgain: String { tr("Impara di nuovo…", "Learn It Again…") }
    public static var learnedTitle: String { tr("Conosco la tua voce", "I know your voice") }
    public static var learnedCaption: String {
        tr(
            "Se la impari di nuovo, quella di adesso vale fino all'ultima frase.",
            "If I learn it again, what I know now stays in use until the last sentence."
        )
    }
    public static var onlyOwner: String { tr("Ascolta solo me", "Listen Only to Me") }
    public static var forget: String { tr("Dimentica la mia voce", "Forget My Voice") }

    public static var forgetQuestion: String { tr("Dimenticare la tua voce?", "Forget your voice?") }
    public static var forgetExplanation: String {
        tr(
            "L'impronta della tua voce viene cancellata da questo Mac e OnlySky torna ad ascoltare tutti. Potrai impararla di nuovo.",
            "Your voiceprint is deleted from this Mac, and OnlySky goes back to listening to everyone. It can learn your voice again later."
        )
    }
    public static var forgetConfirm: String { tr("Dimentica", "Forget") }

    public static var noSession: String {
        tr("OnlySky non è ancora pronto: riprova tra un attimo.", "OnlySky isn’t ready yet: try again in a moment.")
    }
    public static var downloadInterrupted: String { tr("Download interrotto: riprova.", "Download interrupted: try again.") }

    public static func onlyOwnerCaption(available: Bool) -> String {
        available
            ? tr(
                "Danno comandi solo la tua voce e il tasto per parlare. Fermare OnlySky può farlo chiunque.",
                "Only your voice and the talk key can give commands. Anyone can stop OnlySky."
            )
            : tr("Si attiva dopo aver imparato la tua voce.", "Available once OnlySky has learned your voice.")
    }

    public static func downloading(percent: Int) -> String { tr(
        "Scarico il riconoscitore: \(percent)%",
        "Downloading the voice recognizer: \(percent)%"
    ) }

    public static func downloadTitle(after download: OwnerVoiceModel.Download) -> String {
        if case .failed = download { return retry }
        return self.download
    }

    public static func downloadFailed(_ reason: String) -> String {
        tr(
            "Download non riuscito: \(sentence(reason)) Controlla la connessione e riprova.",
            "Download failed: \(sentence(reason)) Check your connection and try again."
        )
    }

    public static func forgetFailed(_ reason: String) -> String { tr(
        "Non ho cancellato la tua voce: \(sentence(reason)) Riprova.",
        "Your voice wasn’t deleted: \(sentence(reason)) Try again."
    ) }

    /// The menu has «Ascolta solo me» once a voice is learned; while it is on, whatever happened to the voice.
    public static func showsInMenu(_ state: OwnerVoiceState) -> Bool { state.isVoiceLearned || state.onlyOwner }

    // The learning window
    public static var windowTitle: String { tr("OnlySky — la tua voce", "OnlySky — Your Voice") }
    public static var learningTitle: String { tr("Imparo la tua voce", "Learning your voice") }
    public static var learningIntro: String {
        tr(
            "Mettiti in un posto tranquillo, senza altre voci. Leggi la frase ad alta voce, con calma: poi vado avanti da solo.",
            "Find a quiet place, with no other voices. Read the sentence aloud, taking your time: then I move on by myself."
        )
    }
    public static var starting: String { tr("Preparo il microfono…", "Getting the microphone ready…") }
    public static var hearing: String { tr("Ti ascolto…", "Listening…") }
    public static var checking: String { tr("Un attimo: metto insieme le frasi…", "One moment: putting the sentences together…") }
    public static var earlierDropped: String {
        tr("Le prime frasi erano di un'altra voce: ne servono ancora.", "The first sentences were in another voice: I need a few more.")
    }
    public static var learnedHeadline: String { tr("Ho imparato la tua voce", "I’ve learned your voice") }
    public static var learningFailedTitle: String { tr("Non ho imparato la tua voce", "I didn’t learn your voice") }
    public static var learningStopped: String {
        tr("Mi sono fermato prima della fine: non è cambiato niente. Riprova.", "I stopped before the end: nothing has changed. Try again.")
    }
    public static var done: String { tr("Fine", "Done") }
    public static var close: String { tr("Chiudi", "Close") }

    public static func progress(_ step: Int, of asked: Int) -> String { tr("Frase \(step) di \(asked)", "Sentence \(step) of \(asked)") }

    public static func learnedBody(onlyOwner: Bool) -> String {
        onlyOwner
            ? tr("Continuo ad ascoltare solo te.", "I still listen only to you.")
            : tr(
                "Per ora ascolto ancora tutti. Per farmi ascoltare solo te, attiva «\(self.onlyOwner)» nelle Impostazioni o nel menu di OnlySky.",
                "For now I still listen to everyone. If I should listen only to you, turn on “\(self.onlyOwner)” in Settings or in the OnlySky menu."
            )
    }

    private static func sentence(_ text: String) -> String {
        let clean = DisplayText.clean(text, maxLength: 200)
        return clean.last.map { ".!?…".contains($0) } == true ? clean : clean + "."
    }
}
