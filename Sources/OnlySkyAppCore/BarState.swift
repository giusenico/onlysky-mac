// OnlySkyAppCore — the bar at the bottom centre of the screen: everything OnlySky shows while it works, in
// one place — the live transcript, the owner's sentence, what OnlySky is doing, its written reply, warnings
// and errors — as a pure function of the session's events. `BarModel` adds the timers and decides when the
// bar may be on screen; `BarContent` is what the view draws.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit

/// The bar's main text when it is a message rather than the session's activity.
public struct BarMessage: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A finished reply: its reading time, then gone.
        case reply
        /// A reply that ends with «?»: it stays until the next turn (or Esc).
        case question
        /// The reply (or narration during a run) still being written.
        case partial
        case warning
        case error
        /// Speech continuous listening heard and ignored: faint, 2 s, then forgotten.
        case ignored
    }

    public var kind: Kind
    public var text: String
    public var detail: String?

    public init(kind: Kind, text: String, detail: String? = nil) {
        self.kind = kind
        self.text = text
        self.detail = detail
    }

    var isReply: Bool { kind == .reply || kind == .question || kind == .partial }
}

/// A reply Kit gave beside the running task (`aside`: chat, or the planner's tell_user).
public struct BarAside: Equatable, Sendable {
    /// Counts the asides received: a new text is a new one, with its own time.
    public var id: Int
    public var text: String
    /// Still being written (`done: false`): the next text replaces it, «» withdraws it.
    public var isWriting: Bool
    /// Finished less than `BarModel.asideProtectedTime` ago (`BarModel` ends this): nothing but the owner's
    /// stop or the talk key takes it away yet.
    public var isProtected: Bool

    /// It stays until the owner answers or asks for something else, like a question that ends a turn.
    var isQuestion: Bool { !isWriting && BarReducer.looksLikeQuestion(text) }

    public init(id: Int, text: String, isWriting: Bool, isProtected: Bool) {
        self.id = id
        self.text = text
        self.isWriting = isWriting
        self.isProtected = isProtected
    }
}

/// Kit's line about whose voice is listened to (`voiceNotice`: a refusal, or that who may command has changed).
public struct BarVoiceNotice: Equatable, Sendable {
    /// Counts the notices received: each has its own time.
    public var id: Int
    public var text: String
    /// It came with the switch's own state (`voiceState`): who may command has changed, so neither Esc nor a new command takes it away unread.
    public var isChange: Bool
    /// It has its place on the bar now (`BarModel` decides, for it knows the mode); false: it waits for one.
    public var isUp = false

    public init(id: Int, text: String, isChange: Bool, isUp: Bool = false) {
        self.id = id
        self.text = text
        self.isChange = isChange
        self.isUp = isUp
    }
}

/// An action and the name its target was given when it started.
public struct TargetedAction: Equatable, Sendable {
    public let action: Action
    public let target: ActionTarget
}

public struct BarState: Equatable {
    public var session: SessionState = .idle
    /// The owner's sentence for this turn («apri Safari»), once heard or typed.
    public var utterance: String?
    /// The live transcript while listening (nil: «Ti ascolto…»); at rest, in continuous listening, the
    /// sentence forming that looks addressed to OnlySky.
    public var transcript: String?
    /// What OnlySky is doing: «Apro Firefox» in agisci, «Farei: aprire «Firefox»» in dry-run.
    public var actionLine: String?
    /// The action line's action went through.
    public var actionDone = false
    /// The last action line came from dry-run (shown with «Dry-run: non tocco nulla»).
    public var dryRunAction = false
    /// The route's note («Chiedo al modello…»), shown while OnlySky thinks.
    public var routeNote: String?
    public var message: BarMessage?
    /// The current action's target (top-left screen points), from `willPerform` until its outcome.
    public var targetFrame: CGRect?
    /// The last voice readiness the session reported.
    public var voice: VoiceStatus?
    /// Element targets learnt in this turn (label and role, from `routed(.element)`), so actions read
    /// «Clic su «Invia»» or «Clic su un pulsante», never an id.
    public var targets: [Int: ActionTarget] = [:]
    /// Kit's name for the next action (`actionTarget`), spent by that action's `willPerform` (or its
    /// denial): planner steps read «Clic su «Cerca»», not «Clic».
    public var pendingTarget: ActionTarget?
    /// The action being performed and the target it was named with, for its outcome's message.
    public var currentAction: TargetedAction?
    /// What became of the last sentence, under whatever is there (`BarModel` keeps it 2.5 s): «Aggiunto: «…»», an instruction the owner
    /// added while a task ran…
    public var queuedNote: String?
    /// …or the sentence heard and not taken, with its reason (`DisplayText.overheard`).
    public var overheard: String?
    /// Listening, and nothing but the live transcript since: if the session rests now, the hold was
    /// cancelled (a right-⌥ chord) and «Ti ascolto…» goes at once.
    public var listeningWithoutUtterance = false
    /// A hold cancelled while background tasks run, one or more: their own line («Al lavoro in background»).
    public var backgroundAfterCancelledHold = false
    /// Guida: OnlySky waits for the owner to do the step it showed (`guidanceWaiting(true)` until `false`).
    public var guidanceWaiting = false
    /// Guida: the note of the point shown (`guidancePoint`), until the mark is cleared.
    public var guidanceNote: String?
    /// Guida: the step sentence (the reply so far) when the wait began, kept through a new sentence.
    public var guidanceStep: String?
    /// The reply given beside the running task: its own place under the task's lines, and its own time
    /// (`BarModel`), so nothing the task does or ends with takes it away.
    public var aside: BarAside?
    /// The one before it, finished less than 2 s before the newer one came: shown above it until then.
    public var earlierAside: BarAside?
    /// The last aside's number.
    public var asideCount = 0
    /// A task stopped halfway waits for «continua» (`taskPaused`): what the bar says at rest, with nothing else to say.
    public var isPaused = false
    /// The line about whose voice is listened to: under everything else, or waiting for its place.
    public var voiceNotice: BarVoiceNotice?
    /// The last such line's number.
    public var voiceNoticeCount = 0
    /// A dictation goes on (`dictation`): the words being said, or being written; "": none. Nil: no dictation.
    public var dictation: String?
    /// The event before this one was the switch's state, or its line: Kit sends the two together, in either order.
    var lastWasVoiceState = false
    var lastWasVoiceNotice = false

    public init() {}

    /// Something to show (the resting «In ascolto» pill aside).
    public var hasContent: Bool { hasTurnContent || aside != nil || voiceNotice?.isUp == true || dictation != nil }

    /// Room for the line about the voice: not with an approval panel up, nor while a sentence is heard or a reply is
    /// written, nor in the place of a reply given beside the task.
    var hasRoomForVoiceNotice: Bool {
        session != .awaitingConfirmation && session != .listening && transcript == nil && message?.kind != .partial && aside == nil
    }

    /// At rest with nothing else said: that line is what the bar says, under the sentence it may be about.
    var saysVoiceNotice: Bool { voiceNotice?.isUp == true && session == .idle && message == nil && !guidanceWaiting }

    /// Something of the turn, or of the session, to show: everything but the asides, which have their own time.
    var hasTurnContent: Bool {
        session != .idle || utterance != nil || actionLine != nil || message != nil || queuedNote != nil || guidanceWaiting
            || overheard != nil || isFormingSentence
    }

    /// Either of the two, as a small line.
    var note: String? { queuedNote ?? overheard.map { BarReducer.ignoredPrefix + $0 } }

    /// At rest, a sentence forming in continuous listening: it is shown, and nothing expires meanwhile.
    public var isFormingSentence: Bool { session == .idle && transcript != nil }

    /// Both asides, oldest first.
    var asides: [BarAside] { [earlierAside, aside].compactMap { $0 } }

    /// Everything shown goes; the session's own facts (state, voice, targets) stay, and so do the asides.
    func cleared() -> BarState {
        var next = self
        next.utterance = nil
        next.transcript = nil
        next.actionLine = nil
        next.actionDone = false
        next.dryRunAction = false
        next.routeNote = nil
        next.message = nil
        next.targetFrame = nil
        next.backgroundAfterCancelledHold = false
        next.queuedNote = nil
        next.overheard = nil
        return next
    }

    func withoutAsides() -> BarState {
        var next = self
        next.aside = nil
        next.earlierAside = nil
        return next
    }

    /// The owner sent away what the bar says: a line about the voice goes too, unless it says that who may command has
    /// changed and has not been up yet.
    func withoutVoiceNotice() -> BarState {
        guard let notice = voiceNotice, notice.isUp || !notice.isChange else { return self }
        var next = self
        next.voiceNotice = nil
        return next
    }
}

public enum BarReducer {
    public static var listeningText: String { tr("Ti ascolto…", "Listening…") }
    public static var thinkingText: String { tr("Ci penso…", "Thinking…") }
    public static var awaitingText: String { tr("In attesa del tuo clic. Esc annulla", "Waiting for your click. Esc cancels") }
    public static var backgroundText: String { tr("In background", "In the background") }
    /// After a hold cancelled while a background task runs (the turn's own lines are gone).
    public static var backgroundAfterHoldText: String { tr("Al lavoro in background", "Working in the background") }
    public static var queuedPrefix: String { tr("Aggiunto: ", "Added: ") }
    public static var dryRunNote: String { tr("Guida: non tocco nulla", "Guide: I’m not touching anything") }
    public static var dryRunPrefix: String { tr("Farei: ", "I would ") }
    /// A dictation, while nothing is being said, and beside a turn's lines.
    public static var dictatingText: String { tr("Scrivo sotto dettatura", "Taking dictation") }
    public static var dictatingHint: String { tr("Per finire: «fine dettatura»", "To finish: “stop dictating”") }
    /// Guida: the owner's turn to do the step shown.
    public static var yourTurnTitle: String { tr("Tocca a te", "Your turn") }
    /// The note as kept for the bar and VoiceOver (Kit's is at most 200 characters).
    public static let maxGuidanceNote = 200
    public static var deniedPrefix: String { tr("Negato: ", "Denied: ") }
    public static var failedPrefix: String { tr("Non riuscito: ", "Didn’t work: ") }
    public static var voicePreparingTitle: String { tr("Voce in preparazione", "Getting voice ready") }
    public static var voicePreparingDetail: String {
        tr("Intanto puoi scrivere i comandi dal menu di OnlySky.", "Meanwhile, you can type commands in the OnlySky menu.")
    }
    /// Kit says "preparing" whenever the voice is not ready; the model downloads only after a click, so
    /// when the app is not preparing it, the truth is that it is not downloaded.
    public static var voiceMissingTitle: String { tr("Voce non scaricata", "Voice not downloaded") }
    public static var voiceMissingDetail: String {
        tr(
            "Scaricala da «\(StatusMenuLabels.permissionsAndVoicePath)»; intanto scrivi i comandi dal menu.",
            "Download it from “\(StatusMenuLabels.permissionsAndVoicePath)”; meanwhile, type commands in the menu."
        )
    }
    public static var voiceUnavailableTitle: String { tr("Voce non disponibile", "Voice not available") }
    public static var continuousFailedTitle: String { tr("Ascolto continuo non disponibile", "Continuous listening not available") }
    public static var ignoredWord: String { tr("Ignorato", "Ignored") }
    public static var ignoredPrefix: String { "\(ignoredWord): " }
    /// The sentence being said, under the lines of a task.
    public static var hearingPrefix: String { tr("Ti sento: ", "Hearing: ") }

    static let maxShown = 160
    /// Kit's ignored-speech line is already short (transcript clipped to 80, quoted, plus a reason).
    public static let maxIgnored = 160
    /// Kit's own messages (the monthly cap's warning and refusal, errors naming a file) are shown whole up to
    /// this length.
    public static let maxMessage = 400
    /// The added instruction shown in «Aggiunto: «…»» (Kit's text is at most 500 characters).
    public static let maxQueuedNote = 120

    /// `elementLabel`: the host's element table, when it has one, for ids the route did not name.
    /// `voicePhase`: the app's own preparation of the speech model, when known.
    public static func reduce(
        _ state: BarState, _ event: SessionEvent, mode: ExecutionMode, elementLabel: ((Int) -> String?)? = nil,
        voicePhase: VoicePreparationModel.Phase? = nil
    ) -> BarState {
        var next = state
        // Only the live transcript (and silent bookkeeping) keeps a hold "without utterance".
        switch event {
        case .state, .partial, .finished, .voice(.ready), .ignoredSpeech, .continuousListening, .escapePressed, .instructionQueued, .actionTarget, .aside,
             .voiceState, .voiceNotice, .taskPaused, .board, .boardHearing, .boardCopyAsked, .dictation, .drawings, .numbers, .help, .killSwitch: break
        default: next.listeningWithoutUtterance = false
        }
        next.lastWasVoiceState = false
        next.lastWasVoiceNotice = false
        func target(for action: Action) -> ActionTarget {
            if let pending = next.pendingTarget { return pending }
            if let current = next.currentAction, current.action == action { return current.target }
            guard let id = elementID(of: action) else { return .unknown }
            return next.targets[id] ?? ActionTarget(label: elementLabel?(id), role: nil)
        }
        func describe(_ action: Action, redactingText: Bool = false) -> String {
            ActionLine.phrase(for: action, target: target(for: action), redactingText: redactingText)
        }
        switch event {
        case .state(let session):
            applyState(session, to: &next)
        case .partial(let text):
            // «» (or nothing visible): the sentence led to nothing; the pill, or what was shown, comes back.
            next.transcript = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clean(text)
        case .heard(let text):
            startTurn(&next, keepingProtectedAsides: true)
            next.utterance = DisplayText.quoted(text, maxLength: maxShown)
        case .routed(let route):
            next.routeNote = DisplayText.route(route)
            if case .element(let match) = route {
                next.targets[match.element.id] = ActionTarget(label: match.element.label, role: match.element.role)
            }
            // «Ferma»: everything stops, what was said beside the task too.
            if case .stop = route { next = next.withoutAsides().withoutVoiceNotice() }
        case .willPerform(let action, let frame):
            next.targetFrame = frame.flatMap { OverlayGeometry.isUsable($0) ? $0 : nil }
            let named = target(for: action)
            next.pendingTarget = nil
            next.currentAction = TargetedAction(action: action, target: named)
            // Say, ask, escalate and done do nothing on screen: the line stays as it was.
            if let line = ActionLine.text(for: action, target: named) {
                next.actionLine = mode == .dryRun ? dryRunPrefix + ActionLine.phrase(for: action, target: named) : line
                next.actionDone = false
                next.dryRunAction = mode == .dryRun
            }
        case .performed(let action, let outcome):
            next.targetFrame = nil
            switch outcome {
            case .ok:
                next.actionDone = next.actionLine != nil
            case .staleTarget:
                next.actionLine = nil
                next.message = BarMessage(kind: .warning, text: ActionLine.staleTarget, detail: describe(action))
            case .failed(let message):
                next.actionLine = nil
                next.message = BarMessage(kind: .error, text: failedPrefix + describe(action), detail: clean(message))
            }
            next.currentAction = nil
        case .skipped(let reason):
            next.targetFrame = nil
            next.pendingTarget = nil
            next.currentAction = nil
            next.message = BarMessage(kind: .warning, text: clean(reason))
        case .denied(let action, let reason):
            next.targetFrame = nil
            next.actionLine = nil
            next.message = BarMessage(kind: .warning, text: deniedPrefix + describe(action, redactingText: true), detail: clean(reason))
            next.pendingTarget = nil
            next.currentAction = nil
        case .replyPartial(let text):
            // Kit's live line, accumulated; empty = a new model response starts: a live line goes (a finished
            // reply keeps its reading time).
            if text.isEmpty {
                if next.message?.kind == .partial { next.message = nil }
            } else if let shown = replyText(text) {
                next.message = BarMessage(kind: .partial, text: shown)
            }
        case .aside(let text, let done):
            applyAside(text, done: done, to: &next)
        case .spoke(let text):
            // The reply takes the action line's place: the sentence, then what OnlySky says.
            if let shown = replyText(text) {
                next.actionLine = nil
                next.actionDone = false
                next.dryRunAction = false
                next.message = BarMessage(kind: looksLikeQuestion(shown) ? .question : .reply, text: shown)
                // Said beside the task already, in the same words: once is enough.
                if next.aside?.text == shown {
                    next.aside = next.earlierAside
                    next.earlierAside = nil
                }
            }
        case .failed(let message):
            next.targetFrame = nil
            next.pendingTarget = nil
            next.currentAction = nil
            next.message = BarMessage(kind: .error, text: DisplayText.clean(message, maxLength: maxMessage))
        case .finished:
            next.targetFrame = nil
            next.pendingTarget = nil
            next.currentAction = nil
        case .voice(let status):
            next.voice = status
            switch status {
            case .preparing:
                switch voicePhase {
                case .notPrepared?, .failed?:
                    next.message = BarMessage(kind: .warning, text: voiceMissingTitle, detail: voiceMissingDetail)
                case .preparing?, .ready?, nil:
                    next.message = BarMessage(kind: .warning, text: voicePreparingTitle, detail: voicePreparingDetail)
                }
            case .ready:
                break
            case .unavailable(let message):
                next.message = BarMessage(kind: .error, text: voiceUnavailableTitle, detail: clean(message))
            }
        case .ignoredSpeech(let text):
            next = ignoredSpeech(text, in: next)
        case .continuousListening(let status):
            next = continuousListening(ListeningSwitchStatus(status), in: next)
        case .escapePressed:
            next = escapePressed(next)
        case .voiceState:
            if state.lastWasVoiceNotice { next.voiceNotice?.isChange = true }
            next.lastWasVoiceState = true
        case .voiceNotice(let text):
            next.voiceNoticeCount += 1
            next.voiceNotice = BarVoiceNotice(
                id: next.voiceNoticeCount, text: DisplayText.clean(text, maxLength: maxMessage), isChange: state.lastWasVoiceState
            )
            if next.message?.kind == .ignored { next.message = nil }
            next.lastWasVoiceNotice = true
        case .taskPaused(let secondsLeft):
            next.isPaused = secondsLeft != nil
        case .bar, .pace, .readOn:
            break // The host moves it and says so; `BarModel` turns the page.
        case .board, .boardHearing, .boardCopyAsked, .drawings, .numbers, .help:
            break // They have windows of their own.
        case .dictation(let words):
            next.dictation = words.map(clean)
            // The words take the place of what the last turn left.
            if words?.isEmpty == false, next.session == .idle { next = next.cleared() }
        case .killSwitch:
            break // What it stops says so itself.
        case .actionTarget(let label, let role):
            next.pendingTarget = ActionTarget(label: label, role: role)
        case .guidancePoint(_, let note):
            let cleaned = GuidanceText.flatten(note, maxLength: maxGuidanceNote)
            next.guidanceNote = cleaned.isEmpty ? nil : cleaned
        case .guidanceWaiting(let waiting):
            next.guidanceWaiting = waiting
            next.guidanceStep = waiting ? (next.message.flatMap { $0.isReply ? $0.text : nil } ?? next.guidanceStep) : nil
        case .guidanceCleared:
            next.guidanceWaiting = false
            next.guidanceStep = nil
            next.guidanceNote = nil
        case .instructionQueued(let text):
            // Answered.
            if next.aside?.isQuestion == true { next = next.withoutAsides() }
            // A one-line note under the sentence; the sentence itself stays the turn's.
            (next.queuedNote, next.overheard) = (queuedPrefix + DisplayText.quoted(text, maxLength: maxQueuedNote), nil)
        }
        return next
    }

    /// Faint «Ignorato: «…» — reason» (Kit's finished line, sanitised again) when the session rests and nothing else is shown (a previous
    /// ignored line is replaced; `BarModel` forgets it after 2 s). Under a task or a reply it is a note: the owner sees that it was heard
    /// and not taken. Not while the talk key is held, nor in the place of a line about the voice.
    public static func ignoredSpeech(_ text: String, in state: BarState) -> BarState {
        guard state.session != .listening, state.voiceNotice == nil else { return state }
        var next = state
        guard state.session == .idle, state.utterance == nil, state.actionLine == nil, state.aside == nil,
              state.message == nil || state.message?.kind == .ignored else {
            (next.queuedNote, next.overheard) = (nil, DisplayText.overheard(text, maxLength: maxIgnored))
            return next
        }
        next.message = BarMessage(kind: .ignored, text: ignoredPrefix + DisplayText.clean(text, maxLength: maxIgnored))
        next.targetFrame = nil
        return next
    }

    /// Only a failure is shown (with Kit's reason); on, starting and off are the pill's and the menu's.
    public static func continuousListening(_ status: ListeningSwitchStatus, in state: BarState) -> BarState {
        guard case .failed(let reason) = status else { return state }
        var next = state
        next.message = BarMessage(kind: .error, text: continuousFailedTitle, detail: DisplayText.clean(reason, maxLength: maxMessage))
        return next
    }

    /// A physical Esc closes the reply and the asides (warnings and errors linger out as usual). At rest nothing
    /// else of the turn stays without it.
    public static func escapePressed(_ state: BarState) -> BarState {
        var next = state.withoutAsides().withoutVoiceNotice()
        if let message = next.message, message.isReply || message.kind == .ignored { next.message = nil }
        // At rest, a sentence forming in continuous listening goes too (a warning still on the bar stays).
        if next.session == .idle { next.transcript = nil }
        if next.session == .idle, next.message == nil { next = next.cleared() }
        return next
    }

    /// A reply that ends with «?» waits for the owner's answer (Kit sends no question flag).
    public static func looksLikeQuestion(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    /// Kit's reply beside the task, the whole text each time. It takes the place of the one before it, unless
    /// that one was finished less than 2 s ago: then both show until its 2 s are up (`BarModel`). «» with `done`
    /// withdraws the one being written, never a finished one.
    private static func applyAside(_ text: String, done: Bool, to next: inout BarState) {
        guard let shown = replyText(text) else {
            if done, next.aside?.isWriting == true {
                next.aside = next.earlierAside
                next.earlierAside = nil
            }
            return
        }
        if let current = next.aside, current.isProtected, current.text != shown { next.earlierAside = current }
        next.asideCount += 1
        next.aside = BarAside(id: next.asideCount, text: shown, isWriting: !done, isProtected: done)
    }

    /// A new turn (the talk key, or a heard or typed command): nothing of the previous one stays. A command
    /// leaves an aside finished less than 2 s ago to its own time: the owner has not had it in front yet.
    private static func startTurn(_ next: inout BarState, keepingProtectedAsides: Bool) {
        next = next.cleared()
        let kept = keepingProtectedAsides ? next.asides.filter { $0.isProtected && !$0.isQuestion } : []
        next.aside = kept.last
        next.earlierAside = kept.dropLast().last
        // A refusal is answered by the new sentence; that who may command has changed is still to be read.
        if next.voiceNotice?.isChange == false { next.voiceNotice = nil }
        next.targets = [:]
        next.pendingTarget = nil
        next.currentAction = nil
    }

    private static func applyState(_ session: SessionState, to next: inout BarState) {
        let cancelledHold = next.listeningWithoutUtterance
        next.listeningWithoutUtterance = false
        next.session = session
        switch session {
        case .idle:
            next.transcript = nil
        case .listening:
            startTurn(&next, keepingProtectedAsides: false)
            next.listeningWithoutUtterance = true
        case .thinking, .acting, .awaitingConfirmation:
            break
        case .background:
            if cancelledHold { next.backgroundAfterCancelledHold = true }
        }
    }

    private static func replyText(_ text: String) -> String? {
        let shown = ReplyText.display(text, maxLength: BarModel.maxStoredCharacters)
        return shown.isEmpty ? nil : shown
    }

    private static func clean(_ text: String) -> String {
        DisplayText.clean(text, maxLength: maxShown)
    }

    /// The table id an action refers to, if any.
    static func elementID(of action: Action) -> Int? {
        switch action {
        case .press(let id), .clickElement(let id): return id
        case .type(let element, _): return element
        default: return nil
        }
    }
}
