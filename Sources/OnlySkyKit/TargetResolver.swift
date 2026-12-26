// OnlySkyKit — which element an action acts on, as the safety gate must see it:
// - `press #N` / `click #N` / `type #N …`: element N of the table the action is performed against;
// - `type "…"` without an element, every `key …` and a held key: the focused element (nil if none);
// - `click x y`, a drag, a stroke (where it starts): the smallest element whose frame contains the point (nil if none).
import CoreGraphics
import Foundation
import OnlySkyContract

enum TargetResolution: Equatable {
    /// Go on with this gate target (nil when the action has none, or nothing is focused / hit).
    case target(UIElement?)
    /// `#N` is not in the table the model saw: the line is skipped, nothing is evaluated or performed.
    case missing(Int)
    /// What the model saw as `#N` is not there any more, or nothing says which of those that look like it it is, or the fresh table is of
    /// another app: treated as `staleTarget`.
    case stale(Int)
}

enum TargetResolver {
    /// - Parameters:
    ///   - snapshot: the table the action will be performed against (the freshest one).
    ///   - modelSnapshot: the table the model's `#N` ids refer to, when older than `snapshot`. The target may have another id now: `action(_:on:)`.
    ///   - last: what the reply pressed last. The same again («Avanti», three times) is meant for what comes then, whatever is written above it.
    static func resolve(_ action: Action, in snapshot: UISnapshot, modelSnapshot: UISnapshot?, last: UIElement? = nil) -> TargetResolution {
        if let id = elementID(of: action) {
            let reference = modelSnapshot ?? snapshot
            guard let seen = reference.element(id) else { return .missing(id) }
            guard let modelSnapshot, modelSnapshot != snapshot else { return .target(seen) }
            let isAgain = last.map { sameIdentity($0, seen) && closeFrames($0.frame, seen.frame) } ?? false
            guard snapshot.bundleID == modelSnapshot.bundleID, let current = control(seen, of: modelSnapshot, in: snapshot, isAgain: isAgain) else { return .stale(id) }
            return .target(current)
        }
        switch action {
        case .type(nil, _), .key, .holdKey:
            return .target(focusedElement(in: snapshot))
        case .clickPoint, .pointerClick, .drag, .stroke, .movePointer:
            // A coordinate action (a drag: its start): the smallest table element there.
            return .target(TurnRun.point(of: action).flatMap { hitTest(at: $0, in: snapshot) })
        default:
            return .target(nil)
        }
    }

    /// `action` on the control its `#N` is now.
    static func action(_ action: Action, on target: UIElement?) -> Action {
        guard let id = target?.id, elementID(of: action) != nil else { return action }
        switch action {
        case .press: return .press(id)
        case .clickElement: return .clickElement(id)
        case .type(_, let text): return .type(element: id, text: text)
        default: return action
        }
    }

    /// After a confirmation: the target recomputed in `fresh`, or nil if it is no longer the element the
    /// user approved in `approvedIn` (`control(_:of:in:)`: `#N` may be elsewhere, and have another id, by now; for actions without a
    /// target, still none). The caller gates it again.
    static func revalidate(_ action: Action, approved: UIElement?, approvedIn: UISnapshot, in fresh: UISnapshot) -> UIElement?? {
        // Keys and focused typing land on whatever has focus: another app or another window (a conversation
        // or a tab switched meanwhile, whose field has the same role, label and frame) is not what was judged.
        // UISnapshot carries no pid: the app is compared by bundle ID.
        if elementID(of: action) == nil, isFocusAction(action),
           fresh.bundleID != approvedIn.bundleID || fresh.windowTitle != approvedIn.windowTitle {
            return nil
        }
        if let id = elementID(of: action) {
            guard let approved else { return fresh.element(id) == nil ? .some(nil) : nil }
            return control(approved, of: approvedIn, in: fresh).map { .some($0) }
        }
        let current: UIElement?
        switch action {
        case .type(nil, _), .key, .holdKey: current = focusedElement(in: fresh)
        case .clickPoint, .pointerClick, .drag, .stroke, .movePointer: current = TurnRun.point(of: action).flatMap { hitTest(at: $0, in: fresh) }
        default: return .some(nil)
        }
        switch (approved, current) {
        case (nil, nil): return .some(nil)
        // Keys and focused typing land on whatever has focus: the same field means the same frame too. So does a point.
        case let (approved?, current?) where closeFrames(current.frame, approved.frame):
            return control(approved, of: approvedIn, in: fresh, candidate: current).map { .some($0) }
        default: return nil
        }
    }

    /// A key chord with ⌘ or ⌃: an app-level shortcut (new tab, next tab, a menu command), not a key for the
    /// focused element. The screenshot-reference check and the re-check after a slow decider compare the
    /// app only for it; after a confirmation `revalidate` stays strict for every key.
    static func isAppLevelChord(_ action: Action) -> Bool {
        switch action {
        case .key(let chord), .holdKey(let chord, _): return chord.modifiers.contains(.cmd) || chord.modifiers.contains(.ctrl)
        default: return false
        }
    }

    static func isFocusAction(_ action: Action) -> Bool {
        if SoundKey(action) != nil { return false }
        switch action {
        case .type(nil, _), .key, .holdKey: return true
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

    /// The control of `fresh` that `seen` of `reference` is now, wherever it is. One that no other shares its role and label with may move, if
    /// what is written above it is not about something else now. Of those that share them («Elimina» in every row of a list) what is written in the row decides (`ListRows`), and the place, within
    /// `frameTolerance`, only when nothing is. `candidate`: the one it has to be, which the caller found near enough.
    static func control(_ seen: UIElement, of reference: UISnapshot, in fresh: UISnapshot, candidate: UIElement? = nil, isAgain: Bool = false) -> UIElement? {
        guard let current = candidate ?? fresh.element(seen.id) else { return elsewhere(seen, of: reference, in: fresh) }
        let isSame = sameIdentity(current, seen)
        if isSame, !isShared(seen, in: reference), !isShared(current, in: fresh) {
            return !isAgain && ListRows.isAboutAnother(current, in: fresh, than: seen, in: reference) ? nil : current
        }
        // Most often nothing has moved.
        if isSame, current.id == seen.id, looksTheSame(reference, fresh) { return current }
        return elsewhere(seen, of: reference, in: fresh, candidate: candidate)
    }

    private static func elsewhere(_ seen: UIElement, of reference: UISnapshot, in fresh: UISnapshot, candidate: UIElement? = nil) -> UIElement? {
        guard isShared(seen, in: reference) || fresh.elements.count(where: { $0.role == seen.role && $0.label == seen.label }) > 1 else { return nil }
        let found = ListRows(fresh).findOrPlace(seen, drawnIn: ListRows(reference), candidate: candidate)
        return candidate == nil || candidate?.id == found?.id ? found : nil
    }

    /// The same elements in the same places, whatever they hold and whichever has the focus.
    static func looksTheSame(_ one: UISnapshot, _ other: UISnapshot) -> Bool {
        one.elements.count == other.elements.count && zip(one.elements, other.elements).allSatisfy { $0.frame == $1.frame && $0.role == $1.role && $0.label == $1.label }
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
    /// was replaced by another one is a change, and so is the same button of another row (`old`, `new`: the tables of then and now;
    /// nil when it is in another app, which has none).
    static func samePointTarget(approved: UIElement?, current: UIElement?, of old: UISnapshot?, in new: UISnapshot?) -> Bool {
        let before = approved.flatMap { ClickTarget.identifies($0) ? $0 : nil }
        let after = current.flatMap { ClickTarget.identifies($0) ? $0 : nil }
        switch (before, after) {
        case (nil, nil):
            return true
        case let (before?, after?):
            return sameIdentity(after, before)
                && abs(after.frame.origin.x - before.frame.origin.x) <= pointFrameTolerance
                && abs(after.frame.origin.y - before.frame.origin.y) <= pointFrameTolerance
                && isSameRow(after, in: new, as: before, in: old)
        default:
            return false
        }
    }

    /// Nothing written in the row of either says that they are of two rows. Either may be one the table leaves out (`liveElement`).
    private static func isSameRow(_ current: UIElement, in new: UISnapshot?, as approved: UIElement, in old: UISnapshot?) -> Bool {
        guard let old, let new, !looksTheSame(old, new) else { return true }
        if old.element(approved.id) == approved, new.element(current.id) == current {
            return control(approved, of: old, in: new, candidate: current) != nil
        }
        if isAlone(approved, in: old), isAlone(current, in: new) { return !ListRows.isAboutAnother(current, in: new, than: approved, in: old) }
        return !ListRows(new).isOtherRow(current, than: approved, unlistedIn: ListRows(old))
    }

    /// It has a name, and no other in `table` has it; `element` itself may be one the table leaves out.
    static func isAlone(_ element: UIElement, in table: UISnapshot) -> Bool {
        TurnRun.gateText(element.label) != nil && !table.elements.contains { $0.role == element.role && $0.label == element.label && !closeFrames($0.frame, element.frame) }
    }

    /// The same button, by its name, and what is written in its row says that it is another row's.
    static func isOtherRow(_ current: UIElement, in new: UISnapshot, than seen: UIElement, in old: UISnapshot) -> Bool {
        sameIdentity(current, seen) && !isSameRow(current, in: new, as: seen, in: old)
    }

    /// The same at a point where the tables show a control.
    static func isOtherRow(at point: CGPoint, _ old: UISnapshot, _ new: UISnapshot) -> Bool {
        guard let seen = hitTest(at: point, in: old), let current = hitTest(at: point, in: new), ClickTarget.identifies(seen) else { return false }
        return isOtherRow(current, in: new, than: seen, in: old)
    }

    /// Another element of `table` has the same role and label.
    private static func isShared(_ element: UIElement, in table: UISnapshot) -> Bool {
        table.elements.contains { $0.id != element.id && $0.role == element.role && $0.label == element.label }
    }
}
