// OnlySkyAppCore — the settings window's tabs and texts: one short caption under each section.
import CoreGraphics

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general, voice, safety, limits, apiKey

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: return "Generale"
        case .voice: return "Voce"
        case .safety: return "Sicurezza"
        case .limits: return "Limiti"
        case .apiKey: return "Chiave API"
        }
    }

    public var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .voice: return "waveform"
        case .safety: return "lock.shield"
        case .limits: return "gauge.with.dots.needle.33percent"
        case .apiKey: return "key"
        }
    }
}

public enum SettingsTexts {
    public static let windowTitle = "Impostazioni di OnlySky"
    public static let windowWidth: CGFloat = 560
    /// The content; with the title bar the window stays under about 540 pt: «Generale» fits whole.
    public static let windowHeight: CGFloat = 510

    // Generale
    public static let modeSection = "Modalità"
    public static let dryRunOption = ModeTexts.menuTitle(.dryRun)
    public static let actOption = "Azione — muove il tuo puntatore, clicca, scrive e preme tasti"
    public static let rememberAct = "Ricorda «Azione» al prossimo avvio"
    public static let rememberCaption = "Senza «Ricorda», OnlySky riparte in Guida a ogni avvio."

    /// The bar: where it writes, how big.
    public static let barSection = "Risposte sullo schermo"
    public static let barPlacePicker = "Posto"
    public static let barPlaceCaption = "Anche a voce: «spostati in alto a destra», «torna al tuo posto»."
    public static let barPlaceAutomatic = "Dove copre meno"
    public static let barSizePicker = "Testo"
    public static let barSizeCaption = "Anche a voce: «scrivi le risposte più grandi»."

    /// What OnlySky remembers of the owner.
    public static let preferencesSection = "Le tue preferenze"
    public static let preferencesPlaceholder = "Per la posta uso Outlook\nRispondi in modo breve"
    public static let preferencesCaption = "Una per riga, o a voce: «ricorda che…», «dimentica che…». Le conferme restano sempre."

    // Voce («La tua voce» is in `OwnerVoiceTexts`)
    public static let voiceSection = "Voce"
    public static let quickReactionToggle = "Reagisci appena finisci la frase"
    public static let quickReactionCaption = "Riconosce i comandi mentre parli e parte dopo una pausa brevissima."
    public static let talkKeyPicker = "Tasto per parlare (tieni premuto)"
    public static let talkKeyCaption = "Esc due volte ferma tutto. Un tuo clic o tasto sospende un compito in corso; muovere il puntatore no."

    // Limiti
    public static let limitsSection = "Durata di un compito"
    public static let limitsCaption = "Dopo questo tempo dalla tua ultima indicazione il compito si ferma; con «continua» riprende."
    public static let monthlySection = "Spesa mensile"
    public static let paceSection = "Velocità"
    public static let pacePicker = "Movimenti del puntatore"
    public static let paceCaption = "Anche a voce: «vai più veloce», «vai più piano»."

    public static func seconds(_ seconds: Double) -> String { "Tempo: \(Int(seconds)) s" }

    // Sicurezza
    public static let excludedSection = "App escluse"
    public static let excludedCaption = "OnlySky non le guarda e non le tocca: nessuna cattura, nessuna azione."
    public static let sensitiveSection = "App sensibili"
    public static let sensitiveCaption = "Ogni azione in queste app chiede conferma."
    public static let chooseApp = "Scegli app…"
    public static let choosePanelMessage = "Scegli un'app da aggiungere all'elenco"
    public static let choosePanelPrompt = "Aggiungi"
    public static let bundleIDPlaceholder = "oppure un bundle ID, es. com.esempio.app"
    public static let add = "Aggiungi"
    public static let remove = "Rimuovi"
    public static let locked = "predefinita"
    /// An app Launch Services does not find (not installed, or a system agent).
    public static let notInstalled = "non trovata"
    public static let refused = "Bundle ID non valido o già presente."
    public static let chosenRefused = "Questa app è già nell'elenco o non ha un bundle ID."

    /// The disclosure row folding the locked defaults that are not installed.
    public static func foldedTitle(_ count: Int) -> String {
        count == 1 ? "Un'altra app protetta (non installata)" : "Altre \(count) app protette (non installate)"
    }

    // Chiave API
    public static let apiKeySection = "Chiave API di Anthropic"
    public static let apiKeyStatus = "Chiave nel Portachiavi"
    public static let apiKeyPlaceholder = "Incolla qui la chiave (sk-ant-…)"
    public static let apiKeySave = "Salva"
    public static let apiKeyRemove = "Rimuovi chiave"
    public static let apiKeyCaption = "Resta solo nel Portachiavi e non viene mai mostrata. Senza: solo comandi istantanei e clic per etichetta, niente chat."
}
