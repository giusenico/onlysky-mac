// OnlySkyKit — the text that an approved send would send: for the panel, and again right before the key that sends it.
//
// The table has only the beginning of a long text, on one line. The field with the focus is read whole (`FocusedFieldReading`), never a password nor
// in an excluded app. It is the owner's: on the panel and in memory until the next action, never journaled.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

/// What a field holds, as far as it can be read.
struct FieldText: Equatable, Sendable {
    let text: String
    /// As the table has it: its lines joined, and of a long one the beginning.
    var isFromTable = false

    var isCut: Bool { isFromTable && text.count >= Self.tableLength && text.hasSuffix("…") }
    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    /// The same words: how the lines are broken depends on which way it was read. Where one is only the beginning, as far as it goes.
    static func areSame(_ one: FieldText?, _ other: FieldText?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return switch (one.isCut, other.isCut) {
        case (true, false): other.words.hasPrefix(one.words.dropLast())
        case (false, true): one.words.hasPrefix(other.words.dropLast())
        default: one.words == other.words
        }
    }

    /// On one line and without what is not seen, as the table has them.
    private var words: String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    /// `ElementText.maxValueLength`.
    private static let tableLength = 200
}

extension TurnRun {
    /// What is written in the focused field; nil when it has no text, or none that can be read.
    func textInField() async -> FieldText? {
        guard snapshotIsLive, !isExcludedApp(snapshot) else { return nil }
        let element = TargetResolver.focusedElement(in: snapshot)
        guard element?.secure != true else { return nil }
        if case .field(let now)? = await (deps.ui as? any FocusedFieldReading)?.focusedField(of: snapshot.bundleID, maxCharacters: Self.longestSentText) {
            guard !now.isSecure else { return nil }
            if let text = now.text.map({ FieldText(text: $0) }), !text.isBlank { return text }
        }
        guard let element, Self.textRoles.contains(element.role) else { return nil }
        return element.value.map { FieldText(text: $0, isFromTable: true) }.flatMap { $0.isBlank ? nil : $0 }
    }

    /// Where the gate asks nothing of the send the owner approved, by key or by its button: what the field holds now, if it is another text than the
    /// one the panel saw.
    func otherText(than approval: PlannerApproval, sentBy action: Action, target: UIElement?) async -> FieldText? {
        guard let send = approval.send, snapshotIsLive, snapshot.bundleID == approval.bundleID,
              DictationField.isSameDocument(snapshot.windowTitle, approval.windowTitle),
              send.covers(action, code: nil, target: target, in: snapshot) || isApprovedButton(approval, action, target: target),
              let now = await textInField(), !FieldText.areSame(send.text, now) else { return nil }
        return now
    }

    private func isApprovedButton(_ approval: PlannerApproval, _ action: Action, target: UIElement?) -> Bool {
        switch action {
        case .press, .clickElement: break
        case .clickPoint, .pointerClick: guard approval.isSameClick(action) else { return false }
        default: return false
        }
        guard let approved = approval.control, let target, ClickTarget.identifies(target) else { return false }
        return TargetResolver.samePointTarget(approved: approved, current: target, of: approval.table, in: snapshot)
    }

    /// What the send would send and `summary` does not say (nil: it says it all): each field this turn wrote in on this page (a recipient, a subject),
    /// as it is now, and the text in the `field` with the focus. And how much of it could be read.
    func textToSend(_ field: FieldText?, unsaidIn summary: String) -> (text: String?, read: SentTextRead) {
        var fields: [(anchor: TypedRunAnchor?, texts: [String])] = []
        for draft in draftsHere {
            guard let text = draft.text else { continue }
            if let anchor = draft.field, let index = fields.firstIndex(where: { $0.anchor?.matches(anchor) == true }) {
                fields[index].texts.append(text)
            } else {
                fields.append((draft.field, [text]))
            }
        }
        let inFocus = TargetResolver.focusedElement(in: snapshot)
        let focused = inFocus.map { TypedRunAnchor(table: snapshot, element: $0) }
        let isWritten = focused.map { focused in fields.contains { $0.anchor?.matches(focused) == true } } ?? false
        var texts: [String] = [], isRead = field != nil, isCut = field?.isCut == true
        for (anchor, written) in fields {
            var now = anchor.flatMap(textInTable)
            if let field, let focused, anchor?.matches(focused) == true { now = field }
            // What was written there is all that is known of it: it may be in the field with the focus, which is shown whole.
            guard let now else { texts += written.filter { isWritten || field?.text.contains($0) != true }; continue }
            guard !now.isBlank else { continue }
            isRead = true
            isCut = isCut || now.isCut
            texts += Self.shown(now, written: written)
        }
        if let field, !isWritten { texts.append(field.text) }
        var seen = Set<String>()
        texts = texts.filter { seen.insert($0).inserted }
        texts = texts.filter { !$0.allSatisfy(\.isWhitespace) && !SaidWords.tells(summary, $0) }
        // The field with the focus says nothing, not even that it is empty: what is known of the others is not the message.
        if field == nil, let inFocus, inFocus.value == nil, Self.textRoles.contains(inFocus.role) { isRead = false }
        // The focus is in «A», and the text below is not of this turn.
        if inFocus?.role != "AXTextArea", !fields.contains(where: { $0.anchor?.role == "AXTextArea" }) {
            isCut = isCut || snapshot.elements.contains { $0.role == "AXTextArea" && !$0.secure && $0.value.map { !$0.allSatisfy(\.isWhitespace) && !SaidWords.tells(summary, $0) } == true }
        }
        return (texts.isEmpty ? nil : texts.joined(separator: "\n"), !isRead ? .nothing : isCut ? .beginning : .whole)
    }

    private func textInTable(of anchor: TypedRunAnchor) -> FieldText? {
        snapshot.elements.first { anchor.matches(TypedRunAnchor(table: snapshot, element: $0)) }?.value.map { FieldText(text: $0, isFromTable: true) }
    }

    /// A field as it is now, `written` piece by piece by this turn: corrected, added to, with something before or after it.
    private static func shown(_ now: FieldText, written: [String]) -> [String] {
        guard now.isFromTable else { return [now.text] }
        let (value, own) = (TextNormalizer.normalize(now.text), TextNormalizer.normalize(written.joined(separator: " ")))
        // What was written goes on where the table stops.
        guard !now.isCut else { return own.hasPrefix(value) ? written : value.hasPrefix(own) ? [now.text] : [now.text] + written }
        // The table joins the lines: as they were written, if nothing else changed.
        return value == own ? written : [now.text]
    }

    private static let textRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]
    /// The panel shows its own part of a longer one, and says how much is left.
    private static let longestSentText = 200_000
}
