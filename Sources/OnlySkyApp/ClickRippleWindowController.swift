// OnlySkyApp — Azione: the click's ripple on screen: one `OverlayPanel` (click-through, never key or main,
// `canHide = false`, hidden from Accessibility, left out of OnlySky's own captures with the rest of its process)
// showing `ClickRippleView`, exactly where `ClickRippleModel.display` says.
//
// Every change is applied synchronously, in the same main-actor turn the model publishes it; nil orders the window
// out at once, with no animation. As an `OverlayClearance` member (after the model) it orders the window out if it
// still touches a point Kit is about to hit-test.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

@MainActor
final class ClickRippleWindowController: HitTestClearing {
    private let panel = OverlayPanel()
    private let host: AccessibilityHiddenHostingView<ClickRippleView>
    private var subscription: AnyCancellable?

    init(model: ClickRippleModel) {
        host = AccessibilityHiddenHostingView(rootView: Self.nothing)
        panel.contentView = host
        subscription = model.$display.sink { [weak self] display in self?.update(display) }
    }

    /// No clock runs while the window is out.
    private static var nothing: ClickRippleView { ClickRippleView(display: nil, start: nil, reduceMotion: false) }

    private func update(_ display: ClickRippleDisplay?) {
        guard let display, let height = MainScreen.height else {
            hide()
            return
        }
        host.rootView = ClickRippleView(
            display: display, start: Date(), reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
        let frame = ScreenGeometry.appKitRect(fromTopLeft: display.frame, mainScreenHeight: height)
        panel.setFrame(frame, display: true)
        host.frame = NSRect(origin: .zero, size: frame.size)
        // No unhide here: `canHide = false` keeps it up, and the owner's ⌘H must stay in effect.
        panel.orderFrontRegardless()
    }

    private func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        host.rootView = Self.nothing
    }

    func clear(boxes: [CGRect]) {
        guard panel.isVisible, let height = MainScreen.height else { return }
        let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
        if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { hide() }
    }
}
