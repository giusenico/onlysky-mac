// OnlySkyAppCore — the clock of the view models. Timers (ring 400 ms, approval 30 s, bar linger,
// permission polling, rebuild debounce) go through `Scheduling`, so tests drive time by hand.
import Foundation

@MainActor
public protocol Scheduling: AnyObject {
    var now: Date { get }
    /// Runs `action` on the main actor after `delay` seconds, unless the returned work is cancelled first.
    @discardableResult
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> ScheduledWork
}

/// A scheduled action that can be cancelled (idempotent).
@MainActor
public final class ScheduledWork {
    private var onCancel: (@MainActor () -> Void)?

    public init(onCancel: @escaping @MainActor () -> Void) {
        self.onCancel = onCancel
    }

    public func cancel() {
        let cancel = onCancel
        onCancel = nil
        cancel?()
    }
}

/// The real clock: a main-actor task that sleeps, then runs the action unless cancelled.
@MainActor
public final class LiveScheduler: Scheduling {
    public init() {}

    public var now: Date { Date() }

    @discardableResult
    public func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> ScheduledWork {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, delay)))
            guard !Task.isCancelled else { return }
            action()
        }
        return ScheduledWork { task.cancel() }
    }
}
