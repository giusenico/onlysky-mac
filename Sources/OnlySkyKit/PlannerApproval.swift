// OnlySkyKit — what an approved `request_confirmation` of the planner covers: the next action only, on the control the owner saw, or, when what they approved says that it sends, the key or the unnamed button that sends it.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The planner's approved `request_confirmation`, bound to the app and window it was shown for and to the control shown on its panel,
/// or to one send there; with neither it covers nothing.
struct PlannerApproval: Equatable, Sendable {
    let control: UIElement?
    let send: ApprovedSend?
    let bundleID: String
    let windowTitle: String?
    /// What the owner read.
    let summary: String
    /// And why the gate would have asked then: the panel said it, or the control's own name did.
    var gateReason: String?

    /// What the gate finds beyond the control approved: where a file goes, what the window around the button says, an address nobody said.
    private static let toldCodes: Set<String> = Set([
        GateReasonCode.fileUpload, .windowText, .addressUnspoken, .addressConfusable, .addressLongParameters, .messageSend, .mailSend, .openExecutable, .deleteAll,
        .sensitiveWord, .sensitiveContainerWord, .sensitiveApp, .mixedScripts, .terminal, .launcherCommand, .paste,
    ].map(\.rawValue))

    static func isSend(_ code: String) -> Bool { [GateReasonCode.messageSend.rawValue, GateReasonCode.mailSend.rawValue].contains(code) }

    /// The owner knew why the gate asks, word for word: another page or another text in the window is another question.
    func tells(_ code: String, _ reason: String) -> Bool {
        !Self.toldCodes.contains(code) || reason == gateReason || Self.isSend(code) && SendingWords.saySending(summary)
    }

    /// The plain click it was asked for: a double or right click, or one with a modifier, does something else on the same control.
    func isSameClick(_ action: Action) -> Bool {
        switch action {
        case .clickPoint: true
        case .pointerClick(_, _, .left, 1, let modifiers): modifiers.isEmpty
        default: false
        }
    }

    /// The owner read what is dragged: its name is in the summary.
    func names(_ dragged: UIElement?) -> Bool {
        dragged.map { SaidWords.contains(summary, $0.label) } ?? false
    }
}

/// One send the owner approved: what was in the field with the focus right after the panel, and where the planner said it would click.
/// (Once «Sto per inviare a Nadia…» is approved, the Return that sends it must not ask the same thing again.)
struct ApprovedSend: Equatable, Sendable {
    let point: CGPoint?
    private let field: TypedRunAnchor
    private let text: String?

    /// Nil when `summary`, what the owner read, does not say that something is sent, or the field no longer has the text it had on the panel
    /// (`shown`; nil: it could not be read).
    init?(summary: String, shown: String?, point: CGPoint?, in table: UISnapshot) {
        guard SendingWords.saySending(summary) else { return nil }
        self.point = point
        let focused = TargetResolver.focusedElement(in: table)
        guard shown == nil || shown == focused?.value else { return nil }
        field = TypedRunAnchor(table: table, element: focused)
        text = focused?.value
    }

    /// `action`, which the gate stopped as a send (`code`), is that one: the same field with the same text, by key or by a click on a
    /// button nothing names, at the point approved.
    func covers(_ action: Action, code: String, target: UIElement?, in table: UISnapshot) -> Bool {
        guard [GateReasonCode.messageSend.rawValue, GateReasonCode.mailSend.rawValue].contains(code) else { return false }
        let focused = TargetResolver.focusedElement(in: table)
        guard field.matches(TypedRunAnchor(table: table, element: focused)), text == focused?.value else { return false }
        switch action {
        case .key:
            return true
        case .clickPoint(let x, let y), .pointerClick(let x, let y, .left, 1, []):
            guard let point, target.map(Self.isNameless) ?? true else { return false }
            return abs(point.x - CGFloat(x)) <= Self.pointTolerance && abs(point.y - CGFloat(y)) <= Self.pointTolerance
        default:
            return false
        }
    }

    /// A picture of a button: nothing says what it does, and it is no field to click into.
    private static func isNameless(_ element: UIElement) -> Bool {
        element.label.allSatisfy(\.isWhitespace) && !["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSecureTextField"].contains(element.role)
    }

    /// The same button, clicked a little beside where it was pointed at.
    static let pointTolerance: CGFloat = 8
}

/// Whether what the owner read says something: whole words, in any case and with any punctuation.
enum SaidWords {
    static func contains(_ summary: String, _ text: String) -> Bool {
        let words = TextNormalizer.normalize(text)
        return !words.isEmpty && " \(TextNormalizer.normalize(summary)) ".contains(" \(words) ")
    }
}
