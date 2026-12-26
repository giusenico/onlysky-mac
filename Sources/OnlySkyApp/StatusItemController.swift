// OnlySkyApp — OnlySky's icon in the menu bar and the panel that opens under it. What the panel says and offers is decided in
// `MenuPanelContent.swift` and drawn by `MenuPanelView`; here are its window, when it opens and closes, and who may use it.
//
// Opening it does not change the frontmost app, so excluding OnlySky does not protect it:
//   - the panel drops every event that OnlySky posted, the mouse's and the keyboard's, before any control sees it;
//   - every command (`perform`, the only way to act from the panel) and the field's Return are also checked with `SelfInputGuard`
//     (via `UserInput`): OnlySky's own synthetic input (marker or own pid) is refused, and the guarded ones (`StatusMenuAction.sensitivity`)
//     also when no event can be read. A refused Return leaves a hint under the field. A press by accessibility
//     has no event of its own, and the last one is read: OnlySky makes none on itself (Platform refuses its own windows, `LiveHitTest.swift`);
//   - the press on the icon is refused when OnlySky itself has just pressed there: its event cannot tell (`SelfInputGuard.iconVerdict`);
//   - a double click is one click, and what has just come under the pointer is not pressed (`MenuPanelModel.isMeant`);
//   - while it is up a running task keeps its hands still (`OwnMenu`).
// A confirmation is never answered from here: this panel only says that one is waiting.
//
// It closes with Esc, a click elsewhere, a click on the icon, ⌘W, another Space, and by itself when it opens something else or a request
// starts (`MenuPanelToggle.leaves`). What was being written stays for the next time, unless it was sent or closed by hand.
// While it is up it is read again every second: tasks end and minutes pass.
import AppKit
import OnlySkyAppCore
import OnlySkyContract
import OnlySkyKit
import os
import SwiftUI

extension NSWindow.Level {
    /// Over every window but the confirmation, whichever came first: a click on the confirmation is never on what covers it.
    static let underConfirmation = NSWindow.Level(NSWindow.Level.modalPanel.rawValue - 1)
}

private final class MenuPanel: NSPanel {
    var onLostKey: (() -> Void)?
    var onEscape: (() -> Void)?
    /// True: the shortcut was for the panel.
    var onShortcut: ((NSEvent) -> Bool)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .underConfirmation
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Presses and keys only: AppKit's own notes to a window are events made in here too, with OnlySky's pid.
    override func sendEvent(_ event: NSEvent) {
        if Self.input.contains(event.type), ApprovalPanel.isPostedByOnlySky(event) { return }
        super.sendEvent(event)
    }

    private static let input: Set<NSEvent.EventType> = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel, .keyDown, .keyUp, .flagsChanged,
    ]

    /// Before the main menu sees it: OnlySky's own shortcuts are swallowed here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if ApprovalPanel.isPostedByOnlySky(event) { return true }
        return onShortcut?(event) == true || super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onEscape?() }

    override func resignKey() {
        super.resignKey()
        onLostKey?()
    }
}

/// The panel is key only from when it is up: its first click counts too.
private final class MenuHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class StatusItemController: NSObject {
    var onCommand: ((String) -> Void)?
    var onModeRequest: ((ExecutionMode) -> Void)?
    var onStop: (() -> Void)?
    var onContinuousListening: (() -> Void)?
    var onOnlyOwner: (() -> Void)?
    var onBoard: (() -> Void)?
    var onHelp: (() -> Void)?
    var onStopTask: ((UUID) -> Void)?
    var onRemoveAlert: ((Int) -> Void)?
    var onRemoveAllAlerts: (() -> Void)?
    var onOnboarding: (() -> Void)?
    var onSettings: (() -> Void)?
    /// The settings where the API key goes.
    var onAPIKey: (() -> Void)?
    var onJournal: (() -> Void)?
    var onLastReply: (() -> Void)?
    var onWillOpen: (() -> Void)?
    /// Every second while it is up.
    var onTick: (() -> Void)?
    /// It closed by itself, and nothing else has taken the keyboard.
    var onKeyboardFree: (() -> Void)?
    /// Told when the panel opens and closes.
    let ownMenu = OwnMenu()

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = MenuPanel()
    private let model = MenuPanelModel()
    private let field: CommandFieldView
    private let host = MenuHostingView(rootView: AnyView(EmptyView()))
    private var ticker: Timer?
    private var clicksElsewhere: [Any] = []
    private var otherSpace: NSObjectProtocol?
    private var openedAt: TimeInterval = 0
    private var closedElsewhereAt: TimeInterval?
    private static let settling: TimeInterval = 0.3
    /// When it opened and closed, and where: nothing of what it shows.
    private static let logger = Logger(subsystem: "local.onlysky.app", category: "menu-panel")

    init(scheduler: Scheduling) {
        field = CommandFieldView(model: CommandFieldModel(scheduler: scheduler, ownPID: UserInput.ownPID), isBare: true)
        super.init()
        host.rootView = AnyView(
            MenuPanelView(model: model, field: field) { [weak self] _ in self?.place() }.frame(maxHeight: .infinity, alignment: .top)
        )
        panel.contentView = host
        panel.onLostKey = { [weak self] in
            // The bar is still handling the press that opened it.
            guard let self, ProcessInfo.processInfo.systemUptime - openedAt > Self.settling else { return }
            close(.elsewhere)
        }
        panel.onEscape = { [weak self] in self?.close() }
        panel.onShortcut = { [weak self] in self?.shortcut($0) ?? false }
        field.onEscape = { [weak self] in self?.close() }
        field.onSubmit = { [weak self] text in
            guard let self, model.isOpen else { return }
            close()
            onCommand?(text)
        }
        model.perform = { [weak self] in self?.perform($0) }
        item.button?.target = self
        item.button?.action = #selector(iconPressed)
        // On the press, like a menu.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        renderIcon()
    }

    /// The keys that open the same field from anywhere, for its hint.
    func setTypeShortcut(_ shortcut: TypeShortcut) {
        var next = current
        next.typeShortcut = shortcut
        update(next)
    }

    func languageChanged() {
        field.languageChanged()
        model.languageChanged()
        renderIcon()
    }

    func update(_ next: MenuSnapshot) {
        let icon = (current.state, current.continuousListeningActive)
        model.update(next)
        if MenuPanelToggle.leaves(from: icon.0, to: next.state, isWriting: !field.isEmpty) { close(.forTask) }
        if icon != (next.state, next.continuousListeningActive) { renderIcon() }
    }

    func update(state: SessionState) {
        var next = current
        next.state = state
        update(next)
    }

    var current: MenuSnapshot { model.snapshot }

    private func renderIcon() {
        let label = StatusPresentation(state: current.state, continuousListening: current.continuousListeningActive).label
        let icon = StatusIcon.image(state: current.state, continuousListening: current.continuousListeningActive)
        icon.accessibilityDescription = "OnlySky: \(label)"
        item.button?.image = icon
        item.button?.title = ""
        item.button?.toolTip = "OnlySky — \(label)"
    }

    // MARK: - Open and closed

    /// AppKit's coordinates.
    private var iconFrame: CGRect? {
        item.button.flatMap { button in button.window?.convertToScreen(button.convert(button.bounds, to: nil)) }
    }

    /// Any press but the one on the icon, which closes it itself.
    private func pressedElsewhere() {
        if iconFrame?.contains(NSEvent.mouseLocation) != true { close(.elsewhere) }
    }

    @objc private func iconPressed() {
        let place = iconFrame.flatMap { icon in
            MainScreen.height.map { CGRect(x: icon.minX, y: $0 - icon.maxY, width: icon.width, height: icon.height) }
        }
        guard UserInput.allowsIconPress(icon: place) else { return }
        if MenuPanelToggle.opens(isOpen: model.isOpen, closedElsewhereAt: closedElsewhereAt, now: ProcessInfo.processInfo.systemUptime) {
            open()
        } else if model.isOpen {
            close()
        } else {
            // This same click has closed it as any other elsewhere.
            onKeyboardFree?()
        }
    }

    private func open() {
        AppVisibility.ensureUnhidden()
        openedAt = ProcessInfo.processInfo.systemUptime
        onWillOpen?()
        model.opened()
        ownMenu.opened()
        place()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reduceMotion ? 1 : 0
        panel.setAccessibilityLabel("OnlySky")
        panel.makeKeyAndOrderFront(nil)
        field.focus()
        // After the press that opened it, which takes the highlight off again.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            item.button?.highlight(model.isOpen)
            Self.logger.notice("""
            open: \(self.model.isOpen), visible: \(self.panel.isVisible), key: \(self.panel.isKeyWindow), \
            frame: \(NSStringFromRect(self.panel.frame), privacy: .public), icon: \(NSStringFromRect(self.iconFrame ?? .zero), privacy: .public)
            """)
        }
        ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.onTick?() } }
        ticker.map { RunLoop.main.add($0, forMode: .common) }
        // A click in the app in front may leave the panel its keyboard.
        let presses: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let inOtherApps = NSEvent.addGlobalMonitorForEvents(matching: presses) { [weak self] _ in
            MainActor.assumeIsolated { self?.pressedElsewhere() }
        }
        // The board and the help never take the keyboard either.
        let inOwnWindows = NSEvent.addLocalMonitorForEvents(matching: presses) { [weak self] event in
            let window = event.windowNumber
            MainActor.assumeIsolated {
                guard let self, ![self.panel.windowNumber, self.item.button?.window?.windowNumber].contains(window) else { return }
                self.pressedElsewhere()
            }
            return event
        }
        clicksElsewhere = [inOtherApps, inOwnWindows].compactMap(\.self)
        otherSpace = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The press on the icon of another display may itself be the change.
            MainActor.assumeIsolated {
                guard let self, ProcessInfo.processInfo.systemUptime - self.openedAt > 0.5 else { return }
                self.close(.elsewhere)
            }
        }
        guard !reduceMotion else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            panel.animator().alphaValue = 1
        }
    }

    /// Quicker than the bar's: it answers a click.
    private static let fade: TimeInterval = 0.1

    private enum Closing {
        /// Esc, ⌘W, the icon, or the field was sent: what is in it has served.
        case byHand
        /// The keyboard goes where the owner clicked, or to what took it (a confirmation, an app).
        case elsewhere
        /// A button that opens something else.
        case byCommand
        case forTask
    }

    private func close(_ closing: Closing = .byHand) {
        guard model.isOpen else { return }
        model.closed()
        Self.logger.notice("closed: \(String(describing: closing), privacy: .public)")
        closedElsewhereAt = closing == .elsewhere ? ProcessInfo.processInfo.systemUptime : nil
        ticker?.invalidate()
        ticker = nil
        clicksElsewhere.forEach(NSEvent.removeMonitor)
        clicksElsewhere = []
        otherSpace.map(NSWorkspace.shared.notificationCenter.removeObserver)
        otherSpace = nil
        panel.orderOut(nil)
        item.button?.highlight(false)
        ownMenu.closed()
        if closing == .byHand { field.reset() }
        // Nothing was written that is still on its way to Kit.
        if closing == .forTask { ownMenu.handedOver() }
        if closing != .elsewhere { onKeyboardFree?() }
    }

    /// Under the icon, at the size its content asks for; its top stays where it is.
    private func place() {
        guard model.isOpen, let icon = iconFrame, let screen = item.button?.window?.screen ?? MainScreen.screen else { return }
        host.layoutSubtreeIfNeeded()
        let frame = MenuPanelGeometry.frame(size: host.fittingSize, under: icon, in: screen.visibleFrame)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: - Acting

    private func shortcut(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
        switch event.charactersIgnoringModifiers {
        case ",": perform(.settings, byKeys: true)
        case "q": perform(.quit, byKeys: true)
        case "w": close()
        default: return false
        }
        return true
    }

    /// The only way to act from the panel: the event behind it must be the owner's, and meant for what it lands on (`byKeys`: on nothing).
    private func perform(_ command: MenuPanelCommand, byKeys: Bool = false) {
        guard model.isOpen, UserInput.allows(command.action.sensitivity, "menu \(command.action.rawValue)"),
              byKeys || model.isMeant(command, clickCount: UserInput.clickCount) else { return }
        if command.closesPanel { close(.byCommand) }
        switch command {
        case .stop: onStop?()
        case .continuousListening: onContinuousListening?()
        case .onlyOwner: onOnlyOwner?()
        case .board: onBoard?()
        case .help: onHelp?()
        case .lastReply: onLastReply?()
        case .settings: onSettings?()
        case .permissions: onOnboarding?()
        case .journal: onJournal?()
        case .quit: NSApp.terminate(nil)
        case .need(let need): need == .apiKey ? onAPIKey?() : onOnboarding?()
        // Outside the button's own update: the first «Azione» asks a question, and that is modal.
        case .mode(let mode): DispatchQueue.main.async { [weak self] in self?.onModeRequest?(mode) }
        case .stopTask(let id): onStopTask?(id)
        case .removeAlert(let id): onRemoveAlert?(id)
        case .removeAllAlerts: onRemoveAllAlerts?()
        }
    }
}
