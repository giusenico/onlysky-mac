// OnlySkyAppCore — whether OnlySky's own menu is in use, for Kit, from any thread: a task that the owner's hands suspended does not go on under
// it, and what is written there is for the task (Kit's `Session+HandsPause`).
import Foundation

public final class OwnMenu: @unchecked Sendable {
    /// What was written reaches Kit a moment after the menu has closed: until then it still counts as in use.
    public static let afterClosing: TimeInterval = 0.75

    private let clock: @Sendable () -> TimeInterval
    private let lock = NSLock()
    private var isOpen = false
    private var closedAt: TimeInterval?

    public init(clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    public func opened() {
        lock.withLock { isOpen = true }
    }

    public func closed() {
        let now = clock()
        lock.withLock {
            guard isOpen else { return }
            isOpen = false
            closedAt = now
        }
    }

    public var isInUse: Bool {
        let now = clock()
        return lock.withLock { isOpen || closedAt.map { now - $0 < Self.afterClosing } ?? false }
    }
}
