// OnlySkyAppCore — the bar's short texts: what OnlySky is doing now (the action line) and a reply made safe
// to show (line breaks kept, nothing hidden or reordered, bounded).
import Foundation
import OnlySkyContract

/// What the app knows about an action's target: its label and its Accessibility role (from the route's
/// element match, or the host's table). Never its table id.
public struct ActionTarget: Equatable, Sendable {
    public var label: String?
    public var role: String?

    public init(label: String?, role: String?) {
        self.label = label
        self.role = role
    }

    public static let unknown = ActionTarget(label: nil, role: nil)

    /// «Bluetooth» (quoted), else the role in plain Italian («un pulsante»), else nil.
    var name: String? {
        label.flatMap { ItalianText.quotedIfVisible($0, maxLength: ActionLine.maxLabelLength) } ?? role.flatMap(ActionLine.roleName)
    }
}

/// The action line: what OnlySky is doing now, in a few words. It replaces itself (never a log); typed text
/// appears only as a character count. It never shows an internal id or coordinates: the target is named by
/// its label, else by its role («Clic su un pulsante»), else not at all («Clic»).
public enum ActionLine {
    public static let staleTarget = "Non eseguito: l'elemento è cambiato"
    static let maxLabelLength = 40
    static let maxTypedLength = 100

    /// Nil for actions that do nothing on screen (say, ask, escalate, done). `drop`: a drag's drop target,
    /// when known.
    public static func text(for action: Action, target: ActionTarget, drop: ActionTarget? = nil) -> String? {
        switch action {
        case .open(let app):
            return "Apro \(ItalianText.clean(app, maxLength: maxLabelLength))"
        case .clickElement, .press, .clickPoint:
            return target.name.map { "Clic su \($0)" } ?? "Clic"
        case .pointerClick(_, _, let button, let count, let modifiers):
            let name = ItalianText.capitalized(clickName(button: button, count: count, modifiers: modifiers))
            return target.name.map { "\(name) su \($0)" } ?? name
        case .drag(_, _, _, _, let modifiers):
            return "Trascino" + dragTail(target: target, drop: drop, modifiers: modifiers)
        case .movePointer:
            return target.name.map { "Porto il puntatore su \($0)" } ?? "Sposto il puntatore"
        case .type(_, let text):
            let count = text.count == 1 ? "Scrivo 1 carattere" : "Scrivo \(text.count) caratteri"
            return target.name.map { "\(count) in \($0)" } ?? count
        case .key(let chord):
            return "Premo \(ItalianText.chordText(chord))"
        case .scroll(let direction, _):
            return "Scorro \(ItalianText.directionText(direction))"
        case .wait:
            return "Attendo"
        case .say, .ask, .escalate, .done:
            return nil
        }
    }

    /// The same action in the infinitive, for «Farei: …», «Negato: …», «Non riuscito: …»: «clic su
    /// «Bluetooth»», «scrivere «ciao» in «Cerca»». `redactingText` hides what a `type` would write.
    public static func phrase(for action: Action, target: ActionTarget, drop: ActionTarget? = nil, redactingText: Bool = false) -> String {
        switch action {
        case .clickElement, .press, .clickPoint:
            return target.name.map { "clic su \($0)" } ?? "clic"
        case .pointerClick(_, _, let button, let count, let modifiers):
            let name = clickName(button: button, count: count, modifiers: modifiers)
            return target.name.map { "\(name) su \($0)" } ?? name
        case .drag(_, _, _, _, let modifiers):
            return "trascinare" + dragTail(target: target, drop: drop, modifiers: modifiers)
        case .movePointer:
            return target.name.map { "portare il puntatore su \($0)" } ?? "spostare il puntatore"
        case .type(_, let text):
            let what = redactingText ? "un testo" : ItalianText.quoted(text, maxLength: maxTypedLength)
            return target.name.map { "scrivere \(what) in \($0)" } ?? "scrivere \(what)"
        case .key, .scroll, .open, .wait, .say, .ask, .escalate, .done:
            return ItalianText.describe(action, targetLabel: nil, redactingText: redactingText)
        }
    }

    /// «clic», «doppio clic», «triplo clic destro», «⌘-clic», «⇧⌘-doppio clic»…
    public static func clickName(button: MouseButton, count: Int, modifiers: Set<Modifier>) -> String {
        var name: String
        switch button {
        case .left: name = "clic"
        case .right: name = "clic destro"
        case .middle: name = "clic centrale"
        }
        if count == 2 { name = "doppio " + name }
        if count >= 3 { name = "triplo " + name }
        return modifiers.isEmpty ? name : "\(modifierSymbols(modifiers))-\(name)"
    }

    /// The modifiers as the Mac writes them, in Apple's order: «⇧⌘», «⌃⌥».
    public static func modifierSymbols(_ modifiers: Set<Modifier>) -> String {
        let order: [(Modifier, String)] = [(.fn, "fn"), (.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        return order.filter { modifiers.contains($0.0) }.map(\.1).joined()
    }

    /// « «X» su «Y» tenendo ⌥», « su «Y»», « con il puntatore»…
    private static func dragTail(target: ActionTarget, drop: ActionTarget?, modifiers: Set<Modifier>) -> String {
        var tail = ""
        if let name = target.name { tail += " \(name)" }
        if let name = drop?.name { tail += " su \(name)" }
        if tail.isEmpty { tail = " con il puntatore" }
        if !modifiers.isEmpty { tail += " tenendo \(modifierSymbols(modifiers))" }
        return tail
    }

    /// An Accessibility role in plain Italian, with its article; nil for roles that say nothing to the owner.
    public static func roleName(_ role: String) -> String? {
        var key = role.lowercased()
        if key.hasPrefix("ax") { key.removeFirst(2) }
        switch key {
        case "button", "toolbarbutton": return "un pulsante"
        case "link": return "un link"
        case "textfield", "textarea", "searchfield", "combobox": return "un campo di testo"
        case "securetextfield": return "un campo password"
        case "checkbox", "switch": return "una casella"
        case "radiobutton": return "un'opzione"
        case "menuitem": return "una voce di menu"
        case "menubaritem": return "un menu"
        case "popupbutton", "menubutton": return "un menu a comparsa"
        case "image": return "un'immagine"
        case "cell", "row": return "una riga"
        case "statictext": return "un testo"
        case "slider": return "un cursore"
        case "disclosuretriangle": return "un triangolo di apertura"
        case "tab": return "una scheda"
        default: return nil
        }
    }
}

/// Reply text: each line sanitised like every other text OnlySky shows (no control or direction
/// characters), line breaks kept, runs of blank lines folded to one, bounded.
enum ReplyText {
    static func display(_ raw: String, maxLength: Int) -> String {
        var lines: [String] = []
        for line in raw.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let cleaned = ItalianText.clean(String(line), maxLength: maxLength).trimmingCharacters(in: .whitespaces)
            if cleaned.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(cleaned)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        let joined = lines.joined(separator: "\n")
        guard joined.count > maxLength else { return joined }
        return String(joined.prefix(maxLength)) + "…"
    }
}
