// OnlySkyKit — one Italian line per event, for the CLI (and any log-like view).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// Italian texts for model errors outside a session (the CLI's `bench`): same wording the session uses,
/// already scrubbed of anything that looks like a key.
public enum ModelErrorText {
    public static var missingKey: String { Messages.missingKey }

    public static func message(for error: Error) -> String {
        Messages.model(error)
    }
}

public enum SessionEventText {
    public static func line(for event: SessionEvent, mode: ExecutionMode) -> String {
        line(for: event, mode: mode, target: nil)
    }

    /// The line, with actions named by `target`: the label and role of the last `.actionTarget` (the CLI's
    /// printer passes it to the `willPerform` and `performed` that follow). Actions read in plain Italian,
    /// never with an element id or a coordinate (the journal keeps those).
    public static func line(for event: SessionEvent, mode: ExecutionMode, target: (label: String?, role: String?)?) -> String {
        let targetName = target.flatMap { ActionWords.name(label: $0.label, role: $0.role) }
        func words(_ action: Action, redactingText: Bool = false) -> String {
            ActionWords.describe(action, target: targetName, redactingText: redactingText)
        }
        switch event {
        case .state(let state):
            return "stato: \(name(of: state))"
        case .partial(let text):
            return "parziale: «\(text)»"
        case .heard(let text):
            return "frase: «\(text)»"
        case .routed(let route):
            return "percorso: \(describe(route))"
        case .willPerform(let action, _):
            let verb = mode == .dryRun ? "farei (Guida)" : "eseguo"
            return "\(verb): \(words(action))"
        case .actionTarget(let label, let role):
            return "obiettivo: " + (ActionWords.name(label: label, role: role) ?? "senza nome")
        case .performed(let action, .ok):
            return "fatto: \(words(action))"
        case .performed(let action, .staleTarget):
            return "elemento cambiato, non eseguito: \(words(action))"
        case .performed(let action, .failed(let message)):
            return "non riuscito: \(words(action)) — \(message)"
        case .skipped(let reason):
            return "saltato: \(reason)"
        case .denied(let action, let reason):
            return "negato: \(words(action, redactingText: true)) — \(reason)"
        case .spoke(let text):
            return "dico: «\(text)»"
        case .replyPartial(let text):
            return "scrivo: «\(text)»"
        case .aside(let text, let done):
            if text.isEmpty { return "a parte: risposta tolta" }
            return done ? "dico a parte: «\(text)»" : "scrivo a parte: «\(text)»"
        case .killSwitch:
            return "Esc due volte: tutto fermo"
        case .escapePressed:
            return "tasto Esc premuto"
        case .instructionQueued(let text):
            return "aggiunto: «\(text)»"
        case .guidancePoint(_, let note):
            // The point is for the app's mark: a line for people says what to do, never coordinates.
            return note.isEmpty ? "guida: ti indico dove" : "guida: \(note)"
        case .guidanceCleared:
            return "guida: indicazione tolta"
        case .guidanceWaiting(let waiting):
            return waiting ? "guida: tocca a te, aspetto che lo faccia" : "guida: vado avanti"
        case .drawings(let drawing):
            // Counts only: the words may echo the screen.
            let marks = drawing.marks.isEmpty ? nil : drawing.marks.count == 1 ? "1 segno" : "\(drawing.marks.count) segni"
            let up = [marks, drawing.card == nil ? nil : "una scheda"].compactMap(\.self)
            return "disegni: " + (up.isEmpty ? "tolti" : up.joined(separator: " e "))
        case .failed(let message):
            return "errore: \(message)"
        case .finished(let record):
            var line = "fine turno: percorso \(record.route.isEmpty ? "nessuno" : record.route), "
                + "\(record.actions.count) \(record.actions.count == 1 ? "azione" : "azioni"), "
                + "costo $\(String(format: "%.4f", record.costUSD))"
            if let executed = record.marks[TurnClock.executed.rawValue] { line += ", prima azione a \(executed) ms" }
            if record.error != nil { line += ", con errore" }
            return line
        case .voice(.preparing):
            return "voce in preparazione: il tasto per parlare si attiva appena il modello è pronto"
        case .voice(.ready):
            return "voce pronta"
        case .voice(.unavailable(let message)):
            return "voce non disponibile: \(message)"
        case .continuousListening(let status):
            return "ascolto continuo: \(describe(status))"
        case .ignoredSpeech:
            // The transcript is for the HUD only: a log-like line never repeats it.
            return "ascolto continuo: frase ignorata"
        case .voiceState(let voice):
            return "chi può dare comandi: \(voice.onlyOwner ? "solo la voce imparata" : "tutti")"
                + ", voce \(voice.isVoiceLearned ? "imparata" : "non imparata")"
                + ", modello \(voice.isModelOnDisk ? "presente" : "non scaricato")"
        case .voiceNotice(let text):
            return "voce: \(text)"
        case .bar:
            return "barra: posto o grandezza"
        case .pace:
            return "velocità"
        case .board(nil):
            return "lavagna: chiusa"
        case .board(let board?):
            let boxes = board.diagram.nodes.count
            return "lavagna: \(boxes) \(boxes == 1 ? "riquadro" : "riquadri"), " + (board.phase == .drawing ? "disegna" : "ferma")
        case .boardHearing:
            // What was said is for the board only: a log-like line never repeats it.
            return "lavagna: ascolta"
        case .boardCopyAsked:
            return "lavagna: copia"
        }
    }

    static func name(of state: SessionState) -> String {
        switch state {
        case .idle: return "pronto"
        case .listening: return "ascolto"
        case .thinking: return "penso"
        case .acting: return "agisco"
        case .awaitingConfirmation: return "in attesa di conferma"
        case .background: return "in background"
        }
    }

    static func describe(_ status: ContinuousListeningStatus) -> String {
        switch status {
        case .off: return "spento"
        case .starting: return "in avvio"
        case .on: return "attivo"
        case .failed(let message): return "non attivo — \(message)"
        }
    }

    static func describe(_ route: Route) -> String {
        switch route {
        case .stop:
            return "stop (livello 0)"
        case .instant(let actions):
            return "comando istantaneo (livello 1): " + actions.map { ActionWords.describe($0, target: nil) }.joined(separator: "; ")
        case .webSearch(let query):
            return "ricerca sul web (livello 1): «\(query)»"
        case .element(let match):
            let name = ActionWords.name(of: match.element)
            return "elemento per etichetta (livello 3): \(name ?? "senza nome") → \(ActionWords.describe(match.action, target: name))"
        case .executor:
            return "esecutore sul modello (livello 4)"
        case .planner:
            return "planner con visione (livello 5)"
        case .background(let task):
            return "compito in background (livello 6): «\(task)»"
        }
    }

}
