// OnlySkyKit — a text that took the place of another, and how «annulla» gives the old one back: one ⌘Z may take back only the last words of the
// new text, so it takes as many as it takes, from wherever the replacement got to, and stops at the owner's own text. In memory only, until the next
// thing OnlySky does.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

struct ReplacedText {
    let place: FieldPlace
    /// What was selected.
    let original: String
    private let text: String
    /// All of the field before, and what stood around the text there. Nil: the app does not tell it (a long document).
    private let field: (before: String, start: String, end: String)?
    /// All of the field once the text was typed: an app may correct a word or curl a quote.
    private var found: String?
    /// Stopped halfway, not all taken back, or not seen to its end: a beginning of it is still it.
    var mayBePart = true
    /// Those it came after, for the next «annulla»: each has none of its own.
    private var earlier: [ReplacedText]
    private static let maxEarlier = 5

    init(_ replacement: TextReplacement, in field: FocusedField, place: FieldPlace, isWhole: Bool, after last: ReplacedText?) {
        (original, text, self.place) = (replacement.original, replacement.text, place)
        var alone = last
        alone?.earlier = []
        earlier = ((last?.earlier ?? []) + (alone.map { [$0] } ?? [])).suffix(Self.maxEarlier)
        self.field = field.text.flatMap { all in
            var part: Range<String.Index>? = isWhole ? all.startIndex..<all.endIndex : nil
            var from = all.startIndex
            while part == nil, let next = all.range(of: replacement.original, range: from..<all.endIndex) {
                // The same words may be there twice.
                if field.before.map({ all[..<next.lowerBound].hasSuffix($0) }) ?? true { part = next }
                from = all.index(after: next.lowerBound)
            }
            return part.map { (all, String(all[..<$0.lowerBound]), String(all[$0.upperBound...])) }
        }
    }

    /// The one before it, which is there again once this is taken back.
    var previous: ReplacedText? {
        var last = earlier.last
        last?.earlier = earlier.dropLast()
        return last
    }

    var isKnown: Bool { field != nil }
    /// All of the field, as it should be with the new text in it.
    var expected: String? { field.map { $0.start + text + $0.end } }

    mutating func note(_ now: String, isAll: Bool) { (found, mayBePart) = (now, !isAll) }

    /// Nothing of the new text is there. An app may give a text back with a line break more, or a quote curled.
    func isBack(_ now: String) -> Bool {
        guard let field else { return false }
        let before = Self.loosely(field.before)
        // Unless only that was changed.
        return now == field.before || Self.loosely(now) == before && expected.map(Self.loosely) != before
    }

    /// The new text as it was typed, but for its quotes, dashes and accents.
    func isAsTyped(_ now: String) -> Bool { expected.map { Self.folded(Self.loosely($0)) == Self.folded(Self.loosely(now)) } ?? true }

    /// None of either, between what stood around them: taken back, or since then sent or deleted by the owner.
    func isGone(_ now: String) -> Bool { middle(of: now).map { Self.words($0).isEmpty } ?? false }

    /// `now` holds the new text (or `orPart` of it, its beginning), and what stood around it: ⌘Z takes back something of OnlySky's.
    func isThere(_ now: String, orPart: Bool = false) -> Bool {
        guard now != found else { return !isBack(now) }
        guard !isBack(now), let middle = middle(of: now) else { return false }
        let (typed, corrected) = (Self.words(text), found.flatMap { self.middle(of: $0) }.map(Self.words) ?? [])
        let words = Self.words(middle)
        // A new message may begin as that one did.
        let isPart = orPart || mayBePart
        guard isPart || words.count == typed.count || words.count == corrected.count else { return false }
        return words.indices.allSatisfy { index in
            [typed, corrected].contains { list in
                // The last one may be cut.
                index < list.count && (isPart && index == words.count - 1 ? list[index].hasPrefix(words[index]) : list[index] == words[index])
            }
        }
    }

    private func middle(of now: String) -> String? {
        guard let field, now.count >= field.start.count + field.end.count, now.hasPrefix(field.start), now.hasSuffix(field.end) else { return nil }
        return String(now.dropFirst(field.start.count).dropLast(field.end.count))
    }

    private static func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
    private static func words(_ text: String) -> [String] { folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    private static func loosely(_ text: String) -> String {
        var text = text
        for (one, other) in [("“", "\""), ("”", "\""), ("„", "\""), ("«", "\""), ("»", "\""), ("’", "'"), ("‘", "'"), ("…", "..."), ("—", "-"), ("–", "-"), ("--", "-"), ("\u{A0}", " "), ("\r\n", "\n"), ("\r", "\n")] {
            text = text.replacingOccurrences(of: one, with: other)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension TurnRun {
    /// «Annulla» after a replacement, all of it or as much as was typed. False: not this.
    func undoesReplacement(_ actions: [Action]) async -> Bool {
        let undo = Action.key(KeyChord(modifiers: [.cmd], key: "z"))
        guard mode == .act, actions == [undo], snapshotIsLive, let reader = deps.ui as? any FocusedFieldReading, var replaced = session.shared.withLock({ $0.replaced }) else { return false }
        let here = FieldPlace(snapshot, field: TargetResolver.focusedElement(in: snapshot))
        guard replaced.place.isSame(as: here), var field = await readField(reader), !isCancelled else { return false }
        if replaced.isKnown {
            // Sent, and not seen yet.
            for _ in 1..<2 * Self.fieldChecks where replaced.mayBePart && field.text.map(replaced.isBack) == true && !isCancelled {
                await timing.sleep(Self.fieldPollMs)
                field = await readField(reader) ?? field
            }
            // Nothing of it is there: what is, is the one before.
            while field.text.map(replaced.isBack) == true, let last = replaced.previous { replaced = last }
            guard !isCancelled, replaced.place.isSame(as: here), let text = field.text, replaced.isThere(text), !replaced.isGone(text) else { return false }
        }
        guard await runSteps(actions) else { return true }
        var shown = field.text
        for _ in 0..<Self.maxUndos {
            var now = await readField(reader)
            for _ in 1..<Self.fieldChecks where now?.text == shown && now?.selection != replaced.original && !isCancelled {
                await timing.sleep(Self.fieldPollMs)
                now = await readField(reader)
            }
            guard !isCancelled else { break }
            // An app that gives a text back selects it too.
            if now?.selection == replaced.original || now?.text.map(replaced.isBack) == true {
                session.shared.withLock { $0.replaced = replaced.previous }
                return true
            }
            guard let text = now?.text, let last = shown, text != last, text.count <= last.count + Self.correctedLength, replaced.isThere(text, orPart: true) else { break }
            guard await deps.actor.perform(undo, snapshot: snapshot) == .ok else { break }
            shown = text
        }
        // Said again, it goes on from here.
        if replaced.isKnown {
            replaced.mayBePart = true
            session.shared.withLock { [replaced] in $0.replaced = replaced }
        }
        guard !isCancelled else { return true }
        // An app with no ⌘Z of its own: what was there is not lost.
        if replaced.isKnown { answer(replaced.original, voiced: false) }
        session.emit(.voiceNotice(Messages.undoneInPart(showsText: replaced.isKnown)))
        return true
    }

    func readField(_ reader: any FocusedFieldReading) async -> FocusedField? {
        guard case .field(let field) = await reader.focusedField(of: snapshot.bundleID, maxCharacters: TextEditor.maxTextLength), !field.isSecure else { return nil }
        return field
    }

    static let fieldChecks = 6
    static let fieldPollMs = 40
    private static let maxUndos = 60
    /// A correction taken back makes the text this much longer at most; more than that is another text.
    private static let correctedLength = 3
}
