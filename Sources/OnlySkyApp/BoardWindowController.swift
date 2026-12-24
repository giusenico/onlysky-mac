// OnlySkyApp — the live board's window: the one overlay the owner can touch.
//
// Unlike the others (`OverlayPanel`) it takes the mouse and shows itself to Accessibility: its buttons work, it is dragged by its
// background, resized from its edges, and the wheel scrolls the drawing. Like them it never becomes key or main and never activates
// OnlySky (a click on a button leaves the focus where it was, so the owner's typing and OnlySky's go on in their app), it is on every
// Space, and it stays when OnlySky hides itself. It floats under the other overlays and under the confirmation (`.modalPanel`):
// nothing that waits for a yes is ever behind it.
//
// Events that OnlySky itself posted are dropped here, before any button sees them; the buttons check once more (`UserInput`).
//
// Never over a click target: `BoardModel` puts it aside when Kit is about to hit-test a point on it, or when a confirmation is about
// something under it; this window follows in the same main-actor turn, with no animation. As an `OverlayClearance` member (after the
// model) it orders itself out if it still touches such a square. It fades in (0.18 s) unless Reduce Motion is on; it always goes at once.
//
// Its frame is remembered (`BoardWindowFrame`); a board that only stepped aside comes back exactly where it was.
import AppKit
import Combine
import OnlySkyAppCore
import SwiftUI

private final class BoardPanel: NSPanel {
    /// Whether a press at a point (from the top left corner) moves the window.
    var drags: ((CGPoint) -> Bool)?

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: BoardWindowFrame.least), styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered, defer: true
        )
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
        minSize = BoardWindowFrame.least
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        languageChanged()
    }

    func languageChanged() {
        setAccessibilityLabel(BoardTexts.menuTitle)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        guard !ApprovalPanel.isPostedByOnlySky(event) else { return }
        // Not `isMovableByWindowBackground`: to AppKit the whole SwiftUI view is background, its buttons too.
        let place = CGPoint(x: event.locationInWindow.x, y: frame.height - event.locationInWindow.y)
        if event.type == .leftMouseDown, drags?(place) == true {
            performDrag(with: event)
        } else {
            super.sendEvent(event)
        }
    }
}

/// The window is never key: every click is a first click. The wheel goes to the drawing.
private final class BoardHostingView: NSHostingView<BoardView> {
    /// A wheel without precise deltas counts lines.
    static let linePoints: CGFloat = 12

    var onScroll: ((CGSize) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func scrollWheel(with event: NSEvent) {
        let unit = event.hasPreciseScrollingDeltas ? 1 : Self.linePoints
        onScroll?(CGSize(width: event.scrollingDeltaX * unit, height: event.scrollingDeltaY * unit))
    }
}

@MainActor
final class BoardWindowController: NSObject, NSWindowDelegate, HitTestClearing {
    static let fadeDuration: TimeInterval = 0.18

    private let model: BoardModel
    private let stage: BoardStage
    private let store: PreferenceStoring
    private let panel = BoardPanel()
    private let host: BoardHostingView
    private var subscriptions: Set<AnyCancellable> = []
    /// The frame was chosen since the board opened: stepping aside does not choose again.
    private var isPlaced = false

    init(model: BoardModel, stage: BoardStage, store: PreferenceStoring) {
        self.model = model
        self.stage = stage
        self.store = store
        host = BoardHostingView(rootView: BoardView(model: model, stage: stage, animates: false))
        super.init()
        // The window has the size the owner gives it, not the one its content would like.
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.onScroll = { [weak stage] step in stage?.scroll(by: step) }
        panel.contentView = host
        panel.drags = { [weak panel, weak stage] point in
            guard let panel, let stage else { return false }
            return stage.dragsWindow(at: point, in: panel.frame.size)
        }
        panel.delegate = self
        model.windowFrame = { [weak self] in self?.frame }
        // The values, not the model: it publishes before it stores them.
        model.$display.map { $0 != nil }.removeDuplicates()
            .combineLatest(model.$isAside.removeDuplicates())
            .sink { [weak self] isOpen, isAside in self?.update(isOpen: isOpen, isAside: isAside) }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } }
            .store(in: &subscriptions)
    }

    /// In top-left screen points; nil while it is not on screen.
    private var frame: CGRect? {
        guard panel.isVisible, let height = MainScreen.height else { return nil }
        return ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
    }

    private func update(isOpen: Bool, isAside: Bool) {
        guard isOpen, !isAside else {
            if !isOpen { isPlaced = false }
            takeOut()
            return
        }
        guard !panel.isVisible else { return }
        if !isPlaced {
            isPlaced = true
            place(from: BoardWindowFrame.load(from: store))
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        host.rootView = BoardView(model: model, stage: stage, animates: !reduceMotion)
        panel.alphaValue = reduceMotion ? 1 : 0
        // Not `makeKey`: the focus stays in the owner's app.
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        guard !reduceMotion else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            panel.animator().alphaValue = 1
        }
    }

    /// Off screen, with nothing left moving in it.
    var visibleFrame: CGRect? { panel.isVisible ? panel.frame : nil }

    private func takeOut() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        host.rootView = BoardView(model: model, stage: stage, animates: false)
    }

    func languageChanged() {
        panel.languageChanged()
        model.languageChanged()
    }

    private func place(from saved: CGRect?) {
        let location = NSEvent.mouseLocation
        let screens = NSScreen.screens
        guard let pointer = screens.first(where: { NSMouseInRect(location, $0.frame, false) }) ?? MainScreen.screen else { return }
        let frame = BoardWindowFrame.opening(saved: saved, screens: screens.map(\.visibleFrame), pointer: pointer.visibleFrame)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }

    /// Its display may be gone.
    private func screensChanged() {
        if isPlaced { place(from: panel.frame) }
    }

    func clear(boxes: [CGRect]) {
        if let frame, OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { takeOut() }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) { remember() }
    func windowDidResize(_ notification: Notification) {
        panel.invalidateShadow()
        remember()
    }

    private func remember() {
        if panel.isVisible { BoardWindowFrame.save(panel.frame, in: store) }
    }
}
