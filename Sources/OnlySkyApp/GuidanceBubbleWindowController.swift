// OnlySkyApp — Guida's note bubble on screen: one `OverlayPanel` (click-through, never key or main,
// `canHide = false`, hidden from Accessibility, left out of OnlySky's own captures with the rest of its
// process) showing `GuidanceBubbleView` exactly where `GuidanceModel.bubble` says: beside OnlySky's cursor,
// never on the 44 pt square around the point the owner has to click (`GuidanceGeometry`).
//
// Changes are applied synchronously in the same main-actor turn the model publishes them; nil orders the
// window out at once, with no animation. Fades in (0.12 s) unless Reduce Motion is on. The window server draws its shadow. As an
// `OverlayClearance` member (after the model) it orders the window out if it still touches a point Kit is
// about to hit-test.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

@MainActor
final class GuidanceBubbleWindowController: HitTestClearing {
    static let fadeInDuration: TimeInterval = 0.12

    private let panel = OverlayPanel()
    private let host: AccessibilityHiddenHostingView<GuidanceBubbleView>
    private var subscription: AnyCancellable?
    private var shown: GuidanceBubbleDisplay?

    init(model: GuidanceModel) {
        host = AccessibilityHiddenHostingView(rootView: GuidanceBubbleView(note: "", size: CGSize(width: 10, height: 10)))
        panel.contentView = host
        panel.hasShadow = true
        subscription = model.$bubble.sink { [weak self] bubble in self?.update(bubble) }
    }

    private func update(_ bubble: GuidanceBubbleDisplay?) {
        guard let bubble, let height = MainScreen.height else {
            hide()
            return
        }
        let frame = ScreenGeometry.appKitRect(fromTopLeft: bubble.frame, mainScreenHeight: height)
        if bubble.note != shown?.note || bubble.frame.size != shown?.frame.size {
            host.rootView = GuidanceBubbleView(note: bubble.note, size: bubble.frame.size)
        }
        // No unhide here: `canHide = false` keeps the bubble up, and the owner's ⌘H must stay in effect.
        panel.setFrame(frame, display: true)
        host.frame = NSRect(origin: .zero, size: frame.size)
        panel.invalidateShadow()
        let appeared = shown == nil || !panel.isVisible
        shown = bubble
        guard appeared else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeInDuration
                panel.animator().alphaValue = 1
            }
        }
    }

    private func hide() {
        panel.orderOut(nil)
        panel.alphaValue = 1
        shown = nil
    }

    func clear(boxes: [CGRect]) {
        guard panel.isVisible, let height = MainScreen.height else { return }
        let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
        if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { hide() }
    }
}
