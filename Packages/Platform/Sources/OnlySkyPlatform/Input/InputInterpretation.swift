import Foundation
import OnlySkyContract

/// Marks the events `SystemActor` posts, so `EventTapMonitor` can tell them from real user input. Public so
/// other OnlySky code (the approval panel) recognises the same marker instead of keeping its own copy.
public enum SyntheticEventMarker {
    /// Written to `CGEventField.eventSourceUserData` of every posted event. ASCII "ONLYSKY".
    public static let userData: Int64 = 0x4F_4E4C_5953_4B59
}

enum SyntheticEventFilter {
    static func isSynthetic(userData: Int64) -> Bool {
        userData == SyntheticEventMarker.userData
    }
}

/// Two Escape presses within `window` seconds (inclusive) → `true` once; the next press starts over.
struct DoubleEscapeDetector {
    static let defaultWindow: TimeInterval = 0.4

    let window: TimeInterval
    private let clock: () -> TimeInterval
    private var lastPress: TimeInterval?

    init(window: TimeInterval = DoubleEscapeDetector.defaultWindow, clock: @escaping () -> TimeInterval) {
        self.window = window
        self.clock = clock
    }

    /// Forgets a pending first press.
    mutating func reset() {
        lastPress = nil
    }

    mutating func escapePressed() -> Bool {
        let now = clock()
        if let lastPress, now - lastPress <= window {
            self.lastPress = nil
            return true
        }
        lastPress = now
        return false
    }
}

/// The push-to-talk key. Modifier keys arrive as `flagsChanged` events and are told apart by their
/// device-dependent flag bit (left and right Option share the device-independent one).
struct TalkKey: Equatable, Sendable {
    let keyCode: Int

    /// Right Option, the default.
    static let rightOption = TalkKey(keyCode: 61)

    /// The NX_DEVICE…KEYMASK bit (IOKit/hidsystem/IOLLEvent.h) for modifier keys, nil for ordinary keys.
    var deviceFlagMask: UInt64? {
        switch keyCode {
        case 59: return 0x0000_0001 // left control   NX_DEVICELCTLKEYMASK
        case 56: return 0x0000_0002 // left shift     NX_DEVICELSHIFTKEYMASK
        case 60: return 0x0000_0004 // right shift    NX_DEVICERSHIFTKEYMASK
        case 55: return 0x0000_0008 // left command   NX_DEVICELCMDKEYMASK
        case 54: return 0x0000_0010 // right command  NX_DEVICERCMDKEYMASK
        case 58: return 0x0000_0020 // left option    NX_DEVICELALTKEYMASK
        case 61: return 0x0000_0040 // right option   NX_DEVICERALTKEYMASK
        case 62: return 0x0000_2000 // right control  NX_DEVICERCTLKEYMASK
        case 63: return 0x0080_0000 // fn             NX_SECONDARYFNMASK
        default: return nil
        }
    }
}

/// A keyboard or mouse event reduced to what the interpreter needs (built from a `CGEvent` by
/// `EventTapMonitor`).
struct RawInputEvent: Equatable {
    enum Kind: Equatable {
        case keyDown, keyUp, flagsChanged, mouseDown, mouseUp, mouseMoved, mouseDragged, scrollWheel
    }

    var kind: Kind
    var keyCode: Int = 0
    var flags: UInt64 = 0
    var isAutorepeat: Bool = false
    var userData: Int64 = 0
}

/// Turns raw events into `InputEvent`s: talk key down/up, every Escape press, double Escape, and real user
/// activity (throttled). Events posted by OnlySky itself are ignored entirely.
///
/// Escape: each real, non-repeated key-down emits `escapePressed` (never throttled), after the press's
/// `userActivity` if any and before `doubleEscape` when the press completes a pair.
///
/// User activity (it suspends a running turn) means a deliberate action: a mouse button down or up
/// (any button), a drag, a scroll or a key down. Moving the pointer, releasing a key and modifier-only
/// changes (`flagsChanged`) are not activity. The filter comes before the 250 ms throttle, so an
/// ignored event never uses up the slot (a move cannot swallow the click that follows it).
///
/// Writing (`typing`, not throttled): the second key-down in a row of a key that writes, and each later one, at most `typingGap`
/// apart. Shortcuts, arrows, function keys and Escape write nothing and end the row; a mouse event does not.
///
/// Talk-key chords: on the Italian layout right ⌥ types @ # [ …, so a hold can be typing. While the
/// talk key is held, the first real key-down of a non-modifier key other than Escape (auto-repeats
/// excluded) emits `talkCancelled` once — not throttled — and that hold's `talkUp` is swallowed.
/// Modifier-only changes (`flagsChanged`), mouse and scroll events never cancel. `talkDown` is still
/// emitted on the key-down itself. Escape keeps its meaning during a hold (it counts towards a double
/// Escape and does not cancel), so the kill switch works whether or not the hold was cancelled.
struct InputInterpreter {
    static let escapeKeyCode = 53

    let talkKey: TalkKey
    let activityInterval: TimeInterval
    private let clock: () -> TimeInterval
    /// The current modifier flags (with device-dependent bits), to resync the talk key on re-enable.
    private let currentFlags: () -> UInt64
    private var escapes: DoubleEscapeDetector
    private var talkHeld = false
    /// The current hold was cancelled by typing: its `talkUp` is swallowed.
    private var holdCancelled = false
    private var lastActivity: TimeInterval?
    /// The last key that wrote, with no other key after it.
    private var lastWritten: TimeInterval?
    static let typingGap: TimeInterval = 1.5

    init(
        talkKey: TalkKey = .rightOption,
        activityInterval: TimeInterval = 0.25,
        escapeWindow: TimeInterval = DoubleEscapeDetector.defaultWindow,
        clock: @escaping () -> TimeInterval,
        currentFlags: @escaping () -> UInt64 = { 0 }
    ) {
        self.talkKey = talkKey
        self.activityInterval = activityInterval
        self.clock = clock
        self.currentFlags = currentFlags
        self.escapes = DoubleEscapeDetector(window: escapeWindow, clock: clock)
    }

    mutating func interpret(_ event: RawInputEvent) -> [InputEvent] {
        if SyntheticEventFilter.isSynthetic(userData: event.userData) { return [] }

        if let talk = talkTransition(event) { return talk }

        var events: [InputEvent] = []
        if cancelsHold(event) {
            holdCancelled = true
            events.append(.talkCancelled)
        }
        if Self.isActivity(event), let activity = throttledActivity() { events.append(activity) }
        if event.kind == .keyDown, isWriting(event) { events.append(.typing) }
        if event.kind == .keyDown, event.keyCode == Self.escapeKeyCode, !event.isAutorepeat {
            // Every physical press on its own (not throttled), then the kill switch when it completes a pair.
            events.append(.escapePressed)
            if escapes.escapePressed() { events.append(.doubleEscape) }
        }
        return events
    }

    /// The event tap was disabled (timeout or user input) and enabled again, so events may have been
    /// lost. The talk key is resynced from its device bit in the current flags: released while
    /// disabled → `[talkUp]`; pressed while disabled and still down → `[talkDown]`; unchanged → `[]`
    /// (a user still holding it keeps talking). Talk keys that are not modifiers have no flag bit and
    /// are treated as released. A pending Escape is forgotten. A cancelled hold found released ends
    /// silently (its `talkUp` was already promised away); one still held stays cancelled until its
    /// release.
    mutating func tapReenabled() -> [InputEvent] {
        escapes.reset()
        let isDown = talkKey.deviceFlagMask.map { currentFlags() & $0 != 0 } ?? false
        return setTalkHeld(isDown)
    }

    /// Now and then, with the tap working: a talk key that is held here and up on the Mac had its release swallowed (the lock screen had
    /// the keyboard), and without it the microphone would stay open. A press is never made up.
    mutating func releaseIfUp() -> [InputEvent] {
        guard talkHeld, let mask = talkKey.deviceFlagMask, currentFlags() & mask == 0 else { return [] }
        return setTalkHeld(false)
    }

    /// The talk key's own events: `[talkDown]`, `[talkUp]`, `[]` for repeats; nil if not the talk key.
    private mutating func talkTransition(_ event: RawInputEvent) -> [InputEvent]? {
        guard event.keyCode == talkKey.keyCode else { return nil }
        let isDown: Bool
        if let mask = talkKey.deviceFlagMask {
            guard event.kind == .flagsChanged else { return nil }
            isDown = event.flags & mask != 0
        } else {
            switch event.kind {
            case .keyDown: isDown = true
            case .keyUp: isDown = false
            default: return nil
            }
        }
        return setTalkHeld(isDown)
    }

    /// `[talkDown]` on press, `[talkUp]` on release unless the hold was cancelled, `[]` if unchanged.
    private mutating func setTalkHeld(_ isDown: Bool) -> [InputEvent] {
        guard isDown != talkHeld else { return [] }
        talkHeld = isDown
        let cancelled = holdCancelled
        holdCancelled = false
        if isDown { return [.talkDown] }
        return cancelled ? [] : [.talkUp]
    }

    /// A real key press while the talk key is held makes the hold typing: key-downs only (modifiers
    /// arrive as `flagsChanged`), not auto-repeats, not Escape (the kill switch), once per hold.
    private func cancelsHold(_ event: RawInputEvent) -> Bool {
        talkHeld && !holdCancelled && event.kind == .keyDown && !event.isAutorepeat
            && event.keyCode != Self.escapeKeyCode && event.keyCode != talkKey.keyCode
    }

    /// Whether a real event is a deliberate action (see the type's documentation).
    static func isActivity(_ event: RawInputEvent) -> Bool {
        switch event.kind {
        case .mouseDown, .mouseUp, .mouseDragged, .scrollWheel, .keyDown: return true
        case .mouseMoved, .keyUp, .flagsChanged: return false
        }
    }

    /// ⌘ or ⌃ held makes a shortcut (`CGEventFlags`).
    private static let shortcutFlags: UInt64 = 0x10_0000 | 0x4_0000
    /// Escape, F1–F20, help, home, end, the page keys and the arrows.
    private static let writesNothing: Set<Int> = [
        53, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 114, 115, 116, 119, 121, 123, 124, 125, 126,
    ]

    /// The key-down `event` goes on with a text.
    private mutating func isWriting(_ event: RawInputEvent) -> Bool {
        guard event.flags & Self.shortcutFlags == 0, !Self.writesNothing.contains(event.keyCode) else {
            lastWritten = nil
            return false
        }
        let now = clock()
        defer { lastWritten = now }
        return lastWritten.map { now - $0 <= Self.typingGap } ?? false
    }

    private mutating func throttledActivity() -> InputEvent? {
        let now = clock()
        if let lastActivity, now - lastActivity < activityInterval { return nil }
        lastActivity = now
        return .userActivity
    }
}
