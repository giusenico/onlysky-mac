import CoreGraphics
import Foundation

/// Whether somebody could be sitting at a Mac they have not unlocked: the lock screen, or another user's session in front.
public enum ScreenLock {
    public static var isLocked: Bool {
        // No session at all (a daemon, a test runner over ssh): nothing to say.
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return isLocked(session)
    }

    /// The system sets the first key only while the screen is locked.
    static func isLocked(_ session: [String: Any]) -> Bool {
        (session["CGSSessionScreenIsLocked"] as? Bool) == true || (session[kCGSessionOnConsoleKey as String] as? Bool) == false
    }
}
