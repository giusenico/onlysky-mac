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
        "slider", "disclosuretriangle", "combobox",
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
        case "button": return "pulsante"
        case "link": return "link"
        case "checkbox": return "casella"
        case "radiobutton": return "pulsante di opzione"
        case "menuitem": return "voce di menu"
        case "menubutton", "popupbutton": return "menu"
        case "textfield", "textarea", "securetextfield", "searchfield", "combobox": return "campo di testo"
        case "statictext": return "testo"
        case "image": return "immagine"
        case "tab": return "pannello"
        case "slider": return "cursore"
        case "disclosuretriangle": return "triangolo di espansione"
        case "cell": return "cella"
        case "row": return "riga"
        case "group": return "gruppo"
        case "outline", "list": return "elenco"
        case "table": return "tabella"
        case "scrollarea": return "area scorrevole"
        case "webarea": return "pagina web"
        case "toolbar": return "barra strumenti"
        case "splitgroup", "layoutarea": return "area"
        case "tabgroup": return "gruppo di pannelli"
        case "window": return "finestra"
        default: return "elemento"
        }
    }
}
