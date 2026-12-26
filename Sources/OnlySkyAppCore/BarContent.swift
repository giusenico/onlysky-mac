// OnlySkyAppCore — what the bar draws, derived from `BarState`: a state mark on the left (symbol and colour,
// so the state reads without reading text), then up to four rows — the owner's sentence (secondary, one
// line), the action line, the main text, a small detail — then what OnlySky said beside the task, and where
// the bar sits on screen.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit

/// The colours the bar uses, named by meaning; the view maps them to system colours.
public enum BarTint: Equatable, Sendable {
    case blue, purple, indigo, green, orange, red, secondary, teal
}

/// A reply given beside the running task, as the bar draws it.
public struct BarAsideLine: Equatable, Sendable {
    public var text: String
    /// Still being written: slightly dimmed.
    public var isWriting: Bool
    /// It waits for the owner's answer.
    public var isQuestion: Bool

    public init(text: String, isWriting: Bool = false, isQuestion: Bool = false) {
        self.text = text
        self.isWriting = isWriting
        self.isQuestion = isQuestion
    }
}

public struct BarContent: Equatable, Sendable {
    public enum Mark: Equatable, Sendable, CaseIterable {
        /// Continuous listening on, nothing else going on: the small «In ascolto» pill.
        case resting
        case listening, thinking, acting, awaiting, background
        /// A task stopped halfway, waiting for «continua».
        case paused
        case reply, question, done
        case warning, error
        case ignored
        /// Guida: the owner's turn to do the step shown («Tocca a te»).
        case yourTurn
        /// What is heard is being typed («inizia a dettare»).
        case dictating

        public var symbolName: String {
            switch self {
            case .resting: return "ear"
            case .listening: return "waveform"
            case .thinking: return "ellipsis"
            case .acting: return "cursorarrow.click.2"
            case .awaiting: return "exclamationmark.shield"
            case .background: return "clock.arrow.circlepath"
            case .paused: return "pause"
            case .reply: return "text.bubble"
            case .question: return "questionmark.bubble"
            case .done: return "checkmark"
            case .warning: return "exclamationmark.triangle"
            case .error: return "xmark.octagon"
            case .ignored: return "ear"
            case .yourTurn: return "hand.point.up.left"
            case .dictating: return "pencil.line"
            }
        }

        public var tint: BarTint {
            switch self {
            case .resting, .listening, .question: return .blue
            case .thinking, .background: return .purple
            case .acting, .dictating: return .indigo
            case .reply, .done: return .green
            case .awaiting, .warning: return .orange
            case .error: return .red
            case .ignored: return .secondary
            case .yourTurn, .paused: return .teal
            }
        }

        /// Read with the state, for the accessibility label of previews and the menu (the bar itself is
        /// hidden from Accessibility; VoiceOver gets each final reply as an announcement).
        public var name: String {
            switch self {
            case .resting: return tr("in ascolto", "listening")
            case .listening: return tr("ascolto", "listening")
            case .thinking: return tr("penso", "thinking")
            case .acting: return tr("agisco", "acting")
            case .awaiting: return tr("in attesa di conferma", "waiting for your approval")
            case .background: return tr("in background", "in the background")
            case .paused: return tr("in pausa", "paused")
            case .reply: return tr("risposta", "reply")
            case .question: return tr("domanda", "question")
            case .done: return tr("fatto", "done")
            case .warning: return tr("attenzione", "warning")
            case .error: return tr("errore", "error")
            case .ignored: return tr("ignorato", "ignored")
            case .yourTurn: return tr("tocca a te", "your turn")
            case .dictating: return tr("scrivo sotto dettatura", "taking dictation")
            }
        }
    }

    public enum Emphasis: Equatable, Sendable {
        /// A reply or the live transcript: primary text.
        case primary
        /// Being written: primary, slightly dimmed.
        case writing
        /// «Ti ascolto…», «Ci penso…», «In background»: secondary.
        case quiet
        case warning
        case error
        /// Ignored speech: faint.
        case faint
    }

    public static var restingText: String { tr("In ascolto", "Listening") }
    public static var workingText: String { tr("Al lavoro", "Working") }
    public static var pausedText: String { tr("In pausa", "Paused") }
    public static var resumeText: String { tr("di' «continua»", "say “continue”") }
    /// Beside the state word of a pill, and plainer than it: OnlySky hears the owner whatever it is doing.
    public static var hearingText: String { tr("ti ascolto", "listening") }

    public var mark: Mark
    public var utterance: String?
    public var actionLine: String?
    public var actionDone: Bool
    public var text: String?
    public var emphasis: Emphasis
    public var detail: String?
    /// «Aggiunto: «…»»: one secondary line under the sentence.
    public var note: String?
    /// The replies given beside the task, oldest first (two only for the older one's first 2 s): each in its own
    /// block at the bottom, so it stays in place while the task's lines above it change.
    public var asides: [BarAsideLine]
    /// One state word beside the orb («In ascolto», «Al lavoro»), and what goes with it (`detail`): the slab closed to a pill.
    public var isPill = false

    public init(
        mark: Mark, utterance: String? = nil, actionLine: String? = nil, actionDone: Bool = false,
        text: String? = nil, emphasis: Emphasis = .primary, detail: String? = nil, note: String? = nil,
        asides: [BarAsideLine] = []
    ) {
        self.mark = mark
        self.utterance = utterance
        self.actionLine = actionLine
        self.actionDone = actionDone
        self.text = text
        self.emphasis = emphasis
        self.detail = detail
        self.note = note
        self.asides = asides
    }

    /// The small pill shown while continuous listening is on and nothing else is going on.
    public static var resting: BarContent { pill(.resting, restingText) }
    /// OnlySky acts in Azione: always these words, whatever the step, so that nothing flickers where the owner is looking.
    public static func working(listening: Bool) -> BarContent { pill(.acting, workingText, listening ? hearingText : nil) }

    /// The owner need not remember what was left halfway, nor the word that takes it up.
    public static var paused: BarContent { pill(.paused, pausedText, resumeText) }

    private static func pill(_ mark: Mark, _ word: String, _ beside: String? = nil) -> BarContent {
        var content = BarContent(mark: mark, text: word, emphasis: .quiet, detail: beside)
        content.isPill = true
        return content
    }

    public var isResting: Bool { mark == .resting }
    public var isQuestion: Bool { mark == .question }

    /// Nil when the state has nothing to show.
    public init?(state: BarState) {
        guard state.hasContent else { return nil }
        var asides = state.asides.map { BarAsideLine(text: $0.text, isWriting: $0.isWriting, isQuestion: $0.isQuestion) }
        // The line about whose voice is listened to: under the rest, unless it is the only thing said.
        if let notice = state.voiceNotice, notice.isUp, !(state.saysVoiceNotice && state.hasTurnContent) {
            asides.append(BarAsideLine(text: notice.text, isWriting: false))
        }
        if !state.hasTurnContent, var dictating = Self.dictating(state) {
            dictating.asides = asides
            self = dictating
            return
        }
        // Nothing of a turn left: the aside is what the bar says.
        if !state.hasTurnContent, let first = asides.first {
            self = BarContent(
                mark: first.isQuestion ? .question : .reply, text: first.text, emphasis: first.isWriting ? .writing : .primary, asides: Array(asides.dropFirst())
            )
            return
        }
        self.asides = asides
        utterance = state.utterance
        // Said while a task runs: under its lines.
        let hearing = state.session == .idle || state.session == .listening ? nil : state.transcript
        note = hearing.map { BarReducer.hearingPrefix + DisplayText.quoted($0, maxLength: BarReducer.maxQueuedNote) } ?? state.note
            ?? (state.dictation == nil ? nil : BarReducer.dictatingText)
        if var waiting = Self.yourTurn(state) {
            waiting.asides = asides
            self = waiting
            return
        }
        if state.isFormingSentence, let sentence = state.transcript {
            self = BarContent(mark: .listening, text: sentence, emphasis: .primary, asides: asides)
            return
        }
        actionLine = state.actionLine
        actionDone = state.actionDone
        if let message = state.message {
            text = message.text
            detail = message.detail
            switch message.kind {
            case .reply, .question: emphasis = .primary
            case .partial: emphasis = .writing
            case .warning: emphasis = .warning
            case .error: emphasis = .error
            case .ignored: emphasis = .faint
            }
        } else if state.saysVoiceNotice {
            text = state.voiceNotice?.text
            emphasis = .primary
            detail = nil
        } else {
            (text, emphasis) = Self.activity(state)
            if state.dryRunAction, state.actionLine != nil {
                detail = BarReducer.dryRunNote
            } else if state.session == .thinking {
                detail = state.routeNote
            } else {
                detail = nil
            }
        }
        mark = Self.mark(state)
    }

    /// All there is of the bar while OnlySky acts in Azione: the sentence being said, what became of the last one, or the small pill. That it
    /// is at work, and nothing else of the task, which the owner is watching.
    static func whileActing(_ state: BarState, listening: Bool) -> BarContent {
        if let sentence = state.transcript { return BarContent(mark: .listening, text: sentence) }
        if let note = state.queuedNote { return BarContent(mark: listening ? .listening : .acting, text: note, emphasis: .quiet) }
        if let dictating = dictating(state) { return dictating }
        // What others say in the room is not to cover the owner's work: a pill too.
        if let overheard = state.overheard { return pill(.ignored, BarReducer.ignoredWord, overheard) }
        return .working(listening: listening)
    }

    /// The words as they are said, or that it is listening for them; and always how to end it.
    private static func dictating(_ state: BarState) -> BarContent? {
        guard let words = state.dictation else { return nil }
        return BarContent(
            mark: .dictating, text: words.isEmpty ? BarReducer.dictatingText : words, emphasis: words.isEmpty ? .quiet : .primary, detail: BarReducer.dictatingHint
        )
    }

    /// Guida's wait: «Tocca a te», the step sentence (or the note), the note under it when both are known. A
    /// warning or an error shows instead.
    private static func yourTurn(_ state: BarState) -> BarContent? {
        guard state.guidanceWaiting else { return nil }
        if let kind = state.message?.kind, kind == .warning || kind == .error { return nil }
        let live = state.message.flatMap { $0.isReply ? $0.text : nil }
        guard let text = live ?? state.guidanceStep ?? state.guidanceNote else {
            return BarContent(mark: .yourTurn, utterance: state.utterance, actionLine: BarReducer.yourTurnTitle, note: state.note)
        }
        let detail = state.guidanceNote == text ? nil : state.guidanceNote
        return BarContent(
            mark: .yourTurn, utterance: state.utterance, actionLine: BarReducer.yourTurnTitle, text: text,
            emphasis: .primary, detail: detail, note: state.note
        )
    }

    private static func activity(_ state: BarState) -> (String?, Emphasis) {
        switch state.session {
        case .listening:
            return state.transcript.map { ($0, .primary) } ?? (BarReducer.listeningText, .quiet)
        case .thinking:
            return (BarReducer.thinkingText, .quiet)
        case .awaitingConfirmation:
            return (BarReducer.awaitingText, .warning)
        case .background:
            return (state.backgroundAfterCancelledHold ? BarReducer.backgroundAfterHoldText : BarReducer.backgroundText, .quiet)
        case .acting, .idle:
            return (nil, .primary)
        }
    }

    /// A warning or an error wins; then what the session is doing; then the reply; at rest, «fatto» when
    /// the last action went through.
    private static func mark(_ state: BarState) -> Mark {
        switch state.message?.kind {
        case .error?: return .error
        case .warning?: return .warning
        default: break
        }
        switch state.session {
        case .listening: return .listening
        case .thinking: return .thinking
        case .acting: return .acting
        case .awaitingConfirmation: return .awaiting
        case .background: return .background
        case .idle: break
        }
        switch state.message?.kind {
        case .question?: return .question
        case .ignored?: return .ignored
        case .reply?, .partial?: return .reply
        default: return state.actionDone && !state.saysVoiceNotice ? .done : .reply
        }
    }
}

/// What the window shows: the content, and the frames (top-left screen points) it must never cover.
public struct BarDisplay: Equatable, Sendable {
    public var content: BarContent
    /// The current action's target, and the frame a confirmation is about: the bar steps aside (off screen).
    public var keepOut: [CGRect]
    /// Guida's mark (square, cursor, bubble): the bar moves out of its way (`BarGeometry.placement`).
    public var avoid: [CGRect]
    /// Where the owner's work is: the bar keeps off it (`BarGeometry.placement(size:visibleFrame:work:…)`).
    public var work: BarWork
    /// The place and the size the owner chose.
    public var look: BarLook

    public init(content: BarContent, keepOut: [CGRect] = [], avoid: [CGRect] = [], work: BarWork = BarWork(), look: BarLook = BarLook()) {
        self.content = content
        self.keepOut = keepOut
        self.avoid = avoid
        self.work = work
        self.look = look
    }
}

/// Where the bar sits: bottom centre of a screen's visible frame (above the Dock), and when it steps aside.
public enum BarGeometry {
    /// Above the bottom of the visible frame (the Dock, when it shows).
    public static let bottomMargin: CGFloat = 64
    /// The bar is ordered out when a keep-out frame comes this close to it.
    public static let keepOutMargin: CGFloat = 12
    public static let maxWidth: CGFloat = 640
    public static let minWidth: CGFloat = 300

    /// AppKit coordinates (bottom-left origin), centred horizontally.
    public static func frame(size: CGSize, visibleFrame: CGRect) -> CGRect {
        CGRect(x: visibleFrame.midX - size.width / 2, y: visibleFrame.minY + bottomMargin, width: size.width, height: size.height)
    }

    /// Whether the bar at `frame` (AppKit coordinates) would come within `keepOutMargin` of any keep-out
    /// frame (top-left contract coordinates).
    public static func mustStepAside(_ frame: CGRect, keepOut: [CGRect], mainScreenHeight: CGFloat) -> Bool {
        keepOut.contains { target in
            OverlayGeometry.overlaps(frame, ScreenGeometry.appKitRect(fromTopLeft: target, mainScreenHeight: mainScreenHeight), margin: keepOutMargin)
        }
    }
}
