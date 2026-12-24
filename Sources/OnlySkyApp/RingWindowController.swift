// OnlySkyApp — the ring «in attesa di conferma»: four thin dashed amber strips just outside a confirmation's
// frame while the approval panel is up, clamped to its screen so the whole ring is visible
// (`ConfirmationGeometry.highlight`), so no OnlySky window ever covers the point the platform hit-tests.
// It is ordered out synchronously when the prompt ends, before Kit hears the answer, so it is gone before
// the platform's hit-test; and like every overlay its strips are click-through, never key, hidden from
// Accessibility (no element, no hit-test result), `canHide = false`, and left out of OnlySky's own
// captures (Kit's capturer excludes OnlySky's whole process). (Where OnlySky acts is shown by its own
// cursor, `CursorWindowController`.)
import AppKit
import Combine
import OnlySkyAppCore

@MainActor
final class RingWindowController: HitTestClearing {
    private let strips: [OverlayPanel]
    private let views: [RingStripView]
    private var subscription: AnyCancellable?

    init(model: RingModel) {
        let views = (0..<4).map { _ in RingStripView(frame: NSRect(x: 0, y: 0, width: 10, height: 10)) }
        self.views = views
        strips = views.map { view in
            let panel = OverlayPanel()
            panel.contentView = view
            return panel
        }
        subscription = model.$display.sink { [weak self] display in
            self?.update(display)
        }
    }

    private func update(_ display: RingDisplay?) {
        guard let display, let rect = Self.rect(for: display) else {
            strips.forEach { $0.orderOut(nil) }
            return
        }
        // No unhide here: `canHide = false` keeps the ring up, and the owner's ⌘H must stay in effect.
        let rects = OverlayGeometry.ringStrips(
            around: rect, thickness: RingDisplay.thickness(display.style), gap: RingDisplay.gap
        )
        for ((panel, view), stripRect) in zip(zip(strips, views), rects) {
            panel.setFrame(stripRect, display: true)
            view.needsDisplay = true
            panel.orderFrontRegardless()
        }
    }

    /// An `OverlayClearance` member (after the model): any strip still on a square Kit is about to hit-test
    /// goes at once.
    func clear(boxes: [CGRect]) {
        guard let height = MainScreen.height else { return }
        for panel in strips where panel.isVisible {
            let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
            if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { panel.orderOut(nil) }
        }
    }

    /// The rect (AppKit points) the strips go around: the frame clamped to its screen. nil when it cannot be
    /// placed (no screen, or the frame is on none).
    private static func rect(for display: RingDisplay) -> CGRect? {
        guard let height = MainScreen.height else { return nil }
        return ConfirmationGeometry.highlight(
            forTopLeft: display.frame, mainScreenHeight: height,
            screens: NSScreen.screens.map(\.frame), outset: ConfirmationGeometry.ringOutset
        )
    }
}

/// One strip of the ring, invisible to Accessibility: amber dashes along its length (`RingDashes`).
final class RingStripView: AccessibilityHiddenView {
    override func draw(_ dirtyRect: NSRect) {
        RingDashes.draw(in: bounds)
    }
}
