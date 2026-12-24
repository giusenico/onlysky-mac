// OnlySkyApp — OnlySky's own drawn cursor on screen (dry-run and Guida): one `OverlayPanel` (click-through, never key or main,
// `canHide = false`, hidden from Accessibility, left out of OnlySky's own captures with the rest of its
// process) showing `CursorView`, placed exactly where `CursorModel.display` says.
//
// Every change is applied synchronously, in the same main-actor turn the model publishes it: the frame of
// each glide step (the model steps the glide itself, so the window is never anywhere the model does not
// know), and nil orders the window out at once, with no animation. Fades in (0.12 s) when the cursor appears
// or jumps, fades out (0.25 s) after the turn, unless Reduce Motion is on. As an `OverlayClearance` member
// (after the model) it orders the window out if it still touches a point Kit is about to hit-test.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

@MainActor
final class CursorWindowController: HitTestClearing {
    static let fadeInDuration: TimeInterval = 0.12

    private let model: CursorModel
    private let panel = OverlayPanel()
    private let host: AccessibilityHiddenHostingView<CursorView>
    private var subscription: AnyCancellable?
    private var shownAppearance: Int?
    private var fadingOut = false
    private var drawn = CursorCorner.bottomRight

    init(model: CursorModel) {
        self.model = model
        host = AccessibilityHiddenHostingView(rootView: CursorView(corner: .bottomRight))
        panel.contentView = host
        subscription = model.$display.sink { [weak self] display in self?.update(display) }
    }

    /// Before each `willPerform`: the screens (to keep the cursor whole on one) and Reduce Motion.
    func syncEnvironment() {
        model.reduceMotion = Self.reduceMotion
        guard let height = MainScreen.height else {
            model.screens = []
            return
        }
        model.screens = NSScreen.screens.map { ScreenGeometry.topLeftRect(fromAppKit: $0.frame, mainScreenHeight: height) }
    }

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func update(_ display: CursorDisplay?) {
        guard let display, let height = MainScreen.height else {
            hide()
            return
        }
        let reduceMotion = Self.reduceMotion
        if drawn != display.corner {
            host.rootView = CursorView(corner: display.corner)
            drawn = display.corner
        }
        let frame = ScreenGeometry.appKitRect(fromTopLeft: display.frame, mainScreenHeight: height)
        // No unhide here: `canHide = false` keeps the cursor up, and the owner's ⌘H must stay in effect.
        panel.setFrame(frame, display: true)
        host.frame = NSRect(origin: .zero, size: frame.size)
        if display.isFadingOut {
            fadingOut = true
            guard !reduceMotion else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = CursorModel.fadeDuration
                panel.animator().alphaValue = 0
            }
            return
        }
        let appeared = display.appearance != shownAppearance || !panel.isVisible
        shownAppearance = display.appearance
        if appeared && !reduceMotion {
            fadingOut = false
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeInDuration
                panel.animator().alphaValue = 1
            }
        } else if appeared || fadingOut {
            // Appears with Reduce Motion, or comes back from a fade that was called off: at once.
            fadingOut = false
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }

    private func hide() {
        panel.orderOut(nil)
        panel.alphaValue = 1
        shownAppearance = nil
        fadingOut = false
    }

    func clear(boxes: [CGRect]) {
        guard panel.isVisible, let height = MainScreen.height else { return }
        let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
        if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { hide() }
    }
}
