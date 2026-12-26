// The keys that open the field to type in, and the field's little window.
import AppKit
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyAppCore

@Suite("The field to type in, from anywhere")
@MainActor
struct TypingPanelTests {
    @Test("Two choices of keys, or none; none of them the talk key alone")
    func choices() {
        #expect(TypeShortcut.allCases == [.optionShiftSpace, .controlShiftSpace, .off])
        #expect(TypeShortcut.default == .optionShiftSpace)
        #expect(TypeShortcut.optionShiftSpace.hotKey == HotKeyCode(key: 49, modifiers: 0x0800 | 0x0200))
        #expect(TypeShortcut.controlShiftSpace.hotKey == HotKeyCode(key: 49, modifiers: 0x1000 | 0x0200))
        #expect(TypeShortcut.off.hotKey == nil)
    }

    @Test("The choice is kept; junk is the default")
    func kept() {
        let store = freshStore()
        let settings = SettingsModel(store: store)
        #expect(settings.typeShortcut == .optionShiftSpace)
        settings.setTypeShortcut(.off)
        #expect(SettingsModel(store: store).typeShortcut == .off)
        store.set("junk", forKey: PreferenceKey.typeShortcut)
        #expect(SettingsModel(store: store).typeShortcut == .optionShiftSpace)
    }

    @Test("The menu's field says which keys open it from anywhere")
    func placeholder() {
        #expect(StatusMenuLabels.commandPlaceholder(.optionShiftSpace).hasSuffix("(⌥⇧Spazio)"))
        #expect(StatusMenuLabels.commandPlaceholder(.off) == StatusMenuLabels.commandPlaceholder)
    }

    @Test("It opens in the middle of the screen, above the centre, wherever that screen is", arguments: [
        CGRect(x: 0, y: 0, width: 1512, height: 944), CGRect(x: -1920, y: 200, width: 1920, height: 1055), CGRect(x: 300, y: 982, width: 1280, height: 700),
    ])
    func place(_ screen: CGRect) {
        let size = CGSize(width: 520, height: 64)
        let frame = TypingPanelGeometry.frame(size: size, in: screen)
        #expect(frame.midX == screen.midX && frame.size == size && screen.contains(frame) && frame.midY > screen.midY)
    }
}
