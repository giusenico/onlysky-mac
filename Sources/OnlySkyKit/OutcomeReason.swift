// OnlySkyKit — why an action was not performed, as the journal keeps it (`outcomeReasons`, one per outcome,
// "" where there is none). A short fixed code plus the message the user already saw for it; nothing of the
// screen beyond what that message contains.
import Foundation

enum OutcomeReason: String, CaseIterable, Sendable {
    /// The planner's first action after a screenshot: another app, or (for actions that depend on it)
    /// another focused element than the screenshot showed.
    case screenChangedSinceScreenshot = "screen-changed-since-screenshot"
    /// `#N` is another element in the fresh table.
    case elementChanged = "element-changed"
    /// `#N` is not in the table the model saw.
    case elementMissing = "element-missing"
    /// After a slow decider: the focused element, its window or the app changed before the key or text.
    case focusChangedDuringCheck = "focus-changed-during-check"
    /// The platform answered stale (app no longer in front, element changed, hit-test, evicted snapshot), with why in a few
    /// fixed words and roles (`PointHitTesting.lastRefusal`) when it says so.
    case actorStale = "actor-stale"
    /// What the user approved changed before it ran (re-check after the panel, or the platform's stale).
    case changedAfterApproval = "changed-after-approval"
    /// After the panel the action needs another confirmation than the one given.
    case changedAfterConfirmation = "changed-after-confirmation"
    case excludedApp = "excluded-app"
    case secureInput = "secure-input"
    /// The app did not come back in front after the confirmation.
    case notFrontmost = "not-frontmost"
    /// An input action while the screen could not be read.
    case screenUnreadable = "screen-unreadable"
    /// The safety gate denied it.
    case denied = "denied"
    case confirmationDenied = "confirmation-denied"
    case confirmationTimeout = "confirmation-timeout"
    /// The turn may only look at the screen (`Admission.look`).
    case lookOnly = "look-only"
    /// Held while the owner was speaking (`SpeechHold`), and the words were for this turn: they came first.
    case ownerSpoke = "owner-spoke"
    /// Another text than the one the owner dictated (`TurnRun+Dictation`).
    case notTheirWords = "not-their-words"
    /// An order for later, with another app, page or window in front than where it was given (`AlertPlace`).
    case elsewhere = "elsewhere"

    /// The longest message kept in an entry.
    static let maxMessageLength = 200

    /// "code: message" (the message clipped to `maxMessageLength` characters, an ellipsis included); the
    /// code alone without a message.
    func entry(_ message: String?) -> String {
        guard let message, !message.isEmpty else { return rawValue }
        let clipped = message.count > Self.maxMessageLength
            ? String(message.prefix(Self.maxMessageLength - 1)) + "…"
            : message
        return "\(rawValue): \(clipped)"
    }
}
