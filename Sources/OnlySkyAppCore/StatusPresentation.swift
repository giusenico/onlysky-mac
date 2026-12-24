// OnlySkyAppCore — the menu-bar icon for each of the six session states, and the status menu's
// labels and short lines.
import Foundation
import OnlySkyContract
import OnlySkyKit

/// Titles of the status menu that other texts point at (the bar, notes), so they always match.
public enum StatusMenuLabels {
    public static let more = "Altro"
    public static let permissionsAndVoice = "Permessi e voce…"
    /// Where «Permessi e voce…» is: inside «Altro».
    public static let permissionsAndVoicePath = "\(more) › \(permissionsAndVoice)"
    public static let settings = "Impostazioni…"
    public static let journal = "Apri il diario"
    public static let quit = "Esci da OnlySky"
    public static let stop = "Ferma tutto"
    /// Shown under «Ferma tutto»: the kill switch that works everywhere.
    public static let stopHint = "Esc Esc"
    public static let continuousListening = "Ascolto continuo"
    public static let continuousListeningHint = "Microfono sempre aperto: parla con OnlySky quando vuoi, senza premere tasti"
    /// The menu's text field.
    public static let commandPlaceholder = "Scrivi una richiesta o una domanda e premi Invio"
    public static let lastReply = "Ultima risposta…"
    public static let lastReplyPreviewLength = 40
    public static let lastReplyWindowTitle = "OnlySky — ultima risposta"

    /// Shown under «Ascolto continuo»: how to toggle it without the menu (the configured talk key).
    public static func continuousListeningShortcut(_ key: TalkKeyChoice) -> String {
        "tocco breve di \(key.shortName)"
    }

    /// The item's tooltip: a one-line preview of the reply.
    public static func lastReplyPreview(_ reply: String) -> String {
        let oneLine = reply.split(whereSeparator: \.isNewline).joined(separator: " ")
        return ItalianText.quoted(oneLine, maxLength: lastReplyPreviewLength)
    }
}

/// The menu's short lines: what OnlySky is doing, and one line only when something needs the owner.
public enum StatusMenuLines {
    public static let talkKeyInactive = "Concedi Accessibilità (\(StatusMenuLabels.permissionsAndVoicePath)) per il tasto per parlare"
    public static let keyMissing = "Manca la chiave API (\(StatusMenuLabels.settings) › Chiave API)"
    public static let voiceToPrepare = "Voce da scaricare (\(StatusMenuLabels.permissionsAndVoicePath))"
    public static let voicePreparing = "Voce in preparazione…"
    public static let voiceUnavailable = "Voce non disponibile (\(StatusMenuLabels.permissionsAndVoicePath))"
    static let maxErrorLength = 90

    /// «OnlySky — pronto», with «· Guida» only in Guida (dry-run).
    public static func state(_ state: SessionState, mode: ExecutionMode, continuousListening: Bool = false) -> String {
        let label = StatusPresentation(state: state, continuousListening: continuousListening).label
        return mode == .dryRun ? "OnlySky — \(label) · \(ItalianText.modeName(mode))" : "OnlySky — \(label)"
    }

    /// The most pressing problem, or nil when all is well: a start error, the talk key without
    /// Accessibility, the API key missing, the voice not ready (in that order).
    public static func problem(startError: String?, talkKeyActive: Bool, keyPresent: Bool, voice: VoicePreparationModel.Phase) -> String? {
        if let startError { return ItalianText.clean(startError, maxLength: maxErrorLength) }
        if !talkKeyActive { return talkKeyInactive }
        if !keyPresent { return keyMissing }
        switch voice {
        case .ready: return nil
        case .notPrepared: return voiceToPrepare
        case .preparing: return voicePreparing
        case .failed: return voiceUnavailable
        }
    }

    /// «Ferma tutto» does something only while a turn or a task runs, or listening is on.
    public static func stopEnabled(state: SessionState, continuousListening: Bool) -> Bool {
        state != .idle || continuousListening
    }
}

public struct StatusPresentation: Equatable, Sendable {
    /// SF Symbol shown as the status item's template image.
    public let symbolName: String
    public let label: String

    /// While continuous listening is on and the session rests, the icon says so («ear»); every other
    /// state keeps its own icon.
    public init(state: SessionState, continuousListening: Bool) {
        self.init(state: state)
        if continuousListening, state == .idle {
            self = StatusPresentation(symbolName: "ear", label: "in ascolto")
        }
    }

    private init(symbolName: String, label: String) {
        self.symbolName = symbolName
        self.label = label
    }

    public init(state: SessionState) {
        switch state {
        case .idle: (symbolName, label) = ("cloud", "pronto")
        case .listening: (symbolName, label) = ("waveform", "ascolto")
        case .thinking: (symbolName, label) = ("ellipsis.bubble", "penso")
        case .acting: (symbolName, label) = ("cursorarrow.click", "agisco")
        case .awaitingConfirmation: (symbolName, label) = ("exclamationmark.shield", "in attesa di conferma")
        case .background: (symbolName, label) = ("clock.arrow.circlepath", "in background")
        }
    }
}
