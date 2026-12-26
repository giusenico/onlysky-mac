// OnlySkyKit — actions in plain words for people (the CLI's lines, the stop messages): «doppio clic su
// «Salva»», «trascino «foto.jpg» su «Cestino»», «porto il puntatore su un link». Named by the target's label,
// else its role, else nothing; never an element id or a coordinate. The journal keeps the DSL (coordinates
// included).
import Foundation
import OnlySkyContract
import OnlySkyCore

enum ActionWords {
    /// A label, a typed text, a spoken line: at most this many characters.
    static let maxNameLength = 60

    /// «Salva» (the quoted label), else the role in words with its article («un pulsante»), else nil.
    static func name(label: String?, role: String?) -> String? {
        if let quoted = quotedLabel(label) { return quoted }
        guard let role, !role.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let words = ClickTarget.roleName(role)
        return words == ClickTarget.unknownRole ? nil : indefinite(words)
    }

    /// The name of `element`, as `name(label:role:)`.
    static func name(of element: UIElement?) -> String? {
        guard let element else { return nil }
        return name(label: element.label, role: element.role)
    }

    /// «Salva»: the label on one line, clipped; nil when blank.
    static func quotedLabel(_ label: String?) -> String? {
        guard let label else { return nil }
        let clean = TurnMemory.clip(label, maxNameLength)
        return clean.isEmpty ? nil : tr("«\(clean)»", "“\(clean)”")
    }

    /// «un pulsante», «una casella», «un'immagine»: a role name with its indefinite article.
    static func indefinite(_ roleName: String) -> String {
        guard let first = roleName.first else { return roleName }
        guard AppLanguage.current == .italian else { return "aeiou".contains(first) ? "an \(roleName)" : "a \(roleName)" }
        let feminine: Set<String> = [
            "casella", "voce di menu", "immagine", "cella", "riga", "tabella", "area scorrevole", "pagina web", "barra strumenti",
            "area", "finestra",
        ]
        guard feminine.contains(roleName) else { return "un \(roleName)" }
        return "aeiou".contains(first) ? "un'\(roleName)" : "una \(roleName)"
    }

    /// The action as a phrase starting in lower case, for a line such as «eseguo: …». `target` and `drop` are
    /// names (`name(label:role:)`); `redactingText` hides what a `type` writes.
    static func describe(_ action: Action, target: String?, drop: String? = nil, redactingText: Bool = false) -> String {
        func on(_ verb: String, _ name: String?) -> String { name.map { tr("\(verb) su \($0)", "\(verb) \($0)") } ?? verb }
        func held(_ modifiers: Set<Modifier>) -> String {
            modifiers.isEmpty ? "" : tr(" tenendo premuto \(modifierSymbols(modifiers))", " while holding \(modifierSymbols(modifiers))")
        }
        switch action {
        case .press, .clickElement, .clickPoint:
            return on(tr("clic", "click"), target)
        case .pointerClick(_, _, let button, let count, let modifiers):
            return on(clickName(button: button, count: count), target) + held(modifiers)
        case .drag(_, _, _, _, let modifiers):
            var text = tr("trascino", "drag")
            if let target { text += " \(target)" }
            if let drop { text += tr(" su \(drop)", " onto \(drop)") }
            return text + held(modifiers)
        case .movePointer:
            return target.map { tr("porto il puntatore su \($0)", "move the pointer to \($0)") } ?? tr("porto il puntatore", "move the pointer")
        case .type(_, let text):
            let what = redactingText ? tr("un testo", "some text") : quoted(text)
            return tr("scrivo \(what)", "type \(what)") + (target.map { " in \($0)" } ?? "")
        case .key(let chord):
            if let sound = SoundKey(action) { return sound.doing.prefix(1).lowercased() + sound.doing.dropFirst() }
            if let button = WindowButton(action) { return button.doing.prefix(1).lowercased() + button.doing.dropFirst() }
            return tr("premo \(ActionSummary.chordText(chord))", "press \(ActionSummary.chordText(chord))")
        case .holdKey(let chord, _):
            return tr("tengo premuto \(ActionSummary.chordText(chord))", "hold down \(ActionSummary.chordText(chord))")
        case .stroke(let points, _, _, let modifiers):
            return (points.count > 1 ? tr("traccio un tratto", "draw a stroke") : on(tr("pressione prolungata", "press and hold"), target)) + held(modifiers)
        case .scroll(let direction, let amount, let modifiers):
            return tr("scorro \(ActionSummary.directionText(direction)) di \(amount)", "scroll \(ActionSummary.directionText(direction)) by \(amount)") + held(modifiers)
        case .open(let app):
            return tr("apro \(TurnMemory.clip(app, maxNameLength))", "open \(TurnMemory.clip(app, maxNameLength))")
        case .wait(let milliseconds):
            return tr("attendo \(milliseconds) ms", "wait \(milliseconds) ms")
        case .say(let text):
            return tr("dico ", "say ") + quoted(text)
        case .ask(let text):
            return tr("chiedo ", "ask ") + quoted(text)
        case .escalate:
            return tr("guardo lo schermo e proseguo", "look at the screen and go on")
        case .done:
            return tr("fine", "finish")
        }
    }

    private static func quoted(_ text: String) -> String {
        let clipped = TurnMemory.clip(text, maxNameLength)
        return tr("«\(clipped)»", "“\(clipped)”")
    }

    /// `describe` as a sentence: «Doppio clic su «Salva»».
    static func sentence(_ action: Action, target: String?, drop: String? = nil, redactingText: Bool = false) -> String {
        let text = describe(action, target: target, drop: drop, redactingText: redactingText)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// «clic», «doppio clic», «triplo clic», «clic destro», «clic centrale» (a double right click: «doppio
    /// clic destro»).
    static func clickName(button: MouseButton, count: Int) -> String {
        guard AppLanguage.current == .italian else {
            let click = switch button {
            case .left: "click"
            case .right: "right-click"
            case .middle: "middle-click"
            }
            return switch count {
            case 2: button == .left ? "double-click" : "double \(click)"
            case 3: button == .left ? "triple-click" : "triple \(click)"
            default: click
            }
        }
        let base: String
        switch count {
        case 2: base = "doppio clic"
        case 3: base = "triplo clic"
        default: base = "clic"
        }
        switch button {
        case .left: return base
        case .right: return "\(base) destro"
        case .middle: return "\(base) centrale"
        }
    }

    /// As a key chord shows them (`ActionSummary.chordText`): «fn » first, then ⌃⌥⇧⌘.
    static func modifierSymbols(_ modifiers: Set<Modifier>) -> String {
        let order: [(Modifier, String)] = [(.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        return (modifiers.contains(.fn) ? "fn " : "") + order.filter { modifiers.contains($0.0) }.map(\.1).joined()
    }
}
