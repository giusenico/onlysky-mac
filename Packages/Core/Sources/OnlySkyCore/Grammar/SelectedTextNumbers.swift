// OnlySkyCore — what no rewriting may change in a text: its numbers, its codes (a tax code, a flight, a number plate, a password) and its addresses. In
// one piece or in groups, with the same letters and digits. Numbers of one to three digits are words like any other: «3 persone» is «tre persone».
import Foundation

extension SelectedTextWork {
    /// Whether one of those of `original` is not in `text`, or a date or an hour of `text` is another. When in doubt, it is.
    static func losesCode(_ text: String, of original: String) -> Bool {
        if addresses(of: original).contains(where: { !holds(text, address: $0) && !isTwoWords($0, in: text) }) { return true }
        let words = emptied(emptied(original, accountForm), plateForm)
        let codes = parts(of: original, accountForm) + parts(of: original, plateForm) + parts(of: words, codeForm).filter(isCode)
        if Set(codes).contains(where: { !holds(text, code: $0) }) { return true }
        // Said in other words, a date and an hour are still right; as numbers they must be the same.
        let (was, now) = (withoutTimes(original), withoutTimes(text))
        if !was.dates.isEmpty, !now.dates.allSatisfy({ date in was.dates.contains { $0.isSame(as: date) } }) { return true }
        if !was.hours.isEmpty, !now.hours.isSubset(of: was.hours) { return true }
        let there = parts(of: text, digitsForm)
        return parts(of: was.rest, numberForm).contains { number in
            let groups = parts(of: number, digitsForm)
            // «15,00 euro» is «15 euro».
            return groups.joined().count >= shortestCode && !isKept(groups, among: there) && (matches(number, wholeForm).isEmpty || !isKept(groups.dropLast(), among: there))
        }
    }

    // MARK: - Numbers

    private static func isKept(_ number: some Collection<String>, among there: [String]) -> Bool {
        let digits = number.joined()
        for start in there.indices {
            var found = ""
            for group in there[start...] where digits.hasPrefix(found) {
                found += group
                if found == digits { return true }
            }
        }
        // «10.000-15.000» is «between 10.000 and 15.000» too.
        var rest = there[...]
        return number.allSatisfy { group in
            guard let index = rest.firstIndex(of: group) else { return false }
            rest = rest[(index + 1)...]
            return true
        }
    }

    // MARK: - Dates and hours

    private struct NumericDate {
        /// Day and month, whichever comes first.
        let days: Set<Int>
        let year: Int?

        func isSame(as other: NumericDate) -> Bool { days == other.days && (year == nil || other.year == nil || year == other.year) }
    }

    /// What can only be a date or an hour, and `text` without it.
    private static func withoutTimes(_ text: String) -> (rest: String, dates: [NumericDate], hours: Set<Int>) {
        let dates = parts(of: text, dateForm).map { part in
            var numbers = parts(of: part, digitsForm)
            let year = numbers.count < 3 ? nil : numbers.remove(at: numbers[0].count == 4 ? 0 : 2)
            return NumericDate(days: Set(numbers.compactMap { Int($0) }), year: year.flatMap { Int($0.suffix(2)) })
        }
        var rest = emptied(emptied(text, dateForm), yearForm)
        // «14.30» is «2:30 pm».
        let hours = parts(of: rest, hourForm).map { part in
            let numbers = parts(of: part, digitsForm).compactMap { Int($0) }
            return numbers[0] % 12 * 60 + numbers[1]
        }
        rest = emptied(rest, hourForm)
        return (rest, dates, Set(hours))
    }

    // MARK: - Codes and addresses

    private static func isCode(_ word: String) -> Bool {
        word.contains(where: \.isLetter) && word.contains(where: \.isNumber) && word.count { $0.isLetter || $0.isNumber } >= shortestCode && matches(word, ordinalForm).isEmpty && matches(word, unitForm).isEmpty
    }

    /// Between its letters and digits there may be a sign more or less. Capitals count where there are both kinds: it may be a password.
    private static func holds(_ text: String, code: String) -> Bool {
        let signs = code.filter { $0.isLetter || $0.isNumber }.map { NSRegularExpression.escapedPattern(for: String($0)) }
        let isMixed = code != code.uppercased() && code != code.lowercased()
        let form = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])"# + signs.joined(separator: #"[^\p{L}\p{N}\n]?"#) + #"(?![\p{L}\p{N}])"#, options: isMixed ? [] : [.caseInsensitive])
        return form.map { !matches(text, $0).isEmpty } ?? false
    }

    /// The same to its end, with «https://» or without.
    private static func holds(_ text: String, address: String) -> Bool {
        let form = try? NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}@._-])"# + NSRegularExpression.escapedPattern(for: address) + #"(?![\p{L}\p{N}])(?![/?&=#_%.:@-]+[\p{L}\p{N}])"#, options: [.caseInsensitive]
        )
        return form.map { !matches(text, $0).isEmpty } ?? false
    }

    /// «Come stai.io bene» was no address: a space was missing, and now it is there.
    private static func isTwoWords(_ address: String, in text: String) -> Bool {
        let halves = address.split(separator: ".", omittingEmptySubsequences: false)
        guard halves.count == 2, halves.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isLetter) }) else { return false }
        return !matches(text, form(#"(?<![\p{L}\p{N}])"# + halves[0] + #"\p{P}*\s+"# + halves[1] + #"(?![\p{L}\p{N}])"#, [.caseInsensitive])).isEmpty
    }

    private static func addresses(of text: String) -> Set<String> {
        let ends = CharacterSet(charactersIn: ".,;:!?()[]<>/\"'“”«»’")
        // With all its signs, commas too, where it says that it is one.
        return Set((parts(of: text, addressForm).filter { $0.contains("://") } + SafetyLexicon.addresses(in: text).map(\.text)).map { address in
            String(address.range(of: "://").map { address[$0.upperBound...] } ?? address[...]).trimmingCharacters(in: ends)
        }.filter { !$0.isEmpty })
    }

    // MARK: -

    private static func matches(_ text: String, _ form: NSRegularExpression) -> [NSTextCheckingResult] { form.matches(in: text, range: NSRange(text.startIndex..., in: text)) }
    private static func parts(of text: String, _ form: NSRegularExpression) -> [String] { matches(text, form).compactMap { Range($0.range, in: text).map { String(text[$0]) } } }
    private static func emptied(_ text: String, _ form: NSRegularExpression) -> String {
        form.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: ";")
    }

    private static func form(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: options) }

    private static let shortestCode = 4
    private static let digitsForm = form(#"\d+"#)
    /// One space, dot, comma, hyphen or slash between its groups.
    private static let numberForm = form(#"\d+(?:[ \u00A0\u202F.,/\u2011-]\d+)*"#)
    /// An IBAN in groups.
    private static let accountForm = form(#"(?<![\p{L}\p{N}])[A-Z]{2}\d{2}(?:[ \u00A0]?[A-Z0-9]{4}){2,7}(?:[ \u00A0]?[A-Z0-9]{1,3})?(?![\p{L}\p{N}])"#)
    /// «AB 123 CD», «AZ-1234».
    private static let plateForm = form(#"(?<![\p{L}\p{N}])(?:[A-Z]{2}[ -]\d{3}[ -][A-Z]{2}|[A-Z]{1,3}-\d{3,}(?:-[A-Z]{1,3})?)(?![\p{L}\p{N}])"#)
    /// A word, with the signs a password may have in it.
    private static let codeForm = form(#"[\p{L}\p{N}]+(?:[!@#$%&*_+=~^]+[\p{L}\p{N}]+)*"#)
    /// «21st», «10am».
    private static let ordinalForm = form(#"^\d{1,2}(?:st|nd|rd|th|am|pm)$"#, [.caseInsensitive])
    /// «20min», «10mila»: digits and what they count.
    private static let unitForm = form(#"^\d+\p{Ll}+$"#)
    /// An amount without cents: «2.000,00», «$1,200.00».
    private static let wholeForm = form(#"^(?:\d+|\d{1,3}(?:[. ]\d{3})+),00$|^(?:\d+|\d{1,3}(?:,\d{3})+)\.00$"#)
    private static let days = #"(?:0?[1-9]|[12]\d|3[01])"#, months = #"(?:0?[1-9]|1[0-2])"#
    /// «25/05/2026», «05/25/26», «2026-05-25», «25/05».
    private static let dateForm = form(
        #"(?<![\d.,/-])(?<!\d )(?:(?:\#(days)([./-])\#(months)|\#(months)([./-])\#(days))(?:\1|\2)(?:(?:19|20)\d{2}|\d{2}(?! \d))|(?:19|20)\d{2}-\#(months)-\#(days)|\#(days)/\#(months)(?! \d))(?![.,/-]?\d)"#
    )
    /// The year of a date said in words.
    private static let yearForm = form(
        #"(?<=\b(?:gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre|january|february|march|april|may|june|july|august|september|october|november|december)\s(?:\d{1,2}(?:st|nd|rd|th)?,?\s)?)(?:19|20)\d{2}(?![.,/-]?\d)"#,
        [.caseInsensitive]
    )
    /// «10.30», «7:45», both of «9.30-12.30»; not a price.
    private static let hourForm = form(#"(?<![\d.,/:])(?<!(?<!\d[.:]\d{2})-)(?<!\d )(?<![€$£])(?<![€$£] )(?:[01]?\d|2[0-3])[.:][0-5]\d(?!\s?(?:[€$£%]|eur|usd|gbp|dollar|pound|sterlin))(?![.,/:]?\d|[ -]\d(?!\d?[.:]\d{2}(?!\d)))"#, [.caseInsensitive])
}
