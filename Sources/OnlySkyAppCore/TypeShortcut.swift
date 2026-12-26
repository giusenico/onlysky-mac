// OnlySkyAppCore — the keys that open the field to type in, from any app (`TypingPanelController` in the app).
import CoreGraphics
import Foundation
import OnlySkyContract

/// As Carbon takes them: a virtual key code and its own modifier bits.
public struct HotKeyCode: Equatable, Sendable {
    public let key: UInt32
    public let modifiers: UInt32

    public init(key: UInt32, modifiers: UInt32) {
        self.key = key
        self.modifiers = modifiers
    }
}

public enum TypeShortcut: String, CaseIterable, Identifiable, Sendable {
    case optionShiftSpace, controlShiftSpace, off

    public static let `default` = TypeShortcut.optionShiftSpace

    public var id: String { rawValue }

    public var hotKey: HotKeyCode? {
        let (space, shift, option, control): (UInt32, UInt32, UInt32, UInt32) = (49, 0x0200, 0x0800, 0x1000)
        switch self {
        case .optionShiftSpace: return HotKeyCode(key: space, modifiers: option | shift)
        case .controlShiftSpace: return HotKeyCode(key: space, modifiers: control | shift)
        case .off: return nil
        }
    }

    public var title: String {
        switch self {
        case .optionShiftSpace: return tr("⌥⇧Spazio", "⌥⇧Space")
        case .controlShiftSpace: return tr("⌃⇧Spazio", "⌃⇧Space")
        case .off: return tr("Nessuno", "None")
        }
    }
}

public enum TypingPanelGeometry {
    public static let size = CGSize(width: 520, height: 64)

    /// `screen`: AppKit's visible frame of the screen in use.
    public static func frame(size: CGSize, in screen: CGRect) -> CGRect {
        CGRect(x: screen.midX - size.width / 2, y: screen.minY + screen.height * 0.72 - size.height / 2, width: size.width, height: size.height)
    }
}
