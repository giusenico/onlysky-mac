// OnlySkyKit — when the planner may not look at the screen, checked on the element table read
// right before every screenshot and before the planner starts:
// - the frontmost app is excluded (password managers, Keychain Access, OnlySky itself): nothing is
//   captured. Matching is the safety policy's own (`SafetyPolicy.isExcluded`, the rule the gate applies to
//   actions): case-insensitive, and an ID that has an excluded ID as a dot-separated prefix is excluded too
//   (`com.1password.1password.helper`). Excluded
//   apps' windows elsewhere on screen are left out of the frame by the capturer itself
//   (`LiveComposition.makeCapturer`), so this check is about the app the planner would act on;
// - the table is empty even after the wait for it (`TurnRun.readTableForPlanner`): both checks are made on the window
//   in front as the window server lists it (`FrontWindow`), and the planner goes on by screenshot. An app with no window
//   at all (its last one was just closed, the Finder's desktop) hides nothing: the screen shows the others, and is
//   captured (after «chiudimi WhatsApp» the next request must not be refused here). An app with no bundle ID
//   (nothing says it is not an excluded one), or a window server nobody asked: nothing is captured;
// - the frontmost window is on none of the displays: no screenshot can show it. On any of them it may be looked at: the
//   capturer takes the display it is on, and the frame says where that lies (`CapturedFrame.origin`).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// What the window server says of the app in front, asked for when its element table is empty.
enum WindowInFront: Equatable, Sendable {
    /// Not asked, or nobody to ask.
    case unknown
    /// The app has no window on screen.
    case noWindow
    case window(FrontWindow)
}

struct CaptureGuard: Sendable {
    /// OnlySky's bundle identifier (`scripts/make-app.sh`): never captured, whatever the policy says.
    static let ownBundleID = SafetyPolicy.ownBundleID

    let excludedBundleIDs: Set<String>
    /// The displays connected now; empty when unknown (the display check is then skipped).
    let displays: @Sendable () -> DisplayLayout

    /// Why `table`'s frontmost app may not be captured, or nil when it may. `front`: asked for when the table is empty.
    func refusal(for table: UISnapshot, front: WindowInFront = .unknown) -> String? {
        if Self.isExcluded(table.bundleID, by: excludedBundleIDs) {
            return Messages.captureExcludedApp(table.appName)
        }
        if table.elements.isEmpty {
            switch front {
            case .window(let window): return refusal(for: window)
            case .noWindow where !Self.isBlank(table.bundleID): return nil
            case .noWindow, .unknown: return Messages.emptyTableForPlanner
            }
        }
        if Self.isOffScreen(table, displays()) { return Messages.windowOffScreen }
        return nil
    }

    func isExcluded(_ table: UISnapshot) -> Bool {
        Self.isExcluded(table.bundleID, by: excludedBundleIDs)
    }

    /// The same two checks on the window in front, for an app whose elements cannot be read.
    private func refusal(for front: FrontWindow) -> String? {
        if Self.isBlank(front.bundleID) || Self.isExcluded(front.bundleID.trimmingCharacters(in: .whitespacesAndNewlines), by: excludedBundleIDs) {
            return Messages.captureExcludedApp(front.appName)
        }
        let displays = displays().bounds
        if !displays.isEmpty, front.frame.isEmpty || !displays.contains(where: front.frame.intersects) { return Messages.windowOffScreen }
        return nil
    }

    private static func isBlank(_ bundleID: String) -> Bool {
        bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The safety policy's matching (`SafetyPolicy.isExcluded`), on `excluded`: case-insensitive, and an
    /// excluded ID also covers IDs that continue it after a dot (helpers, extensions).
    /// `com.1password.1password` covers `com.1password.1password.helper`, not `com.1password.1password2`.
    static func isExcluded(_ bundleID: String, by excluded: Set<String>) -> Bool {
        SafetyPolicy(excludedBundleIDs: excluded).isExcluded(bundleID: bundleID)
    }

    /// True when the table has elements and none of them is on a display, even in part. An empty table cannot tell, and passes
    /// (`refusal` asks the window server); so does any table when the displays are not known.
    static func isOffScreen(_ table: UISnapshot, _ displays: DisplayLayout) -> Bool {
        let frames = table.elements.map(\.frame).filter { !$0.isEmpty }
        guard !frames.isEmpty, !displays.bounds.isEmpty else { return false }
        return !frames.contains { displays.bounds.contains(where: $0.intersects) }
    }
}
