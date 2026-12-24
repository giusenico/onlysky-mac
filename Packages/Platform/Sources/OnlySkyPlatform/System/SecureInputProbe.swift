import Carbon.HIToolbox
import Foundation
import OnlySkyContract

/// Whether secure keyboard input is on: a password field has focus somewhere, Terminal's "Secure
/// Keyboard Entry" is enabled, or an app left it on. While it is on, macOS delivers no key events to
/// event taps, so `EventTapMonitor` cannot hear the double-Escape kill switch. `SystemActor`
/// therefore refuses every input action (`refusalMessage`), and a session can ask before starting an
/// act-mode turn. Check-only, cheap (`IsSecureEventInputEnabled`), never prompts.
public struct SecureInputProbe: Sendable {
    private let read: @Sendable () -> Bool

    public init(_ read: @escaping @Sendable () -> Bool) {
        self.read = read
    }

    /// Read now, every time.
    public var isEnabled: Bool { read() }

    public static let system = SecureInputProbe { IsSecureEventInputEnabled() }

    /// The start of the `.failed` message of every action refused (or interrupted) because secure
    /// input is on.
    public static let refusalMessage = "inserimento sicuro attivo: il tasto Esc non mi raggiungerebbe, quindi non agisco"

    /// Whether `outcome` is such a refusal: the session should stop the turn and say why.
    public static func isRefusal(_ outcome: ActionOutcome) -> Bool {
        guard case .failed(let message) = outcome else { return false }
        return message.hasPrefix(refusalMessage)
    }
}
