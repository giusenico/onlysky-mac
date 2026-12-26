import CoreGraphics
import Foundation

/// A mouse button that OnlySky itself pressed.
public struct OwnPress: Equatable, Sendable {
    /// Global screen points, from the top left of the menu-bar screen.
    public var point: CGPoint
    /// `ProcessInfo.systemUptime`.
    public var at: TimeInterval

    public init(point: CGPoint, at: TimeInterval) {
        self.point = point
        self.at = at
    }
}

/// The last one. For OnlySky's icon in the menu bar: macOS hands a press on it over as an event made anew inside the app, with neither the
/// marker nor the source of the press behind it, so whether it was OnlySky's own can only be asked here.
public final class OwnPresses: @unchecked Sendable {
    public static let shared = OwnPresses()

    private let lock = NSLock()
    private var latest: OwnPress?

    public var last: OwnPress? { lock.withLock { latest } }

    /// Called just before `event` is posted.
    func note(_ event: CGEvent, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) else { return }
        lock.withLock { latest = OwnPress(point: event.location, at: now) }
    }
}
