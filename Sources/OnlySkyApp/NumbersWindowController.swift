// OnlySkyApp — the numbers over the controls, on screen: one `OverlayPanel` for each display that has any (click-through, never key or main,
// hidden from Accessibility, left out of OnlySky's own captures with the rest of its process), exactly where `NumbersModel.boards` says.
//
// Every change is applied synchronously, in the same main-actor turn the model publishes it, and nothing fades: a number is there to be
// read at once and must be gone at once. As an `OverlayClearance` member (after the model) it orders out any window that still touches a
// point Kit is about to hit-test.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

@MainActor
final class NumbersWindowController: HitTestClearing {
    /// As many as were ever up at once; the first ones show `shown`, in order.
    private var panels: [OverlayPanel] = []
    private var shown: [NumberBoard] = []
    private var subscription: AnyCancellable?

    init(model: NumbersModel) {
        subscription = model.$boards.sink { [weak self] boards in self?.update(boards) }
        model.screens = Self.screens
    }

    private static func screens() -> [CGRect] {
        guard let height = MainScreen.height else { return [] }
        return NSScreen.screens.map { ScreenGeometry.topLeftRect(fromAppKit: $0.frame, mainScreenHeight: height) }
    }

    private func update(_ boards: [NumberBoard]) {
        guard let height = MainScreen.height else { return panels.forEach { $0.orderOut(nil) } }
        while panels.count < boards.count { panels.append(OverlayPanel()) }
        for (index, panel) in panels.enumerated() {
            guard index < boards.count else {
                panel.orderOut(nil)
                continue
            }
            if panel.isVisible, index < shown.count, shown[index] == boards[index] { continue }
            panel.contentView = AccessibilityHiddenHostingView(rootView: NumberBadgesView(board: boards[index]))
            panel.setFrame(ScreenGeometry.appKitRect(fromTopLeft: boards[index].frame, mainScreenHeight: height), display: true)
            // No unhide here: `canHide = false` keeps it up, and the owner's ⌘H must stay in effect.
            panel.orderFrontRegardless()
        }
        shown = boards
    }

    func clear(boxes: [CGRect]) {
        guard let height = MainScreen.height else { return }
        for panel in panels where panel.isVisible {
            let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
            if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { panel.orderOut(nil) }
        }
    }
}
