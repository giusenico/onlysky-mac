import Carbon.HIToolbox
import CoreGraphics
import OnlySkyContract

/// Key name (as found in `KeyChord.key`) → macOS virtual key code of the US ANSI layout.
///
/// Pure and layout-independent. `SystemActor` first asks the current keyboard layout for single
/// printable characters (so `cmd+-` works on an Italian keyboard) and falls back to this table.
enum KeyCodeMap {
    static func code(for name: String) -> CGKeyCode? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        if let code = table[key] { return CGKeyCode(code) }
        let compact = key.replacingOccurrences(of: "_", with: "").replacingOccurrences(of: " ", with: "")
        return table[compact].map { CGKeyCode($0) }
    }

    private static let table: [String: Int] = {
        var map: [String: Int] = [
            // Letters
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
            "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
            "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
            "z": kVK_ANSI_Z,
            // Digits
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            // Punctuation (US positions). "+" maps to "=": cmd+= is the standard zoom-in chord.
            "-": kVK_ANSI_Minus, "minus": kVK_ANSI_Minus,
            "=": kVK_ANSI_Equal, "equal": kVK_ANSI_Equal, "equals": kVK_ANSI_Equal,
            "+": kVK_ANSI_Equal, "plus": kVK_ANSI_Equal,
            "[": kVK_ANSI_LeftBracket, "leftbracket": kVK_ANSI_LeftBracket,
            "]": kVK_ANSI_RightBracket, "rightbracket": kVK_ANSI_RightBracket,
            ";": kVK_ANSI_Semicolon, "semicolon": kVK_ANSI_Semicolon,
            "'": kVK_ANSI_Quote, "quote": kVK_ANSI_Quote,
            ",": kVK_ANSI_Comma, "comma": kVK_ANSI_Comma,
            ".": kVK_ANSI_Period, "period": kVK_ANSI_Period,
            "/": kVK_ANSI_Slash, "slash": kVK_ANSI_Slash,
            "\\": kVK_ANSI_Backslash, "backslash": kVK_ANSI_Backslash,
            "`": kVK_ANSI_Grave, "grave": kVK_ANSI_Grave,
            // Named keys, with Italian aliases where the grammar may use them
            "return": kVK_Return, "enter": kVK_Return, "invio": kVK_Return,
            "tab": kVK_Tab,
            "space": kVK_Space, "spazio": kVK_Space,
            "escape": kVK_Escape, "esc": kVK_Escape,
            "delete": kVK_Delete, "backspace": kVK_Delete,
            "forwarddelete": kVK_ForwardDelete, "fwddelete": kVK_ForwardDelete, "canc": kVK_ForwardDelete,
            "left": kVK_LeftArrow, "leftarrow": kVK_LeftArrow, "arrowleft": kVK_LeftArrow,
            "right": kVK_RightArrow, "rightarrow": kVK_RightArrow, "arrowright": kVK_RightArrow,
            "up": kVK_UpArrow, "uparrow": kVK_UpArrow, "arrowup": kVK_UpArrow,
            "down": kVK_DownArrow, "downarrow": kVK_DownArrow, "arrowdown": kVK_DownArrow,
            "pageup": kVK_PageUp, "pgup": kVK_PageUp,
            "pagedown": kVK_PageDown, "pgdn": kVK_PageDown,
            "home": kVK_Home, "end": kVK_End,
            "help": kVK_Help,
        ]
        let functionKeys = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        ]
        for (index, code) in functionKeys.enumerated() {
            map["f\(index + 1)"] = code
        }
        return map
    }()
}

/// A key of the current keyboard layout and the modifiers it needs to produce a character.
struct LayoutKey: Equatable, Sendable {
    var code: CGKeyCode
    var modifiers: Set<Modifier>
}

/// Reverse lookup in a keyboard layout: which key, with which of shift/option, produces a character.
/// `translate` gives the character a key code produces with the given modifiers (nil for dead keys
/// and keys producing nothing). The state with the fewest modifiers wins, then the lowest key code.
/// `holding` (cmd for command chords) is always passed to `translate` — layouts such as "Dvorak –
/// QWERTY ⌘" have a separate Command layer — but is not part of the returned modifiers.
enum LayoutSearch {
    /// Main block only (letters, digits, punctuation, Return, Tab, Space): never keypad or F-keys.
    static let searchedCodes: ClosedRange<UInt16> = 0...0x32
    static let modifierStates: [Set<Modifier>] = [[], [.shift], [.alt], [.shift, .alt]]

    static func key(for character: Character, holding: Set<Modifier> = [], translate: (UInt16, Set<Modifier>) -> String?) -> LayoutKey? {
        let target = String(character)
        for modifiers in modifierStates {
            for code in searchedCodes where translate(code, modifiers.union(holding)) == target {
                return LayoutKey(code: CGKeyCode(code), modifiers: modifiers.subtracting(holding))
            }
        }
        return nil
    }
}
