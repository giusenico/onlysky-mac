// OnlySkyApp — the approval panel: a separate key panel that only a real click on its button, or a real Esc, can answer.
//
// It is a non-activating panel that becomes key, so the target app stays the active app while the user
// reads. Every key-down and modifier change goes to `ApprovalModel.handleKey` (through the CGEvent behind
// it: only events from the keyboard itself count) and is never passed on — no control in the panel can be
// triggered from the keyboard, Return does nothing, Esc does not "close" it, ⌘W / ⌘Q do nothing.
// Its two buttons (`ApprovalButtonView`) hand `ApprovalModel` the mouse events themselves; a click elsewhere can only make the
// panel key (when it did not become key by itself). `dismiss()` orders the panel out and, only when focus would not come back by itself,
// re-activates the app that was frontmost before it appeared — before `ConfirmationAsking.confirm` returns.
//
// What it shows is AppCore's `ApprovalView` (what is approved, and which words are the model's). This file
// sizes it: the panel grows up to its maximum height (never past its screen), and only the box with a typed
// text scrolls beyond that.
//
// Where: with a `targetFrame` the ring draws a dashed amber highlight there (`RingModel.follow`), and the
// panel goes on the screen that holds it, off the highlight when there is room
// (`ConfirmationGeometry.panelOrigin`); without one (or with one on no screen) the panel says «Posizione non
// disponibile» and goes on the screen of the frontmost window, as before.
import AppKit
import OnlySkyAppCore
import OnlySkyPlatform
import SwiftUI

final class ApprovalPanel: NSPanel {
    var onKeyEvent: ((NSEvent) -> Void)?
    var onKeyStatusChange: ((Bool) -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: ApprovalView.width, height: 300),
            styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered, defer: true
        )
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        backgroundColor = SkyColor.windowNS
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        isFloatingPanel = true
        level = .modalPanel
        hidesOnDeactivate = false
        // ⌘H or OnlySky hiding itself must never take the panel away while it waits for an answer.
        canHide = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        isMovableByWindowBackground = true
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .flagsChanged:
            onKeyEvent?(event)
        case .keyUp:
            break
        default:
            // Mouse: a real click may press the button or make the panel key; OnlySky's own posted events are dropped.
            guard !Self.isPostedByOnlySky(event) else { return }
            super.sendEvent(event)
        }
    }

    /// ⌘-shortcuts reach the window here first (before the main menu); answer through the same path and
    /// swallow them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown { onKeyEvent?(event) }
        return true
    }

    override func becomeKey() {
        super.becomeKey()
        onKeyStatusChange?(true)
    }

    override func resignKey() {
        super.resignKey()
        onKeyStatusChange?(false)
    }

    override func cancelOperation(_ sender: Any?) {}
    override func performClose(_ sender: Any?) {}

    static func isPostedByOnlySky(_ event: NSEvent) -> Bool {
        guard let cgEvent = event.cgEvent else { return false }
        return cgEvent.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData
            || cgEvent.getIntegerValueField(.eventSourceUnixProcessID) == Int64(ProcessInfo.processInfo.processIdentifier)
    }
}

@MainActor
final class ApprovalPanelController: ApprovalPresenting {
    static let minHeight: CGFloat = 220
    static let maxHeight: CGFloat = 600
    /// Clear space kept between the panel and the highlighted target's ring.
    static let targetMargin: CGFloat = 16
    /// Room kept above and below the panel on a short screen.
    static let screenMargin: CGFloat = 12

    private let model: ApprovalModel
    private let panel = ApprovalPanel()
    private let host: NSHostingView<ApprovalView>
    private var previousApp: NSRunningApplication?

    init(model: ApprovalModel) {
        self.model = model
        host = NSHostingView(rootView: ApprovalView(prompt: nil, identity: ApprovalAppIdentity(), isLocated: false, textBoxHeight: 0, model: model))
        // The view leaves the title bar's room itself (`ApprovalView.bannerHeight`): nothing is added on top of it.
        host.safeAreaRegions = []
        panel.contentView = host
        panel.onKeyEvent = { [weak model] event in
            // No CGEvent → origin unknown → ignored (fails closed).
            guard let model, let cgEvent = event.cgEvent else { return }
            model.handleKey(ApprovalKeyEvent(cgEvent: cgEvent, timestamp: event.timestamp))
        }
        panel.onKeyStatusChange = { [weak model] isKey in
            model?.panelKeyStatusChanged(isKey: isKey)
        }
        model.presenter = self
    }

    func present(_ prompt: ApprovalPrompt) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ownPID ? nil : front
        AppVisibility.ensureUnhidden()

        let screens = NSScreen.screens
        let mainHeight = MainScreen.height ?? 0
        // The same rect the ring draws around (clamped to its screen); nil → no highlight on screen.
        let highlight = ConfirmationGeometry.highlight(
            forTopLeft: prompt.targetFrame, mainScreenHeight: mainHeight,
            screens: screens.map(\.frame), outset: ConfirmationGeometry.ringOutset
        )
        let targetScreen = highlight == nil ? nil : ConfirmationGeometry.screenIndex(
            forTopLeft: prompt.targetFrame, mainScreenHeight: mainHeight, screens: screens.map(\.frame)
        ).map { screens[$0] }
        let screen = targetScreen ?? Self.screen(forFrontmostWindowOf: previousApp?.processIdentifier)
        let maxHeight = maxContentHeight(on: screen)

        let identity = identity(for: prompt)
        let isLocated = highlight != nil
        host.rootView = ApprovalView(prompt: prompt, identity: identity, isLocated: isLocated, textBoxHeight: 0, model: model)
        host.layoutSubtreeIfNeeded()
        if let typed = prompt.typedText {
            // The rows around the box are fixed; the box takes what is left, up to the text's own height.
            let sizing = ApprovalLayout.sizing(
                fixedHeight: host.fittingSize.height,
                naturalTextHeight: ApprovalView.naturalTextHeight(of: typed),
                minPanelHeight: Self.minHeight, maxPanelHeight: maxHeight
            )
            model.typedTextOverflows(sizing.overflows)
            host.rootView = ApprovalView(prompt: prompt, identity: identity, isLocated: isLocated, textBoxHeight: sizing.textBoxHeight, model: model)
            host.layoutSubtreeIfNeeded()
        }
        let size = NSSize(width: ApprovalView.width, height: min(max(host.fittingSize.height, Self.minHeight), maxHeight))
        panel.setContentSize(size)

        if let visible = screen?.visibleFrame {
            // The panel's frame (title bar included) keeps clear of the highlight and its ring.
            let frameSize = panel.frameRect(forContentRect: NSRect(origin: .zero, size: size)).size
            let ring = highlight?.insetBy(dx: -ConfirmationGeometry.ringOutset, dy: -ConfirmationGeometry.ringOutset)
            panel.setFrameOrigin(ConfirmationGeometry.panelOrigin(
                panelSize: frameSize, visibleFrame: visible, avoiding: targetScreen == nil ? nil : ring, margin: Self.targetMargin
            ))
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        onShown?()
        // Check after this pass of the run loop whether it really became key; if not, the view asks for a click.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.model.prompt?.id == prompt.id else { return }
            self.model.panelKeyStatusChanged(isKey: self.panel.isKeyWindow)
        }
    }

    /// The panel is up, at its final place: the bar must not be over it.
    var onShown: (() -> Void)?
    var visibleFrame: CGRect? { panel.isVisible ? panel.frame : nil }

    /// The panel under the icon had the keyboard, and has gone: Esc is for the confirmation again.
    func takeKeyboard() {
        if panel.isVisible { panel.makeKey() }
    }

    func dismiss() {
        panel.orderOut(nil)
        host.rootView = ApprovalView(prompt: nil, identity: ApprovalAppIdentity(), isLocated: false, textBoxHeight: 0, model: model)
        if let app = previousApp, !app.isTerminated,
           ApprovalFocus.needsReactivation(
               previousPID: app.processIdentifier,
               frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
               ownAppActive: NSApp.isActive
           ) {
            app.activate()
        }
        previousApp = nil
    }

    /// `maxHeight`, or less on a screen too short for it (title bar and a margin kept clear).
    private func maxContentHeight(on screen: NSScreen?) -> CGFloat {
        guard let visible = screen?.visibleFrame else { return Self.maxHeight }
        let probe = NSRect(x: 0, y: 0, width: 100, height: 100)
        let chrome = panel.frameRect(forContentRect: probe).height - probe.height
        return max(Self.minHeight, min(Self.maxHeight, visible.height - chrome - 2 * Self.screenMargin))
    }

    /// Icon and bundle id from the system when the frontmost app is the one the request names.
    private func identity(for prompt: ApprovalPrompt) -> ApprovalAppIdentity {
        // OnlySky's own question, about what it remembers or where it works.
        guard prompt.kind != .memory, prompt.kind != .folder else { return ApprovalAppIdentity(icon: NSApp.applicationIconImage, bundleID: Bundle.main.bundleIdentifier) }
        guard let app = previousApp, app.localizedName == prompt.request.appName else { return ApprovalAppIdentity() }
        return ApprovalAppIdentity(icon: app.icon, bundleID: app.bundleIdentifier)
    }

    /// The screen holding most of the frontmost window of `pid` (window bounds only: no titles, no
    /// pixels), else the screen with the menu bar.
    private static func screen(forFrontmostWindowOf pid: pid_t?) -> NSScreen? {
        let screens = NSScreen.screens
        guard let pid, let primaryHeight = screens.first?.frame.height,
              let bounds = frontmostWindowBounds(ownerPID: pid) else { return MainScreen.screen }
        let rect = ScreenGeometry.appKitRect(fromTopLeft: bounds, mainScreenHeight: primaryHeight)
        guard let index = ScreenGeometry.bestScreenIndex(for: rect, screens: screens.map(\.frame)) else { return MainScreen.screen }
        return screens[index]
    }

    private static func frontmostWindowBounds(ownerPID pid: pid_t) -> CGRect? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? Int).map({ pid_t($0) }) == pid,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            return rect
        }
        return nil
    }
}
