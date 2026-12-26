// OnlySkyKit — one line per event, for the CLI (and any log-like view).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// Texts for model errors outside a session (the CLI's `bench`): same wording the session uses,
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
    /// printer passes it to the `willPerform` and `performed` that follow). Actions read in plain words,
    /// never with an element id or a coordinate (the journal keeps those).
    public static func line(for event: SessionEvent, mode: ExecutionMode, target: (label: String?, role: String?)?) -> String {
        let targetName = target.flatMap { ActionWords.name(label: $0.label, role: $0.role) }
        func words(_ action: Action, redactingText: Bool = false) -> String {
            ActionWords.describe(action, target: targetName, redactingText: redactingText)
        }
        switch event {
        case .state(let state):
            return tr("stato: \(name(of: state))", "state: \(name(of: state))")
        case .partial(let text):
            return tr("parziale: «\(text)»", "partial: “\(text)”")
        case .heard(let text):
            return tr("frase: «\(text)»", "heard: “\(text)”")
        case .routed(let route):
            return tr("percorso: \(describe(route))", "route: \(describe(route))")
        case .willPerform(let action, _):
            let verb = mode == .dryRun ? tr("farei (Guida)", "would do (Guide)") : tr("eseguo", "doing")
            return "\(verb): \(words(action))"
        case .actionTarget(let label, let role):
            return tr("obiettivo: ", "goal: ") + (ActionWords.name(label: label, role: role) ?? tr("senza nome", "unnamed"))
        case .performed(let action, .ok):
            return tr("fatto: \(words(action))", "done: \(words(action))")
        case .performed(let action, .staleTarget):
            return tr("elemento cambiato, non eseguito: \(words(action))", "element changed, not done: \(words(action))")
        case .performed(let action, .failed(let message)):
            return tr("non riuscito: \(words(action)) — \(message)", "failed: \(words(action)) — \(message)")
        case .skipped(let reason):
            return tr("saltato: \(reason)", "skipped: \(reason)")
        case .denied(let action, let reason):
            return tr("negato: \(words(action, redactingText: true)) — \(reason)", "refused: \(words(action, redactingText: true)) — \(reason)")
        case .spoke(let text):
            return tr("dico: «\(text)»", "saying: “\(text)”")
        case .replyPartial(let text):
            return tr("scrivo: «\(text)»", "writing: “\(text)”")
        case .aside(let text, let done):
            if text.isEmpty { return tr("a parte: risposta tolta", "aside: reply removed") }
            return done ? tr("dico a parte: «\(text)»", "saying aside: “\(text)”") : tr("scrivo a parte: «\(text)»", "writing aside: “\(text)”")
        case .killSwitch:
            return tr("Esc due volte: tutto fermo", "Esc twice: everything stopped")
        case .escapePressed:
            return tr("tasto Esc premuto", "Esc key pressed")
        case .taskPaused(let secondsLeft):
            return secondsLeft == nil ? tr("compito non più in pausa", "task no longer paused")
                : tr("compito in pausa: di' «continua» per riprendere", "task paused: say “continue” to go on")
        case .instructionQueued(let text):
            return tr("aggiunto: «\(text)»", "added: “\(text)”")
        case .guidancePoint(_, let note):
            // The point is for the app's mark: a line for people says what to do, never coordinates.
            return note.isEmpty ? tr("guida: ti indico dove", "guide: showing you where") : tr("guida: \(note)", "guide: \(note)")
        case .guidanceCleared:
            return tr("guida: indicazione tolta", "guide: mark removed")
        case .guidanceWaiting(let waiting):
            return waiting ? tr("guida: tocca a te, aspetto che lo faccia", "guide: your turn, I’m waiting for you to do it")
                : tr("guida: vado avanti", "guide: going on")
        case .drawings(let drawing):
            // Counts only: the words may echo the screen.
            let count = drawing.marks.count
            let marks = count == 0 ? nil : count == 1 ? tr("1 segno", "1 mark") : tr("\(count) segni", "\(count) marks")
            let up = [marks, drawing.card == nil ? nil : tr("una scheda", "a card")].compactMap(\.self)
            return tr("disegni: ", "drawings: ") + (up.isEmpty ? tr("tolti", "removed") : up.joined(separator: tr(" e ", " and ")))
        case .numbers(let shown):
            return shown.controls.isEmpty ? tr("numeri: tolti", "numbers: removed") : tr("numeri: \(shown.controls.count)", "numbers: \(shown.controls.count)")
        case .help(let step):
            return switch step {
            case .open: tr("comandi: mostrati", "commands: shown")
            case .turn: tr("comandi: pagina seguente", "commands: next page")
            case .close, .ownerActs: tr("comandi: tolti", "commands: removed")
            }
        case .failed(let message):
            return tr("errore: \(message)", "error: \(message)")
        case .finished(let record):
            var line = tr("fine turno: percorso \(record.route.isEmpty ? "nessuno" : record.route), "
                    + "\(record.actions.count) \(record.actions.count == 1 ? "azione" : "azioni"), "
                    + "costo $\(String(format: "%.4f", record.costUSD))",
                "end of turn: route \(record.route.isEmpty ? "none" : record.route), \(record.actions.count) "
                    + "\(record.actions.count == 1 ? "action" : "actions"), cost $\(String(format: "%.4f", record.costUSD))")
            if let executed = record.marks[TurnClock.executed.rawValue] {
                line += tr(", prima azione a \(executed) ms", ", first action at \(executed) ms")
            }
            if record.error != nil { line += tr(", con errore", ", with an error") }
            return line
        case .voice(.preparing):
            return tr("voce in preparazione: il tasto per parlare si attiva appena il modello è pronto",
                "voice getting ready: the talk key will work as soon as the model is ready")
        case .voice(.ready):
            return tr("voce pronta", "voice ready")
        case .voice(.unavailable(let message)):
            return tr("voce non disponibile: \(message)", "voice unavailable: \(message)")
        case .continuousListening(let status):
            return tr("ascolto continuo: \(describe(status))", "continuous listening: \(describe(status))")
        case .ignoredSpeech:
            // The transcript is for the HUD only: a log-like line never repeats it.
            return tr("ascolto continuo: frase ignorata", "continuous listening: sentence ignored")
        case .voiceState(let voice):
            return tr("chi può dare comandi: \(voice.onlyOwner ? "solo la voce imparata" : "tutti")"
                    + ", voce \(voice.isVoiceLearned ? "imparata" : "non imparata")"
                    + ", modello \(voice.isModelOnDisk ? "presente" : "non scaricato")",
                "who can give commands: \(voice.onlyOwner ? "only the learned voice" : "everyone"), voice "
                    + "\(voice.isVoiceLearned ? "learned" : "not learned"), model \(voice.isModelOnDisk ? "present" : "not downloaded")")
        case .voiceNotice(let text):
            return tr("voce: \(text)", "voice: \(text)")
        case .bar:
            return tr("barra: posto o grandezza", "bar: place or size")
        case .readOn:
            return tr("il resto della risposta", "the rest of the reply")
        case .pace:
            return tr("velocità", "speed")
        case .board(nil):
            return tr("lavagna: chiusa", "board: closed")
        case .board(let board?):
            let boxes = board.diagram.nodes.count
            return tr("lavagna: \(boxes) \(boxes == 1 ? "riquadro" : "riquadri"), ", "board: \(boxes) \(boxes == 1 ? "box" : "boxes"), ")
                + (board.phase == .drawing ? tr("disegna", "drawing") : tr("ferma", "stopped"))
        case .boardHearing:
            // What was said is for the board only: a log-like line never repeats it.
            return tr("lavagna: ascolta", "board: listening")
        case .dictation(let words):
            // Nor of what is dictated.
            return words == nil ? tr("dettatura: finita", "dictation: over") : tr("dettatura: ascolta", "dictation: listening")
        case .boardCopyAsked:
            return tr("lavagna: copia", "board: copy")
        }
    }

    static func name(of state: SessionState) -> String {
        switch state {
        case .idle: return tr("pronto", "ready")
        case .listening: return tr("ascolto", "listening")
        case .thinking: return tr("penso", "thinking")
        case .acting: return tr("agisco", "acting")
        case .awaitingConfirmation: return tr("in attesa di conferma", "waiting for your approval")
        case .background: return tr("in background", "in the background")
        }
    }

    static func describe(_ status: ContinuousListeningStatus) -> String {
        switch status {
        case .off: return tr("spento", "off")
        case .starting: return tr("in avvio", "starting")
        case .on: return tr("attivo", "on")
        case .failed(let message): return tr("non attivo — \(message)", "not on — \(message)")
        }
    }

    static func describe(_ route: Route) -> String {
        switch route {
        case .stop:
            return tr("stop (livello 0)", "stop (level 0)")
        case .instant(let actions):
            return tr("comando istantaneo (livello 1): ", "instant command (level 1): ")
                + actions.map { ActionWords.describe($0, target: nil) }.joined(separator: "; ")
        case .webSearch(let query):
            return tr("ricerca sul web (livello 1): «\(query)»", "web search (level 1): “\(query)”")
        case .element(let match):
            let name = ActionWords.name(of: match.element)
            return tr("elemento per etichetta (livello 3): \(name ?? "senza nome") → \(ActionWords.describe(match.action, target: name))",
                "element by label (level 3): \(name ?? "unnamed") → \(ActionWords.describe(match.action, target: name))")
        case .executor:
            return tr("esecutore sul modello (livello 4)", "executor on the model (level 4)")
        case .planner:
            return tr("planner con visione (livello 5)", "planner with vision (level 5)")
        case .background(let task):
            return tr("compito in background (livello 6): «\(task)»", "background task (level 6): “\(task)”")
        }
    }

}
