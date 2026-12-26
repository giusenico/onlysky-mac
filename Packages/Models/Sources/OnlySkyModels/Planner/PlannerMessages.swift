// OnlySkyModels — fixed texts of the planner, in the language in force: outcomes spoken to the user and tool_result
// texts shown to the model. No text ever includes the API key or raw API error messages.
import Foundation
import OnlySkyContract

enum PlannerMessages {
    static var cancelled: String { tr("Annullato.", "Canceled.") }
    static var captureFailed: String { tr("Non riesco a catturare lo schermo.", "I can’t capture the screen.") }
    static var twoDenials: String {
        tr("Mi sono fermato: due azioni di fila sono state rifiutate.",
           "I stopped: two actions in a row were declined.")
    }
    static var refusal: String { tr("Claude ha rifiutato di proseguire con questa richiesta.", "Claude declined to go on with this request.") }
    static var truncated: String { tr("La risposta di Claude è stata troncata prima della fine.", "Claude’s response was cut off before the end.") }
    static var contextFull: String {
        tr("La conversazione con Claude è diventata troppo lunga: la risposta è stata troncata.",
           "The conversation with Claude got too long: the response was cut off.")
    }
    static var unexpectedStop: String { tr("Claude si è fermato in modo inatteso.", "Claude stopped unexpectedly.") }
    static var paused: String { tr("Claude ha messo in pausa la risposta prima di finire.", "Claude paused its response before finishing.") }
    static var confirmationStopped: String { tr("Mi sono fermato mentre aspettavo la tua conferma.", "I stopped while waiting for your approval.") }
    static var unexpected: String { tr("Qualcosa è andato storto mentre decidevo cosa fare: riprova.", "Something went wrong while I was working out what to do: try again.") }
    static var screenshotLoop: String {
        tr("Mi sono fermato: Claude ha chiesto tre screenshot di fila senza fare altro.",
           "I stopped: Claude asked for three screenshots in a row without doing anything else.")
    }
    static var idleTurns: String {
        tr("Mi sono fermato: tre risposte di fila senza nessuna azione eseguita.",
           "I stopped: three responses in a row did nothing.")
    }
    /// `ComputerUsePlanner.maxWaitOnlyTurns` rounds that only waited, in a row.
    static var stillWaiting: String {
        tr("Mi sono fermato: stavo ancora aspettando, e quello che aspettavo non è finito.",
           "I stopped: I was still waiting, and what I was waiting for isn’t finished.")
    }
    static var guidanceStopped: String { tr("Guida interrotta mentre aspettavo il tuo passo.", "Guide stopped while waiting for your step.") }
    static var guidanceNoResponse: String {
        tr("Mi sono fermato: ho aspettato due volte, e il passo che ti mostravo non è ancora fatto.",
           "I stopped: I waited twice, and the step I showed you isn’t done yet.")
    }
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
            return .failed(tr("Manca la chiave API di Anthropic: aggiungila in Impostazioni › Chiave API.", "Your Anthropic API key is missing: add it in Settings › API Key."))
        case .unauthorized:
            return .failed(tr("Anthropic non accetta la tua chiave API: controllala in Impostazioni › Chiave API.",
                "Anthropic doesn’t accept your API key: check it in Settings › API Key."))
        case .rateLimited:
            return .failed(tr("Troppe richieste a Claude (429): riprova tra poco.", "Too many requests to Claude (429): try again in a moment."))
        case .overloaded:
            return .failed(tr("Claude è sovraccarico in questo momento: riprova tra poco.", "Claude is overloaded right now: try again in a moment."))
        case .http(let status):
            return .failed(tr("Errore dell'API di Claude (HTTP \(status)).", "Claude API error (HTTP \(status))."))
        case .api(let status, let type, let message):
            // The API's own detail (already scrubbed of keys, one line, bounded).
            return .failed(message.isEmpty
                ? tr("Errore dell'API di Claude (HTTP \(status), \(type)).", "Claude API error (HTTP \(status), \(type)).")
                : tr("Errore dell'API di Claude (HTTP \(status), \(type)): \(message)", "Claude API error (HTTP \(status), \(type)): \(message)"))
        case .transport:
            return .failed(tr("Errore di rete: non riesco a raggiungere Claude.", "Network error: I can’t reach Claude."))
        case .malformedStream:
            return .failed(tr("La risposta di Claude si è interrotta prima della fine.", "Claude’s response broke off before the end."))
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
    static var notExecutedUserSpoke: String {
        tr("Non eseguita: l'utente ha parlato mentre lavoravi. Leggi prima le sue nuove parole, "
               + "qui sotto, e decidi da lì.",
           "Not done: the user spoke while you were working. Read their new words first, below, and decide from there.")
    }
    /// Result of a `type` of several lines the owner's words stopped after its first actions. `progress`: `linesWritten`.
    static func typingInterrupted(_ progress: String) -> String {
        tr("Eseguita solo in parte: l'utente ha parlato mentre scrivevi. \(progress) Leggi prima le sue nuove parole, qui "
                + "sotto, e decidi da lì.",
            "Only partly done: the user spoke while you were typing. \(progress) Read their new words first, below, and decide from there.")
    }
    /// Result of a `wait` the owner's words ended.
    static var waitCut: String { tr("Attesa interrotta: l'utente ha parlato.", "Wait interrupted: the user spoke.") }
    /// Result of `tell_user`.
    static var told: String { tr("Mostrato all'utente.", "Shown to the user.") }
    static var missingTellText: String {
        tr("Testo mancante per tell_user: passa in \"text\" una o due frasi. Niente mostrato.",
           "No text for tell_user: pass one or two sentences in \"text\". Nothing was shown.")
    }
    static var missingQuestion: String { tr("Domanda mancante: passa il testo in \"question\".", "No question: pass its text in \"question\".") }
    /// Result of a successful `open_app` followed by something else that shows the screen (a screenshot, another
    /// switch).
    static var appOpened: String { tr("OK. App in primo piano.", "OK. The app is in front.") }
    /// Result of a successful `open_app` with a frame of the app in the same message.
    static var appOpenedWithScreenshot: String {
        tr("OK. App in primo piano: qui c'è il suo screenshot.",
           "OK. The app is in front: here is its screenshot.")
    }
    /// The same when no frame could be captured: another app is in front, so the model looks before acting.
    static var appOpenedNotSeen: String {
        tr("OK. App in primo piano: fai uno screenshot prima di continuare.",
           "OK. The app is in front: take a screenshot before going on.")
    }
    /// Input that follows `open_app` in the same response: the model chose it before seeing the app.
    static var appNotSeenYet: String {
        tr("Non eseguita: l'app appena aperta non l'hai ancora vista. Guarda il suo screenshot (se "
               + "manca, chiedilo con l'azione screenshot) e poi scegli l'azione.",
           "Not done: you haven’t seen the app you just opened. Look at its screenshot (if there is none, ask for one with the screenshot "
               + "action), then choose the action.")
    }
    static var confirmationApproved: String {
        tr("Confermato dall'utente: procedi con l'azione descritta.",
           "Confirmed by the user: go ahead with the action you described.")
    }
    /// Replaces the approval in its result when the owner spoke before the approved action ran.
    static var confirmationDropped: String {
        tr("L'utente aveva confermato, ma poi ha parlato: la conferma non vale più. Leggi le sue "
               + "nuove parole; se quell'azione serve ancora, chiedi di nuovo con request_confirmation.",
           "The user had confirmed, but then spoke: the confirmation no longer holds. Read their new words; if that action is still needed, ask "
               + "again with request_confirmation.")
    }
    /// Result of an action not performed because the owner spoke, when it had been approved in an earlier response.
    static var notExecutedApprovalVoid: String { notExecutedUserSpoke + approvalGone }
    static var confirmationDenied: String {
        tr("L'utente ha detto no: non eseguire quell'azione. Spiega cosa non hai fatto e fermati "
               + "o proponi un'alternativa.",
           "The user said no: do not perform that action. Say what you did not do, then stop or propose an alternative.")
    }
    static var confirmationTimedOut: String {
        tr("Nessuna risposta dall'utente: non eseguire quell'azione. Spiega cosa non hai fatto "
               + "e fermati o proponi un'alternativa.",
           "No answer from the user: do not perform that action. Say what you did not do, then stop or propose an alternative.")
    }
    static var invalidConfirmation: String {
        tr("Riepilogo non valido: passa in \"summary\" una sola frase semplice nella lingua dell'utente, da 1 "
               + "a 200 caratteri, che dica cosa sta per succedere e con quale conseguenza. Nessuna conferma chiesta.",
           "Invalid summary: pass in \"summary\" a single plain sentence in the user’s language, 1 to 200 characters, that says what is about to "
               + "happen and with what consequence. No confirmation was asked.")
    }
    static var invalidConfirmationTarget: String {
        tr("Coordinata non valida per request_confirmation: passa in \"coordinate\" [x, y] "
               + "in pixel dello screenshot più recente, oppure omettila. Nessuna conferma chiesta.",
           "Invalid coordinate for request_confirmation: pass [x, y] in \"coordinate\", in pixels of the latest screenshot, or leave it out. No "
               + "confirmation was asked.")
    }
    static var confirmationTargetOutOfBounds: String {
        tr("Coordinata fuori dallo screenshot. Nessuna conferma chiesta: usa i pixel dello "
               + "screenshot più recente.",
           "Coordinate outside the screenshot. No confirmation was asked: use pixels of the latest screenshot.")
    }
    static var confirmationTargetNeedsScreenshot: String {
        tr("Per indicare il controllo serve uno screenshot che hai già visto: chiedine "
               + "uno con l'azione screenshot. Nessuna conferma chiesta.",
           "To point at the control you need a screenshot you have already seen: ask for one with the screenshot action. No confirmation was "
               + "asked.")
    }
    static var invalidAppName: String {
        tr("Nome dell'app non valido: passa in \"name\" solo il nome dell'app come lo direbbe "
               + "l'utente (per esempio Safari), da 1 a 80 caratteri, senza percorsi né indirizzi. Nessuna azione eseguita.",
           "Invalid app name: pass in \"name\" only the app’s name as the user would say it (for example Safari), 1 to 80 characters, with no "
               + "paths or addresses. No action was performed.")
    }
    static var screenshotNotSeenYet: String {
        tr("Non eseguita: lo screenshot preso in questo stesso turno non l'hai ancora visto. "
               + "Guardalo nel suo risultato e poi scegli l'azione.",
           "Not done: you haven’t seen the screenshot taken in this same turn yet. Look at it in its result, then choose the action.")
    }
    static var zoomFailed: String {
        tr("Ingrandimento non riuscito: nessuna immagine di quella zona. Usa lo screenshot più recente "
               + "o chiedine uno nuovo.",
           "Zoom failed: no image of that area. Use the latest screenshot or ask for a new one.")
    }
    /// Result of `look_at_display` when no display has that name, or has it no more.
    static var noSuchDisplay: String {
        tr("Nessuno schermo si chiama così adesso. Chiedi uno screenshot: accanto ci sono i nomi di quelli collegati.",
           "No display has that name now. Ask for a screenshot: the names of those connected are beside it.")
    }
    /// Result of `read_text` when the window gives no text.
    static var noWindowText: String {
        tr("Questa finestra non dà testo da leggere: guardala con gli screenshot, con zoom e scorrendo.",
           "This window gives no text to read: look at it with screenshots, with zoom and by scrolling.")
    }
    // Guide mode.
    static var notInGuideMode: String {
        tr("Non disponibile in modalità guida: qui non agisci sul Mac. Spiega il passo, indica il "
               + "controllo con point_at e chiama wait_for_user: lo farà l'utente.",
           "Not available in guide mode: here you do not act on the Mac. Explain the step, point at the control with point_at and call "
               + "wait_for_user: the user will do it.")
    }
    static var pointShown: String { tr("Segno mostrato all'utente.", "Mark shown to the user.") }
    static var invalidPoint: String {
        tr("Input non valido per point_at: passa x e y in pixel dello screenshot più recente e in "
               + "\"note\" poche parole, da 1 a 80 caratteri. Nessun segno mostrato.",
           "Invalid input for point_at: pass x and y in pixels of the latest screenshot and a few words, 1 to 80 characters, in \"note\". No "
               + "mark was shown.")
    }
    static var pointOutOfBounds: String {
        tr("Coordinata fuori dallo screenshot. Nessun segno mostrato: usa i pixel dello screenshot "
               + "più recente.",
           "Coordinate outside the screenshot. No mark was shown: use pixels of the latest screenshot.")
    }
    static var userActed: String {
        tr("L'utente ha agito: ecco lo schermo adesso. Controlla se il passo è riuscito, poi indica il "
               + "prossimo o rispondi se ha finito.",
           "The user has acted: here is the screen now. Check whether the step worked, then point at the next one, or reply if it is finished.")
    }
    static var userDidNotAct: String {
        tr("L'utente non ha fatto il passo in tempo. Non aspettare di nuovo: rispondi in una frase "
               + "dicendo dove vi siete fermati e qual è il prossimo passo.",
           "The user did not do the step in time. Do not wait again: reply in one sentence saying where you stopped and what the next step is.")
    }
    // Marks and drawings, in both modes.
    /// A mark that follows an action in the same response: it was placed on the screen of before.
    static var markAfterAction: String {
        tr("Nessun segno mostrato: lo schermo può essere cambiato dopo le azioni di questa stessa risposta. Guarda il "
               + "prossimo screenshot e metti lì i segni.",
           "No mark was shown: the screen may have changed after the actions in this same response. Look at the next screenshot and put the "
               + "marks there.")
    }
    /// Added to the result of a `wait_for_user` that came with an approval no action had used.
    static var approvalGone: String {
        tr(" La conferma che avevi non vale più: se quell'azione serve ancora, chiedi di nuovo con request_confirmation.",
           " The confirmation you had no longer holds: if that action is still needed, ask again with request_confirmation.")
    }
    static var drawingUnavailable: String {
        tr("Qui non si può disegnare sullo schermo: spiegalo a parole.",
           "Nothing can be drawn on the screen here: explain it in words.")
    }
    static var noScreenshotYet: String {
        tr("Non hai uno screenshot aggiornato dello schermo: chiedi prima uno screenshot con "
               + "l'azione screenshot. Nessuna azione eseguita.",
           "You have no up-to-date screenshot: ask for one first with the screenshot action. No action was performed.")
    }

    /// Added to the result of a `type` of several lines that stopped before its end, so that the model does not write
    /// it all again. `lines`: those written, of `total`; `returned`: the Return after the last of them was pressed too.
    static func linesWritten(_ lines: Int, of total: Int, returned: Bool) -> String {
        guard lines > 0 else { return tr("Righe già scritte: nessuna su \(total).", "Lines already written: none of \(total).") }
        return tr("Righe già scritte: \(lines) su \(total), \(returned ? "a capo compreso" : "senza l'a capo dopo l'ultima"). Non riscriverle.",
            "Lines already written: \(lines) of \(total), \(returned ? "line break included" : "without the line break after the last one"). Do "
                + "not write them again.")
    }

    static func declined(_ reason: String) -> String {
        tr("Azione rifiutata dall'utente o dalle regole di sicurezza (declined by user or policy): \(ScreenText.line(reason)). "
                + "Non riprovarla e non aggirarla: scegli un'altra strada o termina.",
            "Action declined by the user or by the safety rules (declined by user or policy): \(ScreenText.line(reason)). Do not retry it and do "
                + "not work around it: choose another way or finish.")
    }

    /// `shown`: a screenshot goes with it (`screenIsHere`). `written`: how much of a text was, before.
    static func actionFailed(_ message: String, written: String = "", shown: Bool) -> String {
        tr("Azione non riuscita: \(ScreenText.line(message))", "Action failed: \(ScreenText.line(message))") + written + (shown ? screenIsHere : "")
    }

    static var staleNotDone: String {
        tr("Azione non riuscita: lo schermo è cambiato prima dell'azione.",
           "Action failed: the screen changed before the action.")
    }
    static var screenIsHere: String {
        tr(" Lo screenshot allegato è lo schermo com'è adesso: riparti da lì.",
           " The attached screenshot is the screen as it is now: go on from there.")
    }

    /// The target had changed; an error result has no screenshot, and the model is told to ask for one. `again`: with nothing done since the
    /// last such refusal, the same point would be refused once more.
    static func staleTarget(again: Bool = false, written: String = "", shown: Bool) -> String {
        staleNotDone + written + (shown ? screenIsHere : tr(" Chiedi un nuovo screenshot con l'azione screenshot prima di riprovare.",
            " Ask for a new screenshot with the screenshot action before trying again."))
            + (again
                ? tr(" È successo di nuovo: non ripetere la stessa azione. Quello che c'è in quel punto cambia da solo o non è quello che sembra: "
                        + "prova un'altra strada, per esempio la tastiera, un altro elemento o un altro punto dello stesso elemento.",
                    " It has happened again: do not repeat the same action. What is at that point changes by itself or is not what it seems: try "
                        + "another way, for example the keyboard, another element or another point of the same element.")
                : "")
    }
}
