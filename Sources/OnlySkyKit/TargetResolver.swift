// OnlySkyKit — which element an action acts on, as the safety gate must see it:
// - `press #N` / `click #N` / `type #N …`: element N of the table the action is performed against;
// - `type "…"` without an element and every `key …`: the focused element (nil if none);
// - `click x y`: the smallest element whose frame contains the point (nil if none).
import CoreGraphics
import Foundation
import OnlySkyContract

enum TargetResolution: Equatable {
    /// Go on with this gate target (nil when the action has none, or nothing is focused / hit).
    case target(UIElement?)
    /// `#N` is not in the table the model saw: the line is skipped, nothing is evaluated or performed.
    case missing(Int)
    /// `#N` is no longer the element the model saw (role, label, secure, enabled), or the fresh table is of
    /// another app: treated as `staleTarget`.
    case stale(Int)
}

enum TargetResolver {
    /// - Parameters:
    ///   - snapshot: the table the action will be performed against (the freshest one).
    ///   - modelSnapshot: the table the model's `#N` ids refer to, when older than `snapshot`.
    static func resolve(_ action: Action, in snapshot: UISnapshot, modelSnapshot: UISnapshot?) -> TargetResolution {
        if let id = elementID(of: action) {
            let reference = modelSnapshot ?? snapshot
            guard let seen = reference.element(id) else { return .missing(id) }
            guard let modelSnapshot, modelSnapshot != snapshot else { return .target(seen) }
            guard snapshot.bundleID == modelSnapshot.bundleID, let current = snapshot.element(id),
                  sameIdentity(current, in: snapshot, as: seen, in: modelSnapshot) else { return .stale(id) }
            return .target(current)
        }
        switch action {
        case .type(nil, _), .key:
            return .target(focusedElement(in: snapshot))
        case .clickPoint, .pointerClick, .drag, .movePointer:
            // A coordinate action (a drag: its start): the smallest table element there.
            return .target(TurnRun.point(of: action).flatMap { hitTest(at: $0, in: snapshot) })
        default:
            return .target(nil)
        }
    }

    /// After a confirmation: the target recomputed in `fresh`, or nil if it is no longer the element the
    /// user approved (`sameIdentity` against `approvedIn`, the table of the approval; for actions without a
    /// target, still none). The caller gates it again.
    static func revalidate(_ action: Action, approved: UIElement?, approvedIn: UISnapshot, in fresh: UISnapshot) -> UIElement?? {
        // Keys and focused typing land on whatever has focus: another app or another window (a conversation
        // or a tab switched meanwhile, whose field has the same role, label and frame) is not what was judged.
        // UISnapshot carries no pid: the app is compared by bundle ID.
        if elementID(of: action) == nil, isFocusAction(action),
           fresh.bundleID != approvedIn.bundleID || fresh.windowTitle != approvedIn.windowTitle {
            return nil
        }
        let current: UIElement?
        if let id = elementID(of: action) {
            current = fresh.element(id)
        } else {
            switch action {
            case .type(nil, _), .key: current = focusedElement(in: fresh)
            case .clickPoint, .pointerClick, .drag, .movePointer: current = TurnRun.point(of: action).flatMap { hitTest(at: $0, in: fresh) }
            default: return .some(nil)
            }
        }
        switch (approved, current) {
        case (nil, nil): return .some(nil)
        case let (approved?, current?) where sameIdentity(current, in: fresh, as: approved, in: approvedIn):
            // Keys and focused typing land on whatever has focus: the same field means the same frame too.
            if elementID(of: action) == nil, isFocusAction(action), !closeFrames(current.frame, approved.frame) { return nil }
            return .some(current)
        default: return nil
        }
    }

    /// A key chord with ⌘ or ⌃: an app-level shortcut (new tab, next tab, a menu command), not a key for the
    /// focused element. The screenshot-reference check and the re-check after a slow decider compare the
    /// app only for it; after a confirmation `revalidate` stays strict for every key.
    static func isAppLevelChord(_ action: Action) -> Bool {
        guard case .key(let chord) = action else { return false }
        return chord.modifiers.contains(.cmd) || chord.modifiers.contains(.ctrl)
    }

    static func isFocusAction(_ action: Action) -> Bool {
        switch action {
        case .type(nil, _), .key: return true
        default: return false
        }
    }

    static func elementID(of action: Action) -> Int? {
        switch action {
        case .press(let id), .clickElement(let id): return id
        case .type(let id?, _): return id
        default: return nil
        }
    }

    static func focusedElement(in snapshot: UISnapshot) -> UIElement? {
        snapshot.elements.first { $0.focused }
    }

    /// The smallest-area element whose frame contains the point; the first one on a tie.
    static func hitTest(x: Int, y: Int, in snapshot: UISnapshot) -> UIElement? {
        hitTest(at: CGPoint(x: x, y: y), in: snapshot)
    }

    /// As `hitTest(x:y:in:)`, at a point.
    static func hitTest(at point: CGPoint, in snapshot: UISnapshot) -> UIElement? {
        var best: (element: UIElement, area: CGFloat)?
        for element in snapshot.elements where element.frame.contains(point) {
            let area = element.frame.width * element.frame.height
            if best == nil || area < best!.area { best = (element, area) }
        }
        return best?.element
    }

    /// Same role, label, secure flag and enabled state. The value is not compared here (a text field's
    /// value changes as the user types); after a confirmation the gate re-evaluates the refreshed target,
    /// value included.
    static func sameIdentity(_ lhs: UIElement, _ rhs: UIElement) -> Bool {
        lhs.role == rhs.role && lhs.label == rhs.label && lhs.secure == rhs.secure && lhs.enabled == rhs.enabled
    }

    /// `sameIdentity`, and when role + label are not unique in either table (a list of "Rispondi" rows that
    /// may have reordered) the frame too, within `frameTolerance`. A unique role + label may move.
    static func sameIdentity(_ current: UIElement, in fresh: UISnapshot, as seen: UIElement, in reference: UISnapshot) -> Bool {
        guard sameIdentity(current, seen) else { return false }
        guard isShared(seen, in: reference) || isShared(current, in: fresh) else { return true }
        return closeFrames(current.frame, seen.frame)
    }

    /// How far an element's origin and size may move and still be "the same" (a layout still settling).
    static let frameTolerance: CGFloat = 8

    /// Origin and size each within `frameTolerance`.
    static func closeFrames(_ old: CGRect, _ new: CGRect) -> Bool {
        let tolerance = frameTolerance
        return abs(old.origin.x - new.origin.x) <= tolerance && abs(old.origin.y - new.origin.y) <= tolerance
            && abs(old.size.width - new.size.width) <= tolerance && abs(old.size.height - new.size.height) <= tolerance
    }

    /// How far a control under a clicked point may move between the approval and the click and still be
    /// "the same" (origin only, as the platform's own check at the click): web pages shift while they load.
    static let pointFrameTolerance: CGFloat = 40

    /// What is under an approved `click x y` now is what was approved: the same control (role, label, secure
    /// and enabled state, origin within `pointFrameTolerance`), or nothing identifiable (`ClickTarget`) both
    /// before and after, whatever plain container holds the point. A control that appeared, disappeared or
    /// was replaced by another one is a change.
    static func samePointTarget(approved: UIElement?, current: UIElement?) -> Bool {
        let before = approved.flatMap { ClickTarget.identifies($0) ? $0 : nil }
        let after = current.flatMap { ClickTarget.identifies($0) ? $0 : nil }
        switch (before, after) {
        case (nil, nil):
            return true
        case let (before?, after?):
            return sameIdentity(after, before)
                && abs(after.frame.origin.x - before.frame.origin.x) <= pointFrameTolerance
                && abs(after.frame.origin.y - before.frame.origin.y) <= pointFrameTolerance
        default:
            return false
        }
    }

    /// Another element of `table` has the same role and label.
    private static func isShared(_ element: UIElement, in table: UISnapshot) -> Bool {
        table.elements.contains { $0.id != element.id && $0.role == element.role && $0.label == element.label }
    }
}
