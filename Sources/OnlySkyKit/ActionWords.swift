// OnlySkyKit — actions in plain Italian for people (the CLI's lines, the stop messages): «doppio clic su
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
        return words == "elemento" ? nil : indefinite(words)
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
        return clean.isEmpty ? nil : "«\(clean)»"
    }

    /// «un pulsante», «una casella», «un'immagine»: a role name with its indefinite article.
    static func indefinite(_ roleName: String) -> String {
        guard let first = roleName.first else { return roleName }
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
        func on(_ verb: String, _ name: String?) -> String { name.map { "\(verb) su \($0)" } ?? verb }
        switch action {
        case .press, .clickElement, .clickPoint:
            return on("clic", target)
        case .pointerClick(_, _, let button, let count, let modifiers):
            let held = modifiers.isEmpty ? "" : " tenendo premuto \(modifierSymbols(modifiers))"
            return on(clickName(button: button, count: count), target) + held
        case .drag(_, _, _, _, let modifiers):
            var text = "trascino"
            if let target { text += " \(target)" }
            if let drop { text += " su \(drop)" }
            return text + (modifiers.isEmpty ? "" : " tenendo premuto \(modifierSymbols(modifiers))")
        case .movePointer:
            return on("porto il puntatore", target)
        case .type(_, let text):
            let what = redactingText ? "un testo" : "«\(TurnMemory.clip(text, maxNameLength))»"
            return "scrivo \(what)" + (target.map { " in \($0)" } ?? "")
        case .key(let chord):
            return "premo \(ActionSummary.chordText(chord))"
        case .scroll(let direction, let amount):
            return "scorro \(ActionSummary.directionText(direction)) di \(amount)"
        case .open(let app):
            return "apro \(TurnMemory.clip(app, maxNameLength))"
        case .wait(let milliseconds):
            return "attendo \(milliseconds) ms"
        case .say(let text):
            return "dico «\(TurnMemory.clip(text, maxNameLength))»"
        case .ask(let text):
            return "chiedo «\(TurnMemory.clip(text, maxNameLength))»"
        case .escalate:
            return "passo al planner con visione"
        case .done:
            return "fine"
        }
    }

    /// `describe` as a sentence: «Doppio clic su «Salva»».
    static func sentence(_ action: Action, target: String?, drop: String? = nil, redactingText: Bool = false) -> String {
        let text = describe(action, target: target, drop: drop, redactingText: redactingText)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// «clic», «doppio clic», «triplo clic», «clic destro», «clic centrale» (a double right click: «doppio
    /// clic destro»).
    static func clickName(button: MouseButton, count: Int) -> String {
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
