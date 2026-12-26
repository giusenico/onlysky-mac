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

    /// «Bluetooth» (quoted), else the role in plain words («un pulsante», “a button”), else nil.
    var name: String? {
        label.flatMap { DisplayText.quotedIfVisible($0, maxLength: ActionLine.maxLabelLength) } ?? role.flatMap(ActionLine.roleName)
    }
}

/// The action line: what OnlySky is doing now, in a few words. It replaces itself (never a log); typed text
/// appears only as a character count. It never shows an internal id or coordinates: the target is named by
/// its label, else by its role («Clic su un pulsante»), else not at all («Clic»).
public enum ActionLine {
    public static var staleTarget: String { tr("Non eseguito: l'elemento è cambiato", "Not done: the item has changed") }
    static let maxLabelLength = 40
    static let maxTypedLength = 100

    /// Nil for actions that do nothing on screen (say, ask, escalate, done). `drop`: a drag's drop target,
    /// when known.
    public static func text(for action: Action, target: ActionTarget, drop: ActionTarget? = nil) -> String? {
        switch action {
        case .open(let app):
            let name = DisplayText.clean(app, maxLength: maxLabelLength)
            return tr("Apro \(name)", "Opening \(name)")
        case .clickElement, .press, .clickPoint:
            return target.name.map { tr("Clic su \($0)", "Clicking \($0)") } ?? tr("Clic", "Clicking")
        case .pointerClick(_, _, let button, let count, let modifiers):
            let click = clickName(button: button, count: count, modifiers: modifiers)
            let name = DisplayText.capitalized(tr(click, "\(click)ing"))
            return target.name.map { tr("\(name) su \($0)", "\(name) \($0)") } ?? name
        case .drag(_, _, _, _, let modifiers):
            return tr("Trascino", "Dragging") + dragTail(target: target, drop: drop, modifiers: modifiers)
        case .movePointer:
            return target.name.map { tr("Porto il puntatore su \($0)", "Moving the pointer to \($0)") } ?? tr("Sposto il puntatore", "Moving the pointer")
        case .type(_, let text):
            let count = text.count == 1 ? tr("Scrivo 1 carattere", "Typing 1 character")
                : tr("Scrivo \(text.count) caratteri", "Typing \(text.count) characters")
            return target.name.map { "\(count) in \($0)" } ?? count
        case .key(let chord):
            if let sound = SoundKey(action) { return sound.doing }
            if let button = WindowButton(action) { return button.doing }
            let keys = DisplayText.chordText(chord)
            return tr("Premo \(keys)", "Pressing \(keys)")
        case .stroke(let points, _, _, let modifiers) where points.count == 1:
            return tr("Pressione prolungata", "Pressing and holding") + (target.name.map { tr(" su \($0)", " \($0)") } ?? "") + held(modifiers)
        case .stroke(_, _, _, let modifiers):
            return tr("Traccio un tratto", "Drawing a stroke") + held(modifiers)
        case .holdKey(let chord, _):
            let keys = DisplayText.chordText(chord)
            return tr("Tengo premuto \(keys)", "Holding down \(keys)")
        case .scroll(let direction, _, let modifiers):
            let way = DisplayText.directionText(direction)
            return tr("Scorro \(way)", "Scrolling \(way)") + held(modifiers)
        case .wait:
            return tr("Attendo", "Waiting")
        case .say, .ask, .escalate, .done:
            return nil
        }
    }

    /// The same action in the infinitive, for «Farei: …», «Negato: …», «Non riuscito: …» (“I would …”, “Denied: …”): «clic su
    /// «Bluetooth»» / “click “Bluetooth””, «scrivere «ciao» in «Cerca»». `redactingText` hides what a `type` would write.
    public static func phrase(for action: Action, target: ActionTarget, drop: ActionTarget? = nil, redactingText: Bool = false) -> String {
        switch action {
        case .clickElement, .press, .clickPoint:
            return target.name.map { tr("clic su \($0)", "click \($0)") } ?? tr("clic", "click")
        case .pointerClick(_, _, let button, let count, let modifiers):
            let name = clickName(button: button, count: count, modifiers: modifiers)
            return target.name.map { tr("\(name) su \($0)", "\(name) \($0)") } ?? name
        case .drag(_, _, _, _, let modifiers):
            return tr("trascinare", "drag") + dragTail(target: target, drop: drop, modifiers: modifiers)
        case .movePointer:
            return target.name.map { tr("portare il puntatore su \($0)", "move the pointer to \($0)") } ?? tr("spostare il puntatore", "move the pointer")
        case .type(_, let text):
            let what = redactingText ? tr("un testo", "some text") : DisplayText.quoted(text, maxLength: maxTypedLength)
            return target.name.map { tr("scrivere \(what) in \($0)", "type \(what) in \($0)") } ?? tr("scrivere \(what)", "type \(what)")
        case .stroke(let points, _, _, let modifiers) where points.count == 1:
            return tr("pressione prolungata", "press and hold") + (target.name.map { tr(" su \($0)", " \($0)") } ?? "") + held(modifiers)
        case .stroke(_, _, _, let modifiers):
            return tr("tracciare un tratto", "draw a stroke") + held(modifiers)
        case .key, .holdKey, .scroll, .open, .wait, .say, .ask, .escalate, .done:
            return DisplayText.describe(action, targetLabel: nil, redactingText: redactingText)
        }
    }

    /// «clic», «doppio clic», «triplo clic destro», «⌘-clic», «⇧⌘-doppio clic»… In English a word that is both a noun and a verb:
    /// “click”, “double-click”, “triple right-click”, “⌘-click”.
    public static func clickName(button: MouseButton, count: Int, modifiers: Set<Modifier>) -> String {
        var name: String
        switch button {
        case .left: name = tr("clic", "click")
        case .right: name = tr("clic destro", "right-click")
        case .middle: name = tr("clic centrale", "middle-click")
        }
        let join = button == .left ? "-" : " "
        if count == 2 { name = tr("doppio " + name, "double" + join + name) }
        if count >= 3 { name = tr("triplo " + name, "triple" + join + name) }
        return modifiers.isEmpty ? name : "\(modifierSymbols(modifiers))-\(name)"
    }

    /// The modifiers as the Mac writes them, in Apple's order: «⇧⌘», «⌃⌥».
    public static func modifierSymbols(_ modifiers: Set<Modifier>) -> String {
        let order: [(Modifier, String)] = [(.fn, "fn"), (.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        return order.filter { modifiers.contains($0.0) }.map(\.1).joined()
    }

    /// « «X» su «Y» tenendo ⌥», « su «Y»», « con il puntatore»… (“ “X” to “Y” while holding ⌥”, “ with the pointer”).
    private static func dragTail(target: ActionTarget, drop: ActionTarget?, modifiers: Set<Modifier>) -> String {
        var tail = ""
        if let name = target.name { tail += " \(name)" }
        if let name = drop?.name { tail += tr(" su \(name)", " to \(name)") }
        if tail.isEmpty { tail = tr(" con il puntatore", " with the pointer") }
        return tail + held(modifiers)
    }

    private static func held(_ modifiers: Set<Modifier>) -> String {
        modifiers.isEmpty ? "" : tr(" tenendo \(modifierSymbols(modifiers))", " while holding \(modifierSymbols(modifiers))")
    }

    /// An Accessibility role in plain words, with its article; nil for roles that say nothing to the owner.
    public static func roleName(_ role: String) -> String? {
        var key = role.lowercased()
        if key.hasPrefix("ax") { key.removeFirst(2) }
        switch key {
        case "button", "toolbarbutton": return tr("un pulsante", "a button")
        case "link": return tr("un link", "a link")
        case "textfield", "textarea", "searchfield", "combobox": return tr("un campo di testo", "a text field")
        case "securetextfield": return tr("un campo password", "a password field")
        case "checkbox", "switch": return tr("una casella", "a checkbox")
        case "radiobutton": return tr("un'opzione", "an option")
        case "menuitem": return tr("una voce di menu", "a menu item")
        case "menubaritem": return tr("un menu", "a menu")
        case "popupbutton", "menubutton": return tr("un menu a comparsa", "a pop-up menu")
        case "image": return tr("un'immagine", "an image")
        case "cell", "row": return tr("una riga", "a row")
        case "statictext": return tr("un testo", "some text")
        case "slider": return tr("un cursore", "a slider")
        case "disclosuretriangle": return tr("un triangolo di apertura", "a disclosure triangle")
        case "tab": return tr("una scheda", "a tab")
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
            let cleaned = DisplayText.clean(String(line), maxLength: maxLength).trimmingCharacters(in: .whitespaces)
            if cleaned.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(cleaned)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        let joined = lines.joined(separator: "\n")
        guard joined.count > maxLength else { return joined }
        return String(joined.prefix(maxLength)) + "…"
    }
}
