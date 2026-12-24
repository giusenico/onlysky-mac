// OnlySkyModels — fixed Italian texts of the planner: outcomes spoken to the user and tool_result
// texts shown to the model. No text ever includes the API key or raw API error messages.
import Foundation

enum PlannerMessages {
    static let cancelled = "Annullato."
    static let captureFailed = "Non riesco a catturare lo schermo."
    static let twoDenials = "Mi sono fermato: due azioni di fila sono state rifiutate."
    static let refusal = "Claude ha rifiutato di proseguire con questa richiesta."
    static let truncated = "La risposta di Claude è stata troncata prima della fine."
    static let contextFull = "La conversazione con Claude è diventata troppo lunga: la risposta è stata troncata."
    static let unexpectedStop = "Claude si è fermato in modo inatteso."
    static let paused = "Claude ha messo in pausa la risposta prima di finire."
    static let confirmationStopped = "Mi sono fermato mentre aspettavo la tua conferma."
    static let unexpected = "Errore imprevisto durante la pianificazione."
    static let screenshotLoop = "Mi sono fermato: Claude ha chiesto tre screenshot di fila senza fare altro."
    static let idleTurns = "Mi sono fermato: tre risposte di fila senza nessuna azione eseguita."
    /// `ComputerUsePlanner.maxWaitOnlyTurns` rounds that only waited, in a row.
    static let stillWaiting = "Mi sono fermato: stavo ancora aspettando, e quello che aspettavo non è finito."
    static let guidanceStopped = "Guida interrotta mentre aspettavo il tuo passo."
    static let guidanceNoResponse = "Mi sono fermato: per due volte di fila non hai fatto il passo indicato."
    /// Longest `ask_user` question shown to the user.
    static let maxSpokenLength = 300
    /// Longest reply (done summary, final text, streamed text per response, `tell_user` text) by default, and the
    /// least it can be set to: room for a few sentences answering a question.
    static let defaultMaxReplyLength = 1000

    /// The outcome for an error thrown by the client or the host.
    static func outcome(for error: Error) -> PlannerOutcome {
        if error is CancellationError { return .stopped(cancelled) }
        guard let error = error as? ClaudeError else { return .failed(unexpected) }
        switch error {
        case .missingKey:
            return .failed("Manca la chiave API di Claude: aggiungila nelle impostazioni.")
        case .unauthorized:
            return .failed("La chiave API di Claude è stata rifiutata (401): controllala nelle impostazioni.")
        case .rateLimited:
            return .failed("Troppe richieste a Claude (429): riprova tra poco.")
        case .overloaded:
            return .failed("Claude è sovraccarico in questo momento: riprova tra poco.")
        case .http(let status):
            return .failed("Errore dell'API di Claude (HTTP \(status)).")
        case .api(let status, let type, let message):
            // The API's own detail (already scrubbed of keys, one line, bounded).
            return .failed(message.isEmpty
                ? "Errore dell'API di Claude (HTTP \(status), \(type))."
                : "Errore dell'API di Claude (HTTP \(status), \(type)): \(message)")
        case .transport:
            return .failed("Errore di rete: non riesco a raggiungere Claude.")
        case .malformedStream:
            return .failed("La risposta di Claude si è interrotta prima della fine.")
        }
    }

    /// The outcome for a response without tool calls.
    static func outcome(forStop reason: String, text: String, maxLength: Int = defaultMaxReplyLength) -> PlannerOutcome {
        switch reason {
        case "end_turn", "stop_sequence":
            let summary = spoken(text, maxLength: maxLength)
            return .done(summary: summary.isEmpty ? nil : summary)
        default:
            return .failed(failure(forStop: reason))
        }
    }

    /// Why a response that may not run its tool calls ends the run: every stop other than `tool_use`
    /// (a truncated response may hold complete calls the model never meant as its whole turn).
    static func failure(forStop reason: String) -> String {
        switch reason {
        case "refusal": refusal
        case "max_tokens": truncated
        case "model_context_window_exceeded": contextFull
        case "pause_turn": paused
        default: unexpectedStop
        }
    }

    /// Which ending a stop reason other than `tool_use` is (with or without tool calls).
    static func ending(forStop reason: String) -> PlannerEnding {
        switch reason {
        case "refusal": .refused
        case "max_tokens": .truncated
        case "model_context_window_exceeded": .contextFull
        case "pause_turn": .paused
        default: .unexpectedStop
        }
    }

    /// Model text shown to the user (it may echo screen content): one line, control and format
    /// characters flattened, whitespace collapsed, at most `maxLength` characters.
    static func spoken(_ text: String, maxLength: Int = maxSpokenLength) -> String {
        let words = ScreenText.flatten(text).split(whereSeparator: \.isWhitespace)
        return ScreenText.truncate(words.joined(separator: " "), maxLength: maxLength)
    }

    // MARK: - tool_result texts (read by the model)

    static let ok = "OK"
    /// Exact text from the computer-use docs for calls after a failed one in the same turn.
    static let notExecuted = "Not executed: an earlier computer action in this turn failed."
    /// Result of every call not run because the owner spoke first. Their words follow in the same message.
    static let notExecutedUserSpoke = "Non eseguita: l'utente ha parlato mentre lavoravi. Leggi prima le sue nuove parole, "
        + "qui sotto, e decidi da lì."
    /// Result of a `type` of several lines the owner's words stopped after its first actions. `progress`: `linesWritten`.
    static func typingInterrupted(_ progress: String) -> String {
        "Eseguita solo in parte: l'utente ha parlato mentre scrivevi. \(progress) Leggi prima le sue nuove parole, qui "
            + "sotto, e decidi da lì."
    }
    /// Result of a `wait` the owner's words ended.
    static let waitCut = "Attesa interrotta: l'utente ha parlato."
    /// Result of `tell_user`.
    static let told = "Mostrato all'utente."
    static let missingTellText = "Testo mancante per tell_user: passa in \"text\" una o due frasi. Niente mostrato."
    static let missingQuestion = "Domanda mancante: passa il testo in \"question\"."
    /// Result of a successful `open_app` followed by something else that shows the screen (a screenshot, another
    /// switch).
    static let appOpened = "OK. App in primo piano."
    /// Result of a successful `open_app` with a frame of the app in the same message.
    static let appOpenedWithScreenshot = "OK. App in primo piano: qui c'è il suo screenshot."
    /// The same when no frame could be captured: another app is in front, so the model looks before acting.
    static let appOpenedNotSeen = "OK. App in primo piano: fai uno screenshot prima di continuare."
    /// Input that follows `open_app` in the same response: the model chose it before seeing the app.
    static let appNotSeenYet = "Non eseguita: l'app appena aperta non l'hai ancora vista. Guarda il suo screenshot (se "
        + "manca, chiedilo con l'azione screenshot) e poi scegli l'azione."
    static let confirmationApproved = "Confermato dall'utente: procedi con l'azione descritta."
    /// Replaces the approval in its result when the owner spoke before the approved action ran.
    static let confirmationDropped = "L'utente aveva confermato, ma poi ha parlato: la conferma non vale più. Leggi le sue "
        + "nuove parole; se quell'azione serve ancora, chiedi di nuovo con request_confirmation."
    /// Result of an action not performed because the owner spoke, when it had been approved in an earlier response.
    static let notExecutedApprovalVoid = notExecutedUserSpoke + " La conferma che avevi non vale più: se quell'azione serve "
        + "ancora, chiedi di nuovo con request_confirmation."
    static let confirmationDenied = "L'utente ha detto no: non eseguire quell'azione. Spiega cosa non hai fatto e fermati "
        + "o proponi un'alternativa."
    static let confirmationTimedOut = "Nessuna risposta dall'utente: non eseguire quell'azione. Spiega cosa non hai fatto "
        + "e fermati o proponi un'alternativa."
    static let invalidConfirmation = "Riepilogo non valido: passa in \"summary\" una sola frase semplice in italiano, da 1 "
        + "a 200 caratteri, che dica cosa sta per succedere e con quale conseguenza. Nessuna conferma chiesta."
    static let invalidConfirmationTarget = "Coordinata non valida per request_confirmation: passa in \"coordinate\" [x, y] "
        + "in pixel dello screenshot più recente, oppure omettila. Nessuna conferma chiesta."
    static let confirmationTargetOutOfBounds = "Coordinata fuori dallo screenshot. Nessuna conferma chiesta: usa i pixel dello "
        + "screenshot più recente."
    static let confirmationTargetNeedsScreenshot = "Per indicare il controllo serve uno screenshot che hai già visto: chiedine "
        + "uno con l'azione screenshot. Nessuna conferma chiesta."
    static let invalidAppName = "Nome dell'app non valido: passa in \"name\" solo il nome dell'app come lo direbbe "
        + "l'utente (per esempio Safari), da 1 a 80 caratteri, senza percorsi né indirizzi. Nessuna azione eseguita."
    static let screenshotNotSeenYet = "Non eseguita: lo screenshot preso in questo stesso turno non l'hai ancora visto. "
        + "Guardalo nel suo risultato e poi scegli l'azione."
    static let zoomFailed = "Ingrandimento non riuscito: nessuna immagine di quella zona. Usa lo screenshot più recente "
        + "o chiedine uno nuovo."
    /// Result of `read_text` when the window gives no text.
    static let noWindowText = "Questa finestra non dà testo da leggere: guardala con gli screenshot, con zoom e scorrendo."
    // Guide mode.
    static let notInGuideMode = "Non disponibile in modalità guida: qui non agisci sul Mac. Spiega il passo, indica il "
        + "controllo con point_at e chiama wait_for_user: lo farà l'utente."
    static let pointShown = "Segno mostrato all'utente."
    static let invalidPoint = "Input non valido per point_at: passa x e y in pixel dello screenshot più recente e in "
        + "\"note\" poche parole, da 1 a 80 caratteri. Nessun segno mostrato."
    static let pointOutOfBounds = "Coordinata fuori dallo screenshot. Nessun segno mostrato: usa i pixel dello screenshot "
        + "più recente."
    static let userActed = "L'utente ha agito: ecco lo schermo adesso. Controlla se il passo è riuscito, poi indica il "
        + "prossimo o rispondi se ha finito."
    static let userDidNotAct = "L'utente non ha fatto il passo in tempo. Non aspettare di nuovo: rispondi in una frase "
        + "dicendo dove vi siete fermati e qual è il prossimo passo."
    // Marks and drawings, in both modes.
    /// A mark that follows an action in the same response: it was placed on the screen of before.
    static let markAfterAction = "Nessun segno mostrato: lo schermo può essere cambiato dopo le azioni di questa stessa risposta. Guarda il "
        + "prossimo screenshot e metti lì i segni."
    /// Added to the result of a `wait_for_user` that came with an approval no action had used.
    static let approvalGone = " La conferma che avevi non vale più: se quell'azione serve ancora, chiedi di nuovo con request_confirmation."
    static let drawingUnavailable = "Qui non si può disegnare sullo schermo: spiegalo a parole."
    static let noScreenshotYet = "Non hai uno screenshot aggiornato dello schermo: chiedi prima uno screenshot con "
        + "l'azione screenshot. Nessuna azione eseguita."

    /// Added to the result of a `type` of several lines that stopped before its end, so that the model does not write
    /// it all again. `lines`: those written, of `total`; `returned`: the Return after the last of them was pressed too.
    static func linesWritten(_ lines: Int, of total: Int, returned: Bool) -> String {
        guard lines > 0 else { return "Righe già scritte: nessuna su \(total)." }
        return "Righe già scritte: \(lines) su \(total), \(returned ? "a capo compreso" : "senza l'a capo dopo l'ultima"). Non riscriverle."
    }

    static func declined(_ reason: String) -> String {
        "Azione rifiutata dall'utente o dalle regole di sicurezza (declined by user or policy): \(ScreenText.line(reason)). "
            + "Non riprovarla e non aggirarla: scegli un'altra strada o termina."
    }

    /// `shown`: a screenshot goes with it (`screenIsHere`). `written`: how much of a text was, before.
    static func actionFailed(_ message: String, written: String = "", shown: Bool) -> String {
        "Azione non riuscita: \(ScreenText.line(message))" + written + (shown ? screenIsHere : "")
    }

    static let staleNotDone = "Azione non riuscita: lo schermo è cambiato prima dell'azione."
    static let screenIsHere = " Lo screenshot allegato è lo schermo com'è adesso: riparti da lì."

    /// The target had changed; an error result has no screenshot, and the model is told to ask for one. `again`: with nothing done since the
    /// last such refusal, the same point would be refused once more.
    static func staleTarget(again: Bool = false, written: String = "", shown: Bool) -> String {
        staleNotDone + written + (shown ? screenIsHere : " Chiedi un nuovo screenshot con l'azione screenshot prima di riprovare.")
            + (again
                ? " È successo di nuovo: non ripetere la stessa azione. Quello che c'è in quel punto cambia da solo o non è quello che sembra: "
                    + "prova un'altra strada, per esempio la tastiera, un altro elemento o un altro punto dello stesso elemento."
                : "")
    }
}
