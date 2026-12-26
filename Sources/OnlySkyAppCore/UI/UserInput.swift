// OnlySkyAppCore — the event AppKit is handling right now, checked with `SelfInputGuard`: OnlySky's
// own UI never accepts input that OnlySky itself posted (marker or own pid). Refusals are logged publicly
// (what was refused and why: no text, no secrets) so a live test can see them.
import AppKit
import OnlySkyPlatform
import os
import SwiftUI

@MainActor
public enum UserInput {
    public static let ownPID = Int64(ProcessInfo.processInfo.processIdentifier)
    private static let logger = Logger(subsystem: "local.onlysky.app", category: "self-input")

    /// The origin of `NSApp.currentEvent`; nil when there is none or it has no CGEvent.
    public static var currentOrigin: InputOrigin? {
        NSApp.currentEvent?.cgEvent.map { InputOrigin(cgEvent: $0) }
    }

    /// Which click in a row is being handled; 1 for anything else: a key, or VoiceOver, whose press has no event and leaves an old one to be read.
    public static var clickCount: Int {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type),
              ProcessInfo.processInfo.systemUptime - event.timestamp < 1 else { return 1 }
        return event.clickCount
    }

    /// Whether the event behind the action being handled may drive `what`.
    public static func allows(_ sensitivity: InputSensitivity, _ what: String) -> Bool {
        accept(SelfInputGuard.verdict(currentOrigin, sensitivity: sensitivity, ownPID: ownPID), what)
    }

    /// A press on the icon in the menu bar (`SelfInputGuard.iconVerdict`). `icon`: where it is, from the top left of the menu-bar screen.
    public static func allowsIconPress(icon: CGRect?) -> Bool {
        accept(
            SelfInputGuard.iconVerdict(currentOrigin, icon: icon, lastOwnPress: OwnPresses.shared.last, now: ProcessInfo.processInfo.systemUptime),
            "menu open"
        )
    }

    /// Logs a refusal; returns whether `verdict` accepts.
    @discardableResult
    public static func accept(_ verdict: SelfInputVerdict, _ what: String) -> Bool {
        if !verdict.isAccepted {
            logger.notice("refused \(what, privacy: .public): \(String(describing: verdict), privacy: .public)")
        }
        return verdict.isAccepted
    }

    /// A binding whose setter runs only for genuine input (the control then shows the model's value again).
    public static func guarded<Value>(
        _ sensitivity: InputSensitivity, _ what: String,
        get: @escaping @MainActor @Sendable () -> Value, set: @escaping @MainActor (Value) -> Void
    ) -> Binding<Value> {
        Binding(get: get, set: { value in
            if allows(sensitivity, what) { set(value) }
        })
    }
}
