// OnlySkyKit — what an approved `request_confirmation` of the planner covers: the next action only, on the control the owner saw, or, when what they approved says that it sends, the key or the unnamed button that sends it.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

/// The planner's approved `request_confirmation`, bound to the app and window it was shown for and to the control shown on its panel,
/// or to one send there; with neither it covers nothing.
struct PlannerApproval: Equatable, Sendable {
    /// Of an action by what the owner approved. `otherText`: it is that send, but this is what the field holds now.
    enum Coverage: Equatable {
        case full
        case otherText(FieldText)
        case none
    }

    let control: UIElement?
    let send: ApprovedSend?
    let bundleID: String
    let windowTitle: String?
    /// What the owner read.
    let summary: String
    /// And why the gate would have asked then: the panel said it, or the control's own name did.
    var gateReason: String?
    /// The control is in another app than the one in front: only a drop goes there.
    var drop: ApprovedDrop?
    /// Where the control was.
    var table: UISnapshot?

    /// What the gate finds beyond the control approved: where a file goes, what the window around the button says, an address nobody said.
    private static let toldCodes: Set<String> = Set([
        GateReasonCode.fileUpload, .windowText, .addressUnspoken, .addressConfusable, .addressLongParameters, .messageSend, .mailSend, .openExecutable, .deleteAll,
        .sensitiveWord, .sensitiveContainerWord, .sensitiveApp, .mixedScripts, .terminal, .launcherCommand, .paste, .screenShown,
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

    /// The drop ends where the owner saw it would: in the app in front, or at that point of the other app's window.
    func isSameDrop(_ point: CGPoint, on spot: DropSpot?) -> Bool {
        guard let drop, let spot else { return drop == nil && spot == nil }
        return drop.covers(point, on: spot)
    }

    /// The owner read what is dragged: its name is in the summary.
    func names(_ dragged: UIElement?) -> Bool {
        dragged.map { SaidWords.contains(summary, $0.label) } ?? false
    }
}

/// The place in another app's window where the owner approved a drop.
struct ApprovedDrop: Equatable, Sendable {
    let point: CGPoint
    let spot: DropSpot

    func covers(_ other: CGPoint, on now: DropSpot) -> Bool {
        now.pid == spot.pid && now.bundleID == spot.bundleID && now.windowTitle == spot.windowTitle
            && abs(point.x - other.x) <= ApprovedSend.pointTolerance && abs(point.y - other.y) <= ApprovedSend.pointTolerance
    }
}

/// One send the owner approved: the field with the focus right after the panel, the text the panel saw in it, and where the planner said it would click.
/// (Once «Sto per inviare a Nadia…» is approved, the Return that sends it must not ask the same thing again.)
struct ApprovedSend: Equatable, Sendable {
    let point: CGPoint?
    private let field: TypedRunAnchor
    /// Nil: the panel said that it sees none.
    let text: FieldText?
    /// The summary said that it sends; if not, only the button it named was approved.
    private let isSaid: Bool

    init(text: FieldText?, isSaid: Bool, point: CGPoint?, in table: UISnapshot) {
        self.point = point
        self.text = text
        self.isSaid = isSaid
        field = TypedRunAnchor(table: table, element: TargetResolver.focusedElement(in: table))
    }

    /// `action`, which the gate stopped as a send (`code`), is that one, whatever the field holds now: from the same field, by key or by a click
    /// on a button nothing names, at the point approved. `code` nil: the gate asks nothing, and of the keys only Return sends.
    func covers(_ action: Action, code: String?, target: UIElement?, in table: UISnapshot) -> Bool {
        guard isSaid, code.map(PlannerApproval.isSend) ?? true else { return false }
        guard field.matches(TypedRunAnchor(table: table, element: TargetResolver.focusedElement(in: table))) else { return false }
        switch action {
        case .key(let chord):
            return code != nil || chord.key == "return" && chord.modifiers.isDisjoint(with: [.shift, .alt])
        case .clickPoint(let x, let y), .pointerClick(let x, let y, .left, 1, []):
            guard let point, target.map(Self.isNameless) ?? true else { return false }
            return abs(point.x - CGFloat(x)) <= Self.pointTolerance && abs(point.y - CGFloat(y)) <= Self.pointTolerance
        default:
            return false
        }
    }

    /// Its name says that it sends, and it is no field to click into («Rispondi a Marta»).
    static func isSendButton(_ element: UIElement) -> Bool {
        SendingWords.names(element.label) && !fieldRoles.contains(element.role)
    }

    /// A picture of a button: nothing says what it does, and it is no field to click into.
    private static func isNameless(_ element: UIElement) -> Bool {
        element.label.allSatisfy(\.isWhitespace) && !fieldRoles.contains(element.role)
    }

    private static let fieldRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSecureTextField"]

    /// The same button, clicked a little beside where it was pointed at.
    static let pointTolerance: CGFloat = 8
}

/// Whether what the owner read says something: whole words, in any case and with any punctuation.
enum SaidWords {
    static func contains(_ summary: String, _ text: String) -> Bool {
        let words = TextNormalizer.normalize(text)
        return !words.isEmpty && " \(TextNormalizer.normalize(summary)) ".contains(" \(words) ")
    }

    /// Whether the summary has `text`, as it is but for the capitals, and nothing more of the message: in the only quotes, or as all that follows the first
    /// colon.
    /// «Non ci vediamo alle otto» has every word of «ci vediamo alle otto».
    static func tells(_ summary: String, _ text: String) -> Bool {
        func words(_ text: some StringProtocol) -> [String] { text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) }
        let afterColon = summary.firstIndex(of: ":").map { String(summary[summary.index(after: $0)...]) }
        let quotes = SendingWords.quoted(in: summary)
        // «Cambio «Vengo» in «Non vengo»»: which of them is sent, nothing says.
        return ([afterColon].compactMap(\.self) + (quotes.count == 1 ? quotes : [])).contains { words($0) == words(text) }
    }
}
