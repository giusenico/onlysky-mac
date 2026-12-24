// OnlySkyAppCore — plain words for actions, chords, routes and modes (bar, approval panel, menu), in the interface's language.
// Each language is written as it is spoken, not word for word: «premere «Invia»», “press “Send””.
//
// Text that comes from the screen or the model is sanitised before it is shown: every line break is a
// visible ⏎ (so nothing can start a new line that looks like the panel's own rows), control characters are
// spaces, format characters (bidi overrides and isolates, zero-width characters, soft hyphens) are removed,
// combining marks are capped per character, every run of whitespace is one space, quotation marks inside a quoted
// text cannot close the quote (« » in Italian, “ ” in English), and everything is clipped.
//
// Text a `type` action would write is shown whole for its approval (`typedForApproval`): same rules, but
// spaces are kept exactly and what is invisible is named instead of dropped — control characters as their
// control pictures (␉ ␛ ␡), format characters as ⟨U+202E⟩ — so what is approved is what gets typed.
import Foundation
import OnlySkyContract
import OnlySkyCore

public enum DisplayText {
    static let maxLabelLength = 60
    static let maxTypedLength = 100
    /// Combining marks (and other extending scalars) kept per character; the rest of a "Zalgo" flood goes.
    static let maxMarksPerCharacter = 2

    /// The element it lands on when there is no label or role (never an id).
    static var unnamedElement: String { tr("questo elemento", "this item") }
    /// The point it lands on when there is no label or role (never coordinates).
    static var unnamedPoint: String { tr("questo punto", "this point") }

    /// "premere «Invia»", "scorrere giù di 3", "premere ⌘S"… The target is named by its label, else by its
    /// role in plain words (`targetRole`), else as «questo elemento» / «questo punto»: never an id or
    /// coordinates. `redactingText` hides what a `type` would write.
    public static func describe(
        _ action: Action, targetLabel: String?, targetRole: String? = nil, redactingText: Bool = false
    ) -> String {
        let label = targetLabel.flatMap { quotedIfVisible($0, maxLength: maxLabelLength) }
        let named = label ?? targetRole.flatMap(ActionLine.roleName)
        switch action {
        case .press:
            return tr("premere \(named ?? unnamedElement)", "press \(named ?? unnamedElement)")
        case .clickElement:
            return tr("fare clic su \(named ?? unnamedElement)", "click \(named ?? unnamedElement)")
        case .clickPoint:
            return tr("fare clic su \(named ?? unnamedPoint)", "click \(named ?? unnamedPoint)")
        case .pointerClick(_, _, let button, let count, let modifiers):
            let click = ActionLine.clickName(button: button, count: count, modifiers: modifiers)
            return tr("fare \(click) su \(named ?? unnamedPoint)", "\(click) \(named ?? unnamedPoint)")
        case .drag(_, _, _, _, let modifiers):
            let keys = ActionLine.modifierSymbols(modifiers)
            let held = modifiers.isEmpty ? "" : tr(" tenendo premuto \(keys)", " while holding \(keys)")
            return tr("trascinare \(named ?? unnamedElement)\(held)", "drag \(named ?? unnamedElement)\(held)")
        case .movePointer:
            return tr("portare il puntatore su \(named ?? unnamedPoint)", "move the pointer to \(named ?? unnamedPoint)")
        case .type(let element, let text):
            let what = redactingText ? tr("un testo", "some text") : quoted(text, maxLength: maxTypedLength)
            if let named { return tr("scrivere \(what) in \(named)", "type \(what) in \(named)") }
            if element != nil { return tr("scrivere \(what) in \(unnamedElement)", "type \(what) in \(unnamedElement)") }
            return tr("scrivere \(what)", "type \(what)")
        case .key(let chord):
            return tr("premere \(chordText(chord))", "press \(chordText(chord))")
        case .scroll(let direction, let amount):
            return tr("scorrere \(directionText(direction)) di \(amount)", "scroll \(directionText(direction)) by \(amount)")
        case .open(let app):
            let name = quoted(app, maxLength: maxLabelLength)
            return tr("aprire \(name)", "open \(name)")
        case .wait(let ms):
            return tr("attendere \(ms) ms", "wait \(ms) ms")
        case .say(let text):
            let words = quoted(text, maxLength: maxTypedLength)
            return tr("dire \(words)", "say \(words)")
        case .ask(let text):
            let words = quoted(text, maxLength: maxTypedLength)
            return tr("chiedere \(words)", "ask \(words)")
        case .escalate:
            return tr("passare al planner con visione", "hand over to the planner, which sees the screen")
        case .done:
            return tr("concludere", "finish")
        }
    }

    /// Mac symbols in Apple's order (⌃⌥⇧⌘), then the key: "⇧⌘S", "⌃⌥Tab", «Invio» / “Return”.
    public static func chordText(_ chord: KeyChord) -> String {
        let order: [(Modifier, String)] = [(.fn, "fn "), (.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        let modifiers = order.filter { chord.modifiers.contains($0.0) }.map(\.1).joined()
        return modifiers + keyName(chord.key)
    }

    static func keyName(_ key: String) -> String {
        let names: [String: String] = [
            "return": tr("Invio", "Return"), "enter": tr("Invio", "Enter"), "tab": "Tab", "space": tr("Spazio", "Space"),
            "delete": tr("Cancella", "Delete"), "forwarddelete": tr("Cancella avanti", "Forward Delete"), "escape": "Esc", "esc": "Esc",
            "left": "←", "right": "→", "up": "↑", "down": "↓", "home": tr("Inizio", "Home"), "end": tr("Fine", "End"),
            "pageup": tr("Pagina su", "Page Up"), "pagedown": tr("Pagina giù", "Page Down"),
        ]
        let lowered = key.lowercased()
        if let name = names[lowered] { return name }
        if lowered.count > 1, lowered.hasPrefix("f"), Int(lowered.dropFirst()) != nil { return lowered.uppercased() }
        return clean(key, maxLength: 12).uppercased()
    }

    static func directionText(_ direction: ScrollDirection) -> String {
        switch direction {
        case .up: return tr("su", "up")
        case .down: return tr("giù", "down")
        case .left: return tr("a sinistra", "left")
        case .right: return tr("a destra", "right")
        }
    }

    /// The bar's note for a route.
    public static func route(_ route: Route) -> String {
        switch route {
        case .stop: return tr("Stop: fermo tutto", "Stop: everything stops")
        case .instant: return tr("Comando istantaneo", "Instant command")
        case .webSearch(let query):
            let words = quoted(query, maxLength: maxTypedLength)
            return tr("Cerco sul web: \(words)", "Searching the web: \(words)")
        case .element(let match):
            let label = quoted(match.element.label, maxLength: maxLabelLength)
            return tr("Elemento \(label)", "Item \(label)")
        case .executor: return tr("Chiedo al modello…", "Asking the model…")
        case .planner: return tr("Serve la visione dello schermo", "I need to see the screen")
        case .background(let task):
            let words = quoted(task, maxLength: maxTypedLength)
            return tr("In background: \(words)", "In the background: \(words)")
        }
    }

    public static func modeName(_ mode: ExecutionMode) -> String {
        switch mode {
        case .dryRun: return tr("Guida", "Guide")
        case .act: return tr("Azione", "Act")
        }
    }

    /// First letter upper-cased ("premere" → "Premere").
    public static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// «text» (“text” in English), sanitised and clipped, with any mark inside it that could close the quote replaced: « » by ‹ › in
    /// Italian; in English every kind of double quotation mark by a single one, since “ ” and " look alike.
    public static func quoted(_ text: String, maxLength: Int) -> String {
        let shown = clean(text, maxLength: maxLength)
        return switch AppLanguage.current {
        case .italian: "«\(shown.replacingOccurrences(of: "«", with: "‹").replacingOccurrences(of: "»", with: "›"))»"
        case .english: "“\(String(shown.map { singleQuotes[$0] ?? $0 }))”"
        }
    }

    private static let singleQuotes: [Character: Character] = [
        "“": "‘", "”": "’", "„": "‚", "‟": "‛", "\"": "'", "″": "′", "‶": "‵", "〝": "‘", "〞": "’", "〟": "‚", "＂": "＇",
    ]

    /// `quoted`, or nil when nothing in `text` would be visible (blank, or only characters that draw nothing,
    /// such as the Hangul fillers and the empty Braille cell): the caller then names it another way.
    static func quotedIfVisible(_ text: String, maxLength: Int) -> String? {
        let hasVisible = clean(text, maxLength: maxLength).unicodeScalars.contains {
            !$0.properties.isWhitespace && !$0.properties.isDefaultIgnorableCodePoint && $0.value != 0x2800
        }
        return hasVisible ? quoted(text, maxLength: maxLength) : nil
    }

    /// Sanitised (see the file header), every whitespace run made one space, then clipped to `maxLength`
    /// characters with "…".
    public static func clean(_ text: String, maxLength: Int) -> String {
        var result = ""
        var count = 0
        var lastWasSpace = false
        for character in text {
            var sanitized = sanitize(character)
            guard !sanitized.isEmpty else { continue }
            let isSpace = sanitized.unicodeScalars.allSatisfy { $0.properties.generalCategory == .spaceSeparator }
            if isSpace {
                guard !lastWasSpace else { continue }
                sanitized = " "
            }
            guard count < maxLength else { return result + "…" }
            lastWasSpace = isSpace
            result += sanitized
            count += 1
        }
        return result
    }

    /// The whole text a `type` action would write, for its approval: line breaks ⏎, control characters as
    /// their control pictures, format and other invisible characters named (⟨U+200B⟩), combining marks
    /// capped, spaces kept as they are. Past `cap` characters the cut is said, never silent.
    public static func typedForApproval(_ text: String, cap: Int) -> String {
        var result = ""
        var shown = 0
        for character in text {
            guard shown < cap else {
                let rest = text.count - shown
                return result + tr("… (altri \(grouped(rest)) caratteri non mostrati)", "… (\(grouped(rest)) more characters not shown)")
            }
            result += visible(character)
            shown += 1
        }
        return result
    }

    /// «1.234» / “1,234”: the thousands as the interface's language writes them.
    public static func grouped(_ value: Int) -> String {
        var digits = String(abs(value))
        var groups: [String] = []
        while digits.count > 3 {
            groups.insert(String(digits.suffix(3)), at: 0)
            digits.removeLast(3)
        }
        groups.insert(digits, at: 0)
        return (value < 0 ? "-" : "") + groups.joined(separator: tr(".", ","))
    }

    /// One character of typed text, nothing hidden: ⏎ for a line break; ␀…␟ / ␡ for control characters;
    /// ⟨U+XXXX⟩ for format, private-use and unassigned scalars and C1 controls; marks capped per character.
    private static func visible(_ character: Character) -> String {
        if character.isNewline { return "⏎" }
        var result = ""
        var hasBase = false
        var extensions = 0
        for scalar in character.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control:
                if scalar.value < 0x20, let picture = Unicode.Scalar(0x2400 + scalar.value) {
                    result.unicodeScalars.append(picture)
                } else if scalar.value == 0x7F {
                    result += "␡"
                } else {
                    result += named(scalar)
                }
            case .format, .unassigned, .privateUse, .surrogate, .lineSeparator, .paragraphSeparator:
                result += named(scalar)
            case .nonspacingMark, .enclosingMark, .spacingMark:
                guard hasBase, extensions < maxMarksPerCharacter else { continue }
                result.unicodeScalars.append(scalar)
                extensions += 1
            default:
                if !hasBase {
                    hasBase = true
                    result.unicodeScalars.append(scalar)
                } else if extensions < maxMarksPerCharacter {
                    result.unicodeScalars.append(scalar)
                    extensions += 1
                }
            }
        }
        return result
    }

    private static func named(_ scalar: Unicode.Scalar) -> String {
        "⟨U+\(String(format: "%04X", scalar.value))⟩"
    }

    /// One user-perceived character: ⏎ for any line break; "" for format characters or a lone mark; a
    /// space for a control character; otherwise its base and at most `maxMarksPerCharacter` extensions.
    private static func sanitize(_ character: Character) -> String {
        if character.isNewline { return "⏎" }
        var scalars = String.UnicodeScalarView()
        var extensions = 0
        for scalar in character.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .format, .unassigned, .privateUse, .surrogate, .lineSeparator, .paragraphSeparator:
                continue
            case .control:
                return " "
            case .nonspacingMark, .enclosingMark, .spacingMark:
                guard !scalars.isEmpty, extensions < maxMarksPerCharacter else { continue }
                scalars.append(scalar)
                extensions += 1
            default:
                if scalars.isEmpty {
                    scalars.append(scalar)
                } else if extensions < maxMarksPerCharacter {
                    scalars.append(scalar)
                    extensions += 1
                }
            }
        }
        return String(scalars)
    }
}
