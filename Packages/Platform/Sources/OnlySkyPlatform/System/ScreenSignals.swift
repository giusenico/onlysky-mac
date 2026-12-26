// OnlySkyPlatform — what says that the screen may show something else: another app came in front, another desktop, the display went off or
// came back, the Mac was locked or unlocked. It only says so: nothing is read, no permission asked.
import AppKit
import Foundation

public enum ScreenSignals {
    /// One word for each, from now until the stream is let go; those not read yet are one.
    public static func mayHaveChanged() -> AsyncStream<Void> {
        mayHaveChanged(workspace: NSWorkspace.shared.notificationCenter, distributed: DistributedNotificationCenter.default())
    }

    static func mayHaveChanged(workspace: NotificationCenter, distributed: NotificationCenter) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let ofWorkspace = [
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.sessionDidResignActiveNotification,
        ]
        let ofLock = ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"].map { Notification.Name($0) }
        let observer = SignalObserver(ofWorkspace.map { (workspace, $0) } + ofLock.map { (distributed, $0) }) { continuation.yield() }
        continuation.onTermination = { _ in observer.stop() }
        return stream
    }
}

/// Hears some notifications until it is stopped. Those between processes are asked for at once: by default macOS keeps them for an app
/// that is not the active one, as OnlySky never is.
final class SignalObserver: NSObject, @unchecked Sendable {
    private let told: @Sendable () -> Void
    private let centers: [NotificationCenter]

    init(_ signals: [(center: NotificationCenter, name: Notification.Name)], told: @escaping @Sendable () -> Void) {
        self.told = told
        centers = signals.map(\.center)
        super.init()
        for (center, name) in signals {
            if let distributed = center as? DistributedNotificationCenter {
                distributed.addObserver(self, selector: #selector(heard), name: name, object: nil, suspensionBehavior: .deliverImmediately)
            } else {
                center.addObserver(self, selector: #selector(heard), name: name, object: nil)
            }
        }
    }

    func stop() { centers.forEach { $0.removeObserver(self) } }

    @objc private func heard(_ notification: Notification) { told() }
}
