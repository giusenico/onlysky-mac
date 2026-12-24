// The element under a point, read live (`SystemActor.liveElement(at:)`), and the rule a point click
// judged against it follows (`SystemActor.perform(_:snapshot:expectedAtPoint:)`). In a web page the
// table's smallest row at a point is often an unlabeled group or the web area, with real controls the
// table never listed under it: the gate judges the live element instead, and the click goes ahead
// only if that same element is still there.
import CoreGraphics
import Foundation
import OnlySkyContract

/// What the live hit-test found at a point.
enum LiveHit: Equatable, Sendable {
    /// The hit-test failed, or the element under the point could not be read, and what is on top there is not known to be the
    /// frontmost app's.
    case unavailable
    /// Something OnlySky must not read or act on: a process other than the frontmost app (an overlay,
    /// OnlySky's own windows), OnlySky itself in front, an unknown frontmost app, or an excluded app.
    case refused
    /// In the frontmost app, but only its window or application element, or nothing it describes: nothing identifiable.
    case bare
    case element(UIElement)
}

/// Reads the element under a point the way the table would show it, with the table's guards.
///
/// The reported element is the hit-test's own element or, when that is not a control (text, an image,
/// an inner group), its nearest control ancestor within `maxAncestors` levels, below the web area,
/// scroll area or window: the table never lists text inside a control as a row of its own. Role,
/// label, value, frame, flags and the secure flag are what a table row would show (`ElementText`
/// cleaning and clipping, the label rule of `ElementDescriber`, values only for value-bearing
/// controls); `id` is 0, never a table id. A secure field's value is never read, nor the value of
/// anything walked through. One hit-test plus a few attribute reads: no tree walk below the hit.
enum LiveElementReader {
    static let maxAncestors = 3
    /// The walk up to a control never crosses these.
    static let boundaries: Set<String> = ["AXApplication", "AXWindow", "AXWebArea", "AXScrollArea"]
    /// Hit only these: nothing identifiable.
    static let bareRoles: Set<String> = ["AXApplication", "AXWindow"]
    /// An app may be slow to answer (a big document) or not describe what it draws itself (a chat list): it is asked this many times…
    static let maxReads = 3
    /// …unless they already took this long.
    static let maxReadSeconds = 0.4

    /// `read`, asked again while it gives nothing. If it never does, but the window on top at the point is the frontmost app's, there is
    /// nothing identifiable there, as with a bare window: the click may go, for the gate judged it so.
    static func settled(
        read: () -> LiveHit, pause: () -> Void, now: () -> TimeInterval, frontAppIsOnTop: () -> Bool
    ) -> LiveHit {
        let start = now()
        var hit = read()
        for _ in 1..<maxReads where hit == .unavailable && now() - start < maxReadSeconds {
            pause()
            hit = read()
        }
        return hit == .unavailable && frontAppIsOnTop() ? .bare : hit
    }

    /// - Parameters:
    ///   - hit: the hit-test's element at `point`; nil when the hit-test failed.
    ///   - frontmost: the live (Accessibility) frontmost app; only its elements are read.
    ///   - excludedBundleIDs: normalized (`CaptureExclusion.normalize`).
    static func read<Node: AXNode>(
        hit: Node?,
        at point: CGPoint,
        pid: (Node) -> pid_t?,
        parent: (Node) -> Node?,
        frontmost: FrontmostApp?,
        ownPID: pid_t,
        excludedBundleIDs: Set<String>
    ) -> LiveHit {
        guard let hit, let hitPID = pid(hit) else { return .unavailable }
        guard let frontmost, hitPID == frontmost.pid, hitPID != ownPID,
              !CaptureExclusion.isExcluded(bundleID: frontmost.bundleID, by: excludedBundleIDs) else { return .refused }
        guard var info = hit.readInfo() else { return .unavailable }
        if bareRoles.contains(info.role) { return .bare }

        var node = hit
        if !isControl(info) {
            var current = hit
            for _ in 0..<maxAncestors {
                guard let up = parent(current), let upInfo = up.readInfo(), !boundaries.contains(upInfo.role) else { break }
                if isControl(upInfo) {
                    node = up
                    info = upInfo
                    break
                }
                current = up
            }
        }

        // Known by its role and words even when it does not say where it is.
        let frame = ElementCollector.usableFrame(info.frame) ?? CGRect(x: point.x, y: point.y, width: 1, height: 1)
        let secure = ElementRoles.isSecure(role: info.role, subrole: info.subrole)
        var value: String?
        if !secure, ElementRoles.actionable.contains(info.role), ElementRoles.valueBearing.contains(info.role) {
            value = node.readValue().map { ElementText.clip($0, max: ElementText.maxValueLength) }
        }
        return .element(UIElement(
            id: 0,
            role: info.role,
            label: ElementDescriber.label(info, of: node),
            value: value,
            frame: frame,
            enabled: info.enabled,
            focused: info.focused,
            secure: secure
        ))
    }

    /// What the table treats as actionable (secure fields included).
    static func isControl<Node>(_ info: AXNodeInfo<Node>) -> Bool {
        ElementRoles.isSecure(role: info.role, subrole: info.subrole) || ElementRoles.actionable.contains(info.role)
    }
}

/// Whether a point click may go ahead, given what the gate judged at the point (`expected`, from
/// `liveElement(at:)`) and what the live hit-test finds now.
///
/// - With an expectation: the live element must match it: same role and label, frame origin within
///   `StaleTargetRule.maxShift` (40 pt), same secure flag (a secure field never matches a non-secure
///   expectation, nor the reverse).
/// - Without one (nothing identifiable was judged there): only nothing identifiable again (`bare`) or a
///   plain unlabeled container (`plainContainers`, empty label, not secure). A labelled control, text,
///   a field (labelled or not) or anything secure that appeared there is a change.
/// - Never: `refused` (another process, OnlySky, an excluded app) or `unavailable`.
enum PointExpectationRule {
    static let plainContainers: Set<String> = [
        "AXGroup", "AXWebArea", "AXScrollArea", "AXRow", "AXCell", "AXUnknown",
        "AXLayoutArea", "AXLayoutItem", "AXSplitGroup", "AXList", "AXTable", "AXOutline",
    ]

    static func allowsClick(live: LiveHit, expected: UIElement?) -> Bool { refusal(live: live, expected: expected) == nil }

    /// Why it may not go, in roles only (nil: it may).
    static func refusal(live: LiveHit, expected: UIElement?) -> String? {
        switch live {
        case .unavailable: return "unreadable"
        case .refused: return "other-app"
        case .bare: return expected.map { "\($0.role) -> nothing" }
        case .element(let element):
            guard let expected else { return isPlainContainer(element) ? nil : "nothing -> \(element.role)" }
            if matches(element, expected: expected) { return nil }
            if element.role != expected.role || element.secure != expected.secure { return "\(expected.role) -> \(element.role)" }
            return "\(element.role), \(element.label == expected.label ? "moved" : "other label")"
        }
    }

    static func matches(_ live: UIElement, expected: UIElement) -> Bool {
        guard live.secure == expected.secure else { return false }
        let observed = ObservedElement(role: live.role, label: live.label, frame: live.frame, secure: live.secure)
        return !StaleTargetRule.isStale(expected: expected, observed: observed)
    }

    static func isPlainContainer(_ element: UIElement) -> Bool {
        plainContainers.contains(element.role) && element.label.isEmpty && !element.secure
    }
}
