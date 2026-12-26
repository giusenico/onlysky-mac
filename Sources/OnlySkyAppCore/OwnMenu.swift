// OnlySkyAppCore — whether the panel under OnlySky's icon, or the field in a window of its own, is in use, for Kit, from any thread: a task that
// the owner's hands suspended does not go on under it, and what is written there is for the task (Kit's `Session+HandsPause`).
import Foundation

public final class OwnMenu: @unchecked Sendable {
    /// What was written reaches Kit a moment after the menu has closed: until then (`handedOver`) it still counts as in use.
    public static let afterClosing: TimeInterval = 0.75

    private let clock: @Sendable () -> TimeInterval
    private let lock = NSLock()
    /// Two of them for a moment, when one opens over the other.
    private var open = 0
    private var closedAt: TimeInterval?

    public init(clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    public func opened() {
        lock.withLock { open += 1 }
    }

    public func closed() {
        let now = clock()
        lock.withLock {
            guard open > 0 else { return }
            open -= 1
            closedAt = now
        }
    }

    /// What was written there is Kit's now: what it asks for does not wait for a panel that has gone.
    public func handedOver() {
        lock.withLock { closedAt = nil }
    }

    public var isInUse: Bool {
        let now = clock()
        return lock.withLock { open > 0 || closedAt.map { now - $0 < Self.afterClosing } ?? false }
    }
}
