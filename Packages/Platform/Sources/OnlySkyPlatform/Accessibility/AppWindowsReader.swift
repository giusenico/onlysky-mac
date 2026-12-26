import AppKit
import ApplicationServices
import Foundation

/// The text of one window of an app that need not be in front.
public struct AppWindowText: Equatable, Sendable {
    /// The same window has the same number at every look.
    public let window: Int
    /// The site a browser's window shows.
    public let page: String?
    /// Its title, then one line for each piece of text.
    public let text: String
    /// False when there was no time for the rest.
    public let isComplete: Bool
    /// No more windows than these are read, nor more than its end of a text this long: what is not in what was read may still be there.
    public static let maxWindows = 12
    public static let maxValue = 20_000

    public init(window: Int, page: String?, text: String, isComplete: Bool = true) {
        self.window = window
        self.page = page
        self.text = text
        self.isComplete = isComplete
    }
}

/// Looks at the windows of an app where they are: nothing is brought to the front, clicked or moved.
public protocol AppWindowsReading: Sendable {
    /// Nil when nothing can be said: the app does not run, or does not answer. No windows at all is an answer.
    func read(_ bundleID: String) async -> [AppWindowText]?
}

enum WindowState: Sendable { case there, gone, silent }

protocol AppWindowsEnvironment: Sendable {
    associatedtype Node: AXNode
    func pid(of bundleID: String) -> pid_t?
    /// Those the app lists now: a window on another desktop is not among them. Nil when it does not answer.
    func windows(of pid: pid_t, deadline: TimeInterval) -> [Node]?
    func isSame(_ a: Node, _ b: Node) -> Bool
    func state(of window: Node, deadline: TimeInterval) -> WindowState
    /// The same window, to be read until `deadline`.
    func renewed(_ window: Node, deadline: TimeInterval) -> Node
    func uptime() -> TimeInterval
    func requestElementTree(of app: FrontmostApp)
}

/// Windows once seen are remembered and read as long as they are there: one that goes to another desktop has not closed, and its text has
/// not gone away.
final class AppWindowsReader<Environment: AppWindowsEnvironment>: AppWindowsReading, @unchecked Sendable {
    private struct Seen {
        let number: Int
        let node: Environment.Node
    }

    /// Seconds for one look at all of them.
    private static var budget: TimeInterval { 1 }
    private static var maxCharacters: Int { 60_000 }

    private let environment: Environment
    private let treeRequests: ElementTreeRequests
    /// Accessibility calls block: not on a thread that Swift's tasks share, and one look at a time.
    private let queue = DispatchQueue(label: "local.onlysky.windows", qos: .utility)
    // On `queue` only.
    private var seen: [String: (pid: pid_t, windows: [Seen])] = [:]
    private var lastNumber = 0

    init(environment: Environment, treeRequests: ElementTreeRequests) {
        self.environment = environment
        self.treeRequests = treeRequests
    }

    func read(_ bundleID: String) async -> [AppWindowText]? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.readNow(bundleID)) }
        }
    }

    private func readNow(_ bundleID: String) -> [AppWindowText]? {
        let deadline = environment.uptime() + Self.budget
        guard let pid = environment.pid(of: bundleID), let listed = environment.windows(of: pid, deadline: deadline) else { return nil }
        var windows: [Seen] = []
        for window in seen[bundleID].flatMap({ $0.pid == pid ? $0.windows : nil }) ?? [] {
            if listed.contains(where: { environment.isSame($0, window.node) }) { windows.append(window); continue }
            switch environment.state(of: window.node, deadline: deadline) {
            case .there: windows.append(window)
            case .gone: break
            case .silent: return nil
            }
        }
        for node in listed where windows.count < AppWindowText.maxWindows && !windows.contains(where: { environment.isSame($0.node, node) }) {
            lastNumber += 1
            windows.append(Seen(number: lastNumber, node: node))
        }
        seen[bundleID] = (pid, windows)

        let texts = windows.map { window in
            let node = environment.renewed(window.node, deadline: deadline)
            guard environment.uptime() < deadline, let read = WindowTextCollector().collectWithPage(root: node, maxCharacters: Self.maxCharacters, deadline: deadline, clock: environment.uptime) else {
                return AppWindowText(window: window.number, page: nil, text: "", isComplete: false)
            }
            return AppWindowText(window: window.number, page: read.page, text: read.text.text, isComplete: read.text.isComplete)
        }
        // No more than the titles: the app may keep the rest to itself until it is asked.
        let app = FrontmostApp(name: "", bundleID: bundleID, pid: pid)
        if !texts.isEmpty, texts.allSatisfy({ !$0.text.contains("\n") }), treeRequests.claim(app) {
            environment.requestElementTree(of: app)
            return nil
        }
        return texts
    }
}

struct SystemAppWindows: AppWindowsEnvironment {
    func pid(of bundleID: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }?.processIdentifier
    }

    func windows(of pid: pid_t, deadline: TimeInterval) -> [SystemAXNode]? {
        guard AXIsProcessTrusted() else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, SystemAXNode.readTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success, let value else { return nil }
        return SystemAXNode.elements(value).map { SystemAXNode($0) }
    }

    func renewed(_ window: SystemAXNode, deadline: TimeInterval) -> SystemAXNode {
        // All the rows of a list: one scrolled out of view has not gone away. A Terminal's window can hold days of text.
        SystemAXNode(window.element, budget: AXBudget(deadline: deadline), allRows: true, tail: AppWindowText.maxValue)
    }

    func isSame(_ a: SystemAXNode, _ b: SystemAXNode) -> Bool { CFEqual(a.element, b.element) }

    func state(of window: SystemAXNode, deadline: TimeInterval) -> WindowState {
        AXUIElementSetMessagingTimeout(window.element, SystemAXNode.readTimeout)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window.element, kAXRoleAttribute as CFString, &value) {
        case .success: return .there
        case .invalidUIElement: return .gone
        default: return .silent
        }
    }

    func uptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    func requestElementTree(of app: FrontmostApp) { SystemAccessibility.requestElementTree(pid: app.pid) }
}

public enum AppWindows {
    /// `excludedBundleIDs`: apps never asked for what they do not show by themselves. Refusing to look at them is the session's policy.
    public static func reader(excludedBundleIDs: Set<String> = []) -> any AppWindowsReading {
        SystemAccessibility.configure()
        return AppWindowsReader(environment: SystemAppWindows(), treeRequests: ElementTreeRequests(excludedBundleIDs: excludedBundleIDs))
    }
}
