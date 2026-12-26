// OnlySkyKit — the sentences of the planner and background paths. Text from the model or from
// Claude Code passes through `scrub` (no key-shaped text, no control characters, bounded length).
import Foundation
import OnlySkyContract
import OnlySkyCore

extension Messages {
    // MARK: - Planner

    /// Said when a guided run («Guida», dry-run) starts: OnlySky looks and shows, the owner does each step.
    static var guidanceStarting: String {
        tr("Guida: guardo lo schermo e ti mostro come fare, non tocco nulla.",
           "Guide: I’ll look at the screen and show you how, without touching anything.")
    }

    /// A guided run stopped by itself (the owner did not do the step it showed): the reply, resumable.
    static func guidanceEndedEarly(_ reason: String) -> String {
        tr("Guida: \(reason) Di' «continua» per riprendere.", "Guide: \(reason) Say “continue” to go on.")
    }

    /// A single Esc while OnlySky waited for the owner's step: the guided run ends, resumable.
    static var guidanceEndedByEscape: String { guidanceEndedEarly(tr("hai premuto Esc, mi fermo.", "you pressed Esc, so I’m stopping.")) }

    /// A whole guided run reached its hard cap (`SessionTiming.guidanceRunMaxMs`): the reply, resumable.
    static func guidanceRunCap(seconds: Int) -> String {
        let time = span(seconds)
        return tr("Guida: dopo \(time) mi fermo qui. Di' «continua» per riprendere.", "Guide: that’s \(time), so I’m stopping here. Say “continue” to go on.")
    }

    private static func span(_ seconds: Int) -> String {
        let (whole, minutes) = (seconds >= 60 && seconds % 60 == 0, seconds / 60)
        return whole ? tr("\(minutes) minuti", minutes == 1 ? "1 minute" : "\(minutes) minutes") : tr("\(seconds) secondi", "\(seconds) seconds")
    }

    /// The same three while teaching in act mode, where there is no guide to name.
    static func teachingEndedEarly(_ reason: String) -> String {
        tr("\(reason) Di' «continua» per riprendere.", "\(reason) Say “continue” to go on.")
    }
    static var teachingEndedByEscape: String { teachingEndedEarly(tr("Hai premuto Esc: mi fermo.", "You pressed Esc: I’m stopping.")) }
    static func teachingCap(seconds: Int) -> String {
        let time = span(seconds)
        return tr("Dopo \(time) mi fermo qui. Di' «continua» per riprendere.", "That’s \(time), so I’m stopping here. Say “continue” to go on.")
    }

    /// Secure keyboard input came on during a planner run: nothing more is captured.
    static var secureInputStop: String {
        tr("Mi fermo: c'è un campo password attivo, o il Terminale è protetto, e lì non guardo lo schermo.",
           "I’m stopping: a password field is active, or Terminal is protected, and I don’t look at the screen there.")
    }

    /// The written reply that ends a planner run (a guide or act mode) when secure input comes on: resumable.
    static func secureInputMidRun(guided: Bool) -> String {
        guided ? guidanceEndedEarly(secureInputStop) : teachingEndedEarly(secureInputStop)
    }

    /// A coordinate click on no known element: the gate cannot label it, so the user decides.
    static var unknownElementAtPoint: String { tr("clic in un punto che non riconosco", "click at a point I don’t recognize") }

    /// The planner's closing sentence (an answer: up to `maxReplyLength` characters), or a plain confirmation.
    static func plannerDone(_ summary: String?) -> String {
        let text = summary.map { scrub($0, maxLength: maxReplyLength) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? tr("Fatto.", "Done.") : text
    }

    static func screenCaptureFailed(_ error: Error) -> String {
        tr("Non riesco a vedere lo schermo: a OnlySky serve il permesso Registrazione schermo "
                + "(Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo). Dettaglio: \(describe(error))",
            "I can’t see the screen: OnlySky needs the Screen Recording permission (System Settings › Privacy & Security › "
                + "Screen & System Audio Recording). Details: \(describe(error))")
    }

    static func screenBeforeClickFailed(_ error: Error) -> String {
        tr("Non riesco a rileggere lo schermo prima del clic (\(describe(error))): mi fermo.",
            "I can’t read the screen again before clicking (\(describe(error))): I’m stopping.")
    }

    static func screenBeforeCaptureFailed(_ error: Error) -> String {
        tr("Non riesco a leggere quale app è in primo piano prima dello screenshot (\(describe(error))): "
                + "non catturo lo schermo e mi fermo.",
            "I can’t tell which app is in front before the screenshot (\(describe(error))): I won’t capture the screen, and I’m stopping.")
    }

    /// The frontmost app is excluded: nothing is captured.
    static func captureExcludedApp(_ appName: String) -> String {
        let name = appName.isEmpty ? "" : " (\(scrub(appName)))"
        return tr("app esclusa: nessuna cattura dello schermo\(name). Mi fermo.", "excluded app: the screen wasn’t captured\(name). I’m stopping.")
    }

    /// Shown beside the task, once per wait, while OnlySky's own window is in front of it.
    static var behindOwnWindow: String {
        tr("Aspetto: c'è una finestra di OnlySky davanti. Chiudila e vado avanti.",
           "Waiting: an OnlySky window is in the way. Close it and I’ll go on.")
    }
    /// It is still there at the end of the wait.
    static var ownWindowStillInFront: String {
        tr("C'è ancora una finestra di OnlySky davanti: mi fermo. Chiudila e ripeti la richiesta.",
           "An OnlySky window is still in the way: I’m stopping. Close it and ask me again.")
    }

    static var windowOffScreen: String {
        tr("La finestra in primo piano è fuori dallo schermo: riportala dentro e riprova.",
           "The window in front is off the screen: bring it back and try again.")
    }

    /// A display was connected, unplugged or moved after the screenshot a point was chosen on: nothing is clicked. Read by the owner and
    /// by the model.
    static var displaysChanged: String {
        tr("Gli schermi collegati sono cambiati: guardo di nuovo prima di cliccare.",
           "The connected displays have changed: looking again before clicking.")
    }

    /// Shown beside the task, once per app, while its elements cannot be read yet (it is starting).
    static func waitingForApp(_ appName: String) -> String {
        let name = scrub(clip(appName, 80))
        return tr("Un attimo: aspetto che \(name.isEmpty ? "l'app in primo piano" : "«\(name)»") sia pronta.",
            "One moment: I’m waiting for \(name.isEmpty ? "the app in front" : "“\(name)”") to be ready.")
    }

    /// Shown beside the task, once for each outage: it goes on by itself.
    static var modelAway: String { tr("Claude non risponde: riprovo tra poco.", "Claude isn’t answering: I’ll try again in a moment.") }

    /// No element in the table and no window known in front: the display and exclusion checks have nothing to go on.
    static var emptyTableForPlanner: String {
        tr("Non riesco a leggere la finestra in primo piano, quindi non so cosa c'è sullo schermo: mi fermo. Porta davanti la "
               + "finestra dell'app e riprova.",
           "I can’t read the window in front, so I don’t know what’s on the screen: I’m stopping. Bring the app’s window to the front and try "
               + "again.")
    }

    /// Said once, in act mode, before the planner's first screenshot.
    static var plannerStarting: String { tr("Guardo lo schermo.", "I’m looking at the screen.") }

    /// The screen changed between the planner's screenshot and its first action (another app in front, or a
    /// different focused element): the model is told to look again.
    static var screenChangedSinceScreenshot: String {
        tr("Lo schermo è cambiato dallo screenshot (un'altra app o un altro "
               + "elemento attivo): non eseguo e faccio riguardare lo schermo.",
           "The screen changed since the screenshot (another app or another active element): I’m not acting, and the screen will be looked at "
               + "again.")
    }

    static var screenChangedTwice: String {
        tr("Lo schermo è cambiato di nuovo tra lo screenshot e l'azione: mi fermo per "
               + "sicurezza. Riprova quando la finestra è ferma.",
           "The screen changed again between the screenshot and the action: I’m stopping to be safe. Try again when the window is still.")
    }

    /// The planner's `open_app` went through but the app is still not in front after the wait. Told to the planner as the action's failure; the turn goes on.
    static func openedAppNotFrontmost(_ app: String) -> String {
        tr("«\(scrub(clip(app, 80)))» non è venuta in primo piano", "“\(scrub(clip(app, 80)))” didn’t come to the front")
    }

    /// The session's note on a turn that ended on a refusal (the gate, or the owner at the confirmation): the
    /// reason is left out, as the gate's reasons can quote what was being typed.
    static var memoryRefused: String { tr("azione rifiutata", "action refused") }

    /// A coordinate click on a point the element table cannot pin down (no element, or a container): what is
    /// known, for the user to decide. Depends only on the element hit, never on how full the table is, so the
    /// re-check after an approval reads the same text even if rows appeared meanwhile.
    static func unidentifiedPoint(in element: UIElement?) -> String {
        guard let element else { return unknownElementAtPoint }
        let label = scrub(clip(element.label, 60))
        let named = label.isEmpty ? tr("un elemento senza nome", "an unnamed element") : "\"\(label)\""
        return tr("clic dentro \(named) (\(ClickTarget.roleName(element.role))), in un punto che non riconosco",
            "click inside \(named) (\(ClickTarget.roleName(element.role))), at a point I don’t recognize")
    }

    // MARK: - Key

    /// The key is in the Keychain but reading it failed (access refused, Keychain locked…).
    static var keyUnreadable: String {
        tr("la chiave c'è ma non è leggibile dal Portachiavi: sblocca il Portachiavi o "
               + "consenti l'accesso a OnlySky quando macOS lo chiede, poi riprova. I comandi istantanei funzionano anche così.",
           "the key is there but can’t be read from the Keychain: unlock the Keychain or allow OnlySky access when macOS asks, then try again. "
               + "Instant commands work anyway.")
    }

    // MARK: - Background

    static func backgroundDryRun(_ task: String) -> String {
        tr("Guida: avvierei un compito in background: \(scrub(clip(task, 120)))", "Guide: I would start a background task: \(scrub(clip(task, 120)))")
    }

    /// `leaving`: what is left alone in the folder, as it was found there.
    static func backgroundStarted(_ task: String, leaving: [String] = []) -> String {
        let started = tr("Avvio in background: \(scrub(clip(task, 120)))", "Starting in the background: \(scrub(clip(task, 120)))")
        guard !leaving.isEmpty else { return started }
        let names = scrub(SafetyGate.leftAlone(leaving))
        return started + (started.last.map { ".…!?".contains($0) } == true ? " " : ". ") + tr("Lascio stare \(names).", "I’ll leave \(names) alone.")
    }

    static var backgroundCancelled: String { tr("Ho fermato il compito in background.", "I stopped the background task.") }
    /// «ferma» stopped the running turn while a background task runs: the task is not stopped by that.
    static var backgroundContinues: String {
        tr("Il compito in background continua: per fermarlo di' ancora «ferma».", "The background task is still running: to stop it say “stop” again.")
    }
    static var backgroundEndedEarly: String {
        tr("Il compito in background si è chiuso prima di partire: riprova.", "The background task closed before it started: try again.")
    }

    // MARK: - Planner endings and confirmations

    /// The planner ended its turn with no text and no tool call: the request is probably not done.
    static func plannerEndedWithoutReply(performed: Int) -> String {
        let resume = tr(" Di' «continua» per riprendere.", " Say “continue” to go on.")
        switch performed {
        case ...0: return tr("Mi sono fermato senza eseguire azioni e senza completare la richiesta.",
            "I stopped without doing anything and without completing the request.") + resume
        case 1: return tr("Mi sono fermato dopo 1 azione senza completare la richiesta.",
            "I stopped after 1 action without completing the request.") + resume
        default: return tr("Mi sono fermato dopo \(performed) azioni senza completare la richiesta.",
            "I stopped after \(performed) actions without completing the request.") + resume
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
        case ...0: count = tr("Nessuna azione eseguita.", "Nothing was done.")
        case 1: count = tr("1 azione eseguita.", "1 action done.")
        default: count = tr("\(performed) azioni eseguite.", "\(performed) actions done.")
        }
        let head = what.trimmingCharacters(in: .whitespacesAndNewlines)
        return (head.isEmpty ? "" : head + " ") + count + (resumable ? tr(" Di' «continua» per riprendere.", " Say “continue” to go on.") : "")
    }

    /// What the session's note says about a planner run that ended with no reply.
    static var memoryNoReply: String { tr("fermato senza completare la richiesta", "stopped without completing the request") }

    /// The planner's `request_confirmation` in dry-run: what would have been asked.
    static func dryRunPlannerConfirmation(_ summary: String) -> String {
        tr("Guida: prima di procedere ti chiederei conferma: \(summary)", "Guide: before going on I would ask for your approval: \(summary)")
    }

    /// The owner did not approve the planner's `request_confirmation` (Esc, or no answer in time).
    static func plannerNotConfirmed(timedOut: Bool) -> String {
        timedOut ? tr("Nessuna risposta alla conferma: non procedo.", "You didn’t answer the approval: I’m not going ahead.")
            : tr("Non confermato: non procedo.", "Not approved: I’m not going ahead.")
    }
}

/// The approval panel's request for the planner's own `request_confirmation`: `action` is `.say(summary)`
/// (never confirmed otherwise: `say` needs no confirmation) and `reason` is `heading`. The app shows it as
/// "«heading»" with the summary as plain text below, instead of an action description.
public enum PlannerConfirmationText {
    public static var heading: String { tr("OnlySky chiede conferma prima di procedere", "OnlySky needs your approval before going on") }

    /// The model's summary (already one line, at most 200 characters) when `request` is the planner's own
    /// confirmation; nil for an action's confirmation.
    public static func summary(in request: ConfirmationRequest) -> String? {
        guard Messages.says(request.reason, heading), case .say(let summary) = request.action else { return nil }
        return summary
    }

    /// The planner's own request: `.say(summary)` with the heading as its reason; with the `control` the
    /// approval is bound to, its label, frame and role (`targetLabel`, `targetFrame`, `targetRole`).
    /// `sentText`: what the approval would send, where the summary does not say it, and `sentRead` how much of it could be read.
    static func request(
        summary: String, appName: String, control: UIElement? = nil, sentText: String? = nil, sentRead: SentTextRead? = nil, gateReason: String? = nil
    ) -> ConfirmationRequest {
        ConfirmationRequest(
            action: .say(summary), targetLabel: control?.label, appName: appName, reason: heading,
            targetFrame: control?.frame, targetRole: control?.role, sentText: sentText, sentRead: sentRead, gateReason: gateReason
        )
    }

    /// What the yes does and the rest of the panel does not say: that it sends, or what of the text was not seen. Nil: nothing more.
    public static func sendNote(in request: ConfirmationRequest) -> String? {
        switch request.sentRead {
        case nil: nil
        case .whole: summary(in: request) != nil && !isBound(request) && request.sentText == nil ? clickSends : nil
        case .beginning: tr("Vedo solo l'inizio del testo: controllalo prima.", "I can only see the start of the text: check it first.")
        case .nothing: tr("Non vedo il testo nel campo: controllalo prima.", "I can’t see the text in the field: check it first.")
        }
    }

    public static var clickSends: String { tr("Con il tuo clic parte.", "Your click sends it.") }

    /// The planner's request names the control the approval is bound to (the panel shows that control as what
    /// is approved, the summary as OnlySky's description); false when it binds nothing, and for an action's
    /// confirmation.
    public static func isBound(_ request: ConfirmationRequest) -> Bool {
        summary(in: request) != nil && request.targetFrame != nil
    }
}
