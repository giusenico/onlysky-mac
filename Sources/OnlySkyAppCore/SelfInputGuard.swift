// OnlySkyAppCore — OnlySky's own UI never accepts OnlySky's own synthetic input.
//
// Why: clicking OnlySky's status item does not change the frontmost app, so the "OnlySky is excluded" rule
// never applies to its menu, and Platform's frontmost check passes. A planner fed instructions by on-screen
// content could otherwise click the status item, type into the command field and press Return (a new
// top-level command), or flip the mode. So the host checks the event behind every menu opening, menu
// action and command submit (`NSApp.currentEvent?.cgEvent`): an event carrying Platform's synthetic marker
// or posted by OnlySky's own process is refused. Guarded actions also refuse when no event can be read.
// The press on the icon itself is judged apart (`iconVerdict`): its event tells nothing of who pressed.
//
// Deliberately NOT the approval panel's HID allowlist: events from other programs (automation tools,
// remote control, accessibility devices) stay accepted here, so the menu is usable with any input device.
// The approval panel keeps its strict allowlist (ApprovalKeys).
import CoreGraphics
import Foundation
import OnlySkyPlatform

/// Where an event came from, as far as OnlySky's own UI cares.
public struct InputOrigin: Equatable, Sendable {
    /// `eventSourceUnixProcessID`: 0 for hardware input, else the process that posted it.
    public var sourcePID: Int64
    /// `eventSourceUserData`: Platform's `SyntheticEventMarker.userData` on everything OnlySky posts.
    public var sourceUserData: Int64

    public init(sourcePID: Int64, sourceUserData: Int64) {
        self.sourcePID = sourcePID
        self.sourceUserData = sourceUserData
    }

    public init(cgEvent event: CGEvent) {
        self.init(
            sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID),
            sourceUserData: event.getIntegerValueField(.eventSourceUserData)
        )
    }
}

public enum InputSensitivity: Equatable, Sendable {
    /// Refuses OnlySky's own events only (an action with no readable event is accepted).
    case standard
    /// Also refuses an action with no readable event behind it (fails closed).
    case guarded
}

public enum SelfInputVerdict: Equatable, Sendable {
    case accepted
    /// Carries OnlySky's synthetic marker.
    case synthetic
    /// Posted by OnlySky's own process.
    case ownProcess
    /// No event could be read, for a guarded action.
    case unreadable

    public var isAccepted: Bool { self == .accepted }
}

public enum SelfInputGuard {
    /// `origin`: the event behind the action, nil if none can be read. `ownPID`: OnlySky's process id.
    public static func verdict(_ origin: InputOrigin?, sensitivity: InputSensitivity, ownPID: Int64) -> SelfInputVerdict {
        guard let origin else { return sensitivity == .guarded ? .unreadable : .accepted }
        if origin.sourceUserData == SyntheticEventMarker.userData { return .synthetic }
        if origin.sourcePID == ownPID { return .ownProcess }
        return .accepted
    }

    /// How long OnlySky's own press on the icon can take to come back to it.
    static let ownPressSeconds: TimeInterval = 2

    /// Room around the icon: its place is the one macOS last told.
    static let iconMargin: CGFloat = 8

    /// A press on the icon in the menu bar. macOS draws the bar in a process of its own and hands the press over as an event made inside
    /// OnlySky: its pid is always OnlySky's, whoever pressed, and the marker is gone. So the question is whether OnlySky has just pressed there.
    /// `icon` as `OwnPress.point`; nil: not known, and any press of OnlySky's counts.
    public static func iconVerdict(_ origin: InputOrigin?, icon: CGRect?, lastOwnPress: OwnPress?, now: TimeInterval) -> SelfInputVerdict {
        if origin?.sourceUserData == SyntheticEventMarker.userData { return .synthetic }
        guard let lastOwnPress, now - lastOwnPress.at < ownPressSeconds else { return .accepted }
        guard let icon else { return .ownProcess }
        return icon.insetBy(dx: -iconMargin, dy: -iconMargin).contains(lastOwnPress.point) ? .ownProcess : .accepted
    }
}

/// What the panel under the menu-bar icon can do, and how strictly each is checked.
public enum StatusMenuAction: String, CaseIterable, Sendable {
    case open, submit, stop, chooseDryRun, chooseAct, onboarding, settings, journal, quit
    /// «Ascolto continuo»: can open the microphone for good.
    case continuousListening
    /// «Ascolta solo me»: changes who may command.
    case onlyOwner
    /// «Avvisi»: takes away what the owner asked to be told, or done.
    case removeAlert
    /// «Ultima risposta»: only shows the last reply's text.
    case lastReply
    /// «Cosa dire»: only shows sentences.
    case help
    /// «Lavagna»: it listens from then on.
    case board
    /// The end of one background task.
    case stopTask
    /// The settings, for the missing API key.
    case apiKey

    /// Guarded: anything that starts a command, changes the mode, stops or quits OnlySky, or opens the
    /// settings. Opening the menu, the permissions window and the journal folder are standard.
    public var sensitivity: InputSensitivity {
        switch self {
        case .submit, .stop, .chooseDryRun, .chooseAct, .settings, .quit, .continuousListening, .onlyOwner, .removeAlert, .board, .stopTask, .apiKey: return .guarded
        case .open, .onboarding, .journal, .lastReply, .help: return .standard
        }
    }
}

/// The menu's typed-command field. Its Return is guarded; and text that OnlySky itself typed into it taints
/// the field, so a later Return (even the user's) cannot send it: the refused text is thrown away.
public struct CommandFieldGuard: Sendable {
    public private(set) var isTainted = false

    public init() {}

    /// The text changed; `origin` is the event behind the edit. An edit with no readable event (dictation,
    /// some input methods) does not taint.
    public mutating func textChanged(_ origin: InputOrigin?, ownPID: Int64) {
        if !SelfInputGuard.verdict(origin, sensitivity: .standard, ownPID: ownPID).isAccepted {
            isTainted = true
        }
    }

    /// Return was pressed: accepted only for a genuine event on untainted text. Clears the taint either way
    /// (the host empties the field).
    public mutating func submit(_ origin: InputOrigin?, ownPID: Int64) -> SelfInputVerdict {
        defer { isTainted = false }
        let verdict = SelfInputGuard.verdict(origin, sensitivity: StatusMenuAction.submit.sensitivity, ownPID: ownPID)
        guard verdict.isAccepted else { return verdict }
        return isTainted ? .synthetic : .accepted
    }

    /// The field was emptied (menu closed or opened).
    public mutating func reset() {
        isTainted = false
    }
}

/// Hiding OnlySky when its last ordinary window closes (and again when an approval ends), so macOS gives
/// focus back to the user's app. The bar, ring and approval panel cannot be hidden (`canHide = false`), so
/// they do not hold the hide back; a pending approval does (its panel must keep the keyboard).
public enum AppHiding {
    public static func shouldHide(otherWindowOpen: Bool, appActive: Bool, approvalPending: Bool) -> Bool {
        !otherWindowOpen && appActive && !approvalPending
    }
}
