// OnlySkyModels — the `key` member's text (xdotool-style, e.g. "Return", "ctrl+s", "alt+Tab")
// → a contract KeyChord with OnlySky key names (those accepted by the Platform key map).
import Foundation
import OnlySkyContract

extension ComputerUseMapping {
    /// Parses a chord. Unknown keys, modifier-only chords and chords with two keys throw `unknownKey`:
    /// a key is never guessed.
    public static func keyChord(_ text: String) throws -> KeyChord {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let unknown = ComputerUseMappingError.unknownKey(text)
        guard !trimmed.isEmpty else { throw unknown }

        var parts: [String]
        var keyPart: String
        if trimmed == "+" {
            parts = []
            keyPart = "+"
        } else if trimmed.hasSuffix("++") {
            // "cmd++": the key is "+" itself.
            parts = String(trimmed.dropLast(2)).components(separatedBy: "+")
            keyPart = "+"
        } else {
            parts = trimmed.components(separatedBy: "+")
            keyPart = parts.removeLast()
        }
        parts = parts.map { $0.trimmingCharacters(in: .whitespaces) }
        keyPart = keyPart.trimmingCharacters(in: .whitespaces)

        var modifiers = Set<Modifier>()
        for part in parts {
            guard let modifier = modifier(named: part) else { throw unknown }
            modifiers.insert(modifier)
        }
        guard let key = keyName(keyPart) else { throw unknown }
        return KeyChord(modifiers: modifiers, key: key)
    }

    static func modifier(named name: String) -> Modifier? {
        modifierNames[name.lowercased()]
    }

    /// OnlySky name of a key, or nil. Modifier names alone are not keys.
    static func keyName(_ name: String) -> String? {
        guard !name.isEmpty else { return nil }
        let lowered = name.lowercased()
        if let named = keyNames[lowered] { return named }
        if lowered.count >= 2, lowered.first == "f", let number = Int(lowered.dropFirst()), (1...20).contains(number) {
            return "f\(number)"
        }
        guard lowered.count == 1, let character = lowered.first,
              character.isLetter || character.isNumber || character.isPunctuation || character.isSymbol else {
            return nil
        }
        return lowered
    }

    private static let modifierNames: [String: Modifier] = [
        "cmd": .cmd, "command": .cmd, "super": .cmd, "super_l": .cmd, "super_r": .cmd,
        "meta": .cmd, "meta_l": .cmd, "meta_r": .cmd, "win": .cmd,
        "shift": .shift, "shift_l": .shift, "shift_r": .shift,
        "alt": .alt, "alt_l": .alt, "alt_r": .alt, "option": .alt, "opt": .alt,
        "ctrl": .ctrl, "control": .ctrl, "control_l": .ctrl, "control_r": .ctrl, "ctrl_l": .ctrl, "ctrl_r": .ctrl,
        "fn": .fn,
    ]

    /// xdotool keysym names (lowercased) → OnlySky names. "BackSpace" deletes to the left (OnlySky
    /// "delete", the Mac's delete key); "Delete" deletes to the right (OnlySky "forwarddelete").
    private static let keyNames: [String: String] = [
        "return": "return", "enter": "return", "kp_enter": "return",
        "tab": "tab",
        "space": "space",
        "backspace": "delete",
        "delete": "forwarddelete", "forwarddelete": "forwarddelete",
        "escape": "escape", "esc": "escape",
        "up": "up", "down": "down", "left": "left", "right": "right",
        "home": "home", "end": "end",
        "page_up": "pageup", "pageup": "pageup", "prior": "pageup",
        "page_down": "pagedown", "pagedown": "pagedown", "next": "pagedown",
        "minus": "-", "plus": "+", "equal": "=", "comma": ",", "period": ".", "slash": "/",
        "backslash": "\\", "semicolon": ";", "apostrophe": "'", "grave": "`",
        "bracketleft": "[", "bracketright": "]",
    ]
}
