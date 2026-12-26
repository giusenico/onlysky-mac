// Which app was in front before this one, for «torna all'app di prima». Only what macOS says as an app comes to the front is kept, in memory:
// a few names, no window and no time.
import AppKit
import Foundation

public final class FrontAppHistory: @unchecked Sendable {
    public struct App: Equatable, Sendable {
        public let name: String
        public let bundleID: String

        public init(name: String, bundleID: String) { (self.name, self.bundleID) = (name, bundleID) }
    }

    private static let kept = 10

    private let lock = NSLock()
    /// The latest last.
    private var apps: [App] = []
    private var observer: (any NSObjectProtocol)?
    private let center: NotificationCenter
    private let isRunning: @Sendable (String) -> Bool

    /// From now until it is let go, beginning with the app in front.
    public convenience init() {
        let own = Bundle.main.bundleIdentifier
        self.init(
            center: NSWorkspace.shared.notificationCenter, inFront: NSWorkspace.shared.frontmostApplication.flatMap { Self.app($0, besides: own) },
            isRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty },
            app: { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication).flatMap { Self.app($0, besides: own) } }
        )
    }

    init(center: NotificationCenter, inFront: App?, isRunning: @escaping @Sendable (String) -> Bool, app: @escaping @Sendable (Notification) -> App?) {
        self.center = center
        self.isRunning = isRunning
        if let inFront { apps = [inFront] }
        observer = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak self] note in
            if let app = app(note) { self?.note(app) }
        }
    }

    deinit { observer.map(center.removeObserver) }

    /// The app that was in front before `current` and is still open. Nil: none is known.
    public func previous(to current: String) -> App? {
        lock.withLock { apps }.last { $0.bundleID.caseInsensitiveCompare(current) != .orderedSame && isRunning($0.bundleID) }
    }

    private func note(_ app: App) {
        lock.withLock {
            apps.removeAll { $0.bundleID == app.bundleID }
            apps.append(app)
            if apps.count > Self.kept { apps.removeFirst() }
        }
    }

    /// One with windows of its own: not OnlySky, not what macOS puts in front for a moment.
    private static func app(_ running: NSRunningApplication, besides own: String?) -> App? {
        guard running.activationPolicy == .regular, let bundleID = running.bundleIdentifier, bundleID != own, let name = running.localizedName else { return nil }
        return App(name: name, bundleID: bundleID)
    }
}
