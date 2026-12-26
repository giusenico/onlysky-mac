// OnlySkyCore — parser and renderer of the action DSL.
//
// One action per line. Text arguments are double-quoted; inside quotes `\"`, `\\`, `\n`, `\r` and `\t`
// are escapes, any other backslash is kept as written. `render` produces exactly what `parse` accepts,
// except `type` text that `parse` refuses: text containing a control character (line break, tab, escape…;
// the model must use `key return` / `key tab`, which the safety gate judges) or longer than
// `maxTypeLength` characters; and a `pointerClick` whose count is outside 1–3 (rendered `count N`, which
// `parse` refuses). A plain left single `pointerClick` renders as `click X Y`, which parses as `clickPoint`
// (the same gesture).
//
// Pointer forms: `click X Y [left|right|middle] [double|triple] [modifiers]` (options in any order, each at
// most once; modifiers joined with "+" as in `key`), `drag X1 Y1 to X2 Y2 [modifiers]`, `move X Y`. An unknown,
// repeated or invalid option is malformed, never a silent default.
//
// `stroke`, `hold` and the modifiers of a `scroll` are only rendered, for the journal: the vision planner has them as tools.
import Foundation
import OnlySkyContract

public enum ActionParseError: Error, Equatable, Sendable {
    /// The line is blank (or only markdown decoration).
    case empty
    /// The first word is not a DSL verb; carries the word as written.
    case unknownVerb(String)
    /// The verb is known but its arguments are not; carries the offending line (or chord).
    case malformed(String)
}

extension ActionParseError {
    /// True when the line started with a DSL verb (matched case-insensitively) but its arguments are wrong
    /// (`.malformed`): the model meant an action and got it wrong. False for blank lines (`.empty`) and for
    /// prose or unknown verbs (`.unknownVerb`).
    public var startedWithVerb: Bool {
        if case .malformed = self { return true }
        return false
    }
}

public enum ActionParser {
    /// `scroll` amounts above this are clamped (a negative or zero amount is malformed).
    static let maxScrollAmount = 50
    /// `wait` values above this many milliseconds are clamped (a negative value is malformed).
    static let maxWaitMs = 10_000
    /// `scroll down` without an amount scrolls this many notches.
    static let defaultScrollAmount = 3
    /// `type` text longer than this many characters is malformed.
    public static let maxTypeLength = 2_000

    /// Parses one DSL line. Tolerates surrounding whitespace, backticks and list markers
    /// (`- `, `* `, `1. `, `2) `, `> `). Throws `ActionParseError`.
    public static func parse(_ line: String) throws -> Action {
        let body = stripMarkdown(line)
        guard !body.isEmpty else { throw ActionParseError.empty }

        var scanner = ArgumentScanner(body)
        let verb = scanner.readVerb()
        guard !verb.isEmpty else {
            throw ActionParseError.unknownVerb(String(body.split(whereSeparator: \.isWhitespace).first ?? ""))
        }
        do {
            switch verb.lowercased() {
            case "press":
                let id = try scanner.readElementRef()
                try scanner.expectEnd()
                return .press(id)
            case "click":
                scanner.skipSpaces()
                if scanner.peek == "#" {
                    let id = try scanner.readElementRef()
                    try scanner.expectEnd()
                    return .clickElement(id)
                }
                let x = try scanner.readSignedInt()
                let y = try scanner.readSignedInt()
                var button: MouseButton?
                var count: Int?
                var modifiers: Set<Modifier>?
                while true {
                    let word = scanner.readWord()
                    if word.isEmpty { break }
                    switch word.lowercased() {
                    case "left", "right", "middle":
                        guard button == nil else { throw Malformed() }
                        button = MouseButton(rawValue: word.lowercased())
                    case "double", "triple":
                        guard count == nil else { throw Malformed() }
                        count = word.lowercased() == "double" ? 2 : 3
                    default:
                        guard modifiers == nil else { throw Malformed() }
                        modifiers = try modifierSet(from: word)
                    }
                }
                let chosen = (button: button ?? .left, count: count ?? 1, modifiers: modifiers ?? [])
                if chosen.button == .left, chosen.count == 1, chosen.modifiers.isEmpty { return .clickPoint(x: x, y: y) }
                return .pointerClick(x: x, y: y, button: chosen.button, count: chosen.count, modifiers: chosen.modifiers)
            case "drag":
                let fromX = try scanner.readSignedInt()
                let fromY = try scanner.readSignedInt()
                guard scanner.readWord().lowercased() == "to" else { throw Malformed() }
                let toX = try scanner.readSignedInt()
                let toY = try scanner.readSignedInt()
                let word = scanner.readWord()
                let modifiers = try word.isEmpty ? Set<Modifier>() : modifierSet(from: word)
                try scanner.expectEnd()
                return .drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY, modifiers: modifiers)
            case "move":
                let x = try scanner.readSignedInt()
                let y = try scanner.readSignedInt()
                try scanner.expectEnd()
                return .movePointer(x: x, y: y)
            case "type":
                scanner.skipSpaces()
                var element: Int?
                if scanner.peek == "#" {
                    element = try scanner.readElementRef()
                }
                let text = try scanner.readQuoted()
                try scanner.expectEnd()
                // Control characters would be posted as Return/Tab/… without passing the gate's key rules.
                guard text.count <= maxTypeLength,
                      !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                    throw Malformed()
                }
                return .type(element: element, text: text)
            case "key":
                let rest = scanner.remainder.trimmingCharacters(in: .whitespaces)
                guard !rest.isEmpty else { throw Malformed() }
                return .key(try chord(from: rest))
            case "scroll":
                guard let direction = ScrollDirection(rawValue: scanner.readWord().lowercased()) else { throw Malformed() }
                scanner.skipSpaces()
                var amount = defaultScrollAmount
                if !scanner.isAtEnd {
                    amount = min(try scanner.readCount(), maxScrollAmount)
                    guard amount > 0 else { throw Malformed() }
                }
                try scanner.expectEnd()
                return .scroll(direction, amount: amount)
            case "open":
                let app = try scanner.readQuoted()
                try scanner.expectEnd()
                guard !app.trimmingCharacters(in: .whitespaces).isEmpty else { throw Malformed() }
                return .open(app: app)
            case "wait":
                let ms = min(try scanner.readCount(), maxWaitMs)
                try scanner.expectEnd()
                return .wait(ms: ms)
            case "say":
                let text = try scanner.readQuoted()
                try scanner.expectEnd()
                return .say(text)
            case "ask":
                let text = try scanner.readQuoted()
                try scanner.expectEnd()
                return .ask(text)
            case "escalate":
                try scanner.expectEnd()
                return .escalate
            case "done":
                try scanner.expectEnd()
                return .done
            default:
                throw ActionParseError.unknownVerb(verb)
            }
        } catch is Malformed {
            throw ActionParseError.malformed(body)
        }
    }

    /// Parses `cmd+shift+s`, `return`, `cmd++`. Modifiers: cmd, shift, alt, ctrl, fn (aliases: command, ⌘,
    /// option, opt, ⌥, control, ctl, ⌃, ⇧, globe). The key is lowercased and canonicalised
    /// (enter → return, esc → escape, backspace → delete, pgdn → pagedown, …). Throws `.malformed`.
    public static func parseChord(_ s: String) throws -> KeyChord {
        do {
            return try chord(from: s)
        } catch {
            throw ActionParseError.malformed(s.trimmingCharacters(in: .whitespaces))
        }
    }

    /// The canonical DSL line for `action`, always a single line.
    public static func render(_ action: Action) -> String {
        switch action {
        case .press(let id): return "press #\(id)"
        case .clickElement(let id): return "click #\(id)"
        case .clickPoint(let x, let y): return "click \(x) \(y)"
        case .pointerClick(let x, let y, let button, let count, let modifiers):
            var parts = ["click \(x) \(y)"]
            if button != .left { parts.append(button.rawValue) }
            switch count {
            case 1: break
            case 2: parts.append("double")
            case 3: parts.append("triple")
            default: parts.append("count \(count)")
            }
            if !modifiers.isEmpty { parts.append(renderModifiers(modifiers)) }
            return parts.joined(separator: " ")
        case .drag(let fromX, let fromY, let toX, let toY, let modifiers):
            let line = "drag \(fromX) \(fromY) to \(toX) \(toY)"
            return modifiers.isEmpty ? line : "\(line) \(renderModifiers(modifiers))"
        case .stroke(let points, let holdMs, let smooth, let modifiers):
            var parts = ["stroke " + points.map { "\($0.x) \($0.y)" }.joined(separator: ", ")]
            if holdMs > 0 { parts.append("hold \(holdMs)") }
            if smooth { parts.append("smooth") }
            if !modifiers.isEmpty { parts.append(renderModifiers(modifiers)) }
            return parts.joined(separator: " ")
        case .movePointer(let x, let y): return "move \(x) \(y)"
        case .type(let element?, let text): return "type #\(element) \(quote(text))"
        case .type(nil, let text): return "type \(quote(text))"
        case .key(let chord): return "key \(renderChord(chord))"
        case .holdKey(let chord, let ms): return "hold \(renderChord(chord)) \(ms)"
        case .scroll(let direction, let amount, let modifiers):
            return "scroll \(direction.rawValue) \(amount)" + (modifiers.isEmpty ? "" : " \(renderModifiers(modifiers))")
        case .open(let app): return "open \(quote(app))"
        case .wait(let ms): return "wait \(ms)"
        case .say(let text): return "say \(quote(text))"
        case .ask(let text): return "ask \(quote(text))"
        case .escalate: return "escalate"
        case .done: return "done"
        }
    }

    /// `cmd+shift+s`: modifiers in `Modifier.allCases` order, then the key.
    static func renderChord(_ chord: KeyChord) -> String {
        let modifiers = Modifier.allCases.filter { chord.modifiers.contains($0) }.map(\.rawValue)
        return (modifiers + [chord.key]).joined(separator: "+")
    }

    /// `cmd+shift`: modifiers alone, in `Modifier.allCases` order (pointer clicks and drags).
    static func renderModifiers(_ modifiers: Set<Modifier>) -> String {
        Modifier.allCases.filter { modifiers.contains($0) }.map(\.rawValue).joined(separator: "+")
    }

    // MARK: - Markdown tolerance

    static func stripMarkdown(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        while true {
            let before = text
            while text.hasPrefix("`") { text.removeFirst() }
            while text.hasSuffix("`") { text.removeLast() }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let first = text.first, "-*+•>".contains(first) {
                let after = text.dropFirst()
                if first == ">" || after.isEmpty || after.first?.isWhitespace == true {
                    text = after.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else if let marker = text.range(of: #"^[0-9]{1,3}[.)]"#, options: .regularExpression) {
                text = text[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if text == before { return text }
        }
    }

    // MARK: - Quoting

    static func quote(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        out.append("\"")
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out.append(contentsOf: #"\\"#.unicodeScalars)
            case "\"": out.append(contentsOf: #"\""#.unicodeScalars)
            case "\n": out.append(contentsOf: #"\n"#.unicodeScalars)
            case "\r": out.append(contentsOf: #"\r"#.unicodeScalars)
            case "\t": out.append(contentsOf: #"\t"#.unicodeScalars)
            default: out.append(scalar)
            }
        }
        out.append("\"")
        return String(out)
    }

    // MARK: - Chords

    private static let modifierNames: [String: Modifier] = [
        "cmd": .cmd, "command": .cmd, "⌘": .cmd,
        "shift": .shift, "⇧": .shift,
        "alt": .alt, "opt": .alt, "option": .alt, "⌥": .alt,
        "ctrl": .ctrl, "control": .ctrl, "ctl": .ctrl, "⌃": .ctrl,
        "fn": .fn, "globe": .fn,
    ]
    private static let modifierGlyphs: [Unicode.Scalar: Modifier] = ["⌘": .cmd, "⇧": .shift, "⌥": .alt, "⌃": .ctrl]

    /// Named keys Platform must understand, in canonical spelling.
    static let namedKeys: Set<String> = {
        var keys: Set<String> = [
            "return", "tab", "space", "delete", "forwarddelete", "escape",
            "up", "down", "left", "right", "home", "end", "pageup", "pagedown",
        ]
        for n in 1...20 { keys.insert("f\(n)") }
        return keys
    }()
    private static let keyAliases: [String: String] = [
        "enter": "return", "ret": "return", "↩": "return",
        "esc": "escape", "⎋": "escape",
        "backspace": "delete", "⌫": "delete",
        "fwddelete": "forwarddelete", "forward-delete": "forwarddelete", "forward_delete": "forwarddelete", "⌦": "forwarddelete",
        "spacebar": "space",
        "arrowup": "up", "uparrow": "up", "↑": "up",
        "arrowdown": "down", "downarrow": "down", "↓": "down",
        "arrowleft": "left", "leftarrow": "left", "←": "left",
        "arrowright": "right", "rightarrow": "right", "→": "right",
        "pgup": "pageup", "page_up": "pageup", "page-up": "pageup",
        "pgdn": "pagedown", "pgdown": "pagedown", "page_down": "pagedown", "page-down": "pagedown",
        "plus": "+", "minus": "-",
        "tabulator": "tab", "⇥": "tab",
    ]

    /// `cmd+shift`, `⌘⇧`, `option+command`: one token of modifiers only (no key); anything else is malformed.
    private static func modifierSet(from token: String) throws -> Set<Modifier> {
        var modifiers = Set<Modifier>()
        for part in token.components(separatedBy: "+") {
            if let modifier = modifierNames[part.lowercased()] {
                modifiers.insert(modifier)
            } else if !part.isEmpty, part.unicodeScalars.allSatisfy({ modifierGlyphs[$0] != nil }) {
                for glyph in part.unicodeScalars { modifiers.insert(modifierGlyphs[glyph]!) }
            } else {
                throw Malformed()
            }
        }
        return modifiers
    }

    private static func chord(from text: String) throws -> KeyChord {
        let compact = String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.map(Character.init))
        guard !compact.isEmpty else { throw Malformed() }

        let keyPart: String
        let modifierPart: String
        if compact == "+" {
            keyPart = "+"
            modifierPart = ""
        } else if compact.hasSuffix("++") {
            keyPart = "+"
            modifierPart = String(compact.dropLast(2))
        } else {
            guard !compact.hasSuffix("+") else { throw Malformed() }
            var parts = compact.components(separatedBy: "+")
            keyPart = parts.removeLast()
            modifierPart = parts.joined(separator: "+")
        }

        var modifiers = Set<Modifier>()
        if !modifierPart.isEmpty {
            for part in modifierPart.components(separatedBy: "+") {
                if let modifier = modifierNames[part.lowercased()] {
                    modifiers.insert(modifier)
                } else if !part.isEmpty, part.unicodeScalars.allSatisfy({ modifierGlyphs[$0] != nil }) {
                    for glyph in part.unicodeScalars { modifiers.insert(modifierGlyphs[glyph]!) }
                } else {
                    throw Malformed()
                }
            }
        }
        return KeyChord(modifiers: modifiers, key: try canonicalKey(keyPart))
    }

    /// The canonical spelling of a key name, without validating it: trimmed, lowercased, aliases mapped
    /// ("Enter" → "return", "BackSpace" → "delete", "⌫" → "delete"). Used by the safety gate, which must
    /// recognise a `KeyChord` built in code (not parsed) whatever its spelling.
    static func canonicalKeyName(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return keyAliases[lowered] ?? lowered
    }

    private static func canonicalKey(_ raw: String) throws -> String {
        let lowered = raw.lowercased()
        let key = keyAliases[lowered] ?? lowered
        if namedKeys.contains(key) { return key }
        // Any single printable character is a key ("s", "1", "=", "[", "ò"). Control, format, private-use,
        // surrogate and unassigned scalars (Unicode "Other", C*) are not printable: "\u{3}", "\u{1B}",
        // "\u{7F}", "\u{200B}" are malformed.
        if key.count == 1, let character = key.first, !character.isWhitespace,
           !character.unicodeScalars.contains(where: isNonPrintable),
           modifierNames[key] == nil, !(character.unicodeScalars.first.map { modifierGlyphs[$0] != nil } ?? false) {
            return key
        }
        throw Malformed()
    }

    private static func isNonPrintable(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .privateUse, .surrogate, .unassigned: return true
        default: return false
        }
    }
}

// MARK: - Argument scanner

/// Internal marker: arguments of a known verb are wrong. Mapped to `.malformed(line)` by `parse`.
private struct Malformed: Error {}

/// Scans a line by Unicode scalars, so "\r\n" or a quote followed by a combining mark is never one unit.
private struct ArgumentScanner {
    private let scalars: [Unicode.Scalar]
    private var index = 0

    init(_ text: String) {
        scalars = Array(text.unicodeScalars)
    }

    var isAtEnd: Bool { index >= scalars.count }
    var peek: Unicode.Scalar? { isAtEnd ? nil : scalars[index] }

    var remainder: String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars[index...])
        return String(view)
    }

    mutating func skipSpaces() {
        while let scalar = peek, scalar.properties.isWhitespace { index += 1 }
    }

    /// Leading ASCII letters.
    mutating func readVerb() -> String {
        var view = String.UnicodeScalarView()
        while let scalar = peek, scalar.isASCII, scalar.properties.isAlphabetic {
            view.append(scalar)
            index += 1
        }
        return String(view)
    }

    /// The next whitespace-delimited word (may be empty at end of line).
    mutating func readWord() -> String {
        skipSpaces()
        var view = String.UnicodeScalarView()
        while let scalar = peek, !scalar.properties.isWhitespace {
            view.append(scalar)
            index += 1
        }
        return String(view)
    }

    /// `#12`
    mutating func readElementRef() throws -> Int {
        skipSpaces()
        guard peek == "#" else { throw Malformed() }
        index += 1
        let digits = readDigits()
        guard !digits.isEmpty, let value = Int(digits) else { throw Malformed() }
        try expectBoundary()
        return value
    }

    /// An optionally negative integer that must fit in `Int`.
    mutating func readSignedInt() throws -> Int {
        skipSpaces()
        var negative = false
        if peek == "-" {
            negative = true
            index += 1
        }
        let digits = readDigits()
        guard !digits.isEmpty, let value = Int((negative ? "-" : "") + digits) else { throw Malformed() }
        try expectBoundary()
        return value
    }

    /// A non-negative integer; values too large for `Int` saturate to `Int.max` (callers clamp).
    mutating func readCount() throws -> Int {
        skipSpaces()
        let digits = readDigits()
        guard !digits.isEmpty else { throw Malformed() }
        try expectBoundary()
        return Int(digits) ?? Int.max
    }

    /// A double-quoted string (or “typographic” quotes) with the escapes documented above.
    mutating func readQuoted() throws -> String {
        skipSpaces()
        guard let open = peek, open == "\"" || open == "“" else { throw Malformed() }
        let close: Unicode.Scalar = open == "“" ? "”" : "\""
        index += 1
        var out = String.UnicodeScalarView()
        while let scalar = peek {
            index += 1
            if scalar == "\\" {
                guard let escaped = peek else { throw Malformed() }
                index += 1
                switch escaped {
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                default:
                    out.append("\\")
                    out.append(escaped)
                }
            } else if scalar == close {
                return String(out)
            } else {
                out.append(scalar)
            }
        }
        throw Malformed()
    }

    mutating func expectEnd() throws {
        skipSpaces()
        guard isAtEnd else { throw Malformed() }
    }

    private mutating func readDigits() -> String {
        var view = String.UnicodeScalarView()
        while let scalar = peek, ("0"..."9").contains(scalar) {
            view.append(scalar)
            index += 1
        }
        return String(view)
    }

    /// A number must be followed by whitespace or the end of the line ("12abc", "640.5" are malformed).
    private func expectBoundary() throws {
        if let scalar = peek, !scalar.properties.isWhitespace { throw Malformed() }
    }
}
