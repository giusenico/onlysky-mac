// OnlySkyCore — what may have a number on it («mostra i numeri»), and what saying the number does.
import OnlySkyContract

public enum NumberedControl {
    /// How close a control is to what the numbers are for: the lowest are left out first when there are too many.
    public enum Kind: Int, Comparable, Sendable {
        case cell, link, control

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// nil: no number. Of the rest a press changes something nobody asked for (the middle of a slider), or nothing.
    public static func kind(of element: UIElement) -> Kind? {
        guard element.enabled else { return nil }
        let role = ElementRoles.canonical(element.role)
        if role == "cell" { return .cell }
        guard ElementRoles.action(for: element) != nil else { return nil }
        return role == "link" ? .link : .control
    }

    /// What a click on its name does (`ElementMatcher`): a press, or the focus of a text field; a cell is clicked.
    public static func action(for element: UIElement) -> Action? {
        guard let kind = kind(of: element) else { return nil }
        return kind == .cell ? .clickElement(element.id) : ElementRoles.action(for: element)
    }

    /// One writes in it.
    public static func isField(_ element: UIElement) -> Bool { ElementRoles.textRoles.contains(ElementRoles.canonical(element.role)) }
}
