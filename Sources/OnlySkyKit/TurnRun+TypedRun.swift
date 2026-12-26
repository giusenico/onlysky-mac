// OnlySkyKit — the run of text a turn has typed into the focused element (`GateContext.typedRun`): `type`
// texts without a target and single printable-character `key` presses, concatenated, since the last
// non-typing action. The safety gate judges typed addresses on `typedRun + text` for a `type` and on the
// run alone for any activation (Return, a press or click), so an address typed in pieces, or key by key and
// then submitted, is judged whole. Every action is gated with the run; a non-typing action ends it only
// once it was performed or denied. A new run also starts at turn start, when a later table shows another
// focused element (or window), and after the owner approved a `type` or an activation: the owner has seen
// that text, so Return submitting it is not asked again.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The focused element (and its app and window) a run was typed into.
struct TypedRunAnchor: Equatable {
    let bundleID: String
    let windowTitle: String?
    let role: String?
    let label: String?
    /// Origin only: a text area that grows while typed into keeps its origin.
    let origin: CGPoint?

    init(table: UISnapshot, element: UIElement?) {
        bundleID = table.bundleID
        windowTitle = table.windowTitle
        role = element?.role
        label = element?.label
        origin = element?.frame.origin
    }

    func matches(_ other: TypedRunAnchor) -> Bool {
        guard bundleID == other.bundleID, role == other.role, label == other.label, DictationField.isSameDocument(windowTitle, other.windowTitle) else { return false }
        switch (origin, other.origin) {
        case (nil, nil): return true
        case let (mine?, theirs?):
            return abs(mine.x - theirs.x) <= TargetResolver.frameTolerance && abs(mine.y - theirs.y) <= TargetResolver.frameTolerance
        default: return false
        }
    }
}

/// A text left in a field of an app or of a page.
struct Draft: Equatable {
    /// Nil: a password.
    var text: String?
    /// Nil: nothing showed which.
    let field: TypedRunAnchor?
    let place: DraftPlace
}

struct DraftPlace: Equatable {
    let bundleID: String
    private let host: String?

    init(_ table: UISnapshot) {
        bundleID = table.bundleID
        host = table.pageHost.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }

    /// The same page, or one of the two did not say which it is.
    func matches(_ other: DraftPlace) -> Bool {
        bundleID == other.bundleID && (host == nil || other.host == nil || host == other.host)
    }
}

extension TurnRun {
    /// What the gate is given for `action`: the run, after checking that the focus is still where it was
    /// typed; nothing for `type #N` into an element other than the focused one.
    func typedRun(for action: Action) -> String {
        let focused = TargetResolver.focusedElement(in: snapshot)
        if let anchor = typedRunAnchor, !anchor.matches(TypedRunAnchor(table: snapshot, element: focused)) {
            resetTypedRun()
        }
        if case .type(let id?, _) = action, focused?.id != id { return "" }
        return typedRun
    }

    /// A typing action: it adds to the run instead of ending it.
    static func addsToTypedRun(_ action: Action) -> Bool {
        switch action {
        case .type(nil, _): return true
        case .key(let chord), .holdKey(let chord, _): return typedCharacter(chord) != nil
        default: return false
        }
    }

    /// The gate denied `action`, or the owner did not approve it: a non-typing screen action ends the run
    /// (after its own gate saw it); a typing one leaves it as it was (its text was not typed).
    func typedRunAfterRefusal(_ action: Action) {
        switch action {
        case .say, .ask, .escalate, .done: return
        default: if !Self.addsToTypedRun(action) { resetTypedRun() }
        }
    }

    /// The owner approved the action: the text typed so far, and a typed text itself, were in front of them
    /// (the confirmation names the address it judged), so the run starts again after it.
    func typedRunAfterApproval() {
        resetTypedRun()
    }

    /// Updates the run after `action` ran (`performed`: it went through) on the current table.
    func recordTypedRun(_ action: Action, performed: Bool, target: UIElement?) {
        // An approved text starts no run: the owner saw it (`typedRunAfterApproval`).
        let adds = performed && !actionApproved
        switch action {
        case .type(nil, let text):
            if adds { append(text, focus: TargetResolver.focusedElement(in: snapshot)) }
        case .type(_?, let text):
            // Typing into element N focuses it (a single-line field takes the whole value): a new run there.
            resetTypedRun()
            if adds { append(text, focus: target) }
        case .key(let chord), .holdKey(let chord, _):
            if let character = Self.typedCharacter(chord) {
                if adds { append(character, focus: TargetResolver.focusedElement(in: snapshot)) }
            } else {
                resetTypedRun()
            }
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .scroll, .open, .wait:
            resetTypedRun()
        case .movePointer:
            // A hover moves no focus: what was typed is still in front of the next Return.
            return
        case .say, .ask, .escalate, .done:
            return
        }
    }

    /// What was left in the app and on the page in front, dictated before this turn included.
    var draftsHere: [Draft] {
        let here = DraftPlace(snapshot)
        return session.dictatedDrafts(on: snapshot) + drafts.filter { $0.place.matches(here) }
    }

    var holdsDraft: Bool { !draftsHere.isEmpty }

    /// A text is left where it was written until the owner approves what sends it.
    func noteDraft(_ action: Action, target: UIElement?) {
        let here = DraftPlace(snapshot)
        switch action {
        case .type(let id, let text):
            let field = id == nil ? TargetResolver.focusedElement(in: snapshot) : target
            // What is typed in the browser's bar opens a page, and a path in the Open panel goes to a folder.
            guard !SafetyGate.isSearchField(field), field.map(SearchFocus.isAddressField) != true, !snapshot.choosesFile,
                  field != nil || !opensPage(text) else { return }
            drafts.append(Draft(text: field?.secure == true ? nil : text, field: field.map { TypedRunAnchor(table: snapshot, element: $0) }, place: here))
        case .holdKey(let chord, _):
            if let character = Self.typedCharacter(chord) { addToDraft(character) }
        case .key, .clickPoint, .pointerClick, .press, .clickElement:
            // A file, or anything else approved on the way, sends nothing yet.
            if actionApproved, Self.sends(approvedCode, target) {
                drafts.removeAll { $0.place.matches(here) }
                session.forgetDictated(on: snapshot)
            } else if case .key(let chord) = action, let character = Self.typedCharacter(chord) {
                addToDraft(character)
            }
        default:
            break
        }
    }

    private func addToDraft(_ character: String) {
        let here = DraftPlace(snapshot)
        if let last = drafts.lastIndex(where: { $0.place.matches(here) }) { drafts[last].text? += character }
    }

    /// Where nothing shows the focus: whatever is typed once a shortcut went to the browser's bar opens a page, and an address does without one too,
    /// but not on the pages of a chat or a mail, where it may as well be the message.
    private func opensPage(_ text: String) -> Bool {
        if deps.gate.isBrowser(snapshot.bundleID), case .key(let chord)? = performedSteps.last?.0, chord.modifiers == [.cmd],
           ["l", "t", "n"].contains(chord.key.lowercased()) { return true }
        return deps.gate.opensPage(text, in: snapshot.bundleID) && !SafetyGate.sendsWhatIsWritten(onPageOf: snapshot.pageHost)
    }

    /// What the owner approved, asked for `code`, sends what is written: a send, or a button that says so.
    private static func sends(_ code: String?, _ target: UIElement?) -> Bool {
        [GateReasonCode.messageSend, .mailSend, .messageLineBreak].contains { $0.rawValue == code } || target.map { SendingWords.names($0.label) } == true
    }

    /// Everything is selected after ⌘A or «Seleziona tutto», until something else is clicked, typed or pressed.
    func noteSelection(_ action: Action, target: UIElement?) {
        switch action {
        case .key(let chord):
            allSelectedIn = chord.modifiers == [.cmd] && chord.key.lowercased() == "a" ? snapshot.bundleID : nil
        case .press, .clickElement, .clickPoint, .pointerClick:
            allSelectedIn = target.map { Self.selectAllLabels.contains(TextNormalizer.normalize($0.label)) } == true ? snapshot.bundleID : nil
        case .type, .drag, .stroke, .holdKey, .open:
            allSelectedIn = nil
        case .movePointer, .scroll, .wait, .say, .ask, .escalate, .done:
            break
        }
    }

    private static let selectAllLabels: Set<String> = [
        "seleziona tutto", "seleziona tutti", "seleziona tutte", "select all", "tout selectionner", "seleccionar todo", "alles auswahlen", "alle auswahlen",
        "selecionar tudo",
    ]

    func resetTypedRun() {
        typedRun = ""
        typedRunAnchor = nil
    }

    private func append(_ text: String, focus: UIElement?) {
        if typedRunAnchor == nil { typedRunAnchor = TypedRunAnchor(table: snapshot, element: focus) }
        typedRun += text
    }

    /// The character a key press types: a single printable character (with shift at most; shift turns a
    /// letter upper-case), or a space. Nil for named keys and chords.
    static func typedCharacter(_ chord: KeyChord) -> String? {
        guard chord.modifiers.isSubset(of: [.shift]) else { return nil }
        if chord.key == "space" { return " " }
        let scalars = chord.key.unicodeScalars
        guard scalars.count == 1, let scalar = scalars.first, !scalar.properties.isWhitespace,
              scalar.properties.generalCategory != .control, scalar.properties.generalCategory != .format else { return nil }
        return chord.modifiers.contains(.shift) ? chord.key.uppercased() : chord.key
    }
}
