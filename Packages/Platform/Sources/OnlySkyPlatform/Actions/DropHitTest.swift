// What lies under a drop point, in whatever app is on top there. A drag starts in the app in front, but may end on another app's
// window, or on the Dock: the gate has to know which, and it must still be that one right before the release.
import CoreGraphics
import Foundation
import OnlySkyContract

/// Whose window a drag or a stroke would end on (`SystemActor.dropPlace(at:)`).
public enum DropPlace: Equatable, Sendable {
    /// The app in front, which `liveElement(at:)` reads; or nobody says whose it is.
    case inFront
    /// OnlySky's own window, an excluded app, the lock screen, a notification: nothing is dropped there.
    case refused
    case otherApp(DropSpot)
}

/// The place a drag or a stroke may end on, in another app than the one in front.
public struct DropSpot: Equatable, Sendable {
    public let appName: String
    public let bundleID: String
    public let pid: pid_t
    /// As `liveElement(at:)` gives it; nil: nothing identifiable.
    public let element: UIElement?
    /// What holds the element, nearest first, and the title of the window last.
    public let containerLabels: [String]
    public let windowTitle: String?
    public let windowFrame: CGRect?

    public init(
        appName: String, bundleID: String, pid: pid_t, element: UIElement?, containerLabels: [String] = [], windowTitle: String? = nil,
        windowFrame: CGRect? = nil
    ) {
        self.appName = appName
        self.bundleID = bundleID
        self.pid = pid
        self.element = element
        self.containerLabels = containerLabels
        self.windowTitle = windowTitle
        self.windowFrame = windowFrame
    }
}

enum DropHit: Equatable, Sendable {
    /// The app in front, which was to be left out: nothing was read.
    case inFront
    /// Nobody says whose it is.
    case unavailable
    /// OnlySky's own window, an excluded app, or a process that is no app one works in: the lock screen, a notification, a helper.
    case refused
    case spot(DropSpot)
}

enum DropReader {
    /// What holds the element is looked for this far up, below its window.
    static let maxContainers = 4
    static let dockBundleID = "com.apple.dock"

    /// - Parameters:
    ///   - top: the window on top at the point, for an app that does not describe itself.
    ///   - app: the app behind a process; nil for what is not one.
    ///   - live: what is at the point in that app, read as in the app in front.
    ///   - front: the app in front, when only another one is of interest.
    static func read<Node: AXNode>(
        hit: Node?, top: ListedWindow?, pid: (Node) -> pid_t?, parent: (Node) -> Node?, window: (Node) -> Node?,
        app: (pid_t) -> FrontmostApp?, live: (FrontmostApp) -> LiveHit, besides front: pid_t? = nil, ownPID: pid_t, excludedBundleIDs: Set<String>
    ) -> DropHit {
        guard let owner = hit.flatMap(pid) ?? top?.ownerPID else { return .unavailable }
        if owner == front { return .inFront }
        guard owner != ownPID, let app = app(owner), !CaptureExclusion.isExcluded(bundleID: app.bundleID, by: excludedBundleIDs) else { return .refused }
        let element: UIElement?
        switch live(app) {
        case .unavailable: return .unavailable
        case .refused: return .refused
        case .bare: element = nil
        case .element(let found): element = found
        }
        let title = hit.flatMap(window).flatMap(label)
        return .spot(DropSpot(
            appName: ElementText.clip(app.name, max: ElementText.maxLabelLength), bundleID: app.bundleID, pid: owner, element: element,
            containerLabels: (hit.map { containers(of: $0, besides: element, parent: parent) } ?? []) + [title].compactMap(\.self),
            windowTitle: title, windowFrame: top?.ownerPID == owner ? top?.frame : nil
        ))
    }

    private static func containers<Node: AXNode>(of hit: Node, besides element: UIElement?, parent: (Node) -> Node?) -> [String] {
        var labels: [String] = []
        var current: Node? = hit
        for _ in 0...maxContainers {
            guard let node = current, let info = node.readInfo(), !LiveElementReader.bareRoles.contains(info.role) else { break }
            if let label = label(node), label != element?.label, label != labels.last { labels.append(label) }
            current = parent(node)
        }
        return labels
    }

    private static func label<Node: AXNode>(_ node: Node) -> String? {
        guard let info = node.readInfo() else { return nil }
        let label = ElementDescriber.label(info, of: node)
        return label.isEmpty ? nil : label
    }
}

/// Whether the drop may still go where the gate judged it would.
enum DropRule {
    /// Why it may not, in fixed words and roles only (nil: it may). `anywhereInWindow`: the app and the window are enough, for a page
    /// that shows where to drop only while something is being dragged over it.
    static func refusal(live: DropHit, expected: DropSpot, anywhereInWindow: Bool = false) -> String? {
        switch live {
        case .unavailable: return "unreadable"
        case .refused, .inFront: return "other-app"
        case .spot(let spot):
            guard spot.pid == expected.pid, spot.bundleID == expected.bundleID else { return "other-app" }
            guard spot.windowTitle == expected.windowTitle, isSameWindow(spot.windowFrame, expected.windowFrame) else { return "other window" }
            if anywhereInWindow { return spot.element?.secure == true ? "secure field" : nil }
            return PointExpectationRule.refusal(live: spot.element.map(LiveHit.element) ?? .bare, expected: expected.element)
        }
    }

    private static func isSameWindow(_ now: CGRect?, _ judged: CGRect?) -> Bool {
        guard let now, let judged else { return true }
        return abs(now.minX - judged.minX) <= StaleTargetRule.maxShift && abs(now.minY - judged.minY) <= StaleTargetRule.maxShift
    }
}
