// OnlySkyCore — what a dictation has written so far, and what to type or delete for the next sentence: one space between two of them, a capital
// after a full stop and none after a comma, whatever the transcriber (which knows only its own sentence) wrote.
//
// It knows the text from where the cursor was put on: once the owner has moved it, what stands before it is theirs (`restart`), of which only
// the end counts. Every sentence is one step, which «annulla» takes back.
//
// It takes away only what it wrote. An app may have put a word right its own way: `follow` finds what it made of the text.
import Foundation

public struct DictatedText: Equatable, Sendable {
    /// What to do in the field, at the cursor.
    public enum Change: Equatable, Sendable {
        /// First `deleting` characters back, then `typing`; a line break in it is its own key in some apps.
        case edit(deleting: Int, typing: String)
        /// The word before the cursor, which is not one that was dictated.
        case deleteWordBefore
        /// There is nothing of this dictation to delete or take back.
        case nothing
        /// There is, but nobody knows where: the cursor was moved since.
        case unsure
    }

    public private(set) var text = ""
    /// How much of its end was typed by the last sentence, with nothing done since but taking away from it.
    public private(set) var typed = 0
    /// The end of what stands before all of it; "": nothing, or not known.
    private var before: String
    /// Nil: a step that cannot be found any more in what the app made of the text.
    private var past: [String?] = []
    /// Something was dictated before the cursor was moved.
    private var isLost = false

    public init(after before: String = "") { self.before = before }

    /// The owner moved the cursor, or wrote something.
    public mutating func restart(after before: String) {
        let lost = isLost || !text.isEmpty
        self = DictatedText(after: before)
        isLost = lost
    }

    /// The pieces of one sentence, in order (`end` changes nothing).
    public mutating func apply(_ pieces: [DictatedPiece]) -> Change {
        let old = text
        if pieces == [.undo] {
            guard let last = past.last else { return isLost ? .unsure : .nothing }
            guard let last else { return .unsure }
            past.removeLast()
            text = last
            return changed(from: old)
        }
        if pieces == [.deleteWord], text.allSatisfy(\.isWhitespace) {
            // The word there now is the owner's, and they mean the one they have just said.
            guard !isLost else { return .unsure }
            self = DictatedText()
            return .deleteWordBefore
        }
        for piece in pieces {
            switch piece {
            case .text(let said): append(said)
            case .mark(let mark):
                text = Self.withoutMark(text) + mark
            case .newLine: text += "\n"
            case .newParagraph: text += "\n\n"
            case .deleteWord: text = Self.withoutLastWord(text)
            case .deleteSentence: text = Self.withoutLastSentence(text)
            case .undo, .end: break
            }
        }
        guard text != old else { return isLost ? .unsure : .nothing }
        past.append(old)
        return changed(from: old)
    }

    /// `there`: the end of what stands before the cursor. The text becomes what the app made of it (a space, an accent, a word put right), so that
    /// what is taken away is what is there. False, and nothing changes: it does not begin or end where it should, or it is another text.
    /// `strictly`: only spaces, capitals, accents and quotes may differ, because somebody else may have written there.
    public mutating func follow(_ there: String, strictly: Bool) -> Bool {
        if there.hasSuffix(text) { return true }
        let (whole, now) = (Array(before + text), Array(there))
        // All of the owner's text before it, as it was: in one place only.
        let places = Self.starts(of: now, in: whole).compactMap { cut -> (cut: Int, same: Int)? in
            let same = zip(whole.dropFirst(cut), now).prefix { $0 == $1 }.count
            return cut <= before.count && same >= before.count - cut ? (cut, same) : nil
        }
        guard places.count == 1, let (cut, same) = places.first else { return false }
        let (own, begin) = (Array(whole.dropFirst(cut)), before.count - cut)
        let sameEnd = zip(own.dropFirst(same).reversed(), now.dropFirst(same).reversed()).prefix { $0 == $1 }.count
        let (was, became) = (own[same..<(own.count - sameEnd)], now[same..<(now.count - sameEnd)])
        guard Self.folded(was) == Self.folded(became) || !strictly && Self.isCorrection(of: was, became) else { return false }
        let new = now[begin...]
        past = past.map { step in
            guard let step else { return nil }
            // Where it stops being the text: before the correction, or after it.
            let end = zip(step, text).prefix { $0 == $1 }.count
            let moved = end <= same - begin ? end : text.count - end <= sameEnd ? new.count - (text.count - end) : nil
            return moved.map { String(new.prefix($0)) + step.dropFirst(end) }
        }
        text = String(new)
        return true
    }

    /// How much of `whole` may stand before `there`: of a long text an app gives only the end.
    private static func starts(of there: [Character], in whole: [Character]) -> [Int] {
        let first = there.prefix(anchor)
        guard first.count == anchor, whole.count > anchor else { return [0] }
        let found = (0...(whole.count - anchor)).filter { whole[$0] == first[0] && whole[$0..<($0 + anchor)] == first }
        return found.isEmpty ? [0] : found
    }

    private static let anchor = 40

    private static func folded(_ text: ArraySlice<Character>) -> String {
        String(text.filter { !$0.isWhitespace && !"'’‘\"“”«»".contains($0) }).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A word or two of it, and not another text.
    private static func isCorrection(of was: ArraySlice<Character>, _ became: ArraySlice<Character>) -> Bool {
        let most = max(4, was.count / 5)
        guard abs(was.count - became.count) <= most, was.count <= 400 else { return false }
        return became.difference(from: was).count <= most
    }

    private mutating func append(_ said: String) {
        let written = text.isEmpty ? before : text
        guard let last = written.last else {
            text += said
            return
        }
        let shaped = Self.shaped(said, after: written)
        text += (TextJoin.needsSpace(after: last, before: shaped) ? " " : "") + shaped
    }

    // MARK: - Capitals

    /// `said` with the first letter that belongs after `text`.
    private static func shaped(_ said: String, after text: String) -> String {
        guard let start = said.firstIndex(where: \.isLetter), said[..<start].allSatisfy({ !$0.isNumber }),
              let end = text.last(where: { !($0 == " " || closing.contains($0)) }) else { return said }
        if end.isNewline || ending.contains(end) {
            return said[..<start] + said[start].uppercased() + said[said.index(after: start)...]
        }
        let word = said[start...].prefix { $0.isLetter || $0.isNumber || "'’".contains($0) }
        guard !keepsCapital(word) else { return said }
        return said[..<start] + said[start].lowercased() + said[said.index(after: start)...]
    }

    /// "I", «WhatsApp», «USA», "Monday". Another name cannot be told from the first word of a sentence.
    private static func keepsCapital(_ word: Substring) -> Bool {
        if word.dropFirst().contains(where: \.isUppercase) { return true }
        let word = word.lowercased()
        return english.contains(word) || ["i'", "i’"].contains(where: word.hasPrefix)
    }

    private static let closing = Set<Character>("\"'»”’)]")
    private static let ending = Set<Character>(".!?…")
    private static let english: Set<String> = [
        "i", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "april", "june", "july", "august", "september", "october",
        "november", "december", "english", "italian",
    ]

    // MARK: - Taking away

    private static func withoutMark(_ text: String) -> String {
        guard let last = text.last(where: { $0 != " " }), !last.isNewline else { return text }
        var text = text
        while let last = text.last, last == " " || ".,;:!?…".contains(last) { text.removeLast() }
        return text
    }

    private static func withoutLastWord(_ text: String) -> String {
        let end = text.lastIndex { !$0.isWhitespace }.map { text.index(after: $0) } ?? text.startIndex
        let start = text[..<end].lastIndex(where: \.isWhitespace)
        // The space before it goes too, never a line break.
        return start.map { String(text[...$0]) }.map { $0.last == " " ? String($0.dropLast()) : $0 } ?? ""
    }

    private static func withoutLastSentence(_ text: String) -> String {
        guard let last = text.lastIndex(where: { !$0.isWhitespace && !ending.contains($0) && !closing.contains($0) }) else { return "" }
        var index = last
        while index > text.startIndex {
            let previous = text.index(before: index)
            if text[index].isWhitespace, ending.contains(text[previous]) || closing.contains(text[previous]) && endsQuoted(text[...previous]) { return String(text[...previous]) }
            if text[previous].isNewline { return String(text[..<index]) }
            index = previous
        }
        return ""
    }

    private static func endsQuoted(_ text: Substring) -> Bool {
        text.last { !closing.contains($0) }.map(ending.contains) ?? false
    }

    private mutating func changed(from old: String) -> Change {
        let kept = zip(old, text).prefix { $0 == $1 }.count
        let (deleting, typing) = (old.count - kept, String(text.dropFirst(kept)))
        typed = typing.isEmpty ? max(0, typed - deleting) : typing.count
        return .edit(deleting: deleting, typing: typing)
    }
}
