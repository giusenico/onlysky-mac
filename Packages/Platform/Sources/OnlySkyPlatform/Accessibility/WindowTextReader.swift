import Foundation
import OnlySkyContract

/// The text of a window as it is read, not as it is seen: what is scrolled out of view too.
public struct WindowText: Equatable, Sendable {
    /// One line for each piece of text, in the order of the page.
    public var text: String
    /// False when there was no time or no room for the rest.
    public var isComplete: Bool

    public init(text: String, isComplete: Bool) {
        self.text = text
        self.isComplete = isComplete
    }
}

/// Reads the whole text of the window in front, without scrolling it.
public protocol WindowTextReading: Sendable {
    /// nil when another app than `bundleID`, the one the caller has judged, is in front by now.
    func windowText(of bundleID: String, maxCharacters: Int) async throws -> WindowText?
}

/// Walks a window in the order of its tree. A page or a text area that gives its text in one read is not visited piece by
/// piece. An element's own label counts only when no text inside says it. Secure fields say nothing: neither their value
/// nor their children are read.
struct WindowTextCollector {
    func collect<Node: AXNode>(root: Node, maxCharacters: Int, deadline: TimeInterval, clock: @escaping () -> TimeInterval) -> WindowText {
        var walk = Walk(room: maxCharacters, deadline: deadline, clock: clock)
        guard let info = root.readInfo() else { return WindowText(text: "", isComplete: true) }
        for child in info.children { walk.visit(child, depth: 0) }
        // The title is all that an app shows of a window when it keeps its elements to itself: that is no text.
        let title = ElementText.clean(info.title ?? "")
        if walk.lines.allSatisfy({ $0 == title }) { walk.lines = [] }
        return WindowText(text: walk.lines.joined(separator: "\n"), isComplete: walk.isComplete)
    }

    /// The same for a window that is only looked at now and then (`AppWindowsReader`): with its title, and the site of its page.
    func collectWithPage<Node: AXNode>(root: Node, maxCharacters: Int, deadline: TimeInterval, clock: @escaping () -> TimeInterval) -> (text: WindowText, page: String?)? {
        guard let info = root.readInfo() else { return nil }
        var walk = Walk(room: maxCharacters, deadline: deadline, clock: clock)
        walk.wantsPage = true
        walk.add([ElementText.clean(info.title ?? "")])
        for child in info.children { walk.visit(child, depth: 0) }
        return (WindowText(text: walk.lines.joined(separator: "\n"), isComplete: walk.isComplete), walk.page)
    }

    private struct Walk {
        /// Characters still allowed, line breaks included.
        var room: Int
        let deadline: TimeInterval
        let clock: () -> TimeInterval
        var lines: [String] = []
        var isComplete = true
        /// The site of the first page there is, when it is wanted: it takes a call of its own.
        var wantsPage = false
        var page: String?

        /// Deeper than any window's tree: a tree that contains itself ends here.
        private static let maxDepth = 200

        mutating func visit<Node: AXNode>(_ node: Node, depth: Int) {
            guard isComplete else { return }
            guard clock() < deadline, depth < Self.maxDepth else { return isComplete = false }
            guard let info = node.readInfo(), !info.hidden, !ElementRoles.isSecure(role: info.role, subrole: info.subrole),
                  !ElementRoles.windowButtons.contains(info.subrole ?? ""), info.role != "AXScrollBar" else { return }
            let label = [info.title, info.descriptionText].lazy.map { ElementText.clean($0 ?? "") }.first { !$0.isEmpty } ?? ""
            switch info.role {
            case ElementRoles.staticText:
                let text = Self.lines(node.readValue())
                add(text.isEmpty ? [label] : text)
            case ElementRoles.webArea:
                if wantsPage, page == nil { page = node.readAttribute(.url).flatMap(ElementCollector.pageHost) }
                let text = Self.lines(node.readWholeText(maxCharacters: room + 1))
                if text.isEmpty { visitChildren(info, depth: depth) } else { add(text) }
            case _ where ElementRoles.textInputs.contains(info.role):
                let text = Self.lines(info.role == "AXTextArea" ? node.readWholeText(maxCharacters: room + 1) ?? node.readValue() : node.readValue())
                let name = label.isEmpty ? ElementText.clean(info.placeholder ?? "") : label
                add(text.isEmpty || name.isEmpty ? (text.isEmpty ? [name] : text) : ["\(name): \(text[0])"] + text.dropFirst())
            default:
                let before = lines.count
                visitChildren(info, depth: depth)
                if lines.count == before { add([label]) }
            }
        }

        private mutating func visitChildren<Node: AXNode>(_ info: AXNodeInfo<Node>, depth: Int) {
            for child in info.children where isComplete { visit(child, depth: depth + 1) }
        }

        mutating func add(_ texts: [String]) {
            for text in texts where !text.isEmpty && isComplete {
                let available = room - (lines.isEmpty ? 0 : 1)
                if text.count > available {
                    isComplete = false
                    if available > 0 { lines.append(String(text.prefix(available))) }
                    return
                }
                room = available - text.count
                lines.append(text)
            }
        }

        private static func lines(_ text: String?) -> [String] {
            (text ?? "").split(whereSeparator: \.isNewline).map { ElementText.clean(String($0)) }.filter { !$0.isEmpty }
        }
    }
}

/// The window in front, read whole. An app that keeps its elements to itself is asked for them (as `SnapshotBuilder` does) and
/// read again a moment later.
struct WindowTextReader<Environment: SnapshotEnvironment>: Sendable {
    /// Seconds for one read: a long page is worth more than the 150 ms of the element table.
    static var budget: TimeInterval { 2 }
    static var maxReads: Int { 3 }
    /// The first time an app is asked for its elements it has to make them all: Firefox takes about a second for a long page.
    static var maxReadsOnceAsked: Int { 7 }
    static var pauseMs: Int { 250 }

    let environment: Environment
    var treeRequests = ElementTreeRequests()
    var pause: @Sendable (Int) async -> Void = { try? await Task.sleep(for: .milliseconds($0)) }

    func read(of bundleID: String, maxCharacters: Int) async throws -> WindowText? {
        var maxReads = Self.maxReads
        var attempt = 0
        while true {
            attempt += 1
            let read = try await Self.offThread { try readOnce(of: bundleID, maxCharacters: maxCharacters) }
            guard case .window(let app, let text) = read else { return read == .noWindow ? WindowText(text: "", isComplete: true) : nil }
            guard text.text.isEmpty, attempt < maxReads, !Task.isCancelled else { return text }
            if treeRequests.claim(app) {
                environment.requestElementTree(of: app)
                maxReads = Self.maxReadsOnceAsked
            }
            await pause(Self.pauseMs)
        }
    }

    private enum Read: Equatable, Sendable {
        case window(FrontmostApp, WindowText)
        case noWindow
        case anotherApp
    }

    private func readOnce(of bundleID: String, maxCharacters: Int) throws -> Read {
        guard environment.isTrusted() else { throw PlatformError.permissionMissing(.accessibility) }
        guard let app = environment.frontmostApp() else { throw PlatformError.noFrontmostApplication }
        guard app.bundleID == bundleID else { return .anotherApp }
        let deadline = environment.uptime() + Self.budget
        guard let window = environment.focusedWindow(of: app, deadline: deadline) else { return .noWindow }
        return .window(app, WindowTextCollector().collect(root: window, maxCharacters: maxCharacters, deadline: deadline, clock: environment.uptime))
    }

    /// Accessibility calls block, here for up to two seconds: not on a thread that Swift's tasks share.
    private static func offThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result(catching: work)) }
        }
    }
}
