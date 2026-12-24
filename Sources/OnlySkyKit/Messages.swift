// OnlySkyKit — every user-facing sentence of a session, in Italian. No message ever carries a secret:
// error texts from other modules pass through `describe`, which strips anything shaped like an API key.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

enum Messages {
    // MARK: - Model and key

    static let missingKey = "Manca la chiave API di Anthropic: questa richiesta ha bisogno del modello. "
        + "Aggiungila nel tuo terminale con `onlysky key set`. I comandi istantanei (come «scorri giù» o "
        + "«apri Safari») e i clic per etichetta funzionano anche senza chiave."

    static let plannerNeeded = "serve il planner: questa richiesta ha bisogno della visione dello schermo, "
        + "che non è ancora disponibile."

    /// A readable Italian sentence for an error of the model client.
    static func model(_ error: Error) -> String {
        guard let claude = error as? ClaudeError else {
            if error is URLError { return "Errore di rete: \(describe(error))." }
            return "Errore del modello: \(describe(error))."
        }
        switch claude {
        case .missingKey:
            return missingKey
        case .unauthorized:
            return keyRejected
        case .rateLimited(let retryAfter):
            if let retryAfter, retryAfter.isFinite, retryAfter > 0 {
                return "Troppe richieste all'API di Claude (429): riprova tra \(Int(retryAfter.rounded(.up))) s."
            }
            return "Troppe richieste all'API di Claude (429): riprova tra poco."
        case .overloaded:
            return "L'API di Claude è sovraccarica: riprova tra poco."
        case .http(let status):
            return "Errore dell'API di Claude (HTTP \(status))."
        case .api(let status, let type, let message):
            return apiError(status: status, type: type, message: message)
        case .transport(let detail):
            return "Errore di rete: \(scrub(detail))."
        case .malformedStream:
            return "La risposta del modello si è interrotta o non è valida: il turno finisce qui "
                + "(le azioni già eseguite restano nel diario)."
        }
    }

    /// The API's own error (its body parsed by Models: type, and the message already scrubbed and clipped to
    /// `ClaudeError.maxAPIMessageLength`): shown and journaled whole, the same text the planner route gives.
    static func apiError(status: Int, type: String, message: String) -> String {
        let head = "Errore dell'API di Claude (HTTP \(status), \(type))"
        return scrub(message.isEmpty ? head + "." : "\(head): \(message)", maxLength: detailedErrorMaxLength)
    }

    /// The longest error text that carries an API's own detail (the HUD shows a failure whole up to 400).
    static let detailedErrorMaxLength = 400

    /// The longest planner reply shown (an answer to a question is a few sentences): the planner's own bound,
    /// `ComputerUsePlanner`'s default `maxReplyLength`.
    static let maxReplyLength = 1_000

    /// A background task's Claude Code bills an API key instead of the plan: cancelled (OnlySky does not
    /// meter that credit).
    static let backgroundUsesAPICredit = "Il tuo Claude Code sta usando credito API invece dell'abbonamento: compito annullato. "
        + "Accedi con l'abbonamento (claude /login) e riprova."

    /// An executor line began with a DSL verb but did not parse: the plan ends.
    static let planInterrupted = "piano interrotto: riga non valida"

    /// Secure keyboard input is on: nothing is performed (spoken and shown).
    static let secureInputOn = "Inserimento sicuro attivo (campo password o Terminale protetto): non agisco finché non lo disattivi"

    /// Secure keyboard input is on when a guide («Guida») would start: it would capture the screen, so it does not
    /// start (the same family as `secureInputOn`; spoken and shown).
    static let secureInputNoLook =
        "Inserimento sicuro attivo (campo password o Terminale protetto): non guardo lo schermo finché non lo disattivi"

    /// The API rejected the key (401); the key kept in memory is forgotten (`KeyRejectionWatcher`).
    static let keyRejected = "chiave rifiutata (401): controllala nelle impostazioni"

    // MARK: - Screen

    static func snapshotUnavailable(_ error: Error) -> String {
        "Non riesco a leggere gli elementi dello schermo (\(describe(error))). "
            + "Senza questa lettura posso solo aprire app, come «apri Safari»."
    }

    /// An input action in act mode while the screen could not be read: it would go to whatever app is in
    /// front, unchecked.
    static func inputWithoutScreen(_ action: Action, _ error: Error?) -> String {
        let cause = error.map(describe) ?? "lettura dello schermo non riuscita"
        return "Non eseguo «\(ActionWords.describe(action, target: nil, redactingText: true))» senza leggere lo schermo "
            + "(\(cause)): mi fermo. Senza questa lettura posso solo aprire app, come «apri Safari»."
    }

    static func snapshotRefreshFailed(_ error: Error) -> String {
        "Non riesco a rileggere lo schermo dopo l'azione (\(describe(error))): mi fermo."
    }

    // MARK: - Plan

    static func missingElement(_ id: Int) -> String {
        "elemento #\(id) non presente nella tabella: riga saltata"
    }

    static func changedElement(_ id: Int) -> String {
        "l'elemento #\(id) è cambiato dopo l'ultima azione: riga non eseguita"
    }

    static func invalidLine(_ error: ActionParseError) -> String {
        switch error {
        case .empty: return "riga vuota scartata"
        case .unknownVerb(let verb): return "riga non valida scartata (verbo sconosciuto «\(clip(verb, 40))»)"
        case .malformed(let line): return "riga non valida scartata: «\(clip(line, 80))»"
        }
    }

    static func dryRunConfirmation(_ reason: String) -> String {
        "Guida: richiederebbe conferma — \(reason)"
    }

    static func notConfirmed(_ reason: String) -> String {
        "non confermata — \(reason)"
    }

    /// A confirmation left unanswered for `SessionTiming.confirmationTimeoutMs` (120 s): counts as denied.
    static let confirmationTimedOut = "nessuna risposta entro 120 s"
    /// Withdrawn by what the owner said while the panel was up.
    static let confirmationCorrected = "la correggo come hai detto"
    static let plannerConfirmationCorrected = "Non confermato: lo correggo come hai detto."

    static func denied(_ reason: String) -> String {
        "Azione negata dal controllo di sicurezza: \(reason)."
    }

    static func notFrontmost(_ appName: String) -> String {
        let name = appName.isEmpty ? "L'app di destinazione" : "«\(appName)»"
        return "\(name) non è tornata in primo piano dopo la conferma: azione non eseguita."
    }

    /// The app was still behind OnlySky's approval panel, closed by a stop or a new request, when that request read the
    /// screen.
    static func notBackAfterPanel(_ appName: String) -> String {
        let name = appName.isEmpty ? "L'app che stavi usando" : "«\(appName)»"
        return "\(name) non è tornata in primo piano dopo il pannello di conferma: riprova."
    }

    static let changedAfterApproval = "elemento cambiato dopo la conferma"

    /// The focused element (or its window) changed while the gate decided: the key or text was not sent.
    static let focusChangedBeforeAction = "elemento attivo cambiato durante la verifica: azione non eseguita"

    /// After the confirmation the refreshed target needs a different check than the one the user approved.
    static func changedAfterConfirmation(_ reason: String) -> String {
        "Dopo la conferma l'azione richiede un'altra verifica (\(reason)): non eseguita."
    }

    /// The executor wrote a gesture on screen coordinates (a click, a drag, a hover): only the planner, which
    /// sees the screen, may use them.
    static let clickPointReserved = "clic, trascinamenti e puntatore su coordinate sono riservati al planner, che vede lo schermo: riga saltata"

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

    static func dropOnTrash(on drop: String?) -> String {
        "Rilasciarlo \(drop.map { "su \($0)" } ?? "qui") lo sposta nel Cestino o lo elimina"
    }

    static func dropUpload(on drop: String?) -> String {
        "Rilasciarlo \(drop.map { "su \($0)" } ?? "qui") può caricarlo online: il file lascerebbe il Mac"
    }

    static let dragUnidentifiedEnd = "Non riconosco con certezza cosa trascino o dove lo rilascio"
    static let dropTargetMissing = "Non so dove verrebbe rilasciato"
    static let alternateClick = "Il clic con Opzione può eseguire un comando nascosto o scaricare un link"
    static let invalidClickCount = "Numero di clic non valido: posso fare clic una, due o tre volte"

    static func actionFailed(_ detail: String) -> String {
        "Azione non riuscita (\(scrub(detail))): mi fermo senza ripetere."
    }

    static let staleNoReplan = "L'app in primo piano o l'elemento sono cambiati prima dell'azione: mi fermo."
    static let staleTwice = "L'elemento è cambiato di nuovo anche dopo una nuova lettura dello schermo: mi fermo."
    static let targetGone = "L'elemento richiesto non c'è più sullo schermo: mi fermo."

    /// The run's limits. Time is enforced during model requests too (`TurnWatchdog`, from the start of the
    /// turn, not counting the time the confirmation panel waits for the user). Spend, when it has a limit, is checked between
    /// requests: a request's cost is known only when it ends, so a run can overshoot `maxUSD` by at most
    /// one request (plus the meter's tolerance). Background tasks are not turns: they keep their own
    /// 30-minute limit.
    ///
    /// `performed`: the actions the turn really performed on the Mac, so the owner
    /// knows how far the task got. Every limit leaves the task resumable, so the line always says «continua»
    /// picks it up again, also with no action performed (the next turn gets the session's note on this one).
    static func limit(_ breach: LimitBreach, _ limits: RunLimits, performed: Int) -> String {
        let head: String
        switch breach {
        case .time: head = "Limite di \(Int(limits.maxSeconds)) s per esecuzione raggiunto"
        case .spend: head = "Limite di spesa di $\(String(format: "%.2f", limits.maxUSD ?? 0)) per esecuzione raggiunto"
        }
        return "\(head): \(limitProgress(performed))"
    }

    static func limitProgress(_ performed: Int) -> String {
        switch performed {
        case ...0: return "mi fermo, nessuna azione eseguita. Di' «continua» per riprendere."
        case 1: return "mi fermo dopo 1 azione eseguita. Di' «continua» per riprendere."
        default: return "mi fermo dopo \(performed) azioni eseguite. Di' «continua» per riprendere."
        }
    }

    static let turnOver = "turno terminato: azione non eseguita"

    /// The frontmost app is excluded (password managers, Keychain Access, OnlySky itself).
    static let excludedApp = "app esclusa: OnlySky non legge né agisce qui"

    // MARK: - Monthly spend

    private static func dollars(_ usd: Double) -> String {
        "$" + String(format: "%.2f", usd)
    }

    /// Once per month, when this month's API spend crosses 80% of the monthly cap. Shown and spoken.
    static func monthlyWarning(spentUSD: Double, capUSD: Double) -> String {
        "Attenzione: questo mese ho speso \(dollars(spentUSD)) di credito API su un tetto mensile di \(dollars(capUSD)) "
            + "(oltre l'80%). Al tetto userò solo i comandi istantanei."
    }

    /// Model-backed routes (executor, planner, risk scorer) once the monthly cap is reached.
    static func monthlyCapReached(spentUSD: Double, capUSD: Double) -> String {
        "Raggiunto il tetto mensile di spesa API (\(dollars(spentUSD)) su \(dollars(capUSD))): per questo mese niente "
            + "modelli. I comandi istantanei e i clic sulle etichette funzionano ancora."
    }

    /// The month's ledger file exists but cannot be read: never reset, model routes refused meanwhile.
    static func monthlyLedgerUnreadable(_ path: String) -> String {
        "Non riesco a leggere il registro della spesa mensile (\(path)): per sicurezza non uso i modelli finché "
            + "non lo sistemi o lo sposti. I comandi istantanei funzionano ancora."
    }

    /// The month's spend could not be written: retried at the end of the next turn, model routes refused meanwhile.
    static let journalNotWritten = "Non riesco a scrivere il diario dei compiti: controlla lo spazio sul disco. Continuo a lavorare."

    static func monthlyLedgerUnwritable(_ path: String, _ error: Error) -> String {
        "Non riesco a scrivere il registro della spesa mensile in \(path) (\(describe(error))): per sicurezza non uso "
            + "i modelli finché non ci riesco. I comandi istantanei funzionano ancora."
    }

    // MARK: - Interruptions

    static let cancelled = "Interrotto: ho fermato tutto."
    /// Written once the browser is in front, while the search is typed.
    static func searching(_ query: String, in browser: String) -> String {
        "Cerco «\(scrub(query))» su \(scrub(browser))."
    }
    /// The table does not show where the new tab's cursor is, or whether there is one, and no planner can look.
    static func searchFieldUnknown(in browser: String) -> String {
        "\(scrub(browser)) è aperto, ma non vedo dove scrivere la ricerca: mi fermo."
    }
    /// The same, for the planner that goes on.
    static func searchLeftToPlanner(_ query: String, in browser: String) -> String {
        "\(scrub(browser)) è aperto su una nuova scheda, se ⌘T ha funzionato (non si vede dov'è il cursore): "
            + "niente è stato scritto, resta da cercare «\(scrub(query))»"
    }
    /// An `open` found no app of that name: for the planner that goes on.
    static func missingAppLeftToPlanner(_ app: String) -> String {
        "su questo Mac non c'è un'app che si chiama «\(scrub(clip(app, 80)))»: può essere un sito, un nome scritto male dal riconoscimento "
            + "della voce o qualcosa da cercare nel browser"
    }
    /// An action failed with nothing done: for the planner that goes on.
    static func undoneLeftToPlanner(_ message: String) -> String {
        "un'azione non è stata eseguita (\(scrub(clip(message, 120)))): la richiesta resta da fare"
    }
    /// The executor's plan ended before the request did: for the planner that goes on.
    static let restLeftToPlanner = "la richiesta non è ancora completa: resta da fare il resto"
    /// In the journal: a text that was not the dictated one was not typed.
    static let notTheirWords = "testo diverso da quello dettato"
    /// For the model that changed what the owner dictated.
    static func typeTheirWords(_ dictated: String) -> String {
        "non scritto: l'utente ha dettato queste parole, da scrivere così come le ha dette: «\(scrub(clip(dictated, 500)))». Scrivi quelle, "
            + "correggendo solo maiuscole, punteggiatura ed errori del riconoscimento vocale, senza aggiungere nulla. Se invece stavi scrivendo "
            + "altro (una ricerca, un indirizzo), scrivilo di nuovo"
    }
    /// The owner turned a confirmation down and had said what to change: for the planner that goes on.
    static let correctedToPlanner = "l'utente non ha confermato l'ultima azione e ha detto cosa cambiare: correggi quello che è sullo schermo "
        + "(sostituisci il testo già scritto) e poi chiedi di nuovo conferma"
    /// The app a plan opened lost the front before the plan was over: what was left was for that app.
    /// Written while the owner is still speaking.
    static func openedAhead(_ app: String) -> String {
        "Intanto apro \(scrub(app))."
    }
    static func leftOpenedApp(_ app: String) -> String {
        "«\(scrub(app))» non è più in primo piano: mi fermo."
    }
    static let suspendedByUser = "Sospeso: hai usato mouse o tastiera. Di' «continua» per riprendere."
    static let stoppedByVoice = "Fermato su tua richiesta."
    /// The same, when the task goes on by itself (`Session+HandsPause`); then that it does, or that it does not.
    static let pausedForHands = "In pausa: riprendo da solo appena lasci mouse e tastiera."
    static let goesOnAfterHands = "Riprendo da dove ero."
    static let staysPaused = "Resto in pausa. Di' «continua» per riprendere."
    /// For the planner that goes on.
    static let handsNote = "l'utente ha usato per un momento mouse o tastiera mentre agivi: l'ultima azione può essere stata fatta, del tutto o in "
        + "parte, o no. Guarda lo schermo prima di fare altro e non ripeterla senza aver visto che serve"
    static let replacedByCommand = "Interrotto: è arrivato un nuovo comando."
    /// The owner dropped the running task for another request («lascia stare, apri Spotify»): what the session's note
    /// says of it. Never shown: the new request speaks for itself.
    static let changedByOwner = "Interrotto: mi hai chiesto un'altra cosa."
    /// The plan of a route left at an action boundary with no planner to go on (the owner's words are the next turn): for
    /// the note.
    static let leftForInstruction = "Lasciato a questo punto: mi hai detto un'altra cosa."
    /// An action held while the owner spoke gave way to their words (for the journal, and an escalation handler other
    /// than the planner; never shown).
    static let heldForWords = "non eseguita: hai parlato prima che la facessi"
    static let bargeIn = "Interrotto: hai premuto il tasto per parlare."
    /// «aspetta», «un attimo» while a turn runs (open microphone): the turn stops like an owner stop, written only,
    /// and «continua» picks it up again.
    static let pausedByVoice = "In pausa. Di' «continua» per riprendere."

    // MARK: - Lasting preferences

    /// What the owner wants remembered is repeated to them, so that a word misheard is noticed.
    static func remembered(_ line: String, whileRunning: Bool) -> String {
        whileRunning ? "Me lo ricordo, dalla prossima richiesta: «\(scrub(line))»." : "Me lo ricordo: «\(scrub(line))»."
    }
    static func allRemembered(_ lines: [String]) -> String {
        "Mi ricordo: \(lines.map { "«\(scrub($0))»" }.joined(separator: ", "))."
    }
    static let nothingRemembered = "Non ricordo ancora niente. Puoi dirmi, per esempio: ricorda che per la posta uso Outlook."
    static func forgotten(_ lines: [String]) -> String {
        "Dimenticato: \(lines.map { "«\(scrub($0))»" }.joined(separator: ", "))."
    }
    static let nothingToForget = "Non ricordo niente del genere."
    static let preferencesFull = "Ricordo già tante cose: fammene dimenticare una."
    static let preferenceTooLong = "È troppo lungo da ricordare: dimmelo in meno parole."
    static let confirmationsStay = "Le conferme restano: si scelgono nelle Impostazioni."
    /// A voice known not to be the owner's.
    static let preferencesOfOwner = "Le preferenze le cambia solo chi mi usa: questa non è la sua voce."

    // MARK: - Talk

    /// Talk (admitted only as such) whose answer needs the Mac: OnlySky's own question; nothing is read or captured
    /// unless the owner says yes.
    static let offerToLook = "Vuoi che guardi lo schermo?"
    /// Why an action was refused in the turn that follows a yes to `offerToLook`: read by the model, and shown.
    static let lookOnly = "per questa frase posso solo guardare lo schermo e rispondere a parole"
    /// The same turn's line in the planner's note: what it may do, said before it tries.
    static let lookOnlyNote = "In questo turno puoi solo guardare lo schermo e rispondere a parole: clic, tasti, testo, "
        + "scorrimento, app e richieste di conferma saranno rifiutati."
    /// The owner said no to `offerToLook`.
    static let offerDeclined = "Va bene."
    /// The same beside a running task, which must not be asked for it.
    static let needsMacLater = "Per risponderti devo guardare il Mac: richiedimelo quando ho finito."
    /// In an open conversation OnlySky looks by itself, once the task is over (`Session.lookLater`).
    static let needsMacSoon = "Per risponderti devo guardare il Mac: lo faccio appena ho finito."

    /// The longest reply to talk shown: well over what the responder may write.
    static let maxTalkLength = 4_000

    /// The longest «Non ho fatto: …» line (`notDone`).
    static let notDoneMaxLength = 300

    /// The line a turn that did not end normally (a limit, a denial, an error, the guide's own stop) adds to its
    /// reply for the instructions it will not run: each one quoted and clipped, the line bounded.
    static func notDone(_ texts: [String]) -> String {
        let quoted = texts.map { "«\(scrub($0, maxLength: 80))»" }.joined(separator: ", ")
        return clip("Non ho fatto: \(quoted)", notDoneMaxLength)
    }

    /// A reply followed by a second line (why the turn stopped after it, what it did not do).
    static func replyWithNote(_ reply: String, _ note: String) -> String {
        "\(reply)\n\(note)"
    }

    // MARK: - Voice

    static func voiceUnavailable(_ error: Error) -> String {
        "Voce non disponibile (\(describe(error))): puoi comunque scrivere i comandi."
    }

    static func microphoneUnavailable(_ error: Error) -> String {
        "Non riesco ad ascoltare (\(describe(error)))."
    }

    static func transcriptionFailed(_ error: Error) -> String {
        "Trascrizione non riuscita (\(describe(error)))."
    }

    static let nothingHeard = "Non ho sentito nulla."

    // MARK: - Continuous listening

    static let listeningUnavailable = "Ascolto continuo non disponibile."

    static func listeningNotStarted(_ error: Error) -> String {
        if let listening = error as? ContinuousListeningError, listening == .modelNotDownloaded {
            return "Ascolto continuo non avviato: \(describe(error)). Va scaricato una volta, su tua richiesta."
        }
        return "Ascolto continuo non avviato (\(describe(error)))."
    }

    static let listeningVoicePreparing = "Ascolto continuo non avviato: la voce è ancora in preparazione, riprova tra poco."

    static func listeningVoiceUnavailable(_ message: String) -> String {
        "Ascolto continuo non avviato: \(message)"
    }

    static let listeningEnded = "Ascolto continuo interrotto: il microfono non è più disponibile. Riattivalo quando vuoi."
    static func listeningEnded(_ error: Error) -> String { "Ascolto continuo interrotto. \(describe(error))" }
    static let listeningLost = "Non ti sento: il microfono non è disponibile. Riprovo da solo finché torna."
    static let listeningBack = "Il microfono è tornato: ti ascolto."
    static let recogniserFailing = "Ti sento ma non riesco a capire le parole. Riavvio il riconoscimento della voce."
    // The live board (`Session+Board`).
    static let boardListening = "Ti ascolto: disegno mentre parli."
    static let boardSubject = "Lo disegno. Continua pure a parlare: aggiungo quello che dici."
    static let boardSubjectOnly = "Lo disegno. Per disegnare mentre parli serve l'ascolto continuo."
    static let boardChanging = "Aggiorno lo schema."
    static let boardSettingsChanged = "Impostazioni cambiate: di' «riprendi a disegnare»."
    static let boardIdle = "Lo schema non cambia da 10 minuti: non ascolto più per disegnare."
    static func board(_ command: BoardCommand) -> String {
        switch command {
        case .close: "Lavagna chiusa."
        case .stop: "Va bene, non disegno più."
        case .resume: boardListening
        case .clear: "Lavagna pulita."
        case .undo: "Ho tolto l'ultima modifica."
        case .copy: "Copio lo schema."
        }
    }

    static let listeningOffBySpeech = "Va bene, smetto di ascoltare."
    static let listeningOffByEscape = "Ascolto continuo spento (doppio Esc)."

    /// The HUD line of a sentence that did not become a command: never journaled or sent anywhere.
    /// The journal's word for a reason, which counts such sentences without their words.
    static func ignoredCode(_ reason: String) -> String {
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
        default: "other"
        }
    }

    /// The journal's word for a sentence dropped as `ignoredNotSure` after the addressee judge was asked: it said no, or nothing.
    static let judgedNoCode = "judgedNo"
    static let unjudgedCode = "unjudged"

    static func ignoredSpeech(_ transcript: String, _ reason: String) -> String {
        "«\(TurnMemory.clip(transcript, 80))» — \(reason)"
    }

    static let ignoredWhileRunning = "c'è già un comando in corso"
    /// An instruction judged after the turn it was for was stopped, taken over, replaced or cut short.
    static let ignoredTurnOver = "il compito a cui si riferiva è già finito"
    /// Heard with nothing running, but the owner stopped everything or asked for something else before it could start.
    static let ignoredOvertaken = "nel frattempo hai fermato tutto o chiesto altro"
    static let ignoredLocked = "il Mac è bloccato"
    static let ignoredNotSure = "non ero sicuro che parlassi con me"
    static let ignoredRateLimited = "troppe frasi dubbie nell'ultimo minuto, non chiedo al modello"
    /// Typed while a task runs, and not taken.
    static func typedNotTaken(_ reason: String) -> String { "Non l'ho preso: \(reason)." }
    /// Already `InstructionQueue.maxPending` instructions wait for the running task: the newest is dropped.
    static let ignoredQueueFull = "troppe istruzioni in attesa per il comando in corso"
    /// «aspetta» while the approval panel is up: the turn is already waiting, and nothing spoken touches a
    /// confirmation.
    static let ignoredDuringConfirmation = "c'è una conferma in attesa: rispondi sul pannello"

    static func ignored(_ reason: OpenMicIgnoreReason) -> String {
        switch reason {
        case .empty: return "nessuna parola"
        case .tooShort: return "una parola sola"
        case .filler: return "non è una richiesta"
        case .notARequest: return "sembra una conversazione, non una richiesta"
        case .acknowledgement: return "solo un riscontro, non è una richiesta"
        // Neutral on purpose: nothing spoken approves anything, and the HUD must not suggest otherwise.
        case .approvalLike: return "risposta breve, non è una richiesta"
        }
    }

    // MARK: - Who is speaking

    /// The bar's lines when only the owner may command; they never repeat what was said.
    static let refusedOtherVoice = "Ignorato: ora ascolto solo te. Se eri tu, ripeti oppure usa il tasto per parlare."
    static let refusedUnsureVoice = "Non sono sicuro che sia tu: ripeti con una frase più lunga, oppure usa il tasto per parlare."
    static let refusedVoiceLoading = "Mi sto preparando a riconoscere la tua voce: riprova tra poco, oppure usa il tasto per parlare."
    static let speakerModeNotSure = "Non sono sicuro che sia tu: puoi farlo dal menu di OnlySky."
    /// The owner's own voice, but nobody could say that it was for OnlySky.
    static let speakerModeByHand = "Non sono sicuro che parlassi con me: puoi farlo dal menu di OnlySky."
    static let learnVoiceFirst = "Prima devo imparare la tua voce: Impostazioni › Voce."
    static let voiceModelFirst = "Prima mi serve il modello che riconosce le voci: Impostazioni › Voce."
    static let onlyOwnerOn = "Da ora ascolto solo te."
    static let onlyOwnerOff = "Da ora ascolto tutti."
    /// «Solo io» went off by itself: the learned voice or its model is gone, or does not work.
    static let onlyOwnerGone = "Non riesco più a riconoscere la tua voce: da ora ascolto tutti. Si rimedia in Impostazioni › Voce."
    static let onlyOwnerForgotten = "Ho dimenticato la tua voce: da ora ascolto tutti."
    static let speakerUnavailable = "Il riconoscimento della voce non è disponibile."

    static func enrolmentRefused(_ refusal: OwnerVoiceEnrolment.Refusal) -> String {
        switch refusal {
        case .tooShort: "Frase troppo corta: leggila tutta, con calma."
        case .tooQuiet: "Ti sento poco: avvicinati al microfono o parla più forte."
        case .unlikeTheOthers: "Questa voce non somiglia alle frasi di prima: riprova in un posto tranquillo, senza altre voci."
        }
    }

    static let enrolmentUnclear = "Non ho sentito bene la voce: ripeti la frase."
    static let enrolmentStopped = "Mi sono fermato: non ho imparato nessuna voce nuova."
    static let enrolmentMicrophoneOff = "Il microfono si è spento: non ho imparato nessuna voce nuova."
    static let enrolmentReplaced = "Ho ricominciato da capo in un'altra finestra."

    static func enrolmentFailed(_ error: Error) -> String {
        "Non ho imparato la tua voce: \(describe(error))."
    }

    // MARK: - Helpers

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
        var result = text.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: "[redatto]", options: .regularExpression)
        result = String(result.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        })
        return clip(result, maxLength)
    }

    static func clip(_ text: String, _ maxLength: Int) -> String {
        text.count > maxLength ? String(text.prefix(maxLength)) + "…" : text
    }
}
