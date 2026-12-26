// OnlySkyApp — the window of «cosa posso dire?» (`HelpModel`). Like the board's, and unlike the other overlays, it takes the mouse where it is (a
// click turns the page) and shows itself to Accessibility, so that VoiceOver reads it. It never becomes key or main and never activates OnlySky,
// everything around it is the app's in front, and it is left out of OnlySky's own captures with the rest of its process. It floats under the
// confirmation: nothing that waits for a yes is ever behind it.
//
// On the bar's screen, off the bar (`HelpGeometry`), which keeps off it too. It fades in (0.18 s) unless Reduce Motion is on, and goes at once,
// in the same main-actor turn the model says so. As an `OverlayClearance` member (after the model) it orders itself out if it still touches a point
// Kit is about to hit-test.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

private final class HelpPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if !ApprovalPanel.isPostedByOnlySky(event) { super.sendEvent(event) }
    }
}

/// The window is never key: every click is a first click.
private final class HelpHostingView: NSHostingView<HelpView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class HelpWindowController: HitTestClearing {
    private let model: HelpModel
    private let panel = HelpPanel()
    private let host: HelpHostingView
    /// Measures the pages, never on screen.
    private let ruler: NSHostingView<HelpView>
    private var subscription: AnyCancellable?
    /// Where the pages go and how big they are, from when the list opens until it goes.
    private var place: (room: CGRect, tallest: CGFloat, size: BarTextSize)?
    private var shownPages: [HelpPage] = []

    /// The bar's window (AppKit) while it is up.
    var bar: () -> CGRect? = { nil }

    init(model: HelpModel) {
        self.model = model
        let nothing = HelpView(page: .empty)
        host = HelpHostingView(rootView: nothing)
        ruler = NSHostingView(rootView: nothing)
        panel.contentView = host
        model.windowFrame = { [weak self] in
            guard let frame = self?.visibleFrame, let height = MainScreen.height else { return nil }
            return ScreenGeometry.topLeftRect(fromAppKit: frame, mainScreenHeight: height)
        }
        model.pointerIsOver = { [weak self] in self?.visibleFrame.map { NSMouseInRect(NSEvent.mouseLocation, $0, false) } ?? false }
        subscription = model.$page.sink { [weak self] page in self?.update(page) }
    }

    /// AppKit coordinates; nil while it is out.
    var visibleFrame: CGRect? { panel.isVisible ? panel.frame : nil }

    private func update(_ page: HelpPage?) {
        guard let page else { return takeOut() }
        if place == nil || shownPages != model.pages { place = findPlace() }
        shownPages = model.pages
        guard let place else { return takeOut() }
        let view = HelpView(page: page, size: place.size, maxWidth: place.room.width) { [weak model] in model?.turn() }
        host.rootView = view
        panel.setFrame(HelpGeometry.frame(measure(page, place.size, place.room.width), tallest: place.tallest, in: place.room), display: true)
        panel.setAccessibilityLabel(HelpTexts.title)
        panel.invalidateShadow()
        guard !panel.isVisible else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduceMotion ? 1 : 0
        // Not `makeKey`: the focus stays in the owner's app.
        panel.orderFrontRegardless()
        guard !reduceMotion else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = BarWindowController.fadeDuration
            panel.animator().alphaValue = 1
        }
    }

    /// The bar's screen, else the pointer's; the largest text, up to the bar's own, at which every page has room.
    private func findPlace() -> (room: CGRect, tallest: CGFloat, size: BarTextSize)? {
        let bar = bar(), screens = NSScreen.screens, pointer = NSEvent.mouseLocation
        guard let screen = bar.flatMap({ bar in screens.first { $0.frame.contains(CGPoint(x: bar.midX, y: bar.midY)) } })
            ?? screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? MainScreen.screen else { return nil }
        let room = HelpGeometry.room(in: screen.visibleFrame, bar: bar, size: model.textSize())
        let (size, tallest) = BarGeometry.fitting(model.textSize(), in: room.size) { size in
            let sizes = model.pages.map { measure($0, size, room.width) }
            return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
        }
        return (room, tallest.height, size)
    }

    private func measure(_ page: HelpPage, _ size: BarTextSize, _ maxWidth: CGFloat) -> CGSize {
        ruler.rootView = HelpView(page: page, size: size, maxWidth: maxWidth)
        ruler.layoutSubtreeIfNeeded()
        return ruler.fittingSize
    }

    private func takeOut() {
        place = nil
        panel.orderOut(nil)
    }

    func clear(boxes: [CGRect]) {
        if let frame = model.windowFrame(), OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { takeOut() }
    }
}
