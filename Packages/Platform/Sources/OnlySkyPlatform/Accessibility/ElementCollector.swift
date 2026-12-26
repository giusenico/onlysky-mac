import CoreGraphics
import Foundation
import OnlySkyContract

struct CollectedElement<Node> {
    let element: UIElement
    let node: Node
    /// The area the element was visible in: window ∩ enclosing scroll areas (infinite if unknown).
    let clip: CGRect
}

struct CollectionResult<Node> {
    var elements: [CollectedElement<Node>]
    var rootTitle: String?
    var timedOut: Bool
    var visitedNodes: Int
    /// Whether some row is the app's own, not just the window's: its close, minimise and zoom buttons and its
    /// title are all that an app shows of a window when it keeps its element tree to itself.
    var hasAppContent = false
    /// `UISnapshot.pageHost`: of the first page met, the nearest to the window.
    var pageHost: String?
    /// `UISnapshot.choosesFile`.
    var choosesFile = false
}

/// Builds the numbered element table from an Accessibility tree.
///
/// Breadth-first from the focused window. Kept: actionable elements (buttons, fields, links, menu
/// items, checkboxes, tabs, cells, …) that have a label or are text inputs, and plain text. Text that
/// is the direct child of an actionable element is never a row of its own; an actionable element with
/// no label of its own is labelled by the texts of its direct children (see `ElementText`). Elements
/// outside the window (or scrolled out of a scroll area) are dropped and their subtrees are not
/// visited. Rows are sorted in reading order and numbered from 1; at most `maxElements` rows; when
/// `deadline` passes the rows collected so far are returned. Secure fields: `secure = true`,
/// `value = nil`, and neither their value nor their children are read. Besides the rows: the host of the page
/// shown and whether the window picks a file, each from an attribute that no text of the window can change.
struct ElementCollector {
    /// The `AXIdentifier` of the system's window that opens a file; the one that saves is `save-panel`.
    static let openPanel = "open-panel"

    var rowTolerance: Double = ReadingOrder.defaultTolerance
    /// Actionable elements with no label are listed too, with an empty one (`EveryControlReading`).
    var keepsUnnamed = false

    private struct QueueItem<Node> {
        let node: Node
        let clip: CGRect
        /// The direct parent is an actionable element (its texts belong to it).
        let insideActionable: Bool
        /// Already read while labelling the parent: not read twice.
        var info: AXNodeInfo<Node>? = nil
    }

    private struct Row<Node> {
        let node: Node
        let role: String
        let label: String
        let value: String?
        let frame: CGRect
        let enabled: Bool
        let focused: Bool
        let secure: Bool
        let clip: CGRect
        var subrole: String? = nil
    }

    func collect<Node: AXNode>(
        root: Node,
        maxElements: Int,
        deadline: TimeInterval?,
        clock: () -> TimeInterval
    ) -> CollectionResult<Node> {
        var result = CollectionResult<Node>(elements: [], rootTitle: nil, timedOut: false, visitedNodes: 0)
        func expired() -> Bool {
            guard let deadline else { return false }
            return clock() >= deadline
        }

        if expired() {
            result.timedOut = true
            return result
        }
        guard let rootInfo = root.readInfo() else { return result }
        result.visitedNodes = 1
        let title = ElementText.clip(rootInfo.title, max: ElementText.maxLabelLength)
        result.rootTitle = title.isEmpty ? nil : title
        result.choosesFile = root.readAttribute(.identifier) == Self.openPanel

        let rootClip = Self.usableFrame(rootInfo.frame) ?? .infinite
        var queue = rootInfo.children.map { QueueItem(node: $0, clip: rootClip, insideActionable: false) }
        var head = 0
        var rows: [Row<Node>] = []
        var hasMetPage = false

        while head < queue.count, rows.count < maxElements {
            if expired() {
                result.timedOut = true
                break
            }
            let item = queue[head]
            let isOnWindow = head < rootInfo.children.count
            head += 1
            guard let info = item.info ?? item.node.readInfo() else { continue }
            result.visitedNodes += 1
            // Hidden elements are not on screen, nor is anything inside them.
            if info.hidden { continue }
            // Directly on the window, where nothing of a page can be.
            if isOnWindow, ElementRoles.windows.contains(info.role), item.node.readAttribute(.identifier) == Self.openPanel {
                result.choosesFile = true
            }

            let isStaticText = info.role == ElementRoles.staticText
            // Text directly inside an actionable element belongs to it, never a row of its own.
            if isStaticText, item.insideActionable { continue }

            let frame = Self.usableFrame(info.frame)
            let visible = frame.map { Self.overlaps($0, item.clip) } ?? false
            // Off screen (outside the window or scrolled out): skip the element and its subtree.
            if frame != nil, !visible { continue }
            // Read at once: the rows or the time may end before the rest of the page.
            if info.role == ElementRoles.webArea, !hasMetPage {
                hasMetPage = true
                result.pageHost = item.node.readAttribute(.url).flatMap(Self.pageHost(of:))
            }

            if isStaticText {
                let text = ElementText.ownLabel(info, readValue: item.node.readValue)
                guard visible, !text.isEmpty, let frame else { continue }
                rows.append(Row(
                    node: item.node, role: info.role, label: text, value: nil, frame: frame,
                    enabled: info.enabled, focused: info.focused, secure: false, clip: item.clip
                ))
                continue
            }

            let secure = ElementRoles.isSecure(role: info.role, subrole: info.subrole)
            let actionable = secure || ElementRoles.actionable.contains(info.role)
            var children = info.children.map { (node: $0, info: AXNodeInfo<Node>?.none) }
            if actionable {
                var label = ElementText.ownLabel(info, readValue: { nil })
                if label.isEmpty, !secure {
                    let fromChildren = ElementText.childrenLabel(info.children)
                    label = fromChildren.label
                    children = fromChildren.otherChildren.map { (node: $0.node, info: $0.info) }
                }
                var value: String?
                if !secure, ElementRoles.valueBearing.contains(info.role) {
                    value = item.node.readValue().map { ElementText.clip($0, max: ElementText.maxValueLength) }
                }
                if visible, let frame, !label.isEmpty || secure || keepsUnnamed || ElementRoles.textInputs.contains(info.role) {
                    rows.append(Row(
                        node: item.node, role: info.role, label: label, value: value, frame: frame,
                        enabled: info.enabled, focused: info.focused, secure: secure, clip: item.clip, subrole: info.subrole
                    ))
                }
            }

            guard !ElementRoles.opaque.contains(info.role), !secure else { continue }
            var childClip = item.clip
            if ElementRoles.clipping.contains(info.role), let frame {
                childClip = item.clip.intersection(frame)
            }
            for child in children {
                queue.append(QueueItem(node: child.node, clip: childClip, insideActionable: actionable, info: child.info))
            }
        }

        result.hasAppContent = rows.contains { row in
            !ElementRoles.windowButtons.contains(row.subrole ?? "")
                && !(row.role == ElementRoles.staticText && row.label == title)
        }
        let order = ReadingOrder.sortedIndices(rows.map(\.frame), tolerance: rowTolerance)
        result.elements = order.enumerated().map { position, rowIndex in
            let row = rows[rowIndex]
            let element = UIElement(
                id: position + 1,
                role: row.role,
                label: row.label,
                value: row.secure ? nil : row.value,
                frame: row.frame,
                enabled: row.enabled,
                focused: row.focused,
                secure: row.secure
            )
            return CollectedElement(element: element, node: row.node, clip: row.clip)
        }
        return result
    }

    /// The host of a page on the web, lower-cased; nil for a file, a page of the browser's own, or no address at all.
    static func pageHost(of address: String) -> String? {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        return host
    }

    /// A frame worth considering: finite, with positive width and height.
    static func usableFrame(_ frame: CGRect?) -> CGRect? {
        guard let frame, !frame.isNull, !frame.isInfinite,
              frame.width > 0, frame.height > 0,
              frame.origin.x.isFinite, frame.origin.y.isFinite else { return nil }
        return frame
    }

    static func overlaps(_ frame: CGRect, _ clip: CGRect) -> Bool {
        let intersection = frame.intersection(clip)
        return !intersection.isNull && intersection.width > 0 && intersection.height > 0
    }
}

/// Reading order: rows by top edge (within `tolerance` points of the row's first element), each row
/// left to right; ties keep the original order.
enum ReadingOrder {
    static let defaultTolerance: Double = 8

    static func sortedIndices(_ frames: [CGRect], tolerance: Double = defaultTolerance) -> [Int] {
        let byTop = frames.indices.sorted { a, b in
            if frames[a].minY != frames[b].minY { return frames[a].minY < frames[b].minY }
            if frames[a].minX != frames[b].minX { return frames[a].minX < frames[b].minX }
            return a < b
        }
        var rows: [[Int]] = []
        var rowTop = -Double.infinity
        for index in byTop {
            if let last = rows.indices.last, frames[index].minY - rowTop <= tolerance {
                rows[last].append(index)
            } else {
                rows.append([index])
                rowTop = frames[index].minY
            }
        }
        return rows.flatMap { row in
            row.sorted { a, b in
                if frames[a].minX != frames[b].minX { return frames[a].minX < frames[b].minX }
                if frames[a].minY != frames[b].minY { return frames[a].minY < frames[b].minY }
                return a < b
            }
        }
    }
}

/// Re-reads one element the way the collector describes it (role, label, frame, secure), for
/// revalidation before acting. Nil (→ stale) when the element is gone, hidden or has no usable
/// frame. Secure fields: neither the value nor the children are read.
enum ElementDescriber {
    static func describe<Node: AXNode>(_ node: Node) -> ObservedElement? {
        guard let info = node.readInfo(), !info.hidden,
              let frame = ElementCollector.usableFrame(info.frame) else { return nil }
        let secure = ElementRoles.isSecure(role: info.role, subrole: info.subrole)
        return ObservedElement(role: info.role, label: label(info, of: node), frame: frame, secure: secure)
    }

    /// The label the table gives the element: its own, else (actionable, not secure) its direct texts.
    static func label<Node: AXNode>(_ info: AXNodeInfo<Node>, of node: Node) -> String {
        let secure = ElementRoles.isSecure(role: info.role, subrole: info.subrole)
        let label = ElementText.ownLabel(info, readValue: secure ? { nil } : node.readValue)
        if label.isEmpty, !secure, ElementRoles.actionable.contains(info.role) {
            return ElementText.childrenLabel(info.children).label
        }
        return label
    }
}

/// An element as re-read just before acting on it.
struct ObservedElement: Equatable {
    var role: String
    var label: String
    var frame: CGRect
    var secure: Bool
}

/// Before acting on `#N` the element is read again: a different role or label, or a frame whose
/// origin moved more than 40 pt, means the table no longer matches the screen.
enum StaleTargetRule {
    static let maxShift: Double = 40

    static func isStale(expected: UIElement, observed: ObservedElement?) -> Bool {
        guard let observed else { return true }
        guard observed.role == expected.role, observed.label == expected.label else { return true }
        let dx = observed.frame.minX - expected.frame.minX
        let dy = observed.frame.minY - expected.frame.minY
        return (dx * dx + dy * dy).squareRoot() > maxShift
    }
}
