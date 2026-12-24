// OnlySkyAppCore — every word the app says about the owner's voice. What Kit says (on the bar, or why a sentence was refused)
// is Kit's.
import Foundation
import OnlySkyKit

public enum OwnerVoiceTexts {
    // Impostazioni › Voce › La tua voce
    public static let section = "La tua voce"
    public static let purpose = "OnlySky può imparare la tua voce e, se vuoi, ascoltare solo te."
    public static let convenience = "È una comodità, non una serratura: una registrazione può ingannarla. L'impronta resta su questo Mac."
    public static let download = "Scarica il riconoscitore"
    public static let retry = "Riprova"
    public static let cancel = "Annulla"
    public static let learn = "Impara la mia voce…"
    public static let learnTitle = "Non conosco ancora la tua voce"
    public static let learnCaption = "Cinque frasi da leggere ad alta voce, in un posto tranquillo."
    public static let learnAgain = "Impara di nuovo…"
    public static let learnedTitle = "Conosco la tua voce"
    public static let learnedCaption = "Se la impari di nuovo, quella di adesso vale fino all'ultima frase."
    public static let onlyOwner = "Ascolta solo me"
    public static let forget = "Dimentica la mia voce"

    public static let forgetQuestion = "Dimenticare la tua voce?"
    public static let forgetExplanation = "L'impronta della tua voce viene cancellata da questo Mac e OnlySky torna ad ascoltare tutti. Potrai impararla di nuovo."
    public static let forgetConfirm = "Dimentica"

    public static let noSession = "OnlySky non è ancora pronto: riprova tra un attimo."
    public static let downloadInterrupted = "Download interrotto: riprova."

    public static func onlyOwnerCaption(available: Bool) -> String {
        available
            ? "Danno comandi solo la tua voce e il tasto per parlare. Fermare OnlySky può farlo chiunque."
            : "Si attiva dopo aver imparato la tua voce."
    }

    public static func downloading(percent: Int) -> String { "Scarico il riconoscitore: \(percent)%" }

    public static func downloadTitle(after download: OwnerVoiceModel.Download) -> String {
        if case .failed = download { return retry }
        return self.download
    }

    public static func downloadFailed(_ reason: String) -> String {
        "Download non riuscito: \(sentence(reason)) Controlla la connessione e riprova."
    }

    public static func forgetFailed(_ reason: String) -> String { "Non ho cancellato la tua voce: \(sentence(reason)) Riprova." }

    /// The menu has «Ascolta solo me» once a voice is learned; while it is on, whatever happened to the voice.
    public static func showsInMenu(_ state: OwnerVoiceState) -> Bool { state.isVoiceLearned || state.onlyOwner }

    // The learning window
    public static let windowTitle = "OnlySky — la tua voce"
    public static let learningTitle = "Imparo la tua voce"
    public static let learningIntro = "Mettiti in un posto tranquillo, senza altre voci. Leggi la frase ad alta voce, con calma: poi vado avanti da solo."
    public static let starting = "Preparo il microfono…"
    public static let hearing = "Ti ascolto…"
    public static let checking = "Un attimo: metto insieme le frasi…"
    public static let earlierDropped = "Le prime frasi erano di un'altra voce: ne servono ancora."
    public static let learnedHeadline = "Ho imparato la tua voce"
    public static let learningFailedTitle = "Non ho imparato la tua voce"
    public static let learningStopped = "Mi sono fermato prima della fine: non è cambiato niente. Riprova."
    public static let done = "Fine"
    public static let close = "Chiudi"

    public static func progress(_ step: Int, of asked: Int) -> String { "Frase \(step) di \(asked)" }

    public static func learnedBody(onlyOwner: Bool) -> String {
        onlyOwner
            ? "Continuo ad ascoltare solo te."
            : "Per ora ascolto ancora tutti. Per farmi ascoltare solo te, attiva «\(self.onlyOwner)» nelle Impostazioni o nel menu di OnlySky."
    }

    private static func sentence(_ text: String) -> String {
        let clean = ItalianText.clean(text, maxLength: 200)
        return clean.last.map { ".!?…".contains($0) } == true ? clean : clean + "."
    }
}
