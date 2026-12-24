// OnlySkyAppCore — which mode the status menu and the settings radio show: the mode the RUNNING session is
// in, never just the requested one. A requested mode that is not running yet is shown as pending: «… — in
// attivazione…» during the short debounce, «… — attivo al termine del task in background» while the
// rebuild waits for a background task (`SessionCoordinator`).
import Combine
import Foundation
import OnlySkyContract

public struct ModeDisplay: Equatable, Sendable {
    public static var switchingSuffix: String { tr("in attivazione…", "switching…") }
    public static var waitingSuffix: String { tr("attivo al termine del compito in background", "starts when the background task ends") }
    /// The settings' control next to a pending line: back to the running mode.
    public static var cancelSwitchTitle: String { tr("Annulla il cambio", "Cancel the Switch") }
    public static var pendingSwitchText: String { tr("Cambio di modalità in sospeso", "Waiting to switch modes") }

    /// The running session's mode (the settings' mode when there is no session yet).
    public let selected: ExecutionMode
    /// The requested mode, while it is not running yet.
    public let pending: ExecutionMode?
    public let waitingForBackgroundTask: Bool

    public init(running: ExecutionMode?, desired: ExecutionMode, waitingForBackgroundTask: Bool) {
        selected = running ?? desired
        pending = desired == selected ? nil : desired
        self.waitingForBackgroundTask = waitingForBackgroundTask
    }

    /// «Azione — attivo al termine del compito in background» for the pending mode; nil for the others (the
    /// host keeps its own title).
    public func pendingTitle(for mode: ExecutionMode) -> String? {
        guard mode == pending else { return nil }
        return "\(Self.name(of: mode)) — \(waitingForBackgroundTask ? Self.waitingSuffix : Self.switchingSuffix)"
    }

    /// The mode «Annulla il cambio» requests (the running one) while a switch is pending; nil otherwise.
    /// Requesting it drops the pending rebuild (`SessionCoordinator`: back to what is running).
    public var revertMode: ExecutionMode? {
        pending == nil ? nil : selected
    }

    public static func name(of mode: ExecutionMode) -> String {
        mode == .act ? tr("Azione", "Act") : tr("Guida", "Guide")
    }
}

/// `ModeDisplay` for SwiftUI (the settings radio) and Combine (the status menu).
@MainActor
public final class ModeStatus: ObservableObject {
    @Published public private(set) var display: ModeDisplay

    public init(display: ModeDisplay = ModeDisplay(running: nil, desired: .dryRun, waitingForBackgroundTask: false)) {
        self.display = display
    }

    func update(_ newDisplay: ModeDisplay) {
        if newDisplay != display { display = newDisplay }
    }
}
