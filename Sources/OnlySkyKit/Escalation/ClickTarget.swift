// OnlySkyKit — when the element a coordinate click hits is actually known.
//
// `TargetResolver` gives a `click x y` the smallest table element containing the point. The table leaves
// out unlabeled controls and stops at `maxElements` rows, so that element can be a container around the
// real target: an unlabeled trash icon inside the cell «Fattura marzo» would be judged as the cell. Only a
// leaf role (a control that holds no other control) identifies the click, whatever the table's size;
// no element, or a container, is an unknown point, for the user to decide (`TurnRun.evaluate`, both the
// full gate and the deterministic re-check after an approval). A full table no longer matters: at
// mouse-down the actor hit-tests the point and refuses (`.staleTarget`) anything but the judged element,
// including an actionable control nested inside a judged leaf row, so a truncated table cannot hide a
// smaller control under a leaf.
import Foundation
import OnlySkyContract

enum ClickTarget {
    /// Leaf roles, canonical form (no "AX" prefix, lowercased). Any role not listed — containers such as
    /// cells, rows, groups, lists, web areas, windows, and roles this list does not know — is not a leaf.
    static let leafRoles: Set<String> = [
        "button", "link", "checkbox", "radiobutton", "menuitem", "menubutton", "popupbutton",
        "textfield", "textarea", "securetextfield", "searchfield", "statictext", "image", "tab",
        "slider", "disclosuretriangle", "combobox", "dockitem",
    ]

    static func canonical(_ role: String) -> String {
        let trimmed = role.trimmingCharacters(in: .whitespaces)
        let bare = trimmed.hasPrefix("AX") ? String(trimmed.dropFirst(2)) : trimmed
        return bare.lowercased()
    }

    static func isLeaf(role: String) -> Bool {
        leafRoles.contains(canonical(role))
    }

    /// Whether the element hit by a coordinate click identifies it: a leaf role (the table's size plays no part).
    static func identifies(_ target: UIElement?) -> Bool {
        guard let target else { return false }
        return isLeaf(role: target.role)
    }

    /// The role in words, for the confirmation panel.
    static func roleName(_ role: String) -> String {
        switch canonical(role) {
        case "button": return tr("pulsante", "button")
        case "link": return "link"
        case "checkbox": return tr("casella", "checkbox")
        case "radiobutton": return tr("pulsante di opzione", "radio button")
        case "menuitem": return tr("voce di menu", "menu item")
        case "menubutton", "popupbutton": return "menu"
        case "textfield", "textarea", "securetextfield", "searchfield", "combobox": return tr("campo di testo", "text field")
        case "statictext": return tr("testo", "text")
        case "image": return tr("immagine", "image")
        case "tab": return tr("pannello", "tab")
        case "slider": return tr("cursore", "slider")
        case "disclosuretriangle": return tr("triangolo di espansione", "disclosure triangle")
        case "cell": return tr("cella", "cell")
        case "row": return tr("riga", "row")
        case "group": return tr("gruppo", "group")
        case "outline", "list": return tr("elenco", "list")
        case "table": return tr("tabella", "table")
        case "scrollarea": return tr("area scorrevole", "scroll area")
        case "webarea": return tr("pagina web", "web page")
        case "toolbar": return tr("barra strumenti", "toolbar")
        case "splitgroup", "layoutarea": return "area"
        case "tabgroup": return tr("gruppo di pannelli", "tab group")
        case "window": return tr("finestra", "window")
        default: return unknownRole
        }
    }

    /// `roleName` of a role not listed above.
    static var unknownRole: String { tr("elemento", "element") }
}
