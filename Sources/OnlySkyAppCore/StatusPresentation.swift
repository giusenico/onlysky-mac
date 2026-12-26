// OnlySkyAppCore — the menu-bar icon for each of the six session states, and the names of what is in the panel under it
// (`MenuPanelContent`).
import Foundation
import OnlySkyContract
import OnlySkyKit

/// Names in the panel under the icon that other texts point at (the bar, notes), so they always match.
public enum StatusMenuLabels {
    public static var more: String { tr("Altro", "More") }
    /// As it looks: the button has no words.
    public static let moreMark = "⋯"
    public static var permissionsAndVoice: String { tr("Permessi e voce…", "Permissions and Voice…") }
    /// Where «Permessi e voce…» is: inside «Altro».
    public static var permissionsAndVoicePath: String { "\(moreMark) › \(permissionsAndVoice)" }
    public static var settings: String { tr("Impostazioni…", "Settings…") }
    public static var journal: String { tr("Apri il diario", "Open the Activity Log") }
    public static var quit: String { tr("Esci da OnlySky", "Quit OnlySky") }
    public static var stop: String { tr("Ferma tutto", "Stop Everything") }
    /// The same from the keyboard, everywhere.
    public static let stopHint = "Esc Esc"
    public static var continuousListening: String { tr("Ascolto continuo", "Continuous Listening") }
    public static var continuousListeningHint: String {
        tr(
            "Microfono sempre aperto: parla con OnlySky quando vuoi, senza premere tasti",
            "The microphone stays on: talk to OnlySky whenever you like, without pressing any key"
        )
    }
    /// The field in a window of its own.
    public static var commandPlaceholder: String {
        tr("Scrivi una richiesta o una domanda e premi Invio", "Type a request or a question and press Return")
    }
    /// With the keys that open the same field from anywhere.
    public static func commandPlaceholder(_ shortcut: TypeShortcut) -> String {
        shortcut == .off ? commandPlaceholder : tr("Scrivi una richiesta o una domanda", "Type a request or a question") + " (\(shortcut.title))"
    }
    public static var lastReply: String { tr("Ultima risposta", "Last reply") }
    public static var lastReplyWindowTitle: String { tr("OnlySky — ultima risposta", "OnlySky — Last Reply") }

    static let maxAlertLength = 70

    /// One alert among what is under way.
    public static func alert(_ alert: AlertSummary) -> String { DisplayText.clean(alert.text, maxLength: maxAlertLength) }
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
        case .awaitingConfirmation: (symbolName, label) = ("exclamationmark.shield", tr("in attesa di conferma", "waiting for your approval"))
        case .background: (symbolName, label) = ("clock.arrow.circlepath", tr("in background", "in the background"))
        }
    }
}
