// OnlySkyApp — windows that must never get in the agent's way: the bar, the confirmation ring, OnlySky's drawn
// cursor and the click's ripple.
//
// The platform layer hit-tests the click point with Accessibility before every click; an OnlySky window
// returned there would make every action stale. So these panels are borderless, non-activating, never key
// or main, always on top, click-through (`ignoresMouseEvents`), out of window cycling and the Windows menu,
// and hidden from Accessibility (no element, no role, no children, no hit-test result). On top of that, the
// ring is drawn outside the frame waiting for confirmation, the cursor never covers the current target (nor
// passes over it while gliding: `CursorGeometry`), the ripple is drawn only once its click was performed
// (`ClickRippleModel`), and the bar steps aside when it comes close to the target or the frame waiting for
// confirmation, and is off screen while OnlySky acts in Azione unless it has a reply to show (`BarModel`).
import AppKit
import SwiftUI

final class OverlayPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        // Stays up when OnlySky hides itself (or the user presses ⌘H while OnlySky is active).
        canHide = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        setAccessibilityElement(false)
        setAccessibilityRole(nil)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }
    override func accessibilityChildren() -> [Any]? { nil }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

/// A plain view invisible to Accessibility (the ring's strips).
class AccessibilityHiddenView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
        setAccessibilityRole(nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }
    override func accessibilityChildren() -> [Any]? { nil }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

/// SwiftUI content invisible to Accessibility (the bar).
final class AccessibilityHiddenHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) {
        super.init(rootView: rootView)
        setAccessibilityElement(false)
        setAccessibilityRole(nil)
    }

    @MainActor required init?(coder: NSCoder) {
        nil
    }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }
    override func accessibilityChildren() -> [Any]? { nil }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

enum MainScreen {
    /// The menu-bar screen: AppKit's global origin and the contract's (0, 0).
    static var screen: NSScreen? { NSScreen.screens.first }

    static var height: CGFloat? { screen?.frame.height }
}

/// OnlySky hides itself when its last ordinary window closes (so focus goes back to the user's app). The
/// overlays and the approval panel cannot be hidden (`canHide = false`). Only the approval panel, as a
/// second line, unhides the app — without activating it — before it is ordered in: the bar and the ring do
/// not, so updating them never undoes the owner's ⌘H.
@MainActor
enum AppVisibility {
    static func ensureUnhidden() {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
    }
}
