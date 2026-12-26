import ApplicationServices
import CoreGraphics
import Foundation
import OnlySkyContract

/// The traversal deadline shared by every node created during one snapshot: each Accessibility call
/// gets at most the remaining budget as its messaging timeout.
final class AXBudget: @unchecked Sendable {
    let deadline: TimeInterval

    init(deadline: TimeInterval) {
        self.deadline = deadline
    }

    var remaining: TimeInterval { deadline - ProcessInfo.processInfo.systemUptime }
}

/// A real Accessibility element: `AXNode` for the collector, `ActionTarget` for the actor.
final class SystemAXNode: AXNode, ActionTarget, @unchecked Sendable {
    /// Timeout of reads outside a snapshot (revalidation before acting).
    static let readTimeout: Float = 0.5
    /// Timeout of actions: AXPress can legitimately take a while to return.
    static let actionTimeout: Float = 1.0
    /// Timeout of the read of a whole page's text.
    static let wholeTextTimeout: Float = 1.0

    let element: AXUIElement
    let budget: AXBudget?
    /// Lists give all their rows, not only the visible ones (`WindowTextReader`).
    let allRows: Bool
    /// A very long text area gives this much of its end, instead of its beginning: what a Terminal writes comes last.
    let tail: Int?
    /// Role and subrole seen by the last `readInfo()`: `readValue()` refuses secure fields and knows
    /// when the value may be huge.
    private var lastRole: String?
    private var lastSubrole: String?

    /// Text areas longer than this (Terminal scrollback, big documents) are read only in part.
    static let longTextThreshold = 4_000
    static let longTextPrefix = 400

    init(_ element: AXUIElement, budget: AXBudget? = nil, allRows: Bool = false, tail: Int? = nil) {
        self.element = element
        self.budget = budget
        self.allRows = allRows
        self.tail = tail
    }

    /// The same element without the snapshot's (expired) budget, for later revalidation.
    func detached() -> SystemAXNode { SystemAXNode(element, budget: nil) }

    // MARK: AXNode

    private static let batch: [String] = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute,
        kAXPlaceholderValueAttribute, kAXPositionAttribute, kAXSizeAttribute,
        kAXEnabledAttribute, kAXFocusedAttribute, kAXHiddenAttribute, kAXChildrenAttribute,
    ]
    private enum Field: Int {
        case role, subrole, title, description, help, placeholder, position, size, enabled, focused, hidden, children
    }

    /// Lists, tables and outlines can have thousands of rows: only the visible ones are visited.
    private static let rowContainers: Set<String> = ["AXTable", "AXOutline", "AXList", "AXBrowser"]

    func readInfo() -> AXNodeInfo<SystemAXNode>? {
        applyTimeout(Self.readTimeout)
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, Self.batch as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw) == .success,
              let values = raw as? [AnyObject], values.count == Self.batch.count else { return nil }
        func value(_ field: Field) -> AnyObject { values[field.rawValue] }
        guard let role = Self.string(value(.role)) else { return nil }
        let subrole = Self.string(value(.subrole))
        lastRole = role
        lastSubrole = subrole

        var children = Self.elements(value(.children))
        if !allRows, Self.rowContainers.contains(role), let rows = copyAttribute(kAXVisibleRowsAttribute).map(Self.elements), !rows.isEmpty {
            children = rows
        }
        var frame: CGRect?
        if let origin = Self.point(value(.position)), let size = Self.size(value(.size)) {
            frame = CGRect(origin: origin, size: size)
        }
        return AXNodeInfo(
            role: ElementRoles.shown(role, subrole: subrole),
            subrole: subrole,
            title: Self.string(value(.title)),
            descriptionText: Self.string(value(.description)),
            help: Self.string(value(.help)),
            placeholder: Self.string(value(.placeholder)),
            frame: frame,
            enabled: Self.bool(value(.enabled)) ?? true,
            focused: Self.bool(value(.focused)) ?? false,
            hidden: Self.bool(value(.hidden)) ?? false,
            children: children.map { SystemAXNode($0, budget: budget, allRows: allRows, tail: tail) }
        )
    }

    func readValue() -> String? {
        applyTimeout(Self.readTimeout)
        // Defence in depth: callers never ask for a secure field's value, and this refuses anyway.
        var role = lastRole
        var subrole = lastSubrole
        if role == nil { (role, subrole) = Self.role(of: element) }
        guard let role, !ElementRoles.isSecure(role: role, subrole: subrole) else { return nil }
        if role == "AXTextArea", let prefix = longTextPrefix() { return prefix }
        guard let value = copyAttribute(kAXValueAttribute) else { return nil }
        if let text = Self.string(value) { return text }
        if let number = value as? NSNumber { return number.stringValue }
        if let attributed = value as? NSAttributedString { return attributed.string }
        if let url = value as? URL { return url.absoluteString }
        return nil
    }

    /// The beginning of a very long text area, without copying the whole text across processes
    /// (the table shows at most `ElementText.maxValueLength` characters anyway). Nil → read it whole.
    private func longTextPrefix() -> String? {
        guard let count = copyAttribute(kAXNumberOfCharactersAttribute) as? NSNumber,
              count.intValue > Self.longTextThreshold else { return nil }
        return text(first: Self.longTextPrefix)
    }

    private func text(first length: Int, from start: Int = 0) -> String? {
        var range = CFRange(location: start, length: length)
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        return copyAttribute(kAXStringForRangeParameterizedAttribute, of: parameter) as? String
    }

    /// A web page's text, from the markers every browser engine gives (WebKit, Chromium with Electron, Gecko); a text
    /// area's, by range when it is longer than asked.
    func readWholeText(maxCharacters: Int) -> String? {
        applyTimeout(Self.wholeTextTimeout)
        var role = lastRole
        var subrole = lastSubrole
        if role == nil { (role, subrole) = Self.role(of: element) }
        guard let role, maxCharacters > 0, !ElementRoles.isSecure(role: role, subrole: subrole) else { return nil }
        switch role {
        case ElementRoles.webArea:
            guard let range = copyAttribute("AXTextMarkerRangeForUIElement", of: element),
                  let text = copyAttribute("AXStringForTextMarkerRange", of: range) as? String else { return nil }
            return String(text.prefix(maxCharacters))
        case "AXTextArea":
            let count = (copyAttribute(kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue ?? 0
            if let tail, count > tail { return text(first: tail, from: count - tail) }
            if count > maxCharacters {
                return text(first: maxCharacters)
            }
            return copyAttribute(kAXValueAttribute).flatMap(Self.string).map { String($0.prefix(maxCharacters)) }
        default:
            return nil
        }
    }

    func readAttribute(_ attribute: AXSingleAttribute) -> String? {
        applyTimeout(Self.readTimeout)
        guard let value = copyAttribute(attribute.rawValue) else { return nil }
        return Self.string(value) ?? (value as? URL)?.absoluteString
    }

    // MARK: ActionTarget

    func observe() -> ObservedElement? {
        ElementDescriber.describe(self)
    }

    func press() -> PressResult {
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        switch AXUIElementPerformAction(element, kAXPressAction as CFString) {
        case .success:
            return .ok
        case .actionUnsupported, .attributeUnsupported:
            return .unsupported
        case .cannotComplete:
            // The app did not answer in time; the press may still have happened.
            return .uncertain
        case .invalidUIElement:
            return .failed(tr("elemento non più valido", "the element is no longer valid"))
        case let error:
            return .failed(tr("AXPress non riuscito (AXError \(error.rawValue))", "AXPress failed (AXError \(error.rawValue))"))
        }
    }

    /// Whether the element lists AXPress among its actions.
    func supportsPress() -> Bool {
        AXUIElementSetMessagingTimeout(element, Self.readTimeout)
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success, let names = names as? [String] else { return false }
        return names.contains(kAXPressAction as String)
    }

    func focus() -> Bool {
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        return AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
    }

    func canSetValue() -> Bool {
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success && settable.boolValue
    }

    func setValue(_ text: String) -> Bool {
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        return AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString) == .success
    }

    // MARK: Helpers

    func copyAttribute(_ name: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let value else { return nil }
        return Self.isAXError(value) ? nil : value
    }

    func copyAttribute(_ name: String, of parameter: AnyObject) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value) == .success, let value else { return nil }
        return Self.isAXError(value) ? nil : value
    }

    func applyTimeout(_ fallback: Float) {
        if let budget {
            AXUIElementSetMessagingTimeout(element, Float(min(max(budget.remaining, 0.01), Double(fallback))))
        } else {
            AXUIElementSetMessagingTimeout(element, fallback)
        }
    }

    static func isAXError(_ value: AnyObject) -> Bool {
        CFGetTypeID(value) == AXValueGetTypeID() && AXValueGetType(value as! AXValue) == .axError
    }

    static func string(_ value: AnyObject) -> String? {
        guard !isAXError(value) else { return nil }
        return value as? String
    }

    static func bool(_ value: AnyObject) -> Bool? {
        guard !isAXError(value), CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return CFBooleanGetValue((value as! CFBoolean))
    }

    static func point(_ value: AnyObject) -> CGPoint? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    static func size(_ value: AnyObject) -> CGSize? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }

    static func elements(_ value: AnyObject) -> [AXUIElement] {
        guard !isAXError(value), let array = value as? [AnyObject] else { return [] }
        return array.compactMap { item in
            CFGetTypeID(item) == AXUIElementGetTypeID() ? (item as! AXUIElement) : nil
        }
    }

    static func role(of element: AXUIElement) -> (role: String?, subrole: String?) {
        let node = SystemAXNode(element)
        return (node.copyAttribute(kAXRoleAttribute).flatMap(string), node.copyAttribute(kAXSubroleAttribute).flatMap(string))
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        let node = SystemAXNode(element)
        guard let origin = node.copyAttribute(kAXPositionAttribute).flatMap(point),
              let size = node.copyAttribute(kAXSizeAttribute).flatMap(size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
