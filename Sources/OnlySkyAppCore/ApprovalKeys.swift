// OnlySkyAppCore — which events may answer the approval panel (the agent, or any other program, must
// never be able to answer it): a click on its button approves (`ApprovalModel.buttonReleased`), Esc denies.
//
// An allowlist that fails closed: a key or a click counts only if its CGEvent says it came from the HID system
// (`eventSourceStateID == hidSystemState`), no process posted it (`eventSourceUnixProcessID == 0`), it does
// not carry OnlySky's marker, and it is not an auto-repeat. Anything else — events posted by OnlySky or its
// child processes, osascript / System Events, Shortcuts, automation tools, events with an unreadable
// origin — is ignored, approve and deny alike.
import CoreGraphics
import Foundation
import OnlySkyPlatform

/// A key event reduced to what the approval panel needs; a click or a scroll read the same way (`kind` is `.other`).
public struct ApprovalKeyEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case keyDown, flagsChanged, other
    }

    public var kind: Kind
    public var keyCode: UInt16
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool
    public var isRepeat: Bool
    /// `CGEventField.eventSourceStateID`; nil when unreadable.
    public var sourceStateID: Int64?
    /// `CGEventField.eventSourceUnixProcessID`; nil when unreadable.
    public var sourcePID: Int64?
    /// `CGEventField.eventSourceUserData`; nil when unreadable.
    public var sourceUserData: Int64?
    /// When the key was pressed, in seconds since start-up (`NSEvent.timestamp`); nil when unknown.
    public var timestamp: TimeInterval?

    public init(
        kind: Kind, keyCode: UInt16, command: Bool, shift: Bool, option: Bool, control: Bool, isRepeat: Bool,
        sourceStateID: Int64?, sourcePID: Int64?, sourceUserData: Int64?, timestamp: TimeInterval?
    ) {
        self.kind = kind
        self.keyCode = keyCode
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
        self.isRepeat = isRepeat
        self.sourceStateID = sourceStateID
        self.sourcePID = sourcePID
        self.sourceUserData = sourceUserData
        self.timestamp = timestamp
    }

    /// Reads everything from the `CGEvent` behind an `NSEvent`. `timestamp` is `NSEvent.timestamp` (the
    /// CGEvent's own timestamp is in host-time units, not seconds).
    public init(cgEvent event: CGEvent, timestamp: TimeInterval?) {
        let kind: Kind
        switch event.type {
        case .keyDown: kind = .keyDown
        case .flagsChanged: kind = .flagsChanged
        default: kind = .other
        }
        let flags = event.flags
        self.init(
            kind: kind,
            keyCode: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
            command: flags.contains(.maskCommand),
            shift: flags.contains(.maskShift),
            option: flags.contains(.maskAlternate),
            control: flags.contains(.maskControl),
            // A keyboard field: on a click it would read something else.
            isRepeat: kind == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            sourceStateID: event.getIntegerValueField(.eventSourceStateID),
            sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID),
            sourceUserData: event.getIntegerValueField(.eventSourceUserData),
            timestamp: timestamp
        )
    }
}

public enum ApprovalKeyCommand: Equatable, Sendable {
    case deny, ignore
}

public enum ApprovalKeyClassifier {
    public static let escape: UInt16 = 53
    public static let hidSystemStateID = Int64(CGEventSourceStateID.hidSystemState.rawValue)

    /// Esc denies; everything else is ignored: no key approves. Only trusted key-downs are considered.
    public static func classify(_ event: ApprovalKeyEvent) -> ApprovalKeyCommand {
        guard isTrusted(event) else { return .ignore }
        return intent(of: event)
    }

    /// What a key-down would mean if it were trusted (the trust check left out): lets the panel say that a
    /// Esc was refused instead of ignoring it silently.
    public static func intent(of event: ApprovalKeyEvent) -> ApprovalKeyCommand {
        event.kind == .keyDown && event.keyCode == escape ? .deny : .ignore
    }

    /// From the keyboard, the mouse or the trackpad: HID system state, no process behind it, no marker, not a repeat. Unreadable → no.
    public static func isTrusted(_ event: ApprovalKeyEvent) -> Bool {
        guard let stateID = event.sourceStateID, stateID == hidSystemStateID,
              let pid = event.sourcePID, pid == 0,
              let userData = event.sourceUserData, userData != SyntheticEventMarker.userData
        else { return false }
        return !event.isRepeat
    }
}

/// Why a click on the button or an Esc was refused, for the log (no secrets: ids and a flag).
public struct ApprovalKeyDiagnostic: Equatable, Sendable {
    public var keyCode: UInt16
    public var sourceStateID: Int64?
    public var sourcePID: Int64?
    /// The event carried OnlySky's synthetic marker.
    public var markerMatched: Bool

    public init(keyCode: UInt16, sourceStateID: Int64?, sourcePID: Int64?, markerMatched: Bool) {
        self.keyCode = keyCode
        self.sourceStateID = sourceStateID
        self.sourcePID = sourcePID
        self.markerMatched = markerMatched
    }

    public init(_ event: ApprovalKeyEvent) {
        self.init(
            keyCode: event.keyCode, sourceStateID: event.sourceStateID, sourcePID: event.sourcePID,
            markerMatched: event.sourceUserData == SyntheticEventMarker.userData
        )
    }
}
