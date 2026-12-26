import AppKit
import ApplicationServices
import Foundation
import OnlySkyContract

/// `UIReading` via Accessibility: the numbered element table of the frontmost app's focused window,
/// breadth first, within a 150 ms budget (whatever was collected by then is returned).
///
/// Throws `PlatformError.permissionMissing(.accessibility)` when the process is not trusted (checked
/// with `AXIsProcessTrusted`, which never prompts). An app without an Accessibility window yields a
/// snapshot with no elements.
///
/// Electron apps (VS Code, Claude, Slack, Discord, …) show only their window's buttons until an assistive app
/// asks for the rest: a reader that finds a window like that asks, once per process (`AXManualAccessibility`,
/// at most 100 ms), and returns what there is. The elements appear a moment later: read again.
public struct AXUIReader: UIReading, WindowTextReading, EveryControlReading {
    private let builder: SnapshotBuilder<SystemSnapshotEnvironment>
    private let everyControl: SnapshotBuilder<SystemSnapshotEnvironment>
    private let textReader: WindowTextReader<SystemSnapshotEnvironment>
    /// Normalized, as `CaptureExclusion` compares them.
    let excludedBundleIDs: Set<String>

    /// `excludedBundleIDs`: apps never asked for their elements (matching as `SystemActor`: case-insensitive,
    /// helpers included). They are still read like any other app: refusing their table is the session's policy.
    public init(excludedBundleIDs: Set<String> = []) {
        self.init(budget: SnapshotBuilder<SystemSnapshotEnvironment>.defaultBudget, excludedBundleIDs: excludedBundleIDs)
    }

    /// `budget`: seconds allowed for one snapshot (the request for the elements comes on top, once per app).
    public init(budget: TimeInterval, excludedBundleIDs: Set<String> = []) {
        SystemAccessibility.configure()
        self.excludedBundleIDs = CaptureExclusion.normalize(excludedBundleIDs)
        let treeRequests = ElementTreeRequests(excludedBundleIDs: excludedBundleIDs)
        builder = SnapshotBuilder(environment: SystemSnapshotEnvironment(), budget: budget, treeRequests: treeRequests)
        everyControl = SnapshotBuilder(
            environment: SystemSnapshotEnvironment(), budget: budget * 2, collector: ElementCollector(keepsUnnamed: true), treeRequests: treeRequests
        )
        textReader = WindowTextReader(environment: SystemSnapshotEnvironment(allRows: true), treeRequests: treeRequests)
    }

    public func snapshot(maxElements: Int) async throws -> UISnapshot {
        try builder.snapshot(maxElements: maxElements)
    }

    public func everyControl(maxElements: Int) async throws -> UISnapshot {
        try everyControl.snapshot(maxElements: maxElements)
    }

    public func windowText(of bundleID: String, maxCharacters: Int) async throws -> WindowText? {
        try await textReader.read(of: bundleID, maxCharacters: maxCharacters)
    }
}

/// The table as `UIReading` gives it, with the controls that have no name besides (their label is empty): nobody can ask for those by voice
/// but by a number on them. No model reads it, so it may be longer, and it is given twice the time.
public protocol EveryControlReading: Sendable {
    func everyControl(maxElements: Int) async throws -> UISnapshot
}

/// The AX nodes behind recent snapshots, shared by `AXUIReader` and `SystemActor` (both have
/// argument-less public initializers, so the link between them is process-wide).
enum SharedElementRegistry {
    static let shared = ElementRegistry<SystemAXNode>(capacity: SystemActor.retainedSnapshotCount)
}

struct SystemSnapshotEnvironment: SnapshotEnvironment {
    /// Lists give all their rows, not only the visible ones.
    var allRows = false

    func isTrusted() -> Bool { AXIsProcessTrusted() }

    /// Live from Accessibility (the pid the actor later compares against), NSWorkspace as a fallback:
    /// a table is still useful, while the actor's own check accepts only the live value.
    func frontmostApp() -> FrontmostApp? {
        FrontmostReader.system.forSnapshot()
    }

    /// Focused, else main, else first window. The lookups share the snapshot deadline: each call's
    /// timeout is at most what is left of it (and 100 ms), so together they never exceed the budget.
    func focusedWindow(of app: FrontmostApp, deadline: TimeInterval) -> SystemAXNode? {
        let budget = AXBudget(deadline: deadline)
        let application = SystemAXNode(AXUIElementCreateApplication(app.pid), budget: budget)
        func read(_ attribute: String) -> AnyObject? {
            let remaining = budget.remaining
            guard remaining > 0 else { return nil }
            AXUIElementSetMessagingTimeout(application.element, Float(min(remaining, 0.1)))
            return application.copyAttribute(attribute)
        }
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let window = read(attribute), CFGetTypeID(window) == AXUIElementGetTypeID() {
                return SystemAXNode(window as! AXUIElement, budget: budget, allRows: allRows)
            }
        }
        if let windows = read(kAXWindowsAttribute).map(SystemAXNode.elements), let first = windows.first {
            return SystemAXNode(first, budget: budget, allRows: allRows)
        }
        return nil
    }

    func now() -> Date { Date() }

    func uptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    func register(_ record: SnapshotRecord<SystemAXNode>, for key: SnapshotKey) {
        let detached = record.elements.mapValues { RegisteredElement(node: $0.node.detached(), clip: $0.clip) }
        SharedElementRegistry.shared.store(SnapshotRecord(pid: record.pid, elements: detached), for: key)
    }

    func requestElementTree(of app: FrontmostApp) {
        SystemAccessibility.requestElementTree(pid: app.pid)
    }
}
