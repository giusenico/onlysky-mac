import CoreGraphics
import Foundation

/// What one batched Accessibility read returns for an element. The value attribute is deliberately
/// not part of it: it is read separately, and never for secure fields.
struct AXNodeInfo<Node> {
    var role: String
    var subrole: String?
    var title: String?
    /// `AXDescription`.
    var descriptionText: String?
    /// `AXHelp` (tooltip text).
    var help: String? = nil
    var placeholder: String?
    /// Global screen points, origin at the top-left of the main display.
    var frame: CGRect?
    var enabled: Bool
    var focused: Bool
    /// `AXHidden`: the element and its subtree are not shown.
    var hidden: Bool = false
    var children: [Node]
}

/// Abstracts Accessibility element access so the tree logic is tested with fake trees.
protocol AXNode {
    /// One batched read of role, subrole, labels, frame, flags and children; nil if the element is gone.
    func readInfo() -> AXNodeInfo<Self>?
    /// The value attribute as text. Callers never invoke it on secure fields.
    func readValue() -> String?
    /// All the text of a page or of a text area in one read, at most `maxCharacters`; nil when the element cannot give it.
    /// Callers never invoke it on secure fields.
    func readWholeText(maxCharacters: Int) -> String?
    /// One attribute that `readInfo()` leaves out, as text: only few elements are asked for it.
    func readAttribute(_ attribute: AXSingleAttribute) -> String?
}

/// What only few elements are asked for, each with a call of its own.
enum AXSingleAttribute: String {
    /// The address of the page a web area shows, given by the browser: nothing written in the page is part of it.
    case url = "AXURL"
    /// The name an app's code gives a window or a control. Not the `id` of a page's element, which is `AXDOMIdentifier`.
    case identifier = "AXIdentifier"
}

extension AXNode {
    /// Default for doubles that have none.
    func readAttribute(_ attribute: AXSingleAttribute) -> String? { nil }
}

/// Role sets used to decide which elements enter the table.
enum ElementRoles {
    /// The role an element goes by: a search field is a text field that says so only in its subrole.
    static func shown(_ role: String, subrole: String?) -> String {
        role == "AXTextField" && subrole == "AXSearchField" ? "AXSearchField" : role
    }

    /// Elements one can act on: buttons, fields, links, menu items, checkboxes, tabs, cells, …
    static let actionable: Set<String> = [
        "AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton",
        "AXTextField", "AXTextArea", "AXSecureTextField", "AXComboBox", "AXSearchField",
        "AXLink", "AXMenuItem", "AXMenuBarItem", "AXTab", "AXCell",
        "AXSlider", "AXIncrementor", "AXDisclosureTriangle", "AXColorWell", "AXDateTimeArea",
    ]

    /// Fields one types into: listed even without a label.
    static let textInputs: Set<String> = [
        "AXTextField", "AXTextArea", "AXSecureTextField", "AXComboBox", "AXSearchField",
    ]

    /// Single-line inputs, where "type into #N" may set the whole value.
    static let singleLineInputs: Set<String> = ["AXTextField", "AXComboBox", "AXSearchField"]

    /// Plain text: listed when it has text, and merged into an unlabeled actionable parent.
    static let staticText = "AXStaticText"

    /// The page of a browser, or of an app made with one.
    static let webArea = "AXWebArea"

    /// A window, and what the system lays on one: a sheet is a direct child of its window.
    static let windows: Set<String> = ["AXWindow", "AXSheet"]

    /// Roles whose value is worth showing (never read for secure fields).
    static let valueBearing: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXStaticText",
        "AXCheckBox", "AXRadioButton", "AXSlider", "AXPopUpButton", "AXIncrementor",
        "AXDisclosureTriangle", "AXDateTimeArea",
    ]

    /// Subtrees not worth visiting: text runs inside fields, scroll bar parts, images, indicators.
    static let opaque: Set<String> = [
        "AXStaticText", "AXTextField", "AXTextArea", "AXSecureTextField", "AXComboBox", "AXSearchField",
        "AXImage", "AXScrollBar", "AXSlider", "AXIncrementor", "AXValueIndicator", "AXProgressIndicator",
        "AXBusyIndicator", "AXRuler", "AXDateTimeArea",
    ]

    /// Containers whose frame clips their content (scrolled-out rows are not on screen).
    static let clipping: Set<String> = ["AXScrollArea"]

    /// Subroles of the buttons every window has, drawn by the system.
    static let windowButtons: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton", "AXToolbarButton"]

    static func isSecure(role: String, subrole: String?) -> Bool {
        role == "AXSecureTextField" || subrole == "AXSecureTextField"
    }
}

/// Normalizes text shown in the table (labels, values, window title, app name): cleaned (`clean`),
/// then clipped with "…". Every label the actor compares — revalidation, the point-click hit-test —
/// goes through the same function, so comparisons are always between cleaned forms.
enum ElementText {
    static let maxLabelLength = 120
    static let maxValueLength = 200

    static func clip(_ text: String?, max: Int) -> String {
        guard let text else { return "" }
        let cleaned = clean(text)
        guard cleaned.count > max else { return cleaned }
        return String(cleaned.prefix(Swift.max(max - 1, 0))) + "…"
    }

    /// No terminal escape sequences (ESC/C1 CSI, OSC, DCS, … removed whole), no Unicode control (Cc)
    /// or format (Cf) characters (bidi overrides and isolates, zero-width joiners and spaces, BOM, soft
    /// hyphen), and every run of whitespace one ordinary space, trimmed. Nothing downstream (terminal
    /// prompts, logs, panels, the model) receives escape sequences or invisible reordering.
    static func clean(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var pendingSpace = false
        var index = 0
        while index < scalars.count {
            if let length = TerminalEscape.length(in: scalars, at: index) {
                index += length
                continue
            }
            let scalar = scalars[index]
            index += 1
            if scalar.properties.isWhitespace {
                pendingSpace = pendingSpace || !output.isEmpty
                continue
            }
            switch scalar.properties.generalCategory {
            case .control, .format: continue
            default: break
            }
            if pendingSpace {
                output.append(" ")
                pendingSpace = false
            }
            output.append(scalar)
        }
        return String(output)
    }

    /// Label of an actionable element without one of its own: the texts of its direct static-text
    /// children, in order, joined by spaces ("Luca Rossi Riunione 10:30" for a mail row). Also
    /// returns the other children (with what was read of them), still to be visited.
    static func childrenLabel<Node: AXNode>(_ children: [Node]) -> (label: String, otherChildren: [(node: Node, info: AXNodeInfo<Node>)]) {
        var texts: [String] = []
        var others: [(node: Node, info: AXNodeInfo<Node>)] = []
        for child in children {
            guard let info = child.readInfo(), !info.hidden else { continue }
            if info.role == ElementRoles.staticText {
                let text = ownLabel(info, readValue: child.readValue)
                if !text.isEmpty { texts.append(text) }
            } else {
                others.append((child, info))
            }
        }
        return (clip(texts.joined(separator: " "), max: maxLabelLength), others)
    }

    /// The element's own label: the first non-empty of title, description (the only text of most
    /// icon-only buttons), help, placeholder. Static text: its value first.
    static func ownLabel<Node>(_ info: AXNodeInfo<Node>, readValue: () -> String?) -> String {
        if info.role == ElementRoles.staticText {
            let text = clip(readValue(), max: maxLabelLength)
            if !text.isEmpty { return text }
        }
        for candidate in [info.title, info.descriptionText, info.help, info.placeholder] {
            let text = clip(candidate, max: maxLabelLength)
            if !text.isEmpty { return text }
        }
        return ""
    }
}

/// Terminal escape sequences (ECMA-48), recognised so they are removed whole rather than leaving
/// "[31m" behind once the ESC itself is stripped.
enum TerminalEscape {
    /// How many scalars the sequence starting at `index` spans; nil if none starts there.
    static func length(in scalars: [Unicode.Scalar], at index: Int) -> Int? {
        switch scalars[index].value {
        case 0x9B: // C1 CSI
            return 1 + controlSequenceLength(scalars, from: index + 1)
        case 0x90, 0x98, 0x9D, 0x9E, 0x9F: // C1 DCS, SOS, OSC, PM, APC
            return 1 + stringLength(scalars, from: index + 1)
        case 0x1B:
            guard index + 1 < scalars.count else { return 1 }
            switch scalars[index + 1].value {
            case 0x5B: // ESC [  (CSI)
                return 2 + controlSequenceLength(scalars, from: index + 2)
            case 0x5D, 0x50, 0x58, 0x5E, 0x5F: // ESC ]  P  X  ^  _  (OSC, DCS, SOS, PM, APC)
                return 2 + stringLength(scalars, from: index + 2)
            default: // ESC, intermediate bytes, one final byte (ESC c, ESC ( B, …)
                var end = index + 1
                while end < scalars.count, (0x20...0x2F).contains(scalars[end].value) { end += 1 }
                if end < scalars.count, (0x30...0x7E).contains(scalars[end].value) { end += 1 }
                return end - index
            }
        default:
            return nil
        }
    }

    /// Parameter and intermediate bytes, up to and including the final byte (0x40–0x7E). Stops before
    /// anything that cannot belong to a control sequence.
    private static func controlSequenceLength(_ scalars: [Unicode.Scalar], from start: Int) -> Int {
        var end = start
        while end < scalars.count {
            let value = scalars[end].value
            if (0x40...0x7E).contains(value) { return end + 1 - start }
            guard (0x20...0x3F).contains(value) else { break }
            end += 1
        }
        return end - start
    }

    /// A control string, up to and including its terminator: BEL, ESC \ or C1 ST. Unterminated: to the end.
    private static func stringLength(_ scalars: [Unicode.Scalar], from start: Int) -> Int {
        var end = start
        while end < scalars.count {
            let value = scalars[end].value
            if value == 0x07 || value == 0x9C { return end + 1 - start }
            if value == 0x1B, end + 1 < scalars.count, scalars[end + 1].value == 0x5C { return end + 2 - start }
            end += 1
        }
        return end - start
    }
}
