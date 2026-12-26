// OnlySkyApp — the field to type in, in a little window of its own: opened by its keys from any app (`TypeShortcut`), closed by Return, by Esc,
// by the same keys, and by a click elsewhere. The app in front stays in front. While it is open a running task keeps its hands still, as under the
// menu (`OwnMenu`): what OnlySky types would land here, and what the user writes here is for it.
import AppKit
import Carbon.HIToolbox
import OnlySkyAppCore

final class TypingPanel: NSPanel {
    var onClickElsewhere: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: TypingPanelGeometry.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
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
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onClickElsewhere?()
    }
}

@MainActor
final class TypingPanelController {
    var onCommand: ((String) -> Void)?
    /// It closed by itself, and nothing else has taken the keyboard.
    var onKeyboardFree: (() -> Void)?

    private let panel = TypingPanel()
    private let field: CommandFieldView
    private let ownMenu: OwnMenu
    private let hotKey = HotKey()
    private var isOpen = false

    init(scheduler: Scheduling, ownMenu: OwnMenu) {
        self.ownMenu = ownMenu
        field = CommandFieldView(model: CommandFieldModel(scheduler: scheduler, ownPID: UserInput.ownPID), width: TypingPanelGeometry.size.width)
        panel.contentView = TypingBox(field: field)
        panel.onClickElsewhere = { [weak self] in self?.close(byElsewhere: true) }
        field.onEscape = { [weak self] in self?.close() }
        field.onSubmit = { [weak self] text in
            self?.close()
            self?.onCommand?(text)
        }
        hotKey.onPress = { [weak self] in self?.toggle() }
    }

    /// False: another app has these keys.
    @discardableResult
    func listen(for shortcut: TypeShortcut) -> Bool { hotKey.register(shortcut.hotKey) }

    func languageChanged() { field.languageChanged() }

    private func toggle() {
        guard !isOpen else { return close() }
        AppVisibility.ensureUnhidden()
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? MainScreen.screen else { return }
        panel.setFrame(TypingPanelGeometry.frame(size: TypingPanelGeometry.size, in: screen.visibleFrame), display: true)
        isOpen = true
        ownMenu.opened()
        panel.makeKeyAndOrderFront(nil)
        field.focus()
    }

    /// `byElsewhere`: something else took the keyboard. What was being written stays for the next time.
    private func close(byElsewhere: Bool = false) {
        guard isOpen else { return }
        // First: going away it loses the keyboard, and that closes it too.
        isOpen = false
        panel.orderOut(nil)
        ownMenu.closed()
        guard !byElsewhere else { return }
        field.reset()
        onKeyboardFree?()
    }
}

/// One global shortcut (Carbon's: no permission, and the app in front does not get the keys).
@MainActor
final class HotKey {
    var onPress: (() -> Void)?
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func register(_ code: HotKeyCode?) -> Bool {
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        guard let code else { return true }
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x4F53_4B59), id: 1) // «OSKY»
        return RegisterEventHotKey(code.key, code.modifiers, id, GetEventDispatcherTarget(), 0, &registered) == noErr
    }

    private func installHandler() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, owner in
            guard let owner else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(owner).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.onPress?() }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
