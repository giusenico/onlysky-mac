// OnlySkyAppCore — the event AppKit is handling right now, checked with `SelfInputGuard`: OnlySky's
// own UI never accepts input that OnlySky itself posted (marker or own pid). Refusals are logged publicly
// (what was refused and why: no text, no secrets) so a live test can see them.
import AppKit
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

    /// Whether the event behind the action being handled may drive `what`.
    public static func allows(_ sensitivity: InputSensitivity, _ what: String) -> Bool {
        accept(SelfInputGuard.verdict(currentOrigin, sensitivity: sensitivity, ownPID: ownPID), what)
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
