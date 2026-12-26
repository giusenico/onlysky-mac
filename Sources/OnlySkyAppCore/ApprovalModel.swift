// OnlySkyAppCore — the approval panel's logic, behind `ConfirmationAsking` (the app wraps it).
//
// Rules: only a trusted click on the panel's button approves, pressed and released on it
// (`ApprovalKeyClassifier.isTrusted`), and only if it was pressed — by the event's own timestamp — at least
// `armingDelay` after the panel appeared. A `type` action shows its whole text; when it does not fit, the button is
// refused (with a visible hint) until the text's end has been shown once, and the arming delay then counts
// from that moment. Trusted ↓ / Page Down / End scroll the text. So a click already on its way to the user's app cannot approve an
// action they have not seen. Esc and a click on «Annulla» deny at once, no other key answers, `timeout` without an answer closes the panel and is
// "unanswered". The presenter is told to dismiss — order the panel out and give focus back to the app that was
// frontmost — *before* `request` returns, because the session then waits for that app to be frontmost again.
//
// One request at a time: a request that arrives while another is on screen is denied at once (never
// queued). The session asks one confirmation at a time, so this only happens when a stopped turn's panel
// is still closing; denying is the safe answer, and a queued request could be approved later, out of context.
// Cancelling the waiting task (the turn was stopped) or `denyPending()` (the session is being replaced)
// denies and dismisses.
//
// What it names always comes from the request itself (Kit reads label, role and frame from one control): the
// label, else the role in words. The planner's own request (`PlannerConfirmationText`) has two parts that must
// never be mixed up: the control Kit found on screen, to which the approval is bound, and the model's summary,
// always marked «Descrizione di OnlySky». Without a control, only the description, and a line saying that a
// risky next action is asked again (Kit's gate does).
import Combine
import CoreGraphics
import Foundation
import os
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit

/// What the panel shows. Texts are plain Italian, sanitised and clipped.
public struct ApprovalPrompt: Equatable, Sendable {
    public let id: Int
    public let request: ConfirmationRequest
    /// When the panel closes if nobody answers.
    public let deadline: Date

    public init(id: Int, request: ConfirmationRequest, deadline: Date) {
        self.id = id
        self.request = request
        self.deadline = deadline
    }

    /// What asks for the confirmation, and so what the panel shows as the thing approved.
    public enum Kind: Equatable, Sendable {
        /// The gate, for one action: the action in words, its element, the reason, the location.
        case action
        /// The planner, bound to a control on screen: the control, then OnlySky's description.
        case boundPlanner
        /// The planner, bound to nothing: OnlySky's description, and that a risky action is asked again.
        case unboundPlanner
        /// What to remember, or forget, for good, said by a voice that is not surely the owner's: the lines, whole.
        case memory
        /// A background task that would work in a folder of the owner's: which one, and what it does there.
        case folder
    }

    public var kind: Kind {
        guard PlannerConfirmationText.summary(in: request) != nil else {
            if MemoryQuestion.summary(in: request) != nil { return .memory }
            return folderTerms == nil ? .action : .folder
        }
        return PlannerConfirmationText.isBound(request) ? .boundPlanner : .unboundPlanner
    }

    /// The app the action is for, shown in its own row (first, with the app's icon) — never as a text line
    /// that a label could imitate.
    public var appName: String {
        let name = DisplayText.clean(request.appName, maxLength: DisplayText.maxLabelLength)
        return name.trimmingCharacters(in: .whitespaces).isEmpty ? tr("sconosciuta", "unknown") : name
    }

    /// "Premere «Invia»", "Premere un pulsante", "Premere questo elemento"; for a `type`, where it goes and a
    /// pointer to the box with the whole text. Never an id or coordinates.
    public var actionText: String {
        guard case .type(let element, _) = request.action else {
            return DisplayText.capitalized(DisplayText.describe(request.action, targetLabel: request.targetLabel, targetRole: request.targetRole))
        }
        let named = quotedLabel ?? request.targetRole.flatMap(ActionLine.roleName) ?? (element == nil ? nil : DisplayText.unnamedElement)
        guard let named else { return tr("Scrivere il testo qui sotto", "Type the text below") }
        return tr("Scrivere il testo qui sotto in \(named)", "Type the text below in \(named)")
    }

    /// The target's label, sanitised, clipped and quoted; nil when there is nothing visible in it.
    private var quotedLabel: String? {
        request.targetLabel.flatMap { DisplayText.quotedIfVisible($0, maxLength: DisplayText.maxLabelLength) }
    }

    /// The DSL's own cap on typed text; anything beyond it is cut visibly (never silently).
    public static let typedTextCap = 2000
    public static var typedHeader: String { tr("Testo da scrivere", "Text to type") }

    /// The text that must be read before approving: what a `type` would write, what an approved send would send, the lines to remember.
    private var boxedText: String? {
        switch kind {
        case .action: if case .type(_, let text) = request.action { text } else { request.sentText }
        case .boundPlanner, .unboundPlanner: request.sentText
        case .memory: MemoryQuestion.summary(in: request)
        case .folder: nil
        }
    }

    /// What a background task does in the folder asked about; nil for the other requests.
    public var folderTerms: String? { FolderQuestion.parts(in: request)?.terms }

    /// It whole, made visible (`DisplayText.typedForApproval`); nil when there is none.
    public var typedText: String? {
        boxedText.map { DisplayText.typedForApproval($0, cap: Self.typedTextCap, breaksLines: true) }
    }

    /// What the text is; `typedHeader` for a `type`.
    public var boxHeader: String {
        switch kind {
        case .action where request.sentText == nil, .folder: Self.typedHeader
        case .action, .boundPlanner, .unboundPlanner: tr("Testo che verrà inviato", "Text that will be sent")
        case .memory: tr("Quello che ho sentito", "What I heard")
        }
    }

    /// «412 caratteri» / «1 carattere»: the text's real length; nil for other actions.
    public var typedCountText: String? {
        guard let text = boxedText else { return nil }
        guard text.count != 1 else { return tr("1 carattere", "1 character") }
        let count = DisplayText.grouped(text.count)
        return tr("\(count) caratteri", "\(count) characters")
    }

    /// "Elemento: «Messaggio»", where what is pressed or typed is not already said to be in it; nil without a label too.
    public var targetText: String? {
        guard let quotedLabel, !actionText.contains(quotedLabel) else { return nil }
        return tr("Elemento: \(quotedLabel)", "Item: \(quotedLabel)")
    }

    public var reasonText: String {
        let reason = DisplayText.clean(request.reason, maxLength: 200)
        return tr("Motivo: \(reason)", "Reason: \(reason)")
    }

    // MARK: - The planner's own confirmation (`request_confirmation`)

    /// The title of an action's confirmation.
    public static var actionHeading: String { tr("Confermi questa azione?", "Approve this action?") }
    /// Kit keeps the summary to one line of at most 200 characters; past that the cut is visible.
    public static let plannerSummaryCap = 200
    public static var plannerEmptySummary: String { tr("Nessun dettaglio.", "No details.") }

    /// Above the control, and above the model's words: which is which.
    public static var controlCaption: String { tr("Elemento sullo schermo", "Item on the screen") }
    public static var descriptionCaption: String { tr("Descrizione di OnlySky", "OnlySky’s description") }
    /// The control's label is what gets approved and has two lines to itself: longer than other labels, so an
    /// amount or a name further in is not cut off.
    static let maxControlLabelLength = 85
    /// A control with no label and no role that says anything.
    static var unnamedControl: String { tr("un elemento", "an item") }
    /// Unbound: approving lets the planner go on, and covers no action.
    public static var askedAgain: String {
        tr("Se la prossima azione è rischiosa, te lo chiedo di nuovo.", "If the next action is risky, I’ll ask you again.")
    }

    /// Bound planner request: the control on screen that the approval covers — its label («Acquista ora»), else
    /// its role in words («Un pulsante»). Never the model's words; nil for the other requests.
    public var controlText: String? {
        controlName.map(DisplayText.capitalized)
    }

    private var controlName: String? {
        guard kind == .boundPlanner else { return nil }
        let label = request.targetLabel.flatMap { DisplayText.quotedIfVisible($0, maxLength: Self.maxControlLabelLength) }
        return label ?? request.targetRole.flatMap(ActionLine.roleName) ?? Self.unnamedControl
    }

    /// Bound planner request: why the gate would have asked about the same control, where its name does not tell.
    public var gateText: String? {
        guard kind == .boundPlanner, let reason = request.gateReason else { return nil }
        let shown = DisplayText.clean(reason, maxLength: 200)
        return tr("Attenzione: \(shown)", "Note: \(shown)")
    }

    /// Unbound planner request: nothing is approved beyond going on; nil for the other requests, and where the yes covers a send.
    public var askedAgainText: String? {
        kind == .unboundPlanner && request.sentText == nil && request.sentRead == nil ? Self.askedAgain : nil
    }

    /// A yes that sends: that it does, where nothing else on the panel says it, or what of the text OnlySky could not see.
    public var sendNote: String? { PlannerConfirmationText.sendNote(in: request) }
    /// Something is for the owner to check.
    public var isSentUnseen: Bool { request.sentRead == .beginning || request.sentRead == .nothing }

    /// The planner's summary when it asks for a confirmation itself (Kit's `PlannerConfirmationText`), made
    /// visible like typed text (nothing hidden, no direction tricks), each run of spaces as one, and shown as
    /// plain text — never markup or links; nil for an action's confirmation.
    public var plannerSummary: String? {
        guard let summary = PlannerConfirmationText.summary(in: request) else { return nil }
        let words = summary.split { $0.isWhitespace && !$0.isNewline }.joined(separator: " ")
        let shown = DisplayText.typedForApproval(words, cap: Self.plannerSummaryCap)
        return shown.isEmpty ? Self.plannerEmptySummary : shown
    }

    /// The panel's title: Kit's own for the planner's request, for what to remember and for a folder, `actionHeading` otherwise.
    public var headingText: String {
        switch kind {
        case .action: Self.actionHeading
        case .boundPlanner, .unboundPlanner: PlannerConfirmationText.heading
        case .memory: request.reason
        case .folder: DisplayText.clean(FolderQuestion.parts(in: request)?.title ?? request.reason, maxLength: 300)
        }
    }

    public static var sendTitle: String { tr("Invia", "Send") }
    public static var confirmTitle: String { tr("Conferma", "Approve") }

    /// The button's title: «Invia» when what is approved sends something, else «Conferma». One of two fixed words, never text from the
    /// screen or the model. It only names what is approved: whether it is asked at all is Core's.
    public var approveTitle: String {
        let said: String
        switch kind {
        case .action:
            let quoted = request.reason.split(maxSplits: 1, whereSeparator: { "«“".contains($0) }).dropFirst().first
            let saysSending = Self.sendingPrefixes.contains { request.reason.lowercased().hasPrefix($0) }
            said = saysSending ? request.reason : quoted.map(String.init) ?? request.targetLabel ?? ""
        case .boundPlanner: said = request.targetLabel ?? ""
        case .unboundPlanner: said = plannerSummary ?? ""
        case .memory, .folder: said = ""
        }
        let first = TextNormalizer.normalize(said).split(separator: " ").first { !Self.wordsBeforeTheVerb.contains(String($0)) }
        return first.map { Self.sendWords.contains(String($0)) } == true ? Self.sendTitle : Self.confirmTitle
    }

    /// Words read in what is asked, not shown: in both languages whatever the interface's is, since a button on the screen speaks its
    /// app's language and a request already waiting keeps the language it was made in.
    private static let sendWords: Set<String> = [
        "invia", "invio", "inviare", "invialo", "inviala", "inoltra", "inoltro", "inoltrare", "manda", "mando", "mandare", "spedisci",
        "spedisco", "spedire", "send", "sending", "forward", "forwarding",
    ]
    /// Core's reasons for sending with no quoted button: «invio di …», “sending …”.
    private static let sendingPrefixes = ["invio di ", "sending "]
    /// «Sto per inviare…», “I’m about to send…”: what may stand before the verb.
    private static let wordsBeforeTheVerb: Set<String> = [
        "sto", "per", "ora", "adesso", "i", "m", "am", "ll", "will", "now", "about", "going", "to",
    ]

    /// The action, its element and the gate's reason: not for the planner's request (it has no action of its
    /// own, and its reason is the heading).
    public var showsActionDetails: Bool { kind == .action }

    /// What VoiceOver reads for the planner's request, after the heading: the control first, then the
    /// description, each named for what it is; nil otherwise (the rows are read one by one).
    public var voiceOverText: String? {
        guard let plannerSummary else { return nil }
        return [
            controlName.map { "\(Self.controlCaption): \($0)" },
            gateText,
            "\(Self.descriptionCaption): \(plannerSummary)",
            askedAgainText,
            sendNote,
        ].compactMap { $0.map(Self.sentence) }.joined(separator: " ")
    }

    /// `text` ending with a full stop unless it already ends a sentence.
    private static func sentence(_ text: String) -> String {
        text.last.map { ".?!…".contains($0) } ?? true ? text : text + "."
    }

    public static var locationShownText: String { tr("Posizione: riquadro tratteggiato sullo schermo", "Location: the dashed box on the screen") }
    public static var locationUnavailableText: String { tr("Posizione non disponibile", "Location not available") }

    /// Where the action will land (top-left screen points): the request's frame when it is usable.
    public var targetFrame: CGRect? {
        request.targetFrame.flatMap { OverlayGeometry.isUsable($0) ? $0 : nil }
    }

    /// The panel's location line: the dashed highlight when one is drawn (a frame on no screen draws none).
    public func locationText(highlighted: Bool) -> String {
        highlighted ? Self.locationShownText : Self.locationUnavailableText
    }
}

/// The window side of the approval: shows and hides the panel.
@MainActor
public protocol ApprovalPresenting: AnyObject {
    func present(_ prompt: ApprovalPrompt)
    /// Must order the panel out and re-activate the previously frontmost app (when needed) before returning.
    func dismiss()
}

@MainActor
public final class ApprovalModel: ObservableObject {
    /// Long enough to come back to the Mac, or to read a long text. Kit gives up on its own after 120 s: stay under it.
    public static let timeout: TimeInterval = 110
    /// A click begun less than this after the panel appeared (by the event's timestamp) is ignored; Esc works at once.
    public static let armingDelay: TimeInterval = 0.7
    public static var cancelTitle: String { tr("Annulla", "Cancel") }
    public static var clickToFocusText: String { tr("Clicca qui per usare Esc", "Click here to use Esc") }
    public static var untrustedKeyText: String {
        tr("Tasto non accettato: l'input non risulta dalla tastiera fisica", "Key not accepted: it didn’t come from the physical keyboard")
    }
    public static var untrustedClickText: String {
        tr("Clic non accettato: non risulta dal mouse o dal trackpad", "Click not accepted: it didn’t come from the mouse or trackpad")
    }
    public static var scrollToReadText: String { tr("Scorri per leggere tutto", "Scroll to read it all") }
    public static var mustScrollText: String {
        tr("Per approvare, scorri prima fino alla fine del testo", "To approve, scroll to the end of the text first")
    }
    /// ↓ and Page Down page through the typed text; End jumps to its end (trusted key-downs only).
    static let pageDownKeys: Set<UInt16> = [125, 121]
    static let endKey: UInt16 = 119
    static let logger = Logger(subsystem: "local.onlysky.app", category: "approval")

    @Published public private(set) var prompt: ApprovalPrompt?
    /// The panel is up but did not become key: Esc needs a click first (the button works anyway).
    @Published public private(set) var needsClickToFocus = false
    /// A click on the button or an Esc arrived but failed the trust check: what the panel says about it, instead of waiting
    /// silently for the timeout.
    @Published public private(set) var untrustedNotice: String?
    /// The approve button counts now: the panel has been up for `armingDelay` and a long text was read to its end.
    @Published public private(set) var isArmed = false
    /// The typed text does not fit and its end has not been shown yet: the button is refused.
    @Published public private(set) var needsScrollToEnd = false
    /// The button was clicked before the end was shown: the panel says what to do.
    @Published public private(set) var mustScrollNotice = false
    /// The latest scroll asked for from the keyboard (the panel's text box performs it).
    @Published public private(set) var scrollRequest: ApprovalScrollRequest?
    /// What the owner said for the task while the panel is up: shown as heard. It never approves; a correction closes the panel (Kit
    /// withdraws the request).
    @Published public private(set) var heard: String?
    public weak var presenter: ApprovalPresenting?
    /// Called with every refused click / Esc (after it is logged), for tests and diagnostics.
    public var onUntrustedKey: ((ApprovalKeyDiagnostic) -> Void)?
    /// Whether OnlySky hears the owner without a key (the host knows).
    public var hearsOwner: () -> Bool = { false }
    /// Called once per request, when its panel is up: the host's sound for an owner who is not looking.
    public var onPresented: (() -> Void)?
    /// Called once per request, right after the panel was dismissed (any outcome), before `request` returns:
    /// the host retries hiding itself, which it skips while an approval is pending.
    public var onFinished: (() -> Void)?

    /// A request is waiting for its answer.
    public var isPending: Bool { continuation != nil }

    private let scheduler: Scheduling
    private let uptime: @MainActor () -> TimeInterval
    private var nextID = 1
    private var continuation: CheckedContinuation<ConfirmationReply, Never>?
    private var presentedAt: TimeInterval?
    /// When the typed text's end was first shown (arming counts from there when it overflowed).
    private var endShownAt: TimeInterval?
    private var nextScrollID = 1
    /// The button pressed by a click that counts, and not released yet.
    private var pressed: ApprovalButton?
    private var timeoutWork: ScheduledWork?
    private var armingWork: ScheduledWork?

    /// `uptime`: seconds since start-up, the clock of `NSEvent.timestamp`.
    public init(
        scheduler: Scheduling,
        uptime: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.scheduler = scheduler
        self.uptime = uptime
    }

    /// Shows the panel and returns the user's answer. The panel is dismissed before this returns.
    public func request(_ request: ConfirmationRequest) async -> ConfirmationReply {
        guard prompt == nil else { return .denied }
        let id = nextID
        nextID += 1
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ConfirmationReply, Never>) in
                guard !Task.isCancelled else {
                    continuation.resume(returning: .denied)
                    return
                }
                begin(id: id, request: request, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resolve(id: id, .denied) }
        }
    }

    /// A key-down or modifier change while the panel is up. Returns true when it answered the request.
    @discardableResult
    public func handleKey(_ event: ApprovalKeyEvent) -> Bool {
        guard let prompt else { return false }
        if let kind = Self.scrollKind(of: event) {
            if ApprovalKeyClassifier.isTrusted(event) {
                scrollRequest = ApprovalScrollRequest(id: nextScrollID, kind: kind)
                nextScrollID += 1
            }
            return false
        }
        if !ApprovalKeyClassifier.isTrusted(event), !event.isRepeat, ApprovalKeyClassifier.intent(of: event) != .ignore {
            reportUntrusted(event, Self.untrustedKeyText)
            return false
        }
        guard ApprovalKeyClassifier.classify(event) == .deny else { return false }
        resolve(id: prompt.id, .denied)
        return true
    }

    /// The mouse went down on a button: it counts only from the mouse or the trackpad. To approve, also not too early and the text read; a no
    /// always counts, like Esc.
    public func buttonPressed(_ event: ApprovalKeyEvent, on button: ApprovalButton = .approve) {
        pressed = nil
        guard prompt != nil else { return }
        guard ApprovalKeyClassifier.isTrusted(event) else {
            reportUntrusted(event, Self.untrustedClickText)
            return
        }
        guard button == .approve else {
            pressed = button
            return
        }
        guard !needsScrollToEnd else {
            mustScrollNotice = true
            return
        }
        if isArmed(for: event) { pressed = .approve }
    }

    /// The mouse went up after `buttonPressed`. Answers when it did so on the same button (`inside`). Returns true when it answered.
    @discardableResult
    public func buttonReleased(_ event: ApprovalKeyEvent, on button: ApprovalButton = .approve, inside: Bool) -> Bool {
        guard let prompt, pressed == button else { return false }
        pressed = nil
        guard inside, ApprovalKeyClassifier.isTrusted(event) else { return false }
        resolve(id: prompt.id, button == .approve ? .approved : .denied)
        return true
    }

    /// The panel became key (or failed to).
    public func panelKeyStatusChanged(isKey: Bool) {
        guard prompt != nil else { return }
        needsClickToFocus = !isKey
    }

    /// The panel measured the typed text: `true` when it does not fit without scrolling. Until its end has
    /// been shown, the button is refused.
    public func typedTextOverflows(_ overflows: Bool) {
        guard prompt != nil else { return }
        needsScrollToEnd = overflows && endShownAt == nil
    }

    /// The typed text's end is visible: the arming delay starts again from now (once per request).
    public func typedTextScrolledToEnd() {
        guard prompt != nil, endShownAt == nil else { return }
        endShownAt = uptime()
        needsScrollToEnd = false
        mustScrollNotice = false
        arm()
    }

    /// The panel's last line: what the owner said meanwhile, else what counts here.
    public var footText: String { heard.map(Self.heardText) ?? (hearsOwner() ? Self.sayStopText : Self.onlyClickText) }

    public static var onlyClickText: String {
        tr("Vale solo il tuo clic: la voce non approva mai.", "Only your click counts: your voice never approves.")
    }
    /// With the open microphone on: a stop word ends the turn that asks, and the panel with it.
    public static var sayStopText: String {
        tr("Approva solo il tuo clic, mai la voce. Di' «ferma» per annullare.", "Only your click approves, never a voice. Say “stop” to cancel.")
    }
    public static func heardText(_ said: String) -> String {
        let words = DisplayText.clean(said, maxLength: DisplayText.maxLabelLength)
        return tr("Vale solo il tuo clic. Ho sentito: «\(words)»", "Only your click counts. I heard: “\(words)”")
    }

    /// The owner's words were kept for the task (`SessionEvent.instructionQueued`).
    public func ownerSaid(_ text: String) {
        guard prompt != nil else { return }
        heard = text
    }

    /// The panel writes its own words again.
    public func languageChanged() { objectWillChange.send() }

    /// Answers a pending request "denied" and dismisses the panel (the session is being replaced).
    public func denyPending() {
        guard let prompt else { return }
        resolve(id: prompt.id, .denied)
    }

    /// Logged publicly (ids and a flag only, nothing typed) so a live test can tell why keys are refused.
    private func reportUntrusted(_ event: ApprovalKeyEvent, _ notice: String) {
        let diagnostic = ApprovalKeyDiagnostic(event)
        let state = diagnostic.sourceStateID.map(String.init) ?? "unreadable"
        let pid = diagnostic.sourcePID.map(String.init) ?? "unreadable"
        Self.logger.notice(
            "approval key refused: keyCode=\(diagnostic.keyCode, privacy: .public) stateID=\(state, privacy: .public) sourcePID=\(pid, privacy: .public) marker=\(diagnostic.markerMatched, privacy: .public)"
        )
        untrustedNotice = notice
        onUntrustedKey?(diagnostic)
    }

    private func isArmed(for event: ApprovalKeyEvent) -> Bool {
        guard let presentedAt, let pressedAt = event.timestamp, pressedAt.isFinite else { return false }
        return pressedAt - max(presentedAt, endShownAt ?? presentedAt) >= Self.armingDelay
    }

    /// `armingDelay` from now the button counts (`isArmed(for:)` decides, by the click's own time): the panel shows it.
    private func arm() {
        isArmed = false
        armingWork?.cancel()
        armingWork = scheduler.schedule(after: Self.armingDelay) { [weak self] in
            guard let self, self.prompt != nil, !self.needsScrollToEnd else { return }
            self.isArmed = true
        }
    }

    private static func scrollKind(of event: ApprovalKeyEvent) -> ApprovalScrollRequest.Kind? {
        guard event.kind == .keyDown, !event.command, !event.option, !event.control else { return nil }
        if pageDownKeys.contains(event.keyCode) { return .pageDown }
        return event.keyCode == endKey ? .end : nil
    }

    private func begin(id: Int, request: ConfirmationRequest, continuation: CheckedContinuation<ConfirmationReply, Never>) {
        guard prompt == nil else {
            continuation.resume(returning: .denied)
            return
        }
        let newPrompt = ApprovalPrompt(id: id, request: request, deadline: scheduler.now.addingTimeInterval(Self.timeout))
        self.continuation = continuation
        presentedAt = uptime()
        pressed = nil
        needsClickToFocus = false
        untrustedNotice = nil
        heard = nil
        resetTypedTextState()
        prompt = newPrompt
        timeoutWork = scheduler.schedule(after: Self.timeout) { [weak self] in
            self?.resolve(id: id, .unanswered)
        }
        arm()
        presenter?.present(newPrompt)
        onPresented?()
    }

    private func resetTypedTextState() {
        endShownAt = nil
        needsScrollToEnd = false
        mustScrollNotice = false
        scrollRequest = nil
    }

    /// Ends request `id` (no-op if it is not the current one): dismiss first, then answer.
    private func resolve(id: Int, _ reply: ConfirmationReply) {
        guard let current = prompt, current.id == id, let continuation else { return }
        timeoutWork?.cancel()
        timeoutWork = nil
        self.continuation = nil
        presentedAt = nil
        armingWork?.cancel()
        armingWork = nil
        isArmed = false
        pressed = nil
        needsClickToFocus = false
        untrustedNotice = nil
        heard = nil
        resetTypedTextState()
        prompt = nil
        presenter?.dismiss()
        onFinished?()
        continuation.resume(returning: reply)
    }
}

/// The panel's two buttons. `cancel` can only ever be a no.
public enum ApprovalButton: Equatable, Sendable {
    case approve, cancel
}

/// A scroll of the typed-text box asked for from the keyboard; `id` tells two equal requests apart.
public struct ApprovalScrollRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case pageDown, end
    }

    public let id: Int
    public let kind: Kind
}
