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
}

/// One send the owner approved: what was in the field with the focus right after the panel, and where the planner said it would click.
/// (Once «Sto per inviare a Nadia…» is approved, the Return that sends it must not ask the same thing again.)
struct ApprovedSend: Equatable, Sendable {
    let point: CGPoint?
    private let field: TypedRunAnchor
    private let text: String?

    /// Nil when `summary`, what the owner read, does not say that something is sent.
    init?(summary: String, point: CGPoint?, in table: UISnapshot) {
        guard SendingWords.saySending(summary) else { return nil }
        self.point = point
        let focused = TargetResolver.focusedElement(in: table)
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
        case .clickPoint(let x, let y), .pointerClick(let x, let y, .left, 1, _):
            guard let point, target == nil else { return false }
            return abs(point.x - CGFloat(x)) <= Self.pointTolerance && abs(point.y - CGFloat(y)) <= Self.pointTolerance
        default:
            return false
        }
    }

    /// The same button, clicked a little beside where it was pointed at.
    static let pointTolerance: CGFloat = 8
}
