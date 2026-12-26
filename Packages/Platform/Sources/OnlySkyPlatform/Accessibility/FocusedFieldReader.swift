import ApplicationServices
import Foundation
import OnlySkyContract

/// The element that has the focus and the text around its cursor. What is in it is the owner's: never logged, and nothing of a password field but
/// that it is one.
public struct FocusedField: Equatable, Sendable {
    /// The same for the same element, however it has moved or grown; for this run of the app only.
    public var identity: Int
    public var role: String
    /// Global screen points, origin at the top-left of the main display.
    public var frame: CGRect?
    public var isSecure: Bool
    /// Something typed now would take the place of what is selected.
    public var isEditable: Bool
    /// What is selected ("": nothing); nil: the app does not say.
    public var selection: String?
    /// All the text of a field; nil: the app does not say, or it is longer than asked.
    public var text: String?
    /// The end of what stands before the cursor, or before what is selected; nil: the app does not say.
    public var before: String?
    /// Something is selected, whatever it is: known even when `selection` was not asked for.
    public var hasSelection: Bool
    /// Nothing is selected, and there is more than text in it (a link, a picture, a list): typed again as a whole, it would be gone.
    public var holdsElements: Bool

    public init(
        identity: Int = 0, role: String, frame: CGRect? = nil, isSecure: Bool = false, isEditable: Bool = true, selection: String? = nil, text: String? = nil,
        before: String? = nil, hasSelection: Bool = false, holdsElements: Bool = false
    ) {
        self.identity = identity
        self.role = role
        self.frame = frame
        self.isSecure = isSecure
        self.isEditable = isEditable
        self.selection = selection
        self.text = text
        self.before = before
        self.hasSelection = hasSelection
        self.holdsElements = holdsElements
    }
}

public enum FocusedFieldRead: Equatable, Sendable {
    case field(FocusedField)
    /// More is selected than was asked for.
    case selectionTooLong
    /// Another app is in front, it is an excluded one, or it does not say what has the focus.
    case unknown
}

public protocol FocusedFieldReading: Sendable {
    /// Of `bundleID`, the app the caller has judged; `maxCharacters` 0: only which field it is and what stands before the cursor.
    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead
}

/// An element that may tell its text and what is selected in it.
protocol AXTextNode: AXNode {
    var identity: Int { get }
    /// `AXSelectedTextRange`, in UTF-16 units.
    func readSelectedRange() -> Range<Int>?
    /// `AXSelectedTextRanges`: how many places something is selected in.
    func readSelectionCount() -> Int?
    /// `AXNumberOfCharacters`.
    func readLength() -> Int?
    func readText(in range: Range<Int>) -> String?
    /// `AXSelectedText`, or what a page says is selected in it.
    func readSelectedText() -> String?
    /// The selection or the whole value can be written.
    func isWritable() -> Bool
}

struct FocusedFieldCollector {
    /// Long enough to find in it what an app has made of a few dictated sentences.
    private static let maxBefore = 2_000

    static func read<Node: AXTextNode>(_ node: Node, maxCharacters: Int) -> FocusedFieldRead {
        guard let info = node.readInfo() else { return .unknown }
        guard !ElementRoles.isSecure(role: info.role, subrole: info.subrole) else {
            return .field(FocusedField(identity: node.identity, role: info.role, frame: info.frame, isSecure: true, isEditable: false))
        }
        let isInput = ElementRoles.textInputs.contains(info.role)
        var field = FocusedField(identity: node.identity, role: info.role, frame: info.frame, isEditable: isInput && node.isWritable())
        let range = isInput ? node.readSelectedRange() : nil
        if let start = range?.lowerBound { field.before = start == 0 ? "" : node.readText(in: max(0, start - maxBefore)..<start) }
        field.hasSelection = range?.isEmpty == false
        guard maxCharacters > 0 else { return .field(field) }
        if let range, range.count > maxCharacters { return .selectionTooLong }
        // An empty range says that nothing is selected even where the text of the selection is not given.
        field.selection = node.readSelectedText() ?? (range?.isEmpty == true ? "" : nil)
        if let selection = field.selection, selection.count > maxCharacters { return .selectionTooLong }
        // `AXSelectedText` may be only the first of several, and what is typed takes the place of them all.
        if field.isEditable, field.selection?.isEmpty == false, let count = node.readSelectionCount(), count > 1 { field.isEditable = false }
        if isInput, (node.readLength() ?? 0) <= maxCharacters, let text = node.readValue(), text.count <= maxCharacters { field.text = text }
        if field.isEditable, field.selection?.allSatisfy(\.isWhitespace) == true {
            // The button that empties a line, or opens its list, is not in its text.
            field.holdsElements = holdsElements(info.children, besides: info.role == "AXTextArea" ? [] : buttons)
        }
        return .field(field)
    }

    private static func holdsElements<Node: AXNode>(_ children: [Node], besides others: Set<String>) -> Bool {
        var (queue, left) = (children[...], maxInside)
        while left > 0, let node = queue.popFirst() {
            left -= 1
            guard let info = node.readInfo() else { continue }
            if elements.contains(info.role), !others.contains(info.role) { return true }
            if info.role != ElementRoles.staticText { queue += info.children }
        }
        return false
    }

    /// Each is a question to the app; a text with more in it has several lines anyway.
    private static let maxInside = 40
    private static let elements: Set<String> = buttons.union(["AXLink", "AXHeading", "AXList", "AXTable", "AXCheckBox"])
    private static let buttons: Set<String> = ["AXButton", "AXPopUpButton", "AXMenuButton", "AXImage"]
}

extension AXUIReader: FocusedFieldReading {
    public func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        guard !bundleID.isEmpty, !CaptureExclusion.isExcluded(bundleID: bundleID, by: excludedBundleIDs) else { return .unknown }
        // Accessibility calls block: not on a thread that Swift's tasks share.
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard AXIsProcessTrusted(), SystemAccessibility.accessibilityFrontmostApplication()?.bundleID == bundleID,
                      let element = SystemAccessibility.focusedElement() else { return continuation.resume(returning: .unknown) }
                let node = SystemAXNode(element, budget: AXBudget(deadline: ProcessInfo.processInfo.systemUptime + Self.focusedFieldBudget))
                continuation.resume(returning: FocusedFieldCollector.read(node, maxCharacters: maxCharacters))
            }
        }
    }

    private static let focusedFieldBudget: TimeInterval = 0.5
}

extension SystemAXNode: AXTextNode {
    var identity: Int { Int(bitPattern: CFHash(element)) }

    func readSelectedRange() -> Range<Int>? {
        applyTimeout(Self.readTimeout)
        guard let value = copyAttribute(kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return range.location..<(range.location + range.length)
    }

    func readSelectionCount() -> Int? {
        applyTimeout(Self.readTimeout)
        return (copyAttribute(kAXSelectedTextRangesAttribute) as? [Any])?.count
    }

    func readLength() -> Int? {
        applyTimeout(Self.readTimeout)
        return (copyAttribute(kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue
    }

    func readText(in range: Range<Int>) -> String? {
        applyTimeout(Self.readTimeout)
        var raw = CFRange(location: range.lowerBound, length: range.count)
        guard let parameter = AXValueCreate(.cfRange, &raw) else { return nil }
        return copyAttribute(kAXStringForRangeParameterizedAttribute, of: parameter) as? String
    }

    func readSelectedText() -> String? {
        applyTimeout(Self.readTimeout)
        if let text = copyAttribute(kAXSelectedTextAttribute).flatMap(Self.string) { return text }
        // A web page tells it by the markers it gives its text with.
        guard let range = copyAttribute("AXSelectedTextMarkerRange") else { return nil }
        return copyAttribute("AXStringForTextMarkerRange", of: range) as? String
    }

    func isWritable() -> Bool {
        applyTimeout(Self.readTimeout)
        return [kAXSelectedTextAttribute, kAXValueAttribute].contains { attribute in
            var settable = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success && settable.boolValue
        }
    }
}
