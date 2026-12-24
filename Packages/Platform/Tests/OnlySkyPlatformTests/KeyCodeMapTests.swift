import CoreGraphics
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("KeyCodeMap")
struct KeyCodeMapTests {
    @Test("letters and digits use ANSI virtual key codes", arguments: [
        ("a", 0x00), ("s", 0x01), ("z", 0x06), ("c", 0x08), ("v", 0x09), ("q", 0x0C), ("w", 0x0D),
        ("r", 0x0F), ("t", 0x11), ("f", 0x03), ("x", 0x07), ("n", 0x2D), ("l", 0x25),
        ("0", 0x1D), ("1", 0x12), ("9", 0x19),
    ])
    func lettersAndDigits(name: String, code: Int) {
        #expect(KeyCodeMap.code(for: name) == CGKeyCode(code))
    }

    @Test("every key the instant grammar can emit has a code", arguments: [
        // nuova/chiudi/riapri scheda, salva, copia/incolla/taglia, annulla/ripeti, seleziona tutto, trova, ricarica
        "t", "w", "s", "c", "v", "x", "z", "a", "f", "r", "q", "n", "l",
        // scheda successiva/precedente, indietro/avanti
        "tab", "[", "]", "left", "right", "up", "down",
        // zoom avanti/indietro e reset
        "+", "plus", "=", "-", "minus", "0",
        // premi invio/tab/esc, scorri pagina
        "return", "enter", "escape", "esc", "space", "pageup", "pagedown", "home", "end",
        "delete", "backspace", "forwarddelete",
    ])
    func grammarKeys(name: String) {
        #expect(KeyCodeMap.code(for: name) != nil, "missing key code for \(name)")
    }

    @Test("named keys", arguments: [
        ("return", 0x24), ("enter", 0x24), ("invio", 0x24), ("tab", 0x30), ("space", 0x31),
        ("escape", 0x35), ("esc", 0x35), ("delete", 0x33), ("backspace", 0x33), ("forwarddelete", 0x75),
        ("left", 0x7B), ("right", 0x7C), ("down", 0x7D), ("up", 0x7E),
        ("pageup", 0x74), ("pagedown", 0x79), ("home", 0x73), ("end", 0x77),
        ("f1", 0x7A), ("f5", 0x60), ("f12", 0x6F),
        ("+", 0x18), ("plus", 0x18), ("=", 0x18), ("-", 0x1B), ("minus", 0x1B),
        ("[", 0x21), ("]", 0x1E), (",", 0x2B), (".", 0x2F), ("/", 0x2C),
    ])
    func namedKeys(name: String, code: Int) {
        #expect(KeyCodeMap.code(for: name) == CGKeyCode(code))
    }

    @Test("lookup ignores case and surrounding spaces")
    func caseInsensitive() {
        #expect(KeyCodeMap.code(for: "S") == 0x01)
        #expect(KeyCodeMap.code(for: " Return ") == 0x24)
        #expect(KeyCodeMap.code(for: "PageDown") == 0x79)
        #expect(KeyCodeMap.code(for: "page_down") == 0x79)
    }

    @Test("unknown names have no code")
    func unknown() {
        #expect(KeyCodeMap.code(for: "") == nil)
        #expect(KeyCodeMap.code(for: "banana") == nil)
        #expect(KeyCodeMap.code(for: "f99") == nil)
    }
}


@Suite("LayoutSearch")
struct LayoutSearchTests {
    /// A slice of the Italian layout: (key code, modifiers) → produced character.
    static let italian: [UInt16: [Set<Modifier>: String]] = [
        0x00: [[]: "a", [.shift]: "A", [.alt]: "å"],
        0x1D: [[]: "0", [.shift]: "=", [.alt]: "≠"],
        0x1E: [[]: "+", [.shift]: "*", [.alt]: "]", [.shift, .alt]: "}"],
        0x21: [[]: "è", [.shift]: "é", [.alt]: "[", [.shift, .alt]: "{"],
        0x29: [[]: "ò", [.shift]: "ç", [.alt]: "@"],
        0x2B: [[]: ",", [.shift]: ";"],
    ]

    func find(_ character: Character) -> LayoutKey? {
        LayoutSearch.key(for: character) { code, modifiers in Self.italian[code]?[modifiers] }
    }

    @Test("unshifted characters need no modifier")
    func plain() {
        #expect(find("a") == LayoutKey(code: 0x00, modifiers: []))
        #expect(find("+") == LayoutKey(code: 0x1E, modifiers: []))
    }

    @Test("characters behind shift or option get those modifiers")
    func modified() {
        #expect(find("[") == LayoutKey(code: 0x21, modifiers: [.alt]))
        #expect(find("]") == LayoutKey(code: 0x1E, modifiers: [.alt]))
        #expect(find("=") == LayoutKey(code: 0x1D, modifiers: [.shift]))
        #expect(find("{") == LayoutKey(code: 0x21, modifiers: [.shift, .alt]))
        #expect(find("@") == LayoutKey(code: 0x29, modifiers: [.alt]))
    }

    @Test("the state with the fewest modifiers wins")
    func fewestModifiers() {
        let table: [UInt16: [Set<Modifier>: String]] = [0x05: [[.alt]: "x"], 0x07: [[]: "x"]]
        #expect(LayoutSearch.key(for: "x") { table[$0]?[$1] } == LayoutKey(code: 0x07, modifiers: []))
    }

    @Test("characters the layout cannot produce give nil")
    func missing() {
        #expect(find("€") == nil)
    }

    @Test("with cmd held, the layout is translated in its Command layer and cmd is not reported as needed")
    func commandLayer() {
        // Dvorak – QWERTY ⌘: physical S (0x01) types "o", but "s" with cmd; physical ; (0x29) types "s".
        let table: [UInt16: [Set<Modifier>: String]] = [
            0x01: [[]: "o", [.cmd]: "s"],
            0x29: [[]: "s", [.cmd]: ";"],
        ]
        let translate: (UInt16, Set<Modifier>) -> String? = { table[$0]?[$1] }
        #expect(LayoutSearch.key(for: "s", translate: translate) == LayoutKey(code: 0x29, modifiers: []))
        #expect(LayoutSearch.key(for: "s", holding: [.cmd], translate: translate) == LayoutKey(code: 0x01, modifiers: []))
    }

    @Test("only main-block key codes are searched")
    func range() {
        #expect(LayoutSearch.searchedCodes == 0...0x32)
    }
}
