// OnlySkyApp — a minimal main menu. A menu-bar app has none by default, and without it ⌘V / ⌘C / ⌘X / ⌘A /
// ⌘Z do nothing in text fields (pasting is the practical way to enter the API key) and ⌘W does not close
// the settings window. It is visible only while OnlySky is active (its own windows are in front).
// The approval panel swallows every key equivalent before the menu sees it, so none of these can act there.
import AppKit

@MainActor
enum MainMenu {
    static func install() {
        let menu = NSMenu()
        menu.addItem(submenu(title: "OnlySky", items: [
            item("Nascondi OnlySky", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            item("Esci da OnlySky", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        menu.addItem(submenu(title: "Modifica", items: [
            item("Annulla", Selector(("undo:")), "z"),
            item("Ripeti", Selector(("redo:")), "z", modifiers: [.command, .shift]),
            .separator(),
            item("Taglia", #selector(NSText.cut(_:)), "x"),
            item("Copia", #selector(NSText.copy(_:)), "c"),
            item("Incolla", #selector(NSText.paste(_:)), "v"),
            item("Seleziona tutto", #selector(NSText.selectAll(_:)), "a"),
        ]))
        let window = submenu(title: "Finestra", items: [
            item("Chiudi", #selector(NSWindow.performClose(_:)), "w"),
            item("Contrai", #selector(NSWindow.performMiniaturize(_:)), "m"),
        ])
        menu.addItem(window)
        NSApp.mainMenu = menu
        NSApp.windowsMenu = window.submenu
    }

    private static func submenu(title: String, items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        item.submenu = menu
        return item
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String, modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
