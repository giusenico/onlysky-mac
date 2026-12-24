// OnlySkyAppCore — the menu-bar icon for each of the six session states, and the status menu's
// labels and short lines.
import Foundation
import OnlySkyContract
import OnlySkyKit

/// Titles of the status menu that other texts point at (the bar, notes), so they always match.
public enum StatusMenuLabels {
    public static var more: String { tr("Altro", "More") }
    public static var permissionsAndVoice: String { tr("Permessi e voce…", "Permissions and Voice…") }
    /// Where «Permessi e voce…» is: inside «Altro».
    public static var permissionsAndVoicePath: String { "\(more) › \(permissionsAndVoice)" }
    public static var settings: String { tr("Impostazioni…", "Settings…") }
    public static var journal: String { tr("Apri il diario", "Open the Activity Log") }
    public static var quit: String { tr("Esci da OnlySky", "Quit OnlySky") }
    public static var stop: String { tr("Ferma tutto", "Stop Everything") }
    /// Shown under «Ferma tutto»: the kill switch that works everywhere.
    public static let stopHint = "Esc Esc"
    public static var continuousListening: String { tr("Ascolto continuo", "Continuous Listening") }
    public static var continuousListeningHint: String {
        tr(
            "Microfono sempre aperto: parla con OnlySky quando vuoi, senza premere tasti",
            "The microphone stays on: talk to OnlySky whenever you like, without pressing any key"
        )
    }
    /// The menu's text field.
    public static var commandPlaceholder: String {
        tr("Scrivi una richiesta o una domanda e premi Invio", "Type a request or a question and press Return")
    }
    public static var lastReply: String { tr("Ultima risposta…", "Last Reply…") }
    public static let lastReplyPreviewLength = 40
    public static var lastReplyWindowTitle: String { tr("OnlySky — ultima risposta", "OnlySky — Last Reply") }

    /// Shown under «Ascolto continuo»: how to toggle it without the menu (the configured talk key).
    public static func continuousListeningShortcut(_ key: TalkKeyChoice) -> String {
        tr("tocco breve di \(key.shortName)", "quick tap on \(key.shortName)")
    }

    /// The item's tooltip: a one-line preview of the reply.
    public static func lastReplyPreview(_ reply: String) -> String {
        let oneLine = reply.split(whereSeparator: \.isNewline).joined(separator: " ")
        return DisplayText.quoted(oneLine, maxLength: lastReplyPreviewLength)
    }
}

/// The menu's short lines: what OnlySky is doing, and one line only when something needs the owner.
public enum StatusMenuLines {
    public static var talkKeyInactive: String {
        tr(
            "Concedi Accessibilità (\(StatusMenuLabels.permissionsAndVoicePath)) per il tasto per parlare",
            "The talk key needs Accessibility (\(StatusMenuLabels.permissionsAndVoicePath))"
        )
    }
    public static var keyMissing: String {
        tr("Manca la chiave API (\(StatusMenuLabels.settings) › Chiave API)", "API key missing (\(StatusMenuLabels.settings) › API Key)")
    }
    public static var voiceToPrepare: String {
        tr("Voce da scaricare (\(StatusMenuLabels.permissionsAndVoicePath))", "Voice not downloaded (\(StatusMenuLabels.permissionsAndVoicePath))")
    }
    public static var voicePreparing: String { tr("Voce in preparazione…", "Getting voice ready…") }
    public static var voiceUnavailable: String {
        tr("Voce non disponibile (\(StatusMenuLabels.permissionsAndVoicePath))", "Voice not available (\(StatusMenuLabels.permissionsAndVoicePath))")
    }
    static let maxErrorLength = 90

    /// «OnlySky — pronto», with «· Guida» only in Guida (dry-run).
    public static func state(_ state: SessionState, mode: ExecutionMode, continuousListening: Bool = false) -> String {
        let label = StatusPresentation(state: state, continuousListening: continuousListening).label
        return mode == .dryRun ? "OnlySky — \(label) · \(DisplayText.modeName(mode))" : "OnlySky — \(label)"
    }

    /// The most pressing problem, or nil when all is well: a start error, the talk key without
    /// Accessibility, the API key missing, the voice not ready (in that order).
    public static func problem(startError: String?, talkKeyActive: Bool, keyPresent: Bool, voice: VoicePreparationModel.Phase) -> String? {
        if let startError { return DisplayText.clean(startError, maxLength: maxErrorLength) }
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
            self = StatusPresentation(symbolName: "ear", label: tr("in ascolto", "listening"))
        }
    }

    private init(symbolName: String, label: String) {
        self.symbolName = symbolName
        self.label = label
    }

    public init(state: SessionState) {
        switch state {
        case .idle: (symbolName, label) = ("cloud", tr("pronto", "ready"))
        case .listening: (symbolName, label) = ("waveform", tr("ascolto", "listening"))
        case .thinking: (symbolName, label) = ("ellipsis.bubble", tr("penso", "thinking"))
        case .acting: (symbolName, label) = ("cursorarrow.click", tr("agisco", "acting"))
        case .awaitingConfirmation: (symbolName, label) = ("exclamationmark.shield", tr("in attesa di conferma", "waiting for confirmation"))
        case .background: (symbolName, label) = ("clock.arrow.circlepath", tr("in background", "in the background"))
        }
    }
}
