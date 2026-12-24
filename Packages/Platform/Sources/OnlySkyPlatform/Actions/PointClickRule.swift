import CoreGraphics
import Foundation
import OnlySkyContract

/// One element found by the `click x y` hit-test: the hit element or one of its ancestors.
struct HitElement: Equatable, Sendable {
    var role: String
    /// As the table would label it (`ElementDescriber.label`).
    var label: String
    /// Supports AXPress.
    var pressable: Bool
}

/// Where the hit element lies relative to the judged row's Accessibility element.
enum RowRelation: Equatable, Sendable {
    /// The row's element or inside it. `below`: the hit element first, then its ancestors up to the
    /// row, the row excluded; empty when the hit element is the row itself.
    case inside(below: [HitElement])
    /// Anything else (or no judged row, or the walk up did not reach the row within its bound).
    case outside
}

/// What the topmost element at the click point is, read right before the button goes down.
struct PointHit: Equatable, Sendable {
    var pid: pid_t
    var relation: RowRelation
}

/// The snapshot row the session judged `click x y` against, as it was in the table.
struct JudgedRow: Equatable, Sendable {
    var role: String
    var label: String
}

/// Whether `click x y` may press the button .
///
/// The session judges a point click against the snapshot row containing the point, but between that
/// judgement and the click a hover can reveal controls (a row's trash or flag icon), a labeled cell
/// can hold unlabeled controls the table never listed, and another app's window can lie over the
/// point. So, right before mouse-down, the topmost element at the point must:
/// (a) belong to the snapshot's process;
/// (b) be the judged row's element or inside it, and neither the hit element nor any ancestor below
///     the row may be another control — a leaf-control role, or AXPress — unless its label is the
///     row's (non-empty) label. This holds inside leaf rows too: a link card can wrap a delete
///     button, a tab its close button, a rich-text area a × button, and a snapshot cut short by the
///     row cap or the deadline can leave a big leaf as the judged row while the real target, a
///     smaller control, never made the table. Not controls: pressable static text or images whose
///     label is part of the row's label (web content inherits AXPress from the enclosing link or a
///     row's click handler), and the text inside a text input (its content, not its label);
/// (c) with no judged row (the session asked the user), only (a) applies.
/// A failed hit-test, or an unknown expected process, refuses.
enum PointClickRule {
    /// Controls whose whole subtree is the same control.
    static let leafControls: Set<String> = Set([
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuBarItem",
        "AXPopUpButton", "AXMenuButton", "AXTab", "AXSlider", "AXDisclosureTriangle",
    ]).union(ElementRoles.textInputs)

    /// The row Kit judges `click x y` against: the smallest-area element whose frame contains the
    /// point, the first one on a tie (same as Kit's `TargetResolver.hitTest`).
    static func judgedRow(at point: CGPoint, in snapshot: UISnapshot) -> UIElement? {
        var best: (element: UIElement, area: CGFloat)?
        for element in snapshot.elements where element.frame.contains(point) {
            let area = element.frame.width * element.frame.height
            if best == nil || area < best!.area { best = (element, area) }
        }
        return best?.element
    }

    static func allowsClick(hit: PointHit?, row: JudgedRow?, expectedPID: pid_t?) -> Bool {
        guard let hit, let expectedPID, hit.pid == expectedPID else { return false }
        guard let row else { return true }
        guard case .inside(let below) = hit.relation else { return false }
        return below.allSatisfy { !isOtherControl($0, in: row) }
    }

    /// A control that is not the row: a different action than the one the session judged.
    private static func isOtherControl(_ element: HitElement, in row: JudgedRow) -> Bool {
        if element.role == ElementRoles.staticText, ElementRoles.textInputs.contains(row.role) { return false }
        if element.role == ElementRoles.staticText || element.role == "AXImage" {
            return element.pressable && !containsWords(row.label, element.label)
        }
        guard leafControls.contains(element.role) || element.pressable else { return false }
        return row.label.isEmpty || element.label != row.label
    }

    /// `part` appears in `whole` as whole space-separated words (row labels join their texts with spaces).
    private static func containsWords(_ whole: String, _ part: String) -> Bool {
        guard !part.isEmpty else { return false }
        return " \(whole) ".contains(" \(part) ")
    }
}

/// Walks up from the hit element to the judged row, describing every element below the row.
enum RowPath {
    /// Nil when an element below the row cannot be read (treated as a failed hit-test).
    static func relation<Element>(
        of element: Element,
        to row: Element,
        maxLevels: Int = TargetAncestry.maxLevels,
        parent: (Element) -> Element?,
        same: (Element, Element) -> Bool,
        describe: (Element) -> HitElement?
    ) -> RowRelation? {
        var below: [HitElement] = []
        var current = element
        for level in 0...max(maxLevels, 0) {
            if same(current, row) { return .inside(below: below) }
            guard level < maxLevels else { break }
            guard let described = describe(current) else { return nil }
            below.append(described)
            guard let next = parent(current) else { break }
            current = next
        }
        return .outside
    }
}
