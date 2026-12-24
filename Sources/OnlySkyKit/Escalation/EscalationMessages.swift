// OnlySkyKit — the Italian sentences of the planner and background paths. Text from the model or from
// Claude Code passes through `scrub` (no key-shaped text, no control characters, bounded length).
import Foundation
import OnlySkyContract

extension Messages {
    // MARK: - Planner

    /// Said when a guided run («Guida», dry-run) starts: OnlySky looks and shows, the owner does each step.
    static let guidanceStarting = "Guida: guardo lo schermo e ti mostro come fare, non tocco nulla."

    /// A guided run stopped by itself (the owner did not do the step it showed): the reply, resumable.
    static func guidanceEndedEarly(_ reason: String) -> String {
        "Guida: \(reason) Di' «continua» per riprendere."
    }

    /// A single Esc while OnlySky waited for the owner's step: the guided run ends, resumable.
    static let guidanceEndedByEscape = guidanceEndedEarly("hai premuto Esc, mi fermo.")

    /// A whole guided run reached its hard cap (`SessionTiming.guidanceRunMaxMs`): the reply, resumable.
    static func guidanceRunCap(seconds: Int) -> String {
        let span = seconds >= 60 && seconds % 60 == 0 ? "\(seconds / 60) minuti" : "\(seconds) secondi"
        return "Guida: dopo \(span) mi fermo qui. Di' «continua» per riprendere."
    }

    /// The same three while teaching in act mode, where there is no guide to name.
    static func teachingEndedEarly(_ reason: String) -> String { "\(reason) Di' «continua» per riprendere." }
    static let teachingEndedByEscape = teachingEndedEarly("Hai premuto Esc: mi fermo.")
    static func teachingCap(seconds: Int) -> String { guidanceRunCap(seconds: seconds).replacingOccurrences(of: "Guida: dopo", with: "Dopo") }

    /// Secure keyboard input came on during a planner run: nothing more is captured.
    static let secureInputStop =
        "Mi fermo: stai scrivendo in un campo protetto (password o Terminale protetto) e lì non guardo lo schermo."

    /// The written reply that ends a planner run (a guide or act mode) when secure input comes on: resumable.
    static func secureInputMidRun(guided: Bool) -> String {
        guided ? guidanceEndedEarly(secureInputStop) : "\(secureInputStop) Di' «continua» per riprendere."
    }

    /// A coordinate click on no known element: the gate cannot label it, so the user decides.
    static let unknownElementAtPoint = "elemento sconosciuto alle coordinate"

    /// The planner's closing sentence (an answer: up to `maxReplyLength` characters), or a plain confirmation.
    static func plannerDone(_ summary: String?) -> String {
        let text = summary.map { scrub($0, maxLength: maxReplyLength) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "Fatto." : text
    }

    static func screenCaptureFailed(_ error: Error) -> String {
        "Non riesco a catturare lo schermo per il planner: serve il permesso Registrazione schermo per OnlySky "
            + "(Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo). Dettaglio: \(describe(error))"
    }

    static func screenBeforeClickFailed(_ error: Error) -> String {
        "Non riesco a rileggere lo schermo prima del clic (\(describe(error))): mi fermo."
    }

    static func screenBeforeCaptureFailed(_ error: Error) -> String {
        "Non riesco a leggere quale app è in primo piano prima dello screenshot (\(describe(error))): "
            + "non catturo lo schermo e mi fermo."
    }

    /// The frontmost app is excluded: nothing is captured.
    static func captureExcludedApp(_ appName: String) -> String {
        let name = appName.isEmpty ? "" : " (\(scrub(appName)))"
        return "app esclusa: nessuna cattura dello schermo\(name). Mi fermo."
    }

    /// Shown beside the task, once per wait, while OnlySky's own window is in front of it.
    static let behindOwnWindow = "Aspetto: c'è una finestra di OnlySky davanti. Chiudila e vado avanti."
    /// It is still there at the end of the wait.
    static let ownWindowStillInFront = "C'è ancora una finestra di OnlySky davanti: mi fermo. Chiudila e ripeti la richiesta."

    static let windowOffMainDisplay = "La finestra in primo piano non è sullo schermo principale e il planner vede "
        + "solo quello: spostala sullo schermo principale e riprova."

    /// Shown beside the task, once per app, while its elements cannot be read yet (it is starting).
    static func waitingForApp(_ appName: String) -> String {
        let name = scrub(clip(appName, 80))
        return "Un attimo: aspetto che \(name.isEmpty ? "l'app in primo piano" : "«\(name)»") sia pronta."
    }

    /// No element in the table and no window known in front: the display and exclusion checks have nothing to go on.
    static let emptyTableForPlanner = "Non leggo nessun elemento nella finestra in primo piano, quindi non posso "
        + "verificare cosa c'è sullo schermo: non passo al planner. Porta in primo piano la finestra dell'app e riprova."

    /// Said once, in act mode, before the planner's first screenshot.
    static let plannerStarting = "Guardo lo schermo."

    /// The screen changed between the planner's screenshot and its first action (another app in front, or a
    /// different focused element): the model is told to look again.
    static let screenChangedSinceScreenshot = "Lo schermo è cambiato dallo screenshot (un'altra app o un altro "
        + "elemento attivo): non eseguo e faccio riguardare lo schermo."

    static let screenChangedTwice = "Lo schermo è cambiato di nuovo tra lo screenshot e l'azione: mi fermo per "
        + "sicurezza. Riprova quando la finestra è ferma."

    /// The planner's `open_app` went through but the app is still not in front after the wait. Told to the planner as the action's failure; the turn goes on.
    static func openedAppNotFrontmost(_ app: String) -> String {
        "«\(scrub(clip(app, 80)))» non è venuta in primo piano"
    }

    /// The session's note on a turn that ended on a refusal (the gate, or the owner at the confirmation): the
    /// reason is left out, as the gate's reasons can quote what was being typed.
    static let memoryRefused = "azione rifiutata"

    /// A coordinate click on a point the element table cannot pin down (no element, or a container): what is
    /// known, for the user to decide. Depends only on the element hit, never on how full the table is, so the
    /// re-check after an approval reads the same text even if rows appeared meanwhile.
    static func unidentifiedPoint(in element: UIElement?) -> String {
        guard let element else { return unknownElementAtPoint }
        let label = scrub(clip(element.label, 60))
        let named = label.isEmpty ? "un elemento senza nome" : "\"\(label)\""
        return "clic in un punto dentro \(named) (\(ClickTarget.roleName(element.role))) — elemento non identificato"
    }

    // MARK: - Key

    /// The key is in the Keychain but reading it failed (access refused, Keychain locked…).
    static let keyUnreadable = "la chiave c'è ma non è leggibile dal Portachiavi: sblocca il Portachiavi o "
        + "consenti l'accesso a OnlySky quando macOS lo chiede, poi riprova. I comandi istantanei funzionano anche così."

    // MARK: - Background

    static func backgroundDryRun(_ task: String) -> String {
        "Guida: avvierei un compito in background: \(scrub(clip(task, 120)))"
    }

    static func backgroundStarted(_ task: String) -> String {
        "Avvio in background: \(scrub(clip(task, 120)))"
    }

    static let backgroundBusy = "Un compito in background è già in corso: aspetta che finisca, oppure fermalo con Esc due volte."

    /// Claude Code's result: its first ~200 characters, on one line.
    static func backgroundFinished(_ result: String) -> String {
        "Compito in background completato: \(scrub(result))"
    }

    static func backgroundFailed(_ message: String) -> String {
        "Compito in background non riuscito: \(scrub(message))"
    }

    static let backgroundCancelled = "Compito in background annullato."
    /// «ferma» stopped the running turn while a background task runs: the task is not stopped by that.
    static let backgroundContinues = "Il compito in background continua. Di' \"ferma\" di nuovo o premi due volte Esc per fermarlo."
    static let backgroundEndedEarly = "Il compito in background si è chiuso prima di partire."

    // MARK: - Planner endings and confirmations

    /// The planner ended its turn with no text and no tool call: the request is probably not done.
    static func plannerEndedWithoutReply(performed: Int) -> String {
        let resume = " Di' «continua» per riprendere."
        switch performed {
        case ...0: return "Mi sono fermato senza eseguire azioni e senza completare la richiesta." + resume
        case 1: return "Mi sono fermato dopo 1 azione senza completare la richiesta." + resume
        default: return "Mi sono fermato dopo \(performed) azioni senza completare la richiesta." + resume
        }
    }

    /// The reply of a planner run that stopped before finishing: the model's last text, if it left one, then
    /// Kit's line saying why and how far it got.
    static func plannerEndedReply(modelText: String?, kitLine: String) -> String {
        guard let modelText else { return kitLine }
        return "\(modelText) — \(kitLine)"
    }

    /// The planner stopped before finishing on its own (`what` says why): how far it got.
    static func plannerEndedEarly(_ what: String, performed: Int, resumable: Bool) -> String {
        let count: String
        switch performed {
        case ...0: count = "Nessuna azione eseguita."
        case 1: count = "1 azione eseguita."
        default: count = "\(performed) azioni eseguite."
        }
        let head = what.trimmingCharacters(in: .whitespacesAndNewlines)
        return (head.isEmpty ? "" : head + " ") + count + (resumable ? " Di' «continua» per riprendere." : "")
    }

    /// What the session's note says about a planner run that ended with no reply.
    static let memoryNoReply = "fermato senza completare la richiesta"

    /// The planner's `request_confirmation` in dry-run: what would have been asked.
    static func dryRunPlannerConfirmation(_ summary: String) -> String {
        "Guida: chiederei conferma prima di procedere — \(summary)"
    }

    /// The owner did not approve the planner's `request_confirmation` (Esc, or no answer in time).
    static func plannerNotConfirmed(timedOut: Bool) -> String {
        timedOut ? "Nessuna risposta alla conferma: non procedo." : "Non confermato: non procedo."
    }
}

/// The approval panel's request for the planner's own `request_confirmation`: `action` is `.say(summary)`
/// (never confirmed otherwise: `say` needs no confirmation) and `reason` is `heading`. The app shows it as
/// "«heading»" with the summary as plain text below, instead of an action description.
public enum PlannerConfirmationText {
    public static let heading = "OnlySky chiede conferma prima di procedere"

    /// The model's summary (already one line, at most 200 characters) when `request` is the planner's own
    /// confirmation; nil for an action's confirmation.
    public static func summary(in request: ConfirmationRequest) -> String? {
        guard request.reason == heading, case .say(let summary) = request.action else { return nil }
        return summary
    }

    /// The planner's own request: `.say(summary)` with the heading as its reason; with the `control` the
    /// approval is bound to, its label, frame and role (`targetLabel`, `targetFrame`, `targetRole`).
    static func request(summary: String, appName: String, control: UIElement? = nil) -> ConfirmationRequest {
        ConfirmationRequest(
            action: .say(summary), targetLabel: control?.label, appName: appName, reason: heading,
            targetFrame: control?.frame, targetRole: control?.role
        )
    }

    /// The planner's request names the control the approval is bound to (the panel shows that control as what
    /// is approved, the summary as OnlySky's description); false when it binds nothing, and for an action's
    /// confirmation.
    public static func isBound(_ request: ConfirmationRequest) -> Bool {
        summary(in: request) != nil && request.targetFrame != nil
    }
}
