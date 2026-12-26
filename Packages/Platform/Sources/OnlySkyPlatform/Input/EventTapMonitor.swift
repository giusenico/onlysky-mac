import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import OnlySkyContract

/// `InputMonitoring` with a listen-only Quartz event tap on its own thread: it never blocks, delays or
/// modifies user input. Right Option (key code 61, via `flagsChanged`) down/up → `talkDown`/`talkUp`;
/// a non-modifier key pressed while it is held (a chord such as ⌥ò = @ on the Italian layout) →
/// `talkCancelled`, and no `talkUp` for that hold; two Escapes within 400 ms → `doubleEscape`; a real
/// mouse button, drag, scroll or key down → `userActivity` (at most one every 250 ms; pointer moves,
/// key ups and modifier-only changes are not activity). Events posted by
/// `SystemActor` carry `SyntheticEventMarker.userData` and are ignored (see `InputInterpreter`).
///
/// `start()` throws `PlatformError.eventTapUnavailable` when Accessibility / Input Monitoring is not
/// granted (checked with check-only calls before creating the tap, so it never prompts) or the tap
/// cannot be created.
public final class EventTapMonitor: InputMonitoring, @unchecked Sendable {
    public let talkKeyCode: Int

    /// Serializes start/stop. A stream's continuation is never finished while it is held: the
    /// consumer's cancellation runs `onTermination` (→ `stop(ifCurrent:)`, which takes it) on the
    /// cancelling thread while that thread holds the consumer task's status lock, which finishing the
    /// stream needs to resume the consumer; finishing under `lifecycle` would deadlock the two.
    private let lifecycle = NSRecursiveLock()
    private var session: TapSession?
    /// Looks at the running session's tap (`lookAtTap`).
    private var watch: TapWatch?
    private var enabledAgain = false

    /// `talkKeyCode`: virtual key code of the push-to-talk key; 61 is right Option.
    public init(talkKeyCode: Int = 61) {
        self.talkKeyCode = talkKeyCode
    }

    deinit {
        stop()
    }

    /// Starts a new tap, stopping the previous one (its stream finishes). Concurrent calls are
    /// serialized, so at most one tap and one thread exist.
    public func start() throws -> AsyncStream<InputEvent> {
        // Finished after `lifecycle` is released: the previous session's stream and, on failure, the new one.
        var toFinish: [AsyncStream<InputEvent>.Continuation] = []
        defer { toFinish.forEach { $0.finish() } }
        return try lifecycle.withLock {
            if let previous = stopLocked() { toFinish.append(previous) }
            guard Self.permitsTap(accessibilityTrusted: AXIsProcessTrusted(), listenEventGranted: CGPreflightListenEventAccess()) else {
                throw PlatformError.eventTapUnavailable
            }
            let (stream, continuation) = AsyncStream<InputEvent>.makeStream(bufferingPolicy: .unbounded)
            let talkKey = TalkKey(keyCode: talkKeyCode)
            let context = TapContext(
                interpreter: InputInterpreter(
                    talkKey: talkKey,
                    clock: { ProcessInfo.processInfo.systemUptime },
                    currentFlags: { Self.currentFlags(talkKey: talkKey) }
                ),
                continuation: continuation
            )
            do {
                let tap = try Self.makeTap(for: context)
                adoptLocked(context, tap: tap)
                watchLocked()
            } catch {
                toFinish.append(continuation)
                throw error
            }
            return stream
        }
    }

    /// A tap that hands its events to `context`, on a thread of its own, already enabled.
    private static func makeTap(for context: TapContext) throws -> CFMachPort {
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(context).toOpaque()
        ) else { throw PlatformError.eventTapUnavailable }
        context.tap = tap
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            throw PlatformError.eventTapUnavailable
        }

        let ready = DispatchSemaphore(value: 0)
        let started = StartFlag()
        let thread = Thread { [context] in
            guard let runLoop = CFRunLoopGetCurrent() else {
                ready.signal()
                return
            }
            context.setRunLoop(runLoop)
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            started.set()
            ready.signal()
            CFRunLoopRun()
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
        thread.name = "OnlySky.EventTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        guard started.isSet else {
            CFMachPortInvalidate(tap)
            throw PlatformError.eventTapUnavailable
        }
        return tap
    }

    // MARK: - A tap that died

    /// How often the tap is looked at. The system switches it off without a word when the permission is taken away, and leaves it so when
    /// it is given back: the talk key and the double Escape would be dead with the app working.
    static let checkSeconds = 5

    /// The same with the display off or the Mac locked: no key is pressed there.
    static func checkSeconds(isDark: Bool) -> Int { isDark ? 60 : checkSeconds }

    enum Cure: Equatable { case none, enable, rebuild }

    /// What a tap in this state needs; nothing without the permission: the next look finds it given back.
    static func cure(isValid: Bool, isEnabled: Bool, isPermitted: Bool, wasEnabledAgain: Bool) -> Cure {
        guard isPermitted else { return .none }
        guard isValid else { return .rebuild }
        guard !isEnabled else { return .none }
        // Switched on at the last look, and off again: this one is lost.
        return wasEnabledAgain ? .rebuild : .enable
    }

    /// With `lifecycle` held.
    private func watchLocked() {
        watch = TapWatch(
            workspace: NSWorkspace.shared.notificationCenter, distributed: DistributedNotificationCenter.default(),
            seconds: { Self.checkSeconds(isDark: CGDisplayIsAsleep(CGMainDisplayID()) != 0 || ScreenLock.isLocked) },
            look: { [weak self] in self?.lookAtTap() }
        )
    }

    private func lookAtTap() {
        // The stream is written to once `lifecycle` is released, as it is finished (see there).
        let (context, wasOff) = lifecycle.withLock { () -> (TapContext?, Bool) in
            guard let session, let tap = session.tap else { return (nil, false) }
            let cure = Self.cure(
                isValid: CFMachPortIsValid(tap), isEnabled: CGEvent.tapIsEnabled(tap: tap),
                isPermitted: Self.permitsTap(accessibilityTrusted: AXIsProcessTrusted(), listenEventGranted: CGPreflightListenEventAccess()),
                wasEnabledAgain: enabledAgain
            )
            enabledAgain = cure == .enable
            switch cure {
            case .none:
                return (session.context, false)
            case .enable:
                CGEvent.tapEnable(tap: tap, enable: true)
            case .rebuild:
                let oldRunLoop = session.context.runLoop
                CFMachPortInvalidate(tap)
                // The same stream goes on: whoever reads it notices nothing.
                guard let newTap = try? Self.makeTap(for: session.context) else { return (nil, false) }
                if let oldRunLoop { CFRunLoopStop(oldRunLoop) }
                self.session = TapSession(tap: newTap, context: session.context)
            }
            return (session.context, true)
        }
        if wasOff { context?.eventsWereLost() } else { context?.releaseIfUp() }
    }

    /// With `lifecycle` held: makes `context` the running session; its stream ending stops it.
    private func adoptLocked(_ context: TapContext, tap: CFMachPort?) {
        session = TapSession(tap: tap, context: context)
        context.continuation.onTermination = { [weak self, weak context] _ in
            guard let context else { return }
            self?.stop(ifCurrent: context)
        }
    }

    /// Test seam: a session like `start()`'s but with no event tap and no thread (nothing is
    /// listened to, no permission is checked), so the stop and cancellation paths can be exercised.
    func startWithoutTap() -> AsyncStream<InputEvent> {
        let (stream, continuation) = AsyncStream<InputEvent>.makeStream(bufferingPolicy: .unbounded)
        let context = TapContext(
            interpreter: InputInterpreter(talkKey: TalkKey(keyCode: talkKeyCode), clock: { 0 }, currentFlags: { 0 }),
            continuation: continuation
        )
        let previous = lifecycle.withLock { () -> AsyncStream<InputEvent>.Continuation? in
            let previous = stopLocked()
            adoptLocked(context, tap: nil)
            return previous
        }
        previous?.finish()
        return stream
    }

    public func stop() {
        lifecycle.withLock { stopLocked() }?.finish()
    }

    /// Stops only if `context` is still the running session (an old stream ending is not a reason to
    /// stop a newer tap). Runs from `onTermination`, possibly concurrently with `stop()`/`start()`.
    private func stop(ifCurrent context: TapContext) {
        lifecycle.withLock { () -> AsyncStream<InputEvent>.Continuation? in
            guard session?.context === context else { return nil }
            return stopLocked()
        }?.finish()
    }

    /// With `lifecycle` held: tears the session down and returns its continuation, which the caller
    /// finishes once `lifecycle` is released.
    private func stopLocked() -> AsyncStream<InputEvent>.Continuation? {
        guard let session else { return nil }
        self.session = nil
        watch?.stop()
        (watch, enabledAgain) = (nil, false)
        if let tap = session.tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop = session.context.runLoop {
            CFRunLoopStop(runLoop)
        }
        return session.context.continuation
    }

    /// The session's current modifier flags. The talk key's device bit is also set when the key is
    /// reported down by `keyState`, in case the flags state omits device-dependent bits.
    static func currentFlags(talkKey: TalkKey) -> UInt64 {
        var flags = CGEventSource.flagsState(.combinedSessionState).rawValue
        if let mask = talkKey.deviceFlagMask, CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(talkKey.keyCode)) {
            flags |= mask
        }
        return flags
    }

    /// Creating a keyboard tap without permission makes macOS show the Input Monitoring prompt, so the
    /// tap is only attempted when a check-only call says it will be allowed.
    static func permitsTap(accessibilityTrusted: Bool, listenEventGranted: Bool) -> Bool {
        accessibilityTrusted || listenEventGranted
    }

    /// Not `mouseMoved`: it means nothing here (`InputInterpreter`), and it would wake this thread a hundred times a second.
    static let eventMask: CGEventMask = {
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
        ]
        return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
    }()
}

/// Has the tap looked at every `seconds`, asked for each time, and at once when the display is back or the Mac is unlocked: whoever comes
/// back must not find the talk key and the double Escape dead until the look that was planned in the dark.
final class TapWatch: Sendable {
    private let timer: any DispatchSourceTimer
    private let screenIsBack: SignalObserver

    init(workspace: NotificationCenter, distributed: NotificationCenter, seconds: @escaping @Sendable () -> Int, look: @escaping @Sendable () -> Void) {
        timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + .seconds(seconds()), leeway: .seconds(1))
        timer.setEventHandler { [weak timer] in
            // Before the look: a screen that comes back during it asks for another.
            timer?.schedule(deadline: .now() + .seconds(seconds()), leeway: .seconds(1))
            look()
        }
        timer.resume()
        screenIsBack = SignalObserver([
            (workspace, NSWorkspace.screensDidWakeNotification), (workspace, NSWorkspace.sessionDidBecomeActiveNotification),
            (distributed, Notification.Name("com.apple.screenIsUnlocked")),
        ]) { [timer] in timer.schedule(deadline: .now(), leeway: .milliseconds(100)) }
    }

    func stop() {
        screenIsBack.stop()
        timer.cancel()
    }
}

private struct TapSession {
    /// nil only for `startWithoutTap()`.
    let tap: CFMachPort?
    let context: TapContext
}

/// Set by the tap thread once its run loop is running.
private final class StartFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }

    func set() {
        lock.withLock { value = true }
    }
}

/// State reached from the C callback. Lives as long as the tap thread.
final class TapContext: @unchecked Sendable {
    let continuation: AsyncStream<InputEvent>.Continuation
    var tap: CFMachPort?

    private let lock = NSLock()
    private var interpreter: InputInterpreter
    private var storedRunLoop: CFRunLoop?

    init(interpreter: InputInterpreter, continuation: AsyncStream<InputEvent>.Continuation) {
        self.interpreter = interpreter
        self.continuation = continuation
    }

    var runLoop: CFRunLoop? { lock.withLock { storedRunLoop } }

    func setRunLoop(_ runLoop: CFRunLoop) {
        lock.withLock { storedRunLoop = runLoop }
    }

    /// While the tap was off: a held talk key is released, so that the next press works.
    func eventsWereLost() {
        for inputEvent in lock.withLock({ interpreter.tapReenabled() }) {
            continuation.yield(inputEvent)
        }
    }

    /// The tap works, and one event may still have been lost.
    func releaseIfUp() {
        for inputEvent in lock.withLock({ interpreter.releaseIfUp() }) {
            continuation.yield(inputEvent)
        }
    }

    func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            eventsWereLost()
            return
        }
        guard let raw = RawInputEvent(type: type, event: event) else { return }
        let events = lock.withLock { interpreter.interpret(raw) }
        for inputEvent in events {
            continuation.yield(inputEvent)
        }
    }
}

extension RawInputEvent {
    /// Reads the fields the interpreter needs from a tapped event; nil for event types it ignores.
    init?(type: CGEventType, event: CGEvent) {
        let kind: Kind
        switch type {
        case .keyDown: kind = .keyDown
        case .keyUp: kind = .keyUp
        case .flagsChanged: kind = .flagsChanged
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: kind = .mouseDown
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: kind = .mouseUp
        case .mouseMoved: kind = .mouseMoved
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: kind = .mouseDragged
        case .scrollWheel: kind = .scrollWheel
        default: return nil
        }
        let isKeyboard = kind == .keyDown || kind == .keyUp || kind == .flagsChanged
        self.init(
            kind: kind,
            keyCode: isKeyboard ? Int(event.getIntegerValueField(.keyboardEventKeycode)) : 0,
            flags: event.flags.rawValue,
            isAutorepeat: isKeyboard && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            userData: event.getIntegerValueField(.eventSourceUserData)
        )
    }
}

/// Listen-only tap callback: hands the event to the interpreter and passes it on untouched.
private func eventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        Unmanaged<TapContext>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}
