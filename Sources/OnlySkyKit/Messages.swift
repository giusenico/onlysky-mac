// OnlySkyKit — every user-facing sentence of a session, in the interface's language. No message ever carries a secret:
// error texts from other modules pass through `describe`, which strips anything shaped like an API key.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

enum Messages {
    // MARK: - Model and key

    static var missingKey: String {
        tr("Per questo mi serve la chiave API di Anthropic: aggiungila in Impostazioni › Chiave API, o con `onlysky key set` nel "
               + "terminale. «Scorri giù», «apri Safari» e simili funzionano anche senza.",
           "For this I need your Anthropic API key: add it in Settings › API Key, or with `onlysky key set` in the terminal. “Scroll down”, "
               + "“open Safari” and the like work without it.")
    }

    static var plannerNeeded: String {
        tr("serve il planner: questa richiesta ha bisogno della visione dello schermo, "
               + "che non è ancora disponibile.",
           "the planner is needed: this request has to see the screen, which isn’t available yet.")
    }

    /// A readable sentence for an error of the model client.
    static func model(_ error: Error) -> String {
        guard let claude = error as? ClaudeError else {
            if error is URLError { return tr("Errore di rete: \(describe(error)).", "Network error: \(describe(error)).") }
            return tr("Errore del modello: \(describe(error)).", "Model error: \(describe(error)).")
        }
        switch claude {
        case .missingKey:
            return missingKey
        case .unauthorized:
            return keyRejected
        case .rateLimited(let retryAfter):
            // A header anybody could send: only a wait that makes sense is said (and fits an Int).
            if let retryAfter, retryAfter > 0, retryAfter <= 86_400 {
                return tr("Troppe richieste all'API di Claude (429): riprova tra \(Int(retryAfter.rounded(.up))) s.",
                    "Too many requests to the Claude API (429): try again in \(Int(retryAfter.rounded(.up))) s.")
            }
            return tr("Troppe richieste all'API di Claude (429): riprova tra poco.",
                "Too many requests to the Claude API (429): try again in a moment.")
        case .overloaded:
            return tr("L'API di Claude è sovraccarica: riprova tra poco.", "The Claude API is overloaded: try again in a moment.")
        case .http(let status):
            return tr("Errore dell'API di Claude (HTTP \(status)).", "Claude API error (HTTP \(status)).")
        case .api(let status, let type, let message):
            return apiError(status: status, type: type, message: message)
        case .transport(let detail):
            return tr("Errore di rete: \(scrub(detail)).", "Network error: \(scrub(detail)).")
        case .malformedStream:
            return tr("La risposta di Claude si è interrotta o non è valida: mi fermo qui. Guarda a che punto ero, poi ridimmelo.",
                "Claude’s response broke off or isn’t valid: I’m stopping here. Check how far I got, then ask me again.")
        }
    }

    /// The API's own error (its body parsed by Models: type, and the message already scrubbed and clipped to
    /// `ClaudeError.maxAPIMessageLength`): shown and journaled whole, the same text the planner route gives.
    static func apiError(status: Int, type: String, message: String) -> String {
        let head = tr("Errore dell'API di Claude (HTTP \(status), \(type))", "Claude API error (HTTP \(status), \(type))")
        return scrub(message.isEmpty ? head + "." : "\(head): \(message)", maxLength: detailedErrorMaxLength)
    }

    /// The longest error text that carries an API's own detail (the HUD shows a failure whole up to 400).
    static let detailedErrorMaxLength = 400

    /// The longest planner reply shown (an answer to a question is a few sentences): the planner's own bound,
    /// `ComputerUsePlanner`'s default `maxReplyLength`.
    static let maxReplyLength = 1_000

    /// A background task's Claude Code bills an API key instead of the plan: cancelled (OnlySky does not
    /// meter that credit).
    static var backgroundUsesAPICredit: String {
        tr("Il tuo Claude Code sta usando credito API invece dell'abbonamento: compito annullato. "
               + "Accedi con l'abbonamento (claude /login) e riprova.",
           "Your Claude Code is using API credit instead of your subscription: task canceled. Log in with your subscription (claude /login) and "
               + "try again.")
    }

    /// An executor line began with a DSL verb but did not parse: the plan ends.
    static var planInterrupted: String { tr("Mi fermo: un passo non era valido. Prova a dirlo in un altro modo.", "I’m stopping: one of the steps wasn’t valid. Try saying it another way.") }

    /// Secure keyboard input is on: nothing is performed (spoken and shown).
    static var secureInputOn: String {
        tr("C'è un campo password attivo, o il Terminale è protetto: finché è così non agisco.",
           "A password field is active, or Terminal is protected: I won’t act while it is.")
    }

    /// Secure keyboard input is on when a guide («Guida») would start: it would capture the screen, so it does not
    /// start (the same family as `secureInputOn`; spoken and shown).
    static var secureInputNoLook: String {
        tr("C'è un campo password attivo, o il Terminale è protetto: finché è così non guardo lo schermo.",
           "A password field is active, or Terminal is protected: I won’t look at the screen while it is.")
    }

    /// The API rejected the key (401); the key kept in memory is forgotten (`KeyRejectionWatcher`).
    static var keyRejected: String { tr("Anthropic non accetta la tua chiave API: controllala in Impostazioni › Chiave API.", "Anthropic doesn’t accept your API key: check it in Settings › API Key.") }

    // MARK: - Screen

    static func snapshotUnavailable(_ error: Error) -> String {
        tr("Non riesco a leggere gli elementi dello schermo (\(describe(error))). "
                + "Senza questa lettura posso solo aprire app, come «apri Safari».",
            "I can’t read what’s on the screen (\(describe(error))). Without that I can only open apps, as with “open Safari”.")
    }

    /// An input action in act mode while the screen could not be read: it would go to whatever app is in
    /// front, unchecked.
    static func inputWithoutScreen(_ action: Action, _ error: Error?) -> String {
        let cause = error.map(describe) ?? tr("lettura dello schermo non riuscita", "the screen couldn’t be read")
        return tr("Non eseguo «\(ActionWords.describe(action, target: nil, redactingText: true))» senza leggere lo schermo "
                + "(\(cause)): mi fermo. Senza questa lettura posso solo aprire app, come «apri Safari».",
            "I won’t do “\(ActionWords.describe(action, target: nil, redactingText: true))” without reading the screen (\(cause)): I’m stopping. "
                + "Without that I can only open apps, as with “open Safari”.")
    }

    static func snapshotRefreshFailed(_ error: Error) -> String {
        tr("Non riesco a rileggere lo schermo dopo l'azione (\(describe(error))): mi fermo.",
            "I can’t read the screen again after the action (\(describe(error))): I’m stopping.")
    }

    // MARK: - Plan

    static func missingElement(_ id: Int) -> String {
        tr("Non trovo più l'elemento \(id) sullo schermo: salto questo passo.", "I can’t find element \(id) on the screen any more: skipping this step.")
    }

    static func changedElement(_ id: Int) -> String {
        tr("L'elemento \(id) è cambiato dopo l'ultima azione: salto questo passo.", "Element \(id) changed after the last action: skipping this step.")
    }

    static func invalidLine(_ error: ActionParseError) -> String {
        switch error {
        case .empty: return tr("Salto un passo vuoto.", "Skipping an empty step.")
        case .unknownVerb(let verb): return tr("Salto un passo che non conosco («\(clip(verb, 40))»).",
            "Skipping a step I don’t know (“\(clip(verb, 40))”).")
        case .malformed(let line): return tr("Salto un passo non valido: «\(clip(line, 80))»", "Skipping a step that isn’t valid: “\(clip(line, 80))”")
        }
    }

    static func dryRunConfirmation(_ reason: String) -> String {
        tr("Guida: ti chiederei conferma (\(reason)).", "Guide: I would ask for your approval (\(reason)).")
    }

    static func notConfirmed(_ reason: String) -> String {
        tr("non confermata (\(reason))", "not approved (\(reason))")
    }

    /// A confirmation nobody answered: not done, like a no.
    static var confirmationTimedOut: String { tr("nessuna risposta", "no answer") }
    /// Withdrawn by what the owner said while the panel was up.
    static var confirmationCorrected: String { tr("la correggo come hai detto", "I’ll change it the way you said") }
    static var plannerConfirmationCorrected: String {
        tr("Non confermato: lo correggo come hai detto.",
           "Not approved: I’ll change it the way you said.")
    }

    static func denied(_ reason: String) -> String {
        tr("Azione negata dal controllo di sicurezza: \(reason).", "Action refused by the safety check: \(reason).")
    }

    /// In Guide, in the words the bar has for an action it does not do.
    static func wouldDo(_ action: String) -> String { tr("Farei: \(action)", "I would \(action)") }

    static func notFrontmost(_ appName: String) -> String {
        let name = appName.isEmpty ? tr("L'app di destinazione", "The target app") : tr("«\(appName)»", "“\(appName)”")
        return tr("\(name) non è tornata in primo piano dopo la conferma: azione non eseguita.",
            "\(name) didn’t come back to the front after you approved: the action wasn’t done.")
    }

    /// The app was still behind OnlySky's approval panel, closed by a stop or a new request, when that request read the
    /// screen.
    static func notBackAfterPanel(_ appName: String) -> String {
        let name = appName.isEmpty ? tr("L'app che stavi usando", "The app you were using") : tr("«\(appName)»", "“\(appName)”")
        return tr("\(name) non è tornata in primo piano dopo il pannello di conferma: riprova.",
            "\(name) didn’t come back to the front after the approval panel: try again.")
    }

    static var changedAfterApproval: String { tr("elemento cambiato dopo la conferma", "the element changed after you approved") }
    /// Why a send is asked about that the safety checks would let go.
    static var sendsOtherText: String { tr("invio di un testo diverso da quello che hai confermato", "sending a text other than the one you approved") }
    static var textKeepsChanging: String { tr("il testo cambia ancora: non l'ho inviato", "the text keeps changing: I didn’t send it") }

    /// The focused element (or its window) changed while the gate decided: the key or text was not sent.
    static var focusChangedBeforeAction: String {
        tr("elemento attivo cambiato durante la verifica: azione non eseguita",
           "the active element changed during the check: action not done")
    }

    /// After the confirmation the refreshed target needs a different check than the one the user approved.
    static func changedAfterConfirmation(_ reason: String) -> String {
        tr("Dopo la conferma l'azione richiede un'altra verifica (\(reason)): non eseguita.",
            "After you approved, the action needs another check (\(reason)): not done.")
    }

    /// The executor wrote a gesture on screen coordinates (a click, a drag, a hover): only the planner, which
    /// sees the screen, may use them.
    static var clickPointReserved: String {
        tr("Senza guardare lo schermo non posso puntare un punto preciso: salto questo passo.",
           "Without looking at the screen I can’t aim at an exact point: skipping this step.")
    }

    // MARK: - Pointer gestures

    /// Kit's own text for the gate's pointer-gesture reason codes (the confirmation panel's reason, a denial's
    /// line); nil for every other code. `drop`: the drop target's quoted label, when known.
    static func gestureReason(code: String, drop: String?) -> String? {
        switch GateReasonCode(rawValue: code) {
        case .dropOnTrash: return dropOnTrash(on: drop)
        case .dropUpload: return dropUpload(on: drop)
        case .dragUnidentifiedEnd: return dragUnidentifiedEnd
        case .dropTargetMissing: return dropTargetMissing
        case .alternateClick: return alternateClick
        case .invalidClickCount: return invalidClickCount
        default: return nil
        }
    }

    /// Where nothing may be dropped, whatever it is.
    static var dropRefused: String {
        tr("Lì non posso rilasciare niente: è un'app esclusa, oppure una finestra di OnlySky o del sistema",
           "I can’t drop anything there: it’s an excluded app, or a window of OnlySky or of the system")
    }

    /// «Trascina qui» in Google Chrome; `app` only when it is not the one in front.
    static func dropName(element: UIElement?, app: String?) -> String? {
        guard let name = ActionWords.quotedLabel(element?.label) else { return app }
        return app.map { "\(name) in \($0)" } ?? name
    }

    static func dropOnTrash(on drop: String?) -> String {
        tr("Rilasciarlo \(drop.map { "su \($0)" } ?? "qui") lo sposta nel Cestino o lo elimina",
            "Dropping it \(drop.map { "on \($0)" } ?? "here") moves it to the Trash or deletes it")
    }

    static func dropUpload(on drop: String?) -> String {
        tr("Rilasciarlo \(drop.map { "su \($0)" } ?? "qui") può caricarlo online: il file lascerebbe il Mac",
            "Dropping it \(drop.map { "on \($0)" } ?? "here") may upload it: the file would leave your Mac")
    }

    static var dragUnidentifiedEnd: String {
        tr("Non riconosco con certezza cosa trascino o dove lo rilascio",
           "I can’t tell for certain what I’m dragging or where I’d drop it")
    }
    static var dropTargetMissing: String { tr("Non so dove verrebbe rilasciato", "I don’t know where it would be dropped") }
    static var alternateClick: String {
        tr("Il clic con Opzione può eseguire un comando nascosto o scaricare un link",
           "An Option-click can run a hidden command or download a link")
    }
    static var invalidClickCount: String {
        tr("Numero di clic non valido: posso fare clic una, due o tre volte",
           "Invalid number of clicks: I can click once, twice or three times")
    }

    static func actionFailed(_ detail: String) -> String {
        tr("Azione non riuscita (\(scrub(detail))): mi fermo senza ripetere.",
            "The action failed (\(scrub(detail))): I’m stopping without repeating it.")
    }

    static var nothingToRepeatHere: String { tr("Qui non c'è niente da ripetere.", "There’s nothing to repeat here.") }
    static var staleNoReplan: String {
        tr("L'app in primo piano o l'elemento sono cambiati prima dell'azione: mi fermo.",
           "The app in front or the element changed before the action: I’m stopping.")
    }
    static var staleTwice: String {
        tr("L'elemento è cambiato di nuovo anche dopo una nuova lettura dello schermo: mi fermo.",
           "The element changed again even after I reread the screen: I’m stopping.")
    }
    static var targetGone: String {
        tr("L'elemento richiesto non c'è più sullo schermo: mi fermo.",
           "The element you asked for is no longer on the screen: I’m stopping.")
    }

    /// The run's limits. Time is enforced during model requests too (`TurnWatchdog`, from the start of the
    /// turn, not counting the time the confirmation panel waits for the user). Spend, when it has a limit, is checked between
    /// requests: a request's cost is known only when it ends, so a run can overshoot `maxUSD` by at most
    /// one request (plus the meter's tolerance). Background tasks are not turns: they keep their own
    /// 30-minute limit.
    ///
    /// `performed`: the actions the turn really performed on the Mac, so the owner
    /// knows how far the task got. Every limit leaves the task resumable, so the line always says «continua»
    /// picks it up again, also with no action performed (the next turn gets the session's note on this one).
    /// `modelAway`: Claude was not answering when it fell.
    static func limit(_ breach: LimitBreach, _ limits: RunLimits, performed: Int, modelAway: Bool = false) -> String {
        let head: String
        switch breach {
        case .time: head = tr("Il tempo per un compito è finito (\(limitTime(limits)))", "The time for one task is up (\(limitTime(limits)))")
        case .spend: head = tr("Raggiunta la spesa massima per un compito (\(dollars(limits.maxUSD ?? 0)))",
            "Spending limit for one task reached (\(dollars(limits.maxUSD ?? 0)))")
        }
        return "\(head)\(modelAway ? tr(", mentre Claude non rispondeva", " while Claude wasn’t answering") : ""): \(limitProgress(performed))"
    }

    private static func limitTime(_ limits: RunLimits) -> String {
        let seconds = Int(limits.maxSeconds)
        guard seconds >= 60, seconds.isMultiple(of: 60) else { return "\(seconds) s" }
        return seconds == 60 ? tr("1 minuto", "1 minute") : tr("\(seconds / 60) minuti", "\(seconds / 60) minutes")
    }

    static func limitProgress(_ performed: Int) -> String {
        switch performed {
        case ...0: return tr("mi fermo, nessuna azione eseguita. Di' «continua» per riprendere.",
            "I’m stopping, nothing was done. Say “continue” to go on.")
        case 1: return tr("mi fermo dopo 1 azione eseguita. Di' «continua» per riprendere.", "I’m stopping after 1 action. Say “continue” to go on.")
        default: return tr("mi fermo dopo \(performed) azioni eseguite. Di' «continua» per riprendere.",
            "I’m stopping after \(performed) actions. Say “continue” to go on.")
        }
    }

    static var turnOver: String { tr("turno terminato: azione non eseguita", "turn over: action not done") }

    /// The frontmost app is excluded (password managers, Keychain Access, OnlySky itself).
    static var excludedApp: String { tr("app esclusa: OnlySky non legge né agisce qui", "excluded app: OnlySky doesn’t read or act here") }

    // MARK: - Monthly spend

    /// «$85,00» / “$85.00”, as in the menu.
    private static func dollars(_ usd: Double) -> String {
        "$" + String(format: "%.2f", usd).replacingOccurrences(of: ".", with: tr(",", "."))
    }

    /// Once per month, when this month's API spend crosses 80% of the monthly cap. Shown and spoken.
    static func monthlyWarning(spentUSD: Double, capUSD: Double) -> String {
        tr("Attenzione: questo mese ho speso \(dollars(spentUSD)) di credito API su un tetto mensile di \(dollars(capUSD)) "
                + "(oltre l'80%). Al tetto userò solo i comandi istantanei.",
            "Heads up: this month I’ve spent \(dollars(spentUSD)) of API credit out of a monthly cap of \(dollars(capUSD)) (over 80%). At the "
                + "cap I’ll use instant commands only.")
    }

    /// Model-backed routes (executor, planner, risk scorer) once the monthly cap is reached.
    static func monthlyCapReached(spentUSD: Double, capUSD: Double) -> String {
        tr("Raggiunto il tetto mensile di spesa API (\(dollars(spentUSD)) su \(dollars(capUSD))): per questo mese niente "
                + "modelli. I comandi istantanei e i clic sulle etichette funzionano ancora.",
            "Monthly API spending cap reached (\(dollars(spentUSD)) of \(dollars(capUSD))): no models for the rest of this month. Instant "
                + "commands and clicks on labels still work.")
    }

    /// The month's ledger file exists but cannot be read: never reset, model routes refused meanwhile.
    static func monthlyLedgerUnreadable(_ path: String) -> String {
        tr("Non riesco a leggere il registro della spesa mensile (\(path)): per sicurezza non uso i modelli finché "
                + "non lo sistemi o lo sposti. I comandi istantanei funzionano ancora.",
            "I can’t read the monthly spending record (\(path)): to be safe I won’t use the models until you fix or move it. Instant commands "
                + "still work.")
    }

    /// The month's spend could not be written: retried at the end of the next turn, model routes refused meanwhile.
    static var journalNotWritten: String {
        tr("Non riesco a scrivere il diario: controlla lo spazio sul disco. Continuo a lavorare.",
           "I can’t write the activity log: check the space on your disk. I’ll keep working.")
    }

    static func monthlyLedgerUnwritable(_ path: String, _ error: Error) -> String {
        tr("Non riesco a scrivere il registro della spesa mensile in \(path) (\(describe(error))): per sicurezza non uso "
                + "i modelli finché non ci riesco. I comandi istantanei funzionano ancora.",
            "I can’t write the monthly spending record in \(path) (\(describe(error))): to be safe I won’t use the models until I can. Instant "
                + "commands still work.")
    }

    // MARK: - Interruptions

    static var cancelled: String { tr("Interrotto: ho fermato tutto.", "Stopped: I’ve stopped everything.") }
    /// Written once the browser is in front, while the search is typed.
    static func searching(_ query: String, in browser: String) -> String {
        tr("Cerco «\(scrub(query))» su \(scrub(browser)).", "Searching for “\(scrub(query))” in \(scrub(browser)).")
    }
    static func openingSite(_ name: String, in browser: String) -> String {
        tr("Apro \(scrub(name)) in \(scrub(browser)).", "Opening \(scrub(name)) in \(scrub(browser)).")
    }
    static func siteLeftToPlanner(_ name: String, address: String, in browser: String) -> String {
        tr("\(scrub(browser)) è aperto su una nuova scheda, se ⌘T ha funzionato (non si vede dov'è il cursore): "
                + "niente è stato scritto, resta da aprire \(scrub(name)), all'indirizzo \(address)",
            "\(scrub(browser)) is open on a new tab, if ⌘T worked (the cursor can’t be seen): nothing has been typed, \(scrub(name)) is still "
                + "to be opened, at \(address)")
    }
    /// The table does not show where the new tab's cursor is, or whether there is one, and no planner can look.
    static func searchFieldUnknown(in browser: String) -> String {
        tr("\(scrub(browser)) è aperto, ma non vedo dove scrivere: mi fermo.",
            "\(scrub(browser)) is open, but I can’t see where to type: I’m stopping.")
    }
    /// ⌘F was pressed, and no field to search in is seen.
    static var findFieldUnknown: String {
        tr("Non vedo dove scrivere le parole da cercare: mi fermo.", "I can’t see where to type the words to find: I’m stopping.")
    }
    /// The same, for the planner that goes on.
    static func findLeftToPlanner(_ words: String) -> String {
        tr("ho premuto ⌘F, ma non si vede dov'è il cursore: niente è stato scritto, resta da trovare «\(scrub(words))» in quello che è aperto",
            "I pressed ⌘F, but the cursor can’t be seen: nothing has been typed, “\(scrub(words))” is still to be found in what is open")
    }
    /// The same, for the planner that goes on.
    static func searchLeftToPlanner(_ query: String, in browser: String) -> String {
        tr("\(scrub(browser)) è aperto su una nuova scheda, se ⌘T ha funzionato (non si vede dov'è il cursore): "
                + "niente è stato scritto, resta da cercare «\(scrub(query))»",
            "\(scrub(browser)) is open on a new tab, if ⌘T worked (the cursor can’t be seen): nothing has been typed, “\(scrub(query))” is still "
                + "to be searched for")
    }
    /// An `open` found no app of that name: for the planner that goes on.
    static func missingAppLeftToPlanner(_ app: String) -> String {
        tr("su questo Mac non c'è un'app che si chiama «\(scrub(clip(app, 80)))»: può essere un sito, un nome scritto male dal riconoscimento "
                + "della voce o qualcosa da cercare nel browser",
            "there is no app called “\(scrub(clip(app, 80)))” on this Mac: it may be a website, a name the speech recognition got wrong or "
                + "something to search for in the browser")
    }
    /// An action failed with nothing done: for the planner that goes on.
    static func undoneLeftToPlanner(_ message: String) -> String {
        tr("un'azione non è stata eseguita (\(scrub(clip(message, 120)))): la richiesta resta da fare",
            "an action was not performed (\(scrub(clip(message, 120)))): the request is still to be done")
    }
    /// The executor's plan ended before the request did: for the planner that goes on.
    static var restLeftToPlanner: String {
        tr("la richiesta non è ancora completa: resta da fare il resto",
           "the request is not complete yet: the rest is still to be done")
    }
    /// In the journal: a text that was not the dictated one was not typed.
    static var notTheirWords: String { tr("testo diverso da quello dettato", "not the text that was dictated") }
    /// For the model that changed what the owner dictated.
    static func typeTheirWords(_ dictated: String) -> String {
        tr("non scritto: l'utente ha dettato queste parole, da scrivere così come le ha dette: «\(scrub(clip(dictated, 500)))». Scrivi quelle, "
                + "correggendo solo maiuscole, punteggiatura ed errori del riconoscimento vocale, senza aggiungere nulla. Se invece stavi scrivendo "
                + "altro (una ricerca, un indirizzo), scrivilo di nuovo",
            "not typed: the user dictated these words, to be written exactly as they said them: “\(scrub(clip(dictated, 500)))”. Write those, "
                + "correcting only capitals, punctuation and speech recognition errors, and adding nothing. If you were typing something else (a "
                + "search, an address), type it again")
    }
    /// The owner turned a confirmation down and had said what to change: for the planner that goes on.
    static var correctedToPlanner: String {
        tr("l'utente non ha confermato l'ultima azione e ha detto cosa cambiare: correggi quello che è sullo schermo "
               + "(sostituisci il testo già scritto) e poi chiedi di nuovo conferma",
           "the user did not approve the last action and said what to change: correct what is on the screen (replace the text already there), "
               + "then ask for confirmation again")
    }
    /// The app a plan opened lost the front before the plan was over: what was left was for that app.
    /// Written while the owner is still speaking.
    static func openedAhead(_ app: String) -> String {
        tr("Intanto apro \(scrub(app)).", "Meanwhile I’m opening \(scrub(app)).")
    }
    static func doneAhead(_ action: Action) -> String {
        switch action {
        case .open(let app): openedAhead(app)
        case .key(InstantGrammar.newTabKey): tr("Intanto apro una nuova scheda.", "Meanwhile I’m opening a new tab.")
        case .key: tr("Intanto apro la ricerca nella pagina.", "Meanwhile I’m opening the search in the page.")
        default: tr("Intanto scorro.", "Meanwhile I’m scrolling.")
        }
    }
    static func leftOpenedApp(_ app: String) -> String {
        tr("«\(scrub(app))» non è più in primo piano: mi fermo.", "“\(scrub(app))” is no longer in front: I’m stopping.")
    }
    static var suspendedByUser: String {
        tr("Sospeso: hai usato mouse o tastiera. Di' «continua» per riprendere.",
           "Paused: you used the mouse or keyboard. Say “continue” to go on.")
    }
    static var stoppedByVoice: String { tr("Fermato su tua richiesta.", "Stopped, as you asked.") }
    /// The same, when the task goes on by itself (`Session+HandsPause`); then that it does, or that it does not.
    static var pausedForHands: String {
        tr("In pausa: riprendo da solo appena lasci mouse e tastiera.",
           "Paused: I’ll go on by myself as soon as you let go of the mouse and keyboard.")
    }
    static var goesOnAfterHands: String { tr("Riprendo da dove ero.", "Picking up where I left off.") }
    static var staysPaused: String { tr("Resto in pausa. Di' «continua» per riprendere.", "Still paused. Say “continue” to go on.") }
    /// For the planner that goes on.
    static var handsNote: String {
        tr("l'utente ha usato per un momento mouse o tastiera mentre agivi: l'ultima azione può essere stata fatta, del tutto o in "
               + "parte, o no. Guarda lo schermo prima di fare altro e non ripeterla senza aver visto che serve",
           "the user used the mouse or keyboard for a moment while you were acting: the last action may have been done, in full or in part, or "
               + "not at all. Look at the screen before doing anything else, and do not repeat it unless you have seen that it is needed")
    }
    static var replacedByCommand: String { tr("Interrotto: è arrivato un nuovo comando.", "Stopped: a new command came in.") }
    /// The owner dropped the running task for another request («lascia stare, apri Spotify»): what the session's note
    /// says of it. Never shown: the new request speaks for itself.
    static var changedByOwner: String { tr("Interrotto: mi hai chiesto un'altra cosa.", "Stopped: you asked me for something else.") }
    /// The plan of a route left at an action boundary with no planner to go on (the owner's words are the next turn): for
    /// the note.
    static var leftForInstruction: String {
        tr("Lasciato a questo punto: mi hai detto un'altra cosa.",
           "Left at this point: you told me something else.")
    }
    /// An action held while the owner spoke gave way to their words (for the journal, and an escalation handler other
    /// than the planner; never shown).
    static var heldForWords: String { tr("non eseguita: hai parlato prima che la facessi", "not done: you spoke before I did it") }
    static var bargeIn: String { tr("Interrotto: hai premuto il tasto per parlare.", "Stopped: you pressed the talk key.") }
    /// «aspetta», «un attimo» while a turn runs (open microphone): the turn stops like an owner stop, written only,
    /// and «continua» picks it up again.
    static var pausedByVoice: String { tr("In pausa. Di' «continua» per riprendere.", "Paused. Say “continue” to go on.") }

    // MARK: - Lasting preferences

    /// What the owner wants remembered is repeated to them, so that a word misheard is noticed.
    static func remembered(_ line: String, whileRunning: Bool) -> String {
        whileRunning ? tr("Me lo ricordo, dalla prossima richiesta: «\(scrub(line))».",
            "I’ll remember it, starting with your next request: “\(scrub(line))”.") : tr("Me lo ricordo: «\(scrub(line))».",
            "I’ll remember it: “\(scrub(line))”.")
    }
    /// Asked about while a task runs: the question comes when it is over.
    static var rememberedLater: String {
        tr("Quando ho finito ti chiedo se devo ricordarmelo sempre.",
           "When I’m done I’ll ask you whether to always remember that.")
    }
    static var memoryUnchanged: String { tr("Va bene, non cambio quello che ricordo.", "All right, I’m not changing what I remember.") }
    static func allRemembered(_ lines: [String]) -> String {
        tr("Mi ricordo: \(lines.map { "«\(scrub($0))»" }.joined(separator: ", ")).",
            "I remember: \(lines.map { "“\(scrub($0))”" }.joined(separator: ", ")).")
    }
    static var nothingRemembered: String {
        tr("Non ricordo ancora niente. Puoi dirmi, per esempio: ricorda che per la posta uso Outlook.",
           "I don’t remember anything yet. You can tell me, for example: remember that I use Outlook for email.")
    }
    static func forgotten(_ lines: [String]) -> String {
        tr("Dimenticato: \(lines.map { "«\(scrub($0))»" }.joined(separator: ", ")).",
            "Forgotten: \(lines.map { "“\(scrub($0))”" }.joined(separator: ", ")).")
    }
    static var nothingToForget: String { tr("Non ricordo niente del genere.", "I don’t remember anything like that.") }
    static var preferencesFull: String {
        tr("Ricordo già tante cose: fammene dimenticare una.",
           "I already remember a lot: have me forget something first.")
    }
    static var preferenceTooLong: String {
        tr("È troppo lungo da ricordare: dimmelo in meno parole.",
           "That’s too long to remember: say it in fewer words.")
    }
    static var confirmationsStay: String {
        tr("Le conferme restano: si scelgono nelle Impostazioni.",
           "Approvals stay: you choose them in Settings.")
    }
    /// A voice known not to be the owner's.
    static var preferencesOfOwner: String {
        tr("Le preferenze le cambia solo la voce che ho imparato, e non è questa.",
           "Only the voice I’ve learned can change preferences, and that wasn’t it.")
    }

    // MARK: - Talk

    /// Talk (admitted only as such) whose answer needs the Mac: OnlySky's own question; nothing is read or captured
    /// unless the owner says yes.
    static var offerToLook: String { tr("Vuoi che guardi lo schermo?", "Do you want me to look at the screen?") }
    /// Why an action was refused in the turn that follows a yes to `offerToLook`: read by the model, and shown.
    static var lookOnly: String {
        tr("per questa frase posso solo guardare lo schermo e rispondere a parole",
           "for this one I can only look at the screen and answer in words")
    }
    /// The same turn's line in the planner's note: what it may do, said before it tries.
    static var lookOnlyNote: String {
        tr("In questo turno puoi solo guardare lo schermo e rispondere a parole: clic, tasti, testo, "
               + "scorrimento, app e richieste di conferma saranno rifiutati.",
           "In this turn you can only look at the screen and answer in words: clicks, keys, text, scrolling, apps and confirmation requests will "
               + "be refused.")
    }
    /// The owner said no to `offerToLook`.
    static var offerDeclined: String { tr("Va bene.", "All right.") }
    /// The same beside a running task, which must not be asked for it.
    static var needsMacLater: String {
        tr("Per risponderti devo guardare il Mac: richiedimelo quando ho finito.",
           "I need to look at your Mac to answer that: ask me again when I’m done.")
    }
    /// In an open conversation OnlySky looks by itself, once the task is over (`Session.lookLater`).
    static var needsMacSoon: String {
        tr("Per risponderti devo guardare il Mac: lo faccio appena ho finito.",
           "I need to look at your Mac to answer that: I’ll do it as soon as I’m done.")
    }

    /// The longest reply to talk shown: well over what the responder may write.
    static let maxTalkLength = 4_000

    /// The longest «Non ho fatto: …» line (`notDone`).
    static let notDoneMaxLength = 300

    /// The line a turn that did not end normally (a limit, a denial, an error, the guide's own stop) adds to its
    /// reply for the instructions it will not run: each one quoted and clipped, the line bounded.
    static func notDone(_ texts: [String]) -> String {
        let quoted = texts.map { tr("«\(scrub($0, maxLength: 80))»", "“\(scrub($0, maxLength: 80))”") }.joined(separator: ", ")
        return clip(tr("Non ho fatto: \(quoted)", "I didn’t do: \(quoted)"), notDoneMaxLength)
    }

    /// A reply followed by a second line (why the turn stopped after it, what it did not do).
    static func replyWithNote(_ reply: String, _ note: String) -> String {
        "\(reply)\n\(note)"
    }

    // MARK: - Voice

    static func voiceUnavailable(_ error: Error) -> String {
        tr("Voce non disponibile (\(describe(error))): puoi comunque scrivere i comandi.",
            "Voice unavailable (\(describe(error))): you can still type your commands.")
    }

    static func microphoneUnavailable(_ error: Error) -> String {
        tr("Non riesco ad ascoltare (\(describe(error))).", "I can’t listen (\(describe(error))).")
    }

    static func transcriptionFailed(_ error: Error) -> String {
        tr("Trascrizione non riuscita (\(describe(error))).", "Transcription failed (\(describe(error))).")
    }

    static var nothingHeard: String { tr("Non ho sentito nulla.", "I didn’t hear anything.") }

    // MARK: - Continuous listening

    static var listeningUnavailable: String { tr("Ascolto continuo non disponibile.", "Continuous listening isn’t available.") }

    static func listeningNotStarted(_ error: Error) -> String {
        if let listening = error as? ContinuousListeningError, listening == .modelNotDownloaded {
            return tr("Ascolto continuo non avviato: \(describe(error)). Va scaricato una volta, su tua richiesta.",
                "Continuous listening didn’t start: \(describe(error)). It has to be downloaded once, when you ask for it.")
        }
        return tr("Ascolto continuo non avviato (\(describe(error))).", "Continuous listening didn’t start (\(describe(error))).")
    }

    static var listeningVoicePreparing: String {
        tr("Ascolto continuo non avviato: la voce è ancora in preparazione, riprova tra poco.",
           "Continuous listening didn’t start: the voice model is still getting ready, try again in a moment.")
    }

    static func listeningVoiceUnavailable(_ message: String) -> String {
        tr("Ascolto continuo non avviato: \(message)", "Continuous listening didn’t start: \(message)")
    }

    static var listeningEnded: String {
        tr("Ascolto continuo interrotto: il microfono non è più disponibile. Riattivalo quando vuoi.",
           "Continuous listening stopped: the microphone is no longer available. Turn it back on whenever you like.")
    }
    static func listeningEnded(_ error: Error) -> String { tr("Ascolto continuo interrotto. \(describe(error))",
        "Continuous listening stopped. \(describe(error))") }
    static var listeningLost: String {
        tr("Non ti sento: il microfono non è disponibile. Riprovo da solo finché torna.",
           "I can’t hear you: the microphone isn’t available. I’ll keep trying until it’s back.")
    }
    static var microphoneSilent: String {
        tr("Dal microfono non arriva nessun suono: controlla che non sia silenziato.", "No sound is coming from the microphone: check that it isn’t muted.")
    }
    static var listeningBack: String { tr("Il microfono è tornato: ti ascolto.", "The microphone is back: I’m listening.") }
    static var recogniserFailing: String {
        tr("Ti sento ma non riesco a capire le parole. Riavvio il riconoscimento della voce.",
           "I can hear you but can’t make out the words. I’m restarting speech recognition.")
    }
    // The live board (`Session+Board`).
    static var boardListening: String { tr("Ti ascolto: disegno mentre parli.", "I’m listening: I’ll draw while you talk.") }
    static var boardSubject: String {
        tr("Lo disegno. Continua pure a parlare: aggiungo quello che dici.",
           "I’m drawing it. Keep talking: I’ll add what you say.")
    }
    static var boardSubjectOnly: String {
        tr("Lo disegno. Per disegnare mentre parli serve l'ascolto continuo.",
           "I’m drawing it. To draw while you talk I need continuous listening.")
    }
    static var boardChanging: String { tr("Aggiorno lo schema.", "I’m updating the diagram.") }
    static var boardSettingsChanged: String { tr("Impostazioni cambiate: di' «riprendi a disegnare».", "Settings changed: say “keep drawing”.") }
    static var boardIdle: String {
        tr("Lo schema non cambia da 10 minuti: non ascolto più per disegnare.",
           "The diagram hasn’t changed for 10 minutes: I’ve stopped listening to draw.")
    }
    static func board(_ command: BoardCommand) -> String {
        switch command {
        case .close: tr("Lavagna chiusa.", "Board closed.")
        case .stop: tr("Va bene, non disegno più.", "All right, no more drawing.")
        case .resume: boardListening
        case .clear: tr("Lavagna pulita.", "Board cleared.")
        case .undo: tr("Ho tolto l'ultima modifica.", "I undid the last change.")
        case .copy: tr("Copio lo schema.", "I’m copying the diagram.")
        }
    }

    /// «Spegni il microfono», with a call that goes on behind the app in front: which microphone was meant is not known, and no one is off.
    static var callIsBehind: String {
        tr("Sembra ci sia una chiamata: il suo microfono non l'ho spento. Portala davanti e ridillo; per il mio di' «smetti di ascoltare».",
           "There seems to be a call: I haven’t turned its microphone off. Bring it to the front and say it again; for mine, say “stop listening”.")
    }
    static var listeningOffBySpeech: String { tr("Va bene, smetto di ascoltare.", "All right, I’ll stop listening.") }
    static var listeningOffByEscape: String { tr("Ascolto continuo spento (doppio Esc).", "Continuous listening off (double Esc).") }

    /// The HUD line of a sentence that did not become a command: never journaled or sent anywhere.
    /// The journal's word for a reason, which counts such sentences without their words.
    static func ignoredCode(_ reason: String) -> String {
        AppLanguage.allCases.lazy.compactMap { language in AppLanguage.$forced.withValue(language) { code(ofReason: reason) } }.first ?? "other"
    }

    private static func code(ofReason reason: String) -> String? {
        for known in [OpenMicIgnoreReason.empty, .tooShort, .filler, .notARequest, .acknowledgement, .approvalLike] where ignored(known) == reason {
            return known.rawValue
        }
        return switch reason {
        case ignoredNotSure: "notSure"
        case ignoredWhileRunning: "busy"
        case ignoredTurnOver, ignoredOvertaken: "overtaken"
        case ignoredRateLimited: "rateLimited"
        case ignoredQueueFull: "queueFull"
        case ignoredDuringConfirmation: "confirmation"
        case ignoredLocked: "locked"
        case ignoredAfterDictation: "dictation"
        default: nil
        }
    }

    /// The journal's word for a sentence dropped as `ignoredNotSure` after the addressee judge was asked: it said no, or nothing.
    static let judgedNoCode = "judgedNo"
    static let unjudgedCode = "unjudged"

    static func ignoredSpeech(_ transcript: String, _ reason: String) -> String {
        tr("«\(TurnMemory.clip(transcript, 80))» — \(reason)", "“\(TurnMemory.clip(transcript, 80))” — \(reason)")
    }

    static var ignoredWhileRunning: String { tr("c'è già un compito in corso", "a task is already running") }
    /// An instruction judged after the turn it was for was stopped, taken over, replaced or cut short.
    static var ignoredTurnOver: String { tr("il compito a cui si riferiva è già finito", "the task it was about is already over") }
    /// Heard with nothing running, but the owner stopped everything or asked for something else before it could start.
    static var ignoredOvertaken: String {
        tr("nel frattempo hai fermato tutto o chiesto altro",
           "meanwhile you stopped everything or asked for something else")
    }
    static var ignoredAfterDictation: String { tr("la dettatura si è appena interrotta", "the dictation has just been cut short") }
    static var ignoredLocked: String { tr("il Mac è bloccato", "your Mac is locked") }
    static var ignoredNotSure: String { tr("non ero sicuro che parlassi con me", "I wasn’t sure you were talking to me") }
    static var ignoredRateLimited: String {
        tr("troppe frasi dubbie nell'ultimo minuto, lascio stare questa",
           "too many unclear sentences in the last minute, I’m letting this one go")
    }
    /// Typed while a task runs, and not taken.
    static func typedNotTaken(_ reason: String) -> String { tr("Non l'ho preso: \(reason).", "I didn’t take it: \(reason).") }
    /// Already `InstructionQueue.maxPending` instructions wait for the running task: the newest is dropped.
    static var ignoredQueueFull: String {
        tr("troppe istruzioni in attesa per il compito in corso",
           "too many instructions waiting for the running task")
    }
    /// «aspetta» while the approval panel is up: the turn is already waiting, and nothing spoken touches a
    /// confirmation.
    static var ignoredDuringConfirmation: String {
        tr("c'è una conferma in attesa: rispondi sul pannello",
           "an approval is waiting: answer on the panel")
    }

    static func ignored(_ reason: OpenMicIgnoreReason) -> String {
        switch reason {
        case .empty: return tr("nessuna parola", "no words")
        case .tooShort: return tr("una parola sola", "just one word")
        case .filler: return tr("non è una richiesta", "not a request")
        case .notARequest: return tr("sembra una conversazione, non una richiesta", "sounds like a conversation, not a request")
        case .acknowledgement: return tr("solo un riscontro, non è una richiesta", "just an acknowledgment, not a request")
        // Neutral on purpose: nothing spoken approves anything, and the HUD must not suggest otherwise.
        case .approvalLike: return tr("risposta breve, non è una richiesta", "a short answer, not a request")
        }
    }

    // MARK: - Who is speaking

    /// The bar's lines when only the owner may command; they never repeat what was said.
    static var refusedOtherVoice: String {
        tr("Ignorato: ora ascolto solo te. Se eri tu, ripeti oppure usa il tasto per parlare.",
           "Ignored: I’m only listening to you now. If that was you, say it again or use the talk key.")
    }
    static var refusedUnsureVoice: String {
        tr("Non sono sicuro che sia tu: ripeti con una frase più lunga, oppure usa il tasto per parlare.",
           "I’m not sure it’s you: say it again in a longer sentence, or use the talk key.")
    }
    static var refusedVoiceLoading: String {
        tr("Mi sto preparando a riconoscere la tua voce: riprova tra poco, oppure usa il tasto per parlare.",
           "I’m getting ready to recognize your voice: try again in a moment, or use the talk key.")
    }
    static var speakerModeNotSure: String {
        tr("Non sono sicuro che sia tu: puoi farlo dal menu di OnlySky.",
           "I’m not sure it’s you: you can do this from the OnlySky menu.")
    }
    /// The owner's own voice, but nobody could say that it was for OnlySky.
    static var speakerModeByHand: String {
        tr("Non sono sicuro che parlassi con me: puoi farlo dal menu di OnlySky.",
           "I’m not sure you were talking to me: you can do this from the OnlySky menu.")
    }
    static var learnVoiceFirst: String {
        tr("Prima devo imparare la tua voce: Impostazioni › Voce.",
           "I need to learn your voice first: Settings › Voice.")
    }
    static var voiceModelFirst: String {
        tr("Prima mi serve il modello che riconosce le voci: Impostazioni › Voce.",
           "I need the model that recognizes voices first: Settings › Voice.")
    }
    static var onlyOwnerOn: String { tr("Da ora ascolto solo te.", "From now on I only listen to you.") }
    static var onlyOwnerOff: String { tr("Da ora ascolto tutti.", "From now on I listen to everyone.") }
    /// «Solo io» with the learned voice or its model gone, or not working: it stays on, and nobody is told from anybody else.
    static var onlyOwnerGone: String {
        tr("Non riesco a riconoscere la tua voce, quindi non ascolto nessuno: usa il tasto per parlare o rimedia in Impostazioni › Voce.",
           "I can’t recognize your voice, so I’m not listening to anyone: use the talk key, or fix this in Settings › Voice.")
    }
    static var onlyOwnerForgotten: String {
        tr("Ho dimenticato la tua voce: da ora ascolto tutti.",
           "I’ve forgotten your voice: from now on I listen to everyone.")
    }
    static var speakerUnavailable: String { tr("Il riconoscimento della voce non è disponibile.", "Voice recognition isn’t available.") }

    static func enrolmentRefused(_ refusal: OwnerVoiceEnrolment.Refusal) -> String {
        switch refusal {
        case .tooShort: tr("Frase troppo corta: leggila tutta, con calma.", "That was too short: read the whole sentence, without rushing.")
        case .tooQuiet: tr("Ti sento poco: avvicinati al microfono o parla più forte.",
            "I can barely hear you: move closer to the microphone or speak up.")
        case .unlikeTheOthers: tr("Questa voce non somiglia alle frasi di prima: riprova in un posto tranquillo, senza altre voci.",
            "This voice doesn’t sound like the sentences before: try again somewhere quiet, with no other voices.")
        }
    }

    static var enrolmentUnclear: String {
        tr("Non ho sentito bene la voce: ripeti la frase.",
           "I didn’t hear the voice well: say the sentence again.")
    }
    static var enrolmentStopped: String { tr("Mi sono fermato: non ho imparato nessuna voce nuova.", "Stopped: I haven’t learned any new voice.") }
    static var enrolmentMicrophoneOff: String {
        tr("Il microfono si è spento: non ho imparato nessuna voce nuova.",
           "The microphone turned off: I haven’t learned any new voice.")
    }
    static var enrolmentReplaced: String { tr("Ho ricominciato da capo in un'altra finestra.", "I started over in another window.") }

    static func enrolmentFailed(_ error: Error) -> String {
        tr("Non ho imparato la tua voce: \(describe(error)).", "I couldn’t learn your voice: \(describe(error)).")
    }

    // MARK: - Helpers

    /// Whether `text` is `message`, in whichever language it was written: the interface's may have changed since.
    static func says(_ text: String?, _ message: @autoclosure () -> String) -> Bool {
        AppLanguage.allCases.contains { language in AppLanguage.$forced.withValue(language) { message() } == text }
    }

    /// `LocalizedError` text or a description, without secrets or control characters, at most 200 characters
    /// (an API error with its own detail: `model(_:)`'s whole text, at most `detailedErrorMaxLength`).
    static func describe(_ error: Error) -> String {
        let text: String
        if let claude = error as? ClaudeError {
            if case .api = claude { return model(claude) }
            text = claude == .unauthorized ? keyRejected : claude.description
        } else if let localized = (error as? LocalizedError)?.errorDescription {
            text = localized
        } else {
            text = (error as NSError).localizedDescription
        }
        return scrub(text)
    }

    /// Removes anything shaped like an Anthropic key, flattens control characters, caps the length at 200.
    static func scrub(_ text: String) -> String {
        scrub(text, maxLength: 200)
    }

    /// `scrub(_:)` with another cap.
    static func scrub(_ text: String, maxLength: Int) -> String {
        var result = text.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: tr("[redatto]", "[redacted]"), options: .regularExpression)
        result = String(result.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        })
        return clip(result, maxLength)
    }

    static func clip(_ text: String, _ maxLength: Int) -> String {
        text.count > maxLength ? String(text.prefix(maxLength)) + "…" : text
    }
}
