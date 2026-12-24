// OnlySkyAppCore — the settings window's tabs and texts: one short caption under each section.
import CoreGraphics
import OnlySkyContract

public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general, voice, safety, limits, apiKey

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: return tr("Generale", "General")
        case .voice: return tr("Voce", "Voice")
        case .safety: return tr("Sicurezza", "Safety")
        case .limits: return tr("Limiti", "Limits")
        case .apiKey: return tr("Chiave API", "API Key")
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
    public static var windowTitle: String { tr("Impostazioni di OnlySky", "OnlySky Settings") }
    public static let windowWidth: CGFloat = 560
    /// The content; with the title bar the window stays under about 540 pt: «Generale» fits whole.
    public static let windowHeight: CGFloat = 510

    // Generale
    public static var modeSection: String { tr("Modalità", "Mode") }
    public static var dryRunOption: String { ModeTexts.menuTitle(.dryRun) }
    public static var actOption: String {
        tr("Azione — muove il tuo puntatore, clicca, scrive e preme tasti", "Act — moves your pointer, clicks, types, and presses keys")
    }
    public static var rememberAct: String { tr("Ricorda «Azione» al prossimo avvio", "Remember Act at the next launch") }
    public static var rememberCaption: String {
        tr("Senza «Ricorda», OnlySky riparte in Guida a ogni avvio.", "When this is off, OnlySky starts in Guide every time.")
    }

    /// The bar: where it writes, how big.
    public static var barSection: String { tr("Risposte sullo schermo", "Replies on screen") }
    public static var barPlacePicker: String { tr("Posto", "Position") }
    public static var barPlaceCaption: String {
        tr("Anche a voce: «spostati in alto a destra», «torna al tuo posto».", "Or just say “move to the top right” or “go back to your place”.")
    }
    public static var barPlaceAutomatic: String { tr("Dove copre meno", "Where it covers least") }
    public static var barSizePicker: String { tr("Testo", "Text size") }
    public static var barSizeCaption: String { tr("Anche a voce: «scrivi le risposte più grandi».", "Or just say “make your replies bigger”.") }

    /// What OnlySky remembers of the owner.
    public static var preferencesSection: String { tr("Le tue preferenze", "Your preferences") }
    public static var preferencesPlaceholder: String {
        tr("Per la posta uso Outlook\nRispondi in modo breve", "I use Outlook for email\nKeep your answers short")
    }
    public static var preferencesCaption: String {
        tr(
            "Una per riga, o a voce: «ricorda che…», «dimentica che…». Le conferme restano sempre.",
            "One per line, or just say “remember that…” or “forget that…”. Confirmations always stay on."
        )
    }

    // Voce («La tua voce» is in `OwnerVoiceTexts`)
    public static var voiceSection: String { tr("Voce", "Voice") }
    public static var quickReactionToggle: String { tr("Reagisci appena finisci la frase", "React as soon as you finish speaking") }
    public static var quickReactionCaption: String {
        tr(
            "Riconosce i comandi mentre parli e parte dopo una pausa brevissima.",
            "Recognizes commands while you talk and starts after a very short pause."
        )
    }
    public static var talkKeyPicker: String { tr("Tasto per parlare (tieni premuto)", "Talk key (hold it down)") }
    public static var talkKeyCaption: String {
        tr(
            "Esc due volte ferma tutto. Un tuo clic o tasto sospende un compito in corso; muovere il puntatore no.",
            "Press Esc twice to stop everything. Clicking or typing pauses a running task; moving the pointer doesn’t."
        )
    }

    // Limiti
    public static var limitsSection: String { tr("Durata di un compito", "Time per task") }
    public static var limitsCaption: String {
        tr(
            "Dopo questo tempo dalla tua ultima indicazione il compito si ferma; con «continua» riprende.",
            "A task stops this long after your last instruction; say “continue” to go on."
        )
    }
    public static var monthlySection: String { tr("Spesa mensile", "Monthly spending") }
    public static var paceSection: String { tr("Velocità", "Speed") }
    public static var pacePicker: String { tr("Movimenti del puntatore", "Pointer movements") }
    public static var paceCaption: String { tr("Anche a voce: «vai più veloce», «vai più piano».", "Or just say “go faster” or “go slower”.") }

    public static func seconds(_ seconds: Double) -> String { tr("Tempo: \(Int(seconds)) s", "Time: \(Int(seconds)) s") }

    // Sicurezza
    public static var excludedSection: String { tr("App escluse", "Excluded apps") }
    public static var excludedCaption: String {
        tr(
            "OnlySky non le guarda e non le tocca: nessuna cattura, nessuna azione.",
            "OnlySky never looks at or touches these apps: no screenshots, no actions."
        )
    }
    public static var sensitiveSection: String { tr("App sensibili", "Sensitive apps") }
    public static var sensitiveCaption: String {
        tr("Ogni azione in queste app chiede conferma.", "Every action in these apps asks for your confirmation.")
    }
    public static var chooseApp: String { tr("Scegli app…", "Choose App…") }
    public static var choosePanelMessage: String { tr("Scegli un'app da aggiungere all'elenco", "Choose an app to add to the list") }
    public static var choosePanelPrompt: String { tr("Aggiungi", "Add") }
    public static var bundleIDPlaceholder: String { tr("oppure un bundle ID, es. com.esempio.app", "or a bundle ID, such as com.example.app") }
    public static var add: String { tr("Aggiungi", "Add") }
    public static var remove: String { tr("Rimuovi", "Remove") }
    public static var locked: String { tr("predefinita", "built-in") }
    /// An app Launch Services does not find (not installed, or a system agent).
    public static var notInstalled: String { tr("non trovata", "not found") }
    public static var refused: String { tr("Bundle ID non valido o già presente.", "That bundle ID isn’t valid or is already in the list.") }
    public static var chosenRefused: String {
        tr("Questa app è già nell'elenco o non ha un bundle ID.", "This app is already in the list or has no bundle ID.")
    }

    /// The disclosure row folding the locked defaults that are not installed.
    public static func foldedTitle(_ count: Int) -> String {
        count == 1 ? tr(
            "Un'altra app protetta (non installata)",
            "1 more protected app (not installed)"
        ) : tr(
            "Altre \(count) app protette (non installate)",
            "\(count) more protected apps (not installed)"
        )
    }

    // Chiave API
    public static var apiKeySection: String { tr("Chiave API di Anthropic", "Anthropic API key") }
    public static var apiKeyStatus: String { tr("Chiave nel Portachiavi", "Key in your Keychain") }
    public static var apiKeyPlaceholder: String { tr("Incolla qui la chiave (sk-ant-…)", "Paste your key here (sk-ant-…)") }
    public static var apiKeySave: String { tr("Salva", "Save") }
    public static var apiKeyRemove: String { tr("Rimuovi chiave", "Remove Key") }
    public static var apiKeyCaption: String {
        tr(
            "La crei su platform.claude.com e paghi Anthropic. Resta nel Portachiavi. Senza: solo comandi istantanei, niente chat.",
            "The key is your own: you create it at platform.claude.com, and Anthropic bills you for what OnlySky uses. It stays in your Keychain and is never shown. Without one, you get only instant commands and clicks on things you name, no chat."
        )
    }
}
