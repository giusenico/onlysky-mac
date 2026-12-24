// OnlySkyApp — a minimal main menu. A menu-bar app has none by default, and without it ⌘V / ⌘C / ⌘X / ⌘A /
// ⌘Z do nothing in text fields (pasting is the practical way to enter the API key) and ⌘W does not close
// the settings window. It is visible only while OnlySky is active (its own windows are in front).
// The approval panel swallows every key equivalent before the menu sees it, so none of these can act there.
import AppKit
import OnlySkyAppCore

@MainActor
enum MainMenu {
    /// Each title again when the language changes: a menu keeps the one it was given.
    private static var titles: [() -> Void] = []

    static func install() {
        let menu = NSMenu()
        menu.addItem(submenu(title: "OnlySky", items: [
            item(MainMenuTexts.hide, #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            item(MainMenuTexts.quit, #selector(NSApplication.terminate(_:)), "q"),
        ]))
        menu.addItem(submenu(title: MainMenuTexts.edit, items: [
            item(MainMenuTexts.undo, Selector(("undo:")), "z"),
            item(MainMenuTexts.redo, Selector(("redo:")), "z", modifiers: [.command, .shift]),
            .separator(),
            item(MainMenuTexts.cut, #selector(NSText.cut(_:)), "x"),
            item(MainMenuTexts.copy, #selector(NSText.copy(_:)), "c"),
            item(MainMenuTexts.paste, #selector(NSText.paste(_:)), "v"),
            item(MainMenuTexts.selectAll, #selector(NSText.selectAll(_:)), "a"),
        ]))
        let window = submenu(title: MainMenuTexts.window, items: [
            item(MainMenuTexts.close, #selector(NSWindow.performClose(_:)), "w"),
            item(MainMenuTexts.minimize, #selector(NSWindow.performMiniaturize(_:)), "m"),
        ])
        menu.addItem(window)
        NSApp.mainMenu = menu
        NSApp.windowsMenu = window.submenu
    }

    static func languageChanged() {
        titles.forEach { $0() }
    }

    private static func submenu(title: @autoclosure @escaping () -> String, items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu()
        items.forEach(menu.addItem)
        item.submenu = menu
        write {
            item.title = title()
            menu.title = title()
        }
        return item
    }

    private static func item(
        _ title: @autoclosure @escaping () -> String, _ action: Selector, _ key: String, modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        write { item.title = title() }
        return item
    }

    private static func write(_ title: @escaping () -> Void) {
        title()
        titles.append(title)
    }
}
