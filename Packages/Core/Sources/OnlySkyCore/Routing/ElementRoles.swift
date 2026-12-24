// OnlySkyCore — how Accessibility roles are read by the matcher and the router.
import OnlySkyContract

enum ElementRoles {
    /// "AXButton" → "button", "button" → "button", "AXTextField" → "textfield".
    static func canonical(_ role: String) -> String {
        (role.hasPrefix("AX") ? String(role.dropFirst(2)) : role).lowercased()
    }

    /// Activated with an AX press (`press #N`).
    static let pressRoles: Set<String> = [
        "button", "link", "menuitem", "menubaritem", "menubutton", "popupbutton", "checkbox", "radiobutton",
        "disclosuretriangle", "tab", "toolbarbutton", "switch", "toggle",
    ]
    /// Controls that a typed space (or another key) presses when they have the focus: the press roles plus
    /// incrementors and segmented controls. The safety gate confirms a `type` aimed at one of them.
    static let pressableControlRoles: Set<String> = pressRoles.union(["incrementor", "segmentedcontrol"])
    /// Focused with a click at their centre (`click #N`).
    static let textRoles: Set<String> = ["textfield", "textarea", "searchfield", "combobox", "securetextfield"]
    /// Never a target by themselves; not counted as actionable.
    static let nonInteractiveRoles: Set<String> = [
        "statictext", "image", "group", "scrollarea", "scrollbar", "splitgroup", "splitter", "window", "unknown",
        "layoutarea", "layoutitem", "toolbar", "heading", "valueindicator", "ruler", "rulermarker", "webarea",
        "application", "sheet", "drawer", "growarea", "matte", "list", "table", "outline", "column", "browser",
        "tabgroup", "menubar", "menu", "busyindicator", "progressindicator", "levelindicator", "relevanceindicator",
    ]

    /// The local action for a matched element, or nil if its role is not a direct target.
    static func action(for element: UIElement) -> Action? {
        let role = canonical(element.role)
        if pressRoles.contains(role) { return .press(element.id) }
        if textRoles.contains(role) { return .clickElement(element.id) }
        return nil
    }

    /// Enabled and of a role someone can interact with (unknown roles count, to be safe).
    static func isActionable(_ element: UIElement) -> Bool {
        element.enabled && !nonInteractiveRoles.contains(canonical(element.role))
    }
}
