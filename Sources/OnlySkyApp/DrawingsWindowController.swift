// OnlySkyApp — what OnlySky draws over the apps, on screen: one small `OverlayPanel` for each mark and one for the card (click-through,
// never key or main, `canHide = false`, hidden from Accessibility, left out of OnlySky's own captures with the rest of its process),
// exactly where `DrawingsModel.display` says.
//
// Every change is applied synchronously, in the same main-actor turn the model publishes it; what goes, goes at once. What appears fades in
// (0.12 s) unless Reduce Motion is on. As an `OverlayClearance` member (after the model) it orders out any window that still touches a
// point Kit is about to hit-test.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

@MainActor
final class DrawingsWindowController: HitTestClearing {
    static let fadeInDuration: TimeInterval = 0.12

    /// As many as were ever up at once (`ScreenDrawing.maxMarks` at most); the first ones show `shown.marks`, in order.
    private var markPanels: [OverlayPanel] = []
    private let cardPanel = OverlayPanel()
    private var shown = DrawingsDisplay()
    private var subscription: AnyCancellable?

    init(model: DrawingsModel) {
        cardPanel.hasShadow = true
        subscription = model.$display.sink { [weak self] display in self?.update(display) }
        model.screens = Self.screens
    }

    /// The card while it is up (AppKit), for the bar to leave it clear.
    var cardFrame: CGRect? { cardPanel.isVisible ? cardPanel.frame : nil }

    /// The one with the keyboard first.
    private static func screens() -> [DrawingScreen] {
        guard let height = MainScreen.height else { return [] }
        let main = NSScreen.main
        return ([main].compactMap(\.self) + NSScreen.screens.filter { $0 != main }).map { screen in
            DrawingScreen(
                frame: ScreenGeometry.topLeftRect(fromAppKit: screen.frame, mainScreenHeight: height),
                visible: ScreenGeometry.topLeftRect(fromAppKit: screen.visibleFrame, mainScreenHeight: height)
            )
        }
    }

    private func update(_ display: DrawingsDisplay) {
        let marks = MainScreen.height == nil ? [] : display.marks
        while markPanels.count < marks.count { markPanels.append(OverlayPanel()) }
        for (index, panel) in markPanels.enumerated() {
            guard index < marks.count else {
                panel.orderOut(nil)
                continue
            }
            let isSame = index < shown.marks.count && shown.marks[index] == marks[index]
            if !isSame || !panel.isVisible { show(DrawnMarkView(mark: marks[index]), at: marks[index].frame, in: panel) }
        }
        if let card = display.card {
            if card != shown.card || !cardPanel.isVisible {
                show(DrawnCardView(card: card.card, size: card.frame.size), at: card.frame, in: cardPanel)
                cardPanel.invalidateShadow()
            }
        } else {
            cardPanel.orderOut(nil)
        }
        shown = display
    }

    private func show(_ view: some View, at frame: CGRect, in panel: OverlayPanel) {
        guard let height = MainScreen.height else { return }
        let appears = !panel.isVisible
        let frame = ScreenGeometry.appKitRect(fromTopLeft: frame, mainScreenHeight: height)
        panel.contentView = AccessibilityHiddenHostingView(rootView: view)
        panel.setFrame(frame, display: true)
        // No unhide here: `canHide = false` keeps it up, and the owner's ⌘H must stay in effect.
        let fades = appears && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = fades ? 0 : 1
        panel.orderFrontRegardless()
        guard fades else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeInDuration
            panel.animator().alphaValue = 1
        }
    }

    func clear(boxes: [CGRect]) {
        guard let height = MainScreen.height else { return }
        for panel in markPanels + [cardPanel] where panel.isVisible {
            let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
            if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { panel.orderOut(nil) }
        }
    }
}
