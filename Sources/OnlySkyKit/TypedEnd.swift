// OnlySkyKit — where the last typed text ended, for the next «scrivi …»: said one after the other, the two would join in one word. In memory
// only, and only the last character: what was typed is not kept. Anything else done to the Mac, by OnlySky or by the owner, forgets it.
import CoreGraphics
import OnlySkyContract
import OnlySkyCore

struct TypedEnd: Equatable {
    let last: Character
    private let place: FieldPlace

    init?(_ text: String, in table: UISnapshot, field: UIElement?) {
        guard let last = text.last else { return nil }
        self.last = last
        place = FieldPlace(table, field: field)
    }

    func isIn(_ table: UISnapshot) -> Bool {
        place.isSame(as: FieldPlace(table, field: TargetResolver.focusedElement(in: table)))
    }
}

/// Which field, by what the table says of it.
struct FieldPlace: Equatable {
    private let bundleID: String
    private let role: String?
    private let frame: CGRect?

    init(_ table: UISnapshot, field: UIElement?) {
        bundleID = table.bundleID
        role = field?.role
        frame = field?.frame
    }

    /// It may have grown a line, up or down, and its window may have another title since.
    func isSame(as other: FieldPlace) -> Bool {
        guard bundleID == other.bundleID, role == other.role else { return false }
        guard let frame, let now = other.frame else { return true }
        func same(_ one: CGFloat, _ other: CGFloat) -> Bool { abs(one - other) <= TargetResolver.frameTolerance }
        return same(frame.minX, now.minX) && (same(frame.minY, now.minY) || same(frame.maxY, now.maxY))
    }
}

extension TurnRun {
    /// «Scrivi …» after what was just typed there: with the space that keeps the two apart.
    func spaced(_ action: Action) -> Action {
        guard typesAsSaid, case .type(nil, let text) = action, let end = session.shared.withLock({ $0.typedEnd }), end.isIn(snapshot),
              TextJoin.needsSpace(after: end.last, before: text) else { return action }
        return .type(element: nil, text: " " + text)
    }

    func noteTypedEnd(_ action: Action, performed: Bool, target: UIElement?) {
        let end: TypedEnd?
        switch action {
        case .type(let id, let text):
            end = performed ? TypedEnd(text, in: snapshot, field: id == nil ? TargetResolver.focusedElement(in: snapshot) : target) : nil
        case .key(let chord), .holdKey(let chord, _):
            end = performed ? Self.typedCharacter(chord).flatMap { TypedEnd($0, in: snapshot, field: TargetResolver.focusedElement(in: snapshot)) } : nil
        case .movePointer, .scroll, .wait, .say, .ask, .escalate, .done:
            return
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .open:
            end = nil
        }
        let keepsReplaced = replacing != nil
        session.shared.withLock { state in
            state.typedEnd = end
            if !keepsReplaced { state.replaced = nil }
        }
    }
}
