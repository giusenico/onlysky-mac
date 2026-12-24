import CoreGraphics
import Foundation
import OnlySkyContract

struct FrontmostApp: Equatable, Sendable {
    let name: String
    let bundleID: String
    let pid: pid_t
}

/// Identifies a snapshot, so the actor can find the Accessibility elements behind its `#N` ids.
struct SnapshotKey: Hashable, Sendable {
    let takenAt: Date
    let bundleID: String

    init(takenAt: Date, bundleID: String) {
        self.takenAt = takenAt
        self.bundleID = bundleID
    }

    init(_ snapshot: UISnapshot) {
        self.init(takenAt: snapshot.takenAt, bundleID: snapshot.bundleID)
    }
}

/// An element behind a snapshot id, with the area it was visible in (nil if unknown).
struct RegisteredElement<Node> {
    let node: Node
    let clip: CGRect?
}

/// What the actor needs to act on a snapshot: the process it describes and its elements by id.
struct SnapshotRecord<Node> {
    let pid: pid_t
    let elements: [Int: RegisteredElement<Node>]
}

/// The system services `SnapshotBuilder` needs, faked in tests.
protocol SnapshotEnvironment: Sendable {
    associatedtype Node: AXNode
    func isTrusted() -> Bool
    func frontmostApp() -> FrontmostApp?
    /// The focused window (or main window) of `app`; nil when the app exposes none.
    func focusedWindow(of app: FrontmostApp, deadline: TimeInterval) -> Node?
    func now() -> Date
    /// Monotonic seconds, the clock of `deadline`.
    func uptime() -> TimeInterval
    func register(_ record: SnapshotRecord<Node>, for key: SnapshotKey)
    /// Asks `app` to expose its element tree to Accessibility. It appears a while later, if at all.
    func requestElementTree(of app: FrontmostApp)
}

/// Which apps have been asked for their element tree. Electron apps (VS Code, Claude, Slack, Discord, …) build
/// one only once an assistive app asks; asking has a cost for the app, so each process is asked once.
/// Never asked: excluded apps (matched as everywhere, helpers included), apps without a bundle ID, which
/// cannot be told from an excluded one, and OnlySky itself.
final class ElementTreeRequests: @unchecked Sendable {
    private struct Process: Hashable {
        let pid: pid_t
        let bundleID: String
    }

    private let excludedBundleIDs: Set<String>
    private let lock = NSLock()
    private var asked = Set<Process>()

    init(excludedBundleIDs: Set<String> = []) {
        self.excludedBundleIDs = CaptureExclusion.normalize(excludedBundleIDs)
    }

    /// True the first time for a process that may be asked: the caller then asks it.
    func claim(_ app: FrontmostApp) -> Bool {
        guard !app.bundleID.isEmpty, app.pid != ProcessInfo.processInfo.processIdentifier,
              !CaptureExclusion.isExcluded(bundleID: app.bundleID, by: excludedBundleIDs) else { return false }
        return lock.withLock { asked.insert(Process(pid: app.pid, bundleID: app.bundleID)).inserted }
    }
}

/// `UIReading` logic: frontmost app → focused window → element table within the time budget. When the window
/// shows nothing of the app's own, the app is asked for its element tree and the table returned as it is:
/// the caller reads again.
struct SnapshotBuilder<Environment: SnapshotEnvironment>: Sendable {
    static var defaultBudget: TimeInterval { 0.150 }

    let environment: Environment
    let budget: TimeInterval
    let collector: ElementCollector
    let treeRequests: ElementTreeRequests

    init(
        environment: Environment,
        budget: TimeInterval = SnapshotBuilder.defaultBudget,
        collector: ElementCollector = ElementCollector(),
        treeRequests: ElementTreeRequests = ElementTreeRequests()
    ) {
        self.environment = environment
        self.budget = budget
        self.collector = collector
        self.treeRequests = treeRequests
    }

    func snapshot(maxElements: Int) throws -> UISnapshot {
        // The budget covers the whole snapshot, the frontmost-app read included.
        let deadline = environment.uptime() + budget
        guard environment.isTrusted() else { throw PlatformError.permissionMissing(.accessibility) }
        guard let app = environment.frontmostApp() else { throw PlatformError.noFrontmostApplication }

        var elements: [CollectedElement<Environment.Node>] = []
        var windowTitle: String?
        var pageHost: String?
        var choosesFile = false
        // Without a window there is nothing to ask for: the app may still be launching, and lose the request.
        var lacksTree = false
        if maxElements > 0, let window = environment.focusedWindow(of: app, deadline: deadline) {
            let result = collector.collect(root: window, maxElements: maxElements, deadline: deadline, clock: environment.uptime)
            elements = result.elements
            windowTitle = result.rootTitle
            pageHost = result.pageHost
            choosesFile = result.choosesFile
            lacksTree = !result.hasAppContent
        }

        let snapshot = UISnapshot(
            appName: ElementText.clip(app.name, max: ElementText.maxLabelLength),
            bundleID: app.bundleID,
            windowTitle: windowTitle,
            elements: elements.map(\.element),
            takenAt: environment.now(),
            pageHost: pageHost,
            choosesFile: choosesFile
        )
        // Registered even when empty: the actor checks the pid before keys, scrolls and clicks.
        let registered = elements.map { collected in
            (collected.element.id, RegisteredElement(node: collected.node, clip: collected.clip.isInfinite ? nil : collected.clip))
        }
        let record = SnapshotRecord(pid: app.pid, elements: Dictionary(registered, uniquingKeysWith: { first, _ in first }))
        environment.register(record, for: SnapshotKey(snapshot))
        if lacksTree, treeRequests.claim(app) { environment.requestElementTree(of: app) }
        return snapshot
    }
}

/// What the registry knows of a snapshot.
enum SnapshotRetention: Equatable, Sendable {
    /// Its elements are still held.
    case retained
    /// It was held and pushed out by newer snapshots: acting on it must answer `.staleTarget`.
    case evicted
    /// Never stored here (or evicted so long ago that it was forgotten).
    case unknown
}

/// Process-wide memory of the Accessibility nodes behind the last few snapshots, plus the keys of the
/// last `evictedMemory` snapshots pushed out, so an action on an evicted snapshot is recognised.
final class ElementRegistry<Node>: @unchecked Sendable {
    static var defaultEvictedMemory: Int { 64 }

    let capacity: Int
    let evictedMemory: Int
    private let lock = NSLock()
    private var entries: [(key: SnapshotKey, record: SnapshotRecord<Node>)] = []
    private var evicted: [SnapshotKey] = []

    init(capacity: Int = SystemActor.retainedSnapshotCount, evictedMemory: Int = ElementRegistry.defaultEvictedMemory) {
        self.capacity = capacity
        self.evictedMemory = evictedMemory
    }

    func store(_ record: SnapshotRecord<Node>, for key: SnapshotKey) {
        lock.withLock {
            entries.removeAll { $0.key == key }
            evicted.removeAll { $0 == key }
            entries.append((key, record))
            if entries.count > capacity {
                let dropped = entries.prefix(entries.count - capacity).map(\.key)
                entries.removeFirst(dropped.count)
                evicted.append(contentsOf: dropped)
                if evicted.count > evictedMemory { evicted.removeFirst(evicted.count - evictedMemory) }
            }
        }
    }

    func retention(of key: SnapshotKey) -> SnapshotRetention {
        lock.withLock {
            if entries.contains(where: { $0.key == key }) { return .retained }
            return evicted.contains(key) ? .evicted : .unknown
        }
    }

    func record(for key: SnapshotKey) -> SnapshotRecord<Node>? {
        lock.withLock { entries.last { $0.key == key }?.record }
    }
}
