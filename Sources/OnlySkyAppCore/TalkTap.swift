// OnlySkyAppCore — the talk key's tap: holding it stays push-to-talk exactly as before; a short tap
// (down → up in under `tapThreshold`) toggles continuous listening instead. Kit still sees the tap's down
// (its tiny capture starts) and then `talkCancelled` in place of the up, so that capture is thrown away by
// the existing cancel path and nothing is transcribed. The event tap behind it already ignores OnlySky's own
// synthetic events (`SyntheticEventMarker`), so OnlySky cannot tap the key for itself.
import Foundation
import OnlySkyContract

/// Tells taps from holds in the input stream (pure; times in seconds since start-up).
public struct TalkTapFilter: Sendable {
    /// Down → up faster than this is a tap (toggle); this long or longer is a hold (push-to-talk).
    public static let tapThreshold: TimeInterval = 0.3

    public enum Output: Equatable, Sendable {
        /// Pass this event on to Kit.
        case forward(InputEvent)
        /// The talk key was tapped: toggle continuous listening (reported after the forwarded cancel).
        case tap
    }

    private var downAt: TimeInterval?

    public init() {}

    public mutating func process(_ event: InputEvent, at time: TimeInterval) -> [Output] {
        switch event {
        case .talkDown:
            downAt = time
            return [.forward(.talkDown)]
        case .talkUp:
            defer { downAt = nil }
            guard let downAt, time - downAt < Self.tapThreshold else { return [.forward(.talkUp)] }
            return [.forward(.talkCancelled), .tap]
        case .talkCancelled:
            downAt = nil
            return [.forward(.talkCancelled)]
        case .doubleEscape, .userActivity, .escapePressed, .typing:
            return [.forward(event)]
        }
    }
}

/// The owner's answer to a confirmation (the click or Esc: down and up) is not
/// «you used mouse or keyboard»: user activity is held back while the panel is up and for
/// `quietAfterAnswer` after it is answered. Thread-safe (the monitor's pump reads it).
public final class ConfirmationQuietWindow: @unchecked Sendable {
    public static let quietAfterAnswer: TimeInterval = 0.4

    private let clock: @Sendable () -> TimeInterval
    private let lock = NSLock()
    private var panelUp = false
    private var answeredAt: TimeInterval?

    public init(clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    public func confirmationShown() {
        lock.withLock { panelUp = true }
    }

    public func confirmationAnswered() {
        let now = clock()
        lock.withLock {
            panelUp = false
            answeredAt = now
        }
    }

    public func allowsActivity() -> Bool {
        let now = clock()
        return lock.withLock {
            guard !panelUp else { return false }
            guard let answeredAt else { return true }
            return now - answeredAt >= Self.quietAfterAnswer
        }
    }
}

/// The input monitor Kit gets: the event tap, with taps turned into a cancel plus `onTap`, and user activity
/// held back around a confirmation (`ConfirmationQuietWindow`).
public final class TalkTapInputMonitor: InputMonitoring, @unchecked Sendable {
    private let inner: InputMonitoring
    private let clock: @Sendable () -> TimeInterval
    private let quiet: ConfirmationQuietWindow?
    private let onTap: @Sendable () -> Void
    private let lock = NSLock()
    private var pump: Task<Void, Never>?

    /// `clock`: seconds since start-up when an event is read (the event tap delivers at once).
    /// `onTap`: called from the pump's task; hop to the main actor there.
    public init(
        inner: InputMonitoring,
        clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        quiet: ConfirmationQuietWindow? = nil,
        onTap: @escaping @Sendable () -> Void
    ) {
        self.inner = inner
        self.clock = clock
        self.quiet = quiet
        self.onTap = onTap
    }

    public func start() throws -> AsyncStream<InputEvent> {
        let source = try inner.start()
        let (stream, continuation) = AsyncStream.makeStream(of: InputEvent.self)
        let clock = clock
        let quiet = quiet
        let onTap = onTap
        let task = Task {
            var filter = TalkTapFilter()
            for await event in source {
                if Task.isCancelled { break }
                for output in filter.process(event, at: clock()) {
                    switch output {
                    case .forward(.userActivity):
                        if quiet?.allowsActivity() ?? true { continuation.yield(.userActivity) }
                    case .forward(let forwarded): continuation.yield(forwarded)
                    case .tap: onTap()
                    }
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        lock.withLock {
            pump?.cancel()
            pump = task
        }
        return stream
    }

    public func stop() {
        lock.withLock {
            pump?.cancel()
            pump = nil
        }
        inner.stop()
    }
}
