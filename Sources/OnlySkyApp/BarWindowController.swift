// OnlySkyApp — the bar's window: one `OverlayPanel` on the screen where OnlySky last acted in this turn, else on the one the
// pointer is on (pinned there while it stays up), at the bottom centre above the Dock or wherever it hides less of the owner's work (`BarGeometry.placement`). Like every overlay it is click-through, never key or
// main, `canHide = false`, hidden from Accessibility, and left out of OnlySky's own captures (Kit's capturer
// excludes OnlySky's whole process).
//
// Never over a click target: `BarModel.display` is only a small pill while the session acts in Azione (unless a reply given
// beside the task is up), and the window is ordered out whenever the bar would come within 12 pt of a keep-out
// frame (the current action's target, the frame a confirmation is about, the squares Kit is about to hit-test) —
// synchronously, in the same main-actor turn the model publishes, with no animation. As an `OverlayClearance`
// member (after the model) it orders the window out if it still touches such a square. Fades in (0.18 s) unless
// Reduce Motion is on; always goes at once.
//
// While it stays up and nothing has to be kept clear, it glides from one size to the next (`BarGlide`, 0.32 s): this
// file sets each step's frame, so the window is always exactly the bar and its frame always the real one; any
// frame to keep clear ends the glide at once. The size comes from a second, still copy of the view that is never on
// screen. Out of sight, the view goes back to the still pill: no clock runs. The window server draws the
// shadow, outside the window's frame.
//
// Never over the approval panel, which is below it: `approvalShown` moves it as soon as that panel is up.
//
// Never over Guida's mark: while one is up the bar takes the first place on its screen that keeps 12 pt from
// the mark's square, cursor and bubble (`BarGeometry.placement`; none: off screen while the mark is up). With
// several displays that screen is the mark's own (`BarGeometry.screenIndex`), and the pinned one again when
// the mark goes. A change of place or screen is a go-at-once and a fade-in there, so it never sweeps across
// the control.
import AppKit
import Combine
import OnlySkyAppCore
import QuartzCore
import SwiftUI

@MainActor
final class BarWindowController: HitTestClearing {
    static let fadeDuration: TimeInterval = 0.18

    private let panel = OverlayPanel()
    private let host: AccessibilityHiddenHostingView<BarView>
    /// Measures each content at its own size, with nothing moving (never on screen).
    private let ruler = NSHostingView(rootView: BarView(content: .resting))
    private var subscription: AnyCancellable?
    /// What the window shows; nil while it is out.
    private var shown: BarContent?
    private var glide: (path: BarGlide, start: TimeInterval, clock: CADisplayLink)?
    /// The bar's usual screen: the pointer's when the bar appeared, or the one it followed the work to, kept while it stays up. (Screens are told
    /// apart by their frames: AppKit may make new `NSScreen`s when the displays change.)
    private var pinnedScreen: CGRect?
    /// The screen it is on now (the mark's while a mark is up), and where on it.
    private var shownScreen: CGRect?
    private(set) var slot: BarSlot?
    private let model: BarModel
    /// macOS says that nobody can see the window (the display is off, the Mac locked): nothing moves in it.
    private var isUnseen = false
    private var sightSubscription: AnyCancellable?
    /// The approval panel while it is up (AppKit): the bar is above it, so it is never where the owner reads what they approve.
    var approvalPanel: () -> CGRect? = { nil }
    /// The live board while it is up: left clear when there is another place.
    var board: () -> CGRect? = { nil }
    /// The card OnlySky has drawn (AppKit), the same.
    var card: () -> CGRect? = { nil }
    /// The list of what can be said (AppKit), the same.
    var help: () -> CGRect? = { nil }

    init(model: BarModel) {
        self.model = model
        host = AccessibilityHiddenHostingView(rootView: BarView(content: .resting))
        panel.contentView = host
        panel.hasShadow = true
        subscription = model.$display.sink { [weak self] display in self?.update(display) }
        sightSubscription = NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: panel)
            .sink { [weak self] _ in self?.sightChanged() }
    }

    /// AppKit coordinates; nil while it is out.
    var visibleFrame: CGRect? { panel.isVisible ? panel.frame : nil }

    /// VoiceOver: the reply as an announcement (the bar itself is hidden from Accessibility).
    static func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    /// The approval panel has just come up: off it at once, in the same turn of the main actor.
    func approvalShown() { update(model.display) }

    private func sightChanged() {
        let isUnseen = panel.isVisible && !panel.occlusionState.contains(.visible)
        guard isUnseen != self.isUnseen else { return }
        self.isUnseen = isUnseen
        if shown != nil { update(model.display) }
    }

    private func update(_ display: BarDisplay?) {
        let screens = NSScreen.screens
        let frames = screens.map(\.frame)
        // Its display unplugged or rearranged: the pointer's again.
        let usual = pinnedScreen.flatMap { frames.contains($0) ? $0 : nil } ?? Self.pointerScreen()?.frame
        guard let display, let mainHeight = MainScreen.height, let index = BarGeometry.screenIndex(
            usual: usual.flatMap(frames.firstIndex(of:)), avoid: display.avoid, recent: display.work.recent, screens: frames,
            mainScreenHeight: mainHeight
        ) else {
            hide()
            return
        }
        let screen = screens[index]
        let room = BarGeometry.room(in: screen.visibleFrame)
        let (textSize, size) = BarGeometry.fitting(display.look.size, in: room) { measure(display.content, $0, room.width) }
        model.fit = (textSize, room.width)
        func topLeft(_ frame: CGRect) -> CGRect { ScreenGeometry.topLeftRect(fromAppKit: frame, mainScreenHeight: mainHeight) }
        let keepOut = display.keepOut + [approvalPanel()].compactMap { $0.map(topLeft) }
        let boards = [board(), card(), help()].compactMap { $0.map(topLeft) }
        guard let placement = display.avoid.isEmpty
            ? BarGeometry.placement(
                size: size, visibleFrame: screen.visibleFrame, work: display.work, keepOut: keepOut,
                boards: boards, current: panel.isVisible && screen.frame == shownScreen ? slot : nil, look: display.look, mainScreenHeight: mainHeight
            )
            : BarGeometry.placement(size: size, visibleFrame: screen.visibleFrame, avoid: display.avoid, boards: boards, look: display.look, mainScreenHeight: mainHeight),
            !BarGeometry.mustStepAside(placement.frame, keepOut: keepOut, mainScreenHeight: mainHeight)
        else {
            takeOut()
            return
        }
        // Another place (the work is here now, Guida's mark came or went): out at once, then in again there.
        if panel.isVisible, placement.slot != slot || screen.frame != shownScreen { takeOut() }
        slot = placement.slot
        shownScreen = screen.frame
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let glides = panel.isVisible && BarGlide.isAllowed(from: shown, to: display, reduceMotion: reduceMotion)
        shown = display.content
        host.rootView = BarView(content: display.content, animates: !reduceMotion && !isUnseen, fillsWindow: true, size: textSize, maxWidth: room.width)
        // No unhide here: `canHide = false` keeps the bar up, and the owner's ⌘H must stay in effect.
        move(to: placement.frame, gliding: glides)
        pinnedScreen = display.avoid.isEmpty ? screen.frame : usual
        guard !panel.isVisible else { return }
        if reduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeDuration
                panel.animator().alphaValue = 1
            }
        }
    }

    private func measure(_ content: BarContent, _ size: BarTextSize, _ maxWidth: CGFloat) -> CGSize {
        ruler.rootView = BarView(content: content, size: size, maxWidth: maxWidth)
        ruler.layoutSubtreeIfNeeded()
        return ruler.fittingSize
    }

    // MARK: - The window's frame

    private func move(to frame: CGRect, gliding: Bool) {
        if gliding, glide?.path.to == frame { return }
        stopGlide()
        guard gliding, panel.frame != frame else {
            set(frame)
            return
        }
        let clock = host.displayLink(target: GlideTick { [weak self] in self?.stepGlide() }, selector: #selector(GlideTick.tick))
        glide = (BarGlide(from: panel.frame, to: frame), CACurrentMediaTime(), clock)
        clock.add(to: .main, forMode: .common)
        // A display link may be held back (the display asleep): the bar gets its full size in any case.
        DispatchQueue.main.asyncAfter(deadline: .now() + SkyMotion.glide + 0.1) { [weak self, weak clock] in
            guard let self, let clock, self.glide?.clock === clock else { return }
            self.finishGlide()
        }
    }

    private func stepGlide() {
        guard let glide else { return }
        let elapsed = CACurrentMediaTime() - glide.start
        set(glide.path.frame(at: elapsed))
        if glide.path.isDone(at: elapsed) { stopGlide() }
    }

    private func stopGlide() {
        glide?.clock.invalidate()
        glide = nil
    }

    /// Where a glide was going, at once.
    private func finishGlide() {
        guard let end = glide?.path.to else { return }
        stopGlide()
        set(end)
    }

    private func set(_ frame: CGRect) {
        panel.setFrame(frame, display: true)
        host.frame = NSRect(origin: .zero, size: frame.size)
        panel.invalidateShadow()
    }

    /// Off screen, with nothing left moving in it.
    private func takeOut() {
        stopGlide()
        panel.orderOut(nil)
        guard shown != nil else { return }
        shown = nil
        host.rootView = BarView(content: .resting)
    }

    private func hide() {
        takeOut()
        panel.alphaValue = 1
        pinnedScreen = nil
        shownScreen = nil
        slot = nil
    }

    func clear(boxes: [CGRect]) {
        guard panel.isVisible, let height = MainScreen.height else { return }
        finishGlide()
        let frame = ScreenGeometry.topLeftRect(fromAppKit: panel.frame, mainScreenHeight: height)
        let grown = boxes.map { $0.insetBy(dx: -BarGeometry.keepOutMargin, dy: -BarGeometry.keepOutMargin) }
        if OverlayClearance.mustOrderOut(windowFrame: frame, boxes: grown) { takeOut() }
    }

    private static func pointerScreen() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) } ?? MainScreen.screen
    }
}

/// A display link's target (it holds its target until it is invalidated).
private final class GlideTick: NSObject {
    private let step: @MainActor () -> Void

    init(_ step: @escaping @MainActor () -> Void) {
        self.step = step
    }

    @MainActor @objc func tick() { step() }
}
