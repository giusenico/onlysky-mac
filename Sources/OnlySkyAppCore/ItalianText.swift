// OnlySkyAppCore — plain Italian texts for actions, chords, routes and modes (bar, approval panel, menu).
//
// Text that comes from the screen or the model is sanitised before it is shown: every line break is a
// visible ⏎ (so nothing can start a new line that looks like the panel's own rows), control characters are
// spaces, format characters (bidi overrides and isolates, zero-width characters, soft hyphens) are removed,
// combining marks are capped per character, every run of whitespace is one space, guillemets inside a quoted
// text cannot close the quote, and everything is clipped.
//
// Text a `type` action would write is shown whole for its approval (`typedForApproval`): same rules, but
// spaces are kept exactly and what is invisible is named instead of dropped — control characters as their
// control pictures (␉ ␛ ␡), format characters as ⟨U+202E⟩ — so what is approved is what gets typed.
import Foundation
import OnlySkyContract
import OnlySkyCore

public enum ItalianText {
    static let maxLabelLength = 60
    static let maxTypedLength = 100
    /// Combining marks (and other extending scalars) kept per character; the rest of a "Zalgo" flood goes.
    static let maxMarksPerCharacter = 2

    /// The element it lands on when there is no label or role (never an id).
    static let unnamedElement = "questo elemento"
    /// The point it lands on when there is no label or role (never coordinates).
    static let unnamedPoint = "questo punto"

    /// "premere «Invia»", "scorrere giù di 3", "premere ⌘S"… The target is named by its label, else by its
    /// role in plain Italian (`targetRole`), else as «questo elemento» / «questo punto»: never an id or
    /// coordinates. `redactingText` hides what a `type` would write.
    public static func describe(
        _ action: Action, targetLabel: String?, targetRole: String? = nil, redactingText: Bool = false
    ) -> String {
        let label = targetLabel.flatMap { quotedIfVisible($0, maxLength: maxLabelLength) }
        let named = label ?? targetRole.flatMap(ActionLine.roleName)
        switch action {
        case .press:
            return "premere \(named ?? unnamedElement)"
        case .clickElement:
            return "fare clic su \(named ?? unnamedElement)"
        case .clickPoint:
            return "fare clic su \(named ?? unnamedPoint)"
        case .pointerClick(_, _, let button, let count, let modifiers):
            return "fare \(ActionLine.clickName(button: button, count: count, modifiers: modifiers)) su \(named ?? unnamedPoint)"
        case .drag(_, _, _, _, let modifiers):
            let held = modifiers.isEmpty ? "" : " tenendo premuto \(ActionLine.modifierSymbols(modifiers))"
            return "trascinare \(named ?? unnamedElement)\(held)"
        case .movePointer:
            return "portare il puntatore su \(named ?? unnamedPoint)"
        case .type(let element, let text):
            let what = redactingText ? "un testo" : quoted(text, maxLength: maxTypedLength)
            if let named { return "scrivere \(what) in \(named)" }
            if element != nil { return "scrivere \(what) in \(unnamedElement)" }
            return "scrivere \(what)"
        case .key(let chord):
            return "premere \(chordText(chord))"
        case .scroll(let direction, let amount):
            return "scorrere \(directionText(direction)) di \(amount)"
        case .open(let app):
            return "aprire \(quoted(app, maxLength: maxLabelLength))"
        case .wait(let ms):
            return "attendere \(ms) ms"
        case .say(let text):
            return "dire \(quoted(text, maxLength: maxTypedLength))"
        case .ask(let text):
            return "chiedere \(quoted(text, maxLength: maxTypedLength))"
        case .escalate:
            return "passare al planner con visione"
        case .done:
            return "concludere"
        }
    }

    /// Mac symbols in Apple's order (⌃⌥⇧⌘), then the key: "⇧⌘S", "⌃⌥Tab", "Invio".
    public static func chordText(_ chord: KeyChord) -> String {
        let order: [(Modifier, String)] = [(.fn, "fn "), (.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        let modifiers = order.filter { chord.modifiers.contains($0.0) }.map(\.1).joined()
        return modifiers + keyName(chord.key)
    }

    static func keyName(_ key: String) -> String {
        let names: [String: String] = [
            "return": "Invio", "enter": "Invio", "tab": "Tab", "space": "Spazio", "delete": "Cancella",
            "forwarddelete": "Cancella avanti", "escape": "Esc", "esc": "Esc", "left": "←", "right": "→",
            "up": "↑", "down": "↓", "home": "Inizio", "end": "Fine", "pageup": "Pagina su", "pagedown": "Pagina giù",
        ]
        let lowered = key.lowercased()
        if let name = names[lowered] { return name }
        if lowered.count > 1, lowered.hasPrefix("f"), Int(lowered.dropFirst()) != nil { return lowered.uppercased() }
        return clean(key, maxLength: 12).uppercased()
    }

    static func directionText(_ direction: ScrollDirection) -> String {
        switch direction {
        case .up: return "su"
        case .down: return "giù"
        case .left: return "a sinistra"
        case .right: return "a destra"
        }
    }

    /// The bar's note for a route.
    public static func route(_ route: Route) -> String {
        switch route {
        case .stop: return "Stop: fermo tutto"
        case .instant: return "Comando istantaneo"
        case .webSearch(let query): return "Cerco sul web: \(quoted(query, maxLength: maxTypedLength))"
        case .element(let match): return "Elemento \(quoted(match.element.label, maxLength: maxLabelLength))"
        case .executor: return "Chiedo al modello…"
        case .planner: return "Serve la visione dello schermo"
        case .background(let task): return "In background: \(quoted(task, maxLength: maxTypedLength))"
        }
    }

    public static func modeName(_ mode: ExecutionMode) -> String {
        switch mode {
        case .dryRun: return "Guida"
        case .act: return "Azione"
        }
    }

    /// First letter upper-cased ("premere" → "Premere").
    public static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// «text», sanitised and clipped, with any « » inside it replaced by ‹ › so it cannot close the quote.
    public static func quoted(_ text: String, maxLength: Int) -> String {
        let inner = clean(text, maxLength: maxLength)
            .replacingOccurrences(of: "«", with: "‹")
            .replacingOccurrences(of: "»", with: "›")
        return "«\(inner)»"
    }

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
                return result + "… (altri \(grouped(rest)) caratteri non mostrati)"
            }
            result += visible(character)
            shown += 1
        }
        return result
    }

    /// "1.234": dots between thousands, as Italian writes them.
    public static func grouped(_ value: Int) -> String {
        var digits = String(abs(value))
        var groups: [String] = []
        while digits.count > 3 {
            groups.insert(String(digits.suffix(3)), at: 0)
            digits.removeLast(3)
        }
        groups.insert(digits, at: 0)
        return (value < 0 ? "-" : "") + groups.joined(separator: ".")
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
