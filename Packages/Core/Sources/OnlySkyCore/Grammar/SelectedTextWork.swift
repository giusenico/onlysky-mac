// OnlySkyCore — what the Mac does to a selected text by itself, with no model: a word for another, capitals, counting; and the shape of a text
// that a model wrote to take its place.
import Foundation

public enum SelectedTextWork {
    /// Whole words, whatever their case, and whole numbers (no «5» in «1,5»); a capital stays one. Nil: it is not there.
    public static func replacing(_ old: String, with new: String, in text: String) -> String? {
        let form = try! NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}])"# + (old.first?.isNumber == true ? #"(?<!\p{N}[.,:/-])"# : "") + NSRegularExpression.escapedPattern(for: old)
                + (old.last?.isNumber == true ? #"(?![.,:/-]\p{N})"# : "") + #"(?![\p{L}\p{N}\p{M}])"#,
            options: [.caseInsensitive]
        )
        // A link or a mail address is one thing: with a word of it changed it leads elsewhere.
        let whole = old.contains(where: "@./".contains) ? [] : addresses(in: text)
        let matches = form.matches(in: text, range: NSRange(text.startIndex..., in: text)).filter { match in
            Range(match.range, in: text).map { range in !whole.contains { $0.contains(range.lowerBound) } } ?? false
        }
        guard !matches.isEmpty else { return nil }
        var result = text
        for match in matches.reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            result.replaceSubrange(range, with: shaped(new, like: text[range], said: old))
        }
        return result
    }

    /// «casa» said, «Casa» or «CASA» there.
    private static func shaped(_ new: String, like there: Substring, said: String) -> String {
        guard there != said[...], new == new.lowercased() else { return new }
        if there.count > 1, there == there.uppercased()[...], there != there.lowercased()[...] { return new.uppercased() }
        return there.first?.isUppercase == true && said.first?.isUppercase == false ? new.prefix(1).uppercased() + new.dropFirst() : new
    }

    /// But for links and addresses: with other letters they lead nowhere.
    public static func letters(_ letterCase: SelectedTextOrder.LetterCase, _ text: String) -> String {
        let isAllCapitals = text == text.uppercased()
        func changed(_ part: Substring) -> String {
            switch letterCase {
            case .upper: part.uppercased()
            case .lower: part.lowercased()
            case .initials: isAllCapitals ? part.capitalized : initials(part)
            }
        }
        var (result, start) = ("", text.startIndex)
        for address in addresses(in: text) {
            result += changed(text[start..<address.lowerBound]) + text[address]
            start = address.upperBound
        }
        return result + changed(text[start...])
    }

    /// Only the first letters change: «NASA» and «iPhone» stay as they are written, unless there is nothing but capitals.
    private static func initials(_ text: Substring) -> String {
        var (words, result, isInWord) = (text, "", false)
        while let letter = words.popFirst() {
            let isLetter = letter.isLetter || letter.isNumber
            // «l'iPhone» is one word, and so is what has a capital further on.
            let isFirst = isLetter && !isInWord && !words.prefix { $0.isLetter || $0.isNumber }.contains(where: \.isUppercase)
            result += isFirst ? String(letter).uppercased() : String(letter)
            isInWord = isLetter || isInWord && "'’".contains(letter)
        }
        return result
    }

    public static func count(_ unit: SelectedTextOrder.Unit, in text: String) -> Int {
        switch unit {
        case .words: text.split(whereSeparator: \.isWhitespace).count { $0.contains { $0.isLetter || $0.isNumber } }
        case .characters: text.count
        }
    }

    /// A picture, an attachment, the box of a list: one character for Accessibility, and gone if it is typed again.
    public static func holdsObject(_ text: String) -> Bool { text.unicodeScalars.contains { (0xFFF9...0xFFFC).contains($0.value) } }

    /// Whether typing `text` over `original` line by line gives just that: a tab moves to the next cell, field or level, and an app that writes for its owner
    /// begins a new line as the last one began.
    static func isPlain(_ text: String) -> Bool {
        guard !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && !"\n\r".unicodeScalars.contains($0) || [0x2028, 0x2029].contains($0.value) }) else {
            return false
        }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return lines.count < 2 || !lines.dropFirst().contains { $0.first?.isWhitespace == true } && !lines.contains { $0.range(of: listMark, options: .regularExpression) != nil }
            && !lines.dropLast().contains { $0.range(of: openList, options: .regularExpression) != nil }
    }

    /// Whether what a model wrote leaves out most of the text, or an address, a code or a number that was in it. A summary is asked for as such.
    public static func losesSome(_ text: String, of original: String) -> Bool {
        original.count > 120 && text.count * 8 < original.count || losesCode(text, of: original)
    }

    /// Somebody named in a chat, who is told of it: typed again it is only a word.
    static func namesSomebody(_ text: String) -> Bool { text.range(of: #"(?:^|\s)@\p{L}"#, options: .regularExpression) != nil }

    private static func addresses(in text: String) -> [Range<String.Index>] {
        addressForm.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
    }

    static let addressForm = try! NSRegularExpression(pattern: #"\S+@\S+\.\S+|\S+://\S+|(?<![\p{L}\p{N}])www\.\S+"#, options: [.caseInsensitive])

    /// What takes the place of `original`: the blank space around it is the original's, and so is whether it has line breaks. Every line end is a «\n»:
    /// typed, those of other systems are a Return, which sends.
    public static func fitted(_ result: String, to original: String) -> String {
        func unified(_ text: String) -> String { text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
        var (body, original) = (unified(result), unified(original))
        // Typed, a tab may go to the next field.
        if !original.contains("\t") { body = body.replacingOccurrences(of: "\t", with: " ") }
        body = String(body.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !original.contains(where: \.isNewline) { body = body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }
        guard !body.isEmpty else { return "" }
        let start = original.prefix(while: \.isWhitespace)
        let end = original.dropFirst(start.count).reversed().prefix(while: \.isWhitespace).reversed()
        return start + body + String(end)
    }

    /// A line that ends so has a list of names or emoji open under it, and the key that breaks the line may choose from it.
    private static let openList = #"(?:^|\s)[@#:/]\p{L}\S*$"#
    private static let listMark = #"^(?:[-–*+•◦▪‣>]|\d{1,3}[.)]|#{1,6}|\[[ xX]?\])(?:\s|$)"#
}
