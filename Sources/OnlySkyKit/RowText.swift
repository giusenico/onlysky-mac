// OnlySkyKit — of two texts in the same place, whether the second is the first with a count gone on («34 %», «3 min fa», a clock) or names another
// thing («Ordine 4513» for 4512, «900 €» for 100). Of two orders of one sender nothing else tells: in doubt a number is a name.
import Foundation

enum RowText {
    private enum Kind: Equatable {
        case share, amount, clock
        /// Of so many seconds.
        case time(Double)
        case name
    }

    private struct Number {
        let range: Range<Int>
        let value: Double
        let kind: Kind
    }

    private static let amounts: Set<String> = ["b", "kb", "mb", "gb", "tb", "kib", "mib", "gib", "byte", "bytes"]
    private static let times: [String: Double] = {
        let words: [(Double, [String])] = [
            (1, ["s", "sec", "secs", "second", "seconds", "secondo", "secondi"]), (60, ["m", "min", "mins", "minute", "minutes", "minuto", "minuti"]),
            (3_600, ["h", "hr", "hrs", "hour", "hours", "ora", "ore"]), (86_400, ["d", "g", "gg", "day", "days", "giorno", "giorni"]),
            (604_800, ["week", "weeks", "settimana", "settimane"]), (2_592_000, ["month", "months", "mese", "mesi"]), (31_536_000, ["year", "years", "anno", "anni"]),
        ]
        return Dictionary(uniqueKeysWithValues: words.flatMap { seconds, words in words.map { ($0, seconds) } })
    }()

    static func hasLetters(_ text: String) -> Bool { text.contains(where: \.isLetter) }

    /// What is counted comes after the number, or it is an hour.
    private static func hasNumberBeforeItsEnd(_ text: String) -> Bool {
        var wasDigit = false
        for byte in text.utf8 {
            let isDigit = (48...57).contains(byte)
            if wasDigit, !isDigit { return true }
            wasDigit = isDigit
        }
        return false
    }

    private static func isMoney(_ text: String) -> Bool {
        text.contains { $0.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol } }
            || text.lowercased().split { !$0.isLetter }.contains { ["eur", "euro", "usd", "chf", "gbp"].contains($0) }
    }

    /// The numbers of `text`, each with what it is said to be of.
    private static func numbers(in text: [Character]) -> [Number] {
        var numbers: [Number] = [], index = 0
        while index < text.count {
            guard text[index].isASCII, text[index].isNumber else {
                index += 1
                continue
            }
            let start = index, isInName = start > 0 && (text[start - 1].isLetter || text[start - 1] == "_")
            func isDigit(_ index: Int) -> Bool { index < text.count && text[index].isASCII && text[index].isNumber }
            while isDigit(index) || (index < text.count && ".,:".contains(text[index]) && isDigit(index + 1)) { index += 1 }
            let digits = String(text[start..<index]), parts = digits.split(separator: ":")
            if parts.count > 1 {
                numbers.append(Number(range: start..<index, value: parts.reduce(0) { $0 * 60 + (Double($1) ?? 0) }, kind: isInName ? .name : .clock))
                continue
            }
            var after = index
            while after < text.count, text[after].isWhitespace { after += 1 }
            var end = after
            while end < text.count, text[end].isLetter { end += 1 }
            let unit = String(text[after..<end]).lowercased()
            let kind: Kind = isInName ? .name : after < text.count && text[after] == "%" ? .share : amounts.contains(unit) ? .amount : times[unit].map { .time($0) } ?? .name
            numbers.append(Number(range: start..<index, value: Double(digits.replacingOccurrences(of: ",", with: ".")) ?? 0, kind: kind))
        }
        return numbers
    }

    private static func text(_ text: [Character], without numbers: [Number]) -> String {
        var result = "", index = 0
        for number in numbers {
            result += String(text[index..<number.range.lowerBound]) + "0"
            index = number.range.upperBound
        }
        return result + String(text[index...])
    }

    /// `text` with 0 for what may count or tick in it.
    static func withoutCounts(_ text: String) -> String {
        guard hasNumberBeforeItsEnd(text) else { return text }
        let characters = Array(text)
        return self.text(characters, without: numbers(in: characters).filter { $0.kind != .name })
    }

    /// `new`, that is `old` but for its counts, is `old` some seconds later: not another price of «10 GB», nor the flight after.
    static func hasOnlyGoneOn(from old: String, to new: String, after seconds: TimeInterval) -> Bool {
        if old == new { return true }
        let (before, now) = (numbers(in: Array(old)), numbers(in: Array(new)))
        guard before.count == now.count else { return false }
        let pairs = Array(zip(before, now)), changed = pairs.filter { $0.value != $1.value }
        return changed.allSatisfy { was, number in
            let step = abs(number.value - was.value)
            switch number.kind {
            case .share: return true
            // «3 MB di 10»: of the same whole.
            case .amount: return changed.count < pairs.count || new.contains("/s")
            // With words it is an hour («Salvato alle 10:31»), alone it may be a player's.
            case .clock: return step <= (hasLetters(new) ? seconds / 60 + 2 : seconds + 3)
            case .time(let unit):
                let isAgo = [" fa", " ago"].contains { new.lowercased().hasSuffix($0) }
                return step <= seconds / unit + (unit == 1 ? 3 : 2) && (!isAgo || number.value > was.value)
            case .name: return false
            }
        }
    }

    /// Above the only button of its name: `new` asks, or says, the same of something else («Eliminare «Foto»?» for «Tesi», «Marco vuole entrare» for
    /// Anna). A line that changes by itself («Salvato», «4 elementi», another song) does not.
    static func isAboutAnother(_ old: String, _ new: String, after seconds: TimeInterval) -> Bool {
        if old == new { return false }
        if old.contains("?") || new.contains("?") { return true }
        let (was, now) = (Array(old), Array(new)), (before, after) = (numbers(in: was), numbers(in: now))
        if text(was, without: before) == text(now, without: after) {
            if isMoney(new) { return true }
            let hours = zip(before, after).filter { $0.kind == .clock && $0.value != $1.value }
            return hasLetters(new) && !hours.isEmpty && !hasOnlyGoneOn(from: old, to: new, after: seconds)
        }
        return isSameButForAName(old, new)
    }

    static func isSameButForAName(_ one: String, _ other: String) -> Bool {
        let (old, new) = (one.split(whereSeparator: \.isWhitespace), other.split(whereSeparator: \.isWhitespace))
        func isSame(_ pair: (Substring, Substring)) -> Bool { pair.0.caseInsensitiveCompare(pair.1) == .orderedSame }
        let start = zip(old, new).prefix(while: isSame).count
        let end = min(zip(old.reversed(), new.reversed()).prefix(while: isSame).count, min(old.count, new.count) - start)
        let shared = old.prefix(start) + old.suffix(end), names = [old, new].map { $0.dropFirst(start).dropLast(end) }
        guard shared.contains(where: { hasLetters(String($0)) }), names.allSatisfy({ name in name.contains { hasLetters(String($0)) } }) else { return false }
        // The first word has a capital whatever it is; further on it is what makes it a name, or its marks do («Sincronizzazione completata» is none).
        return start == 0 || names.allSatisfy { $0.contains { looksLikeAName(String($0)) } }
    }

    private static func looksLikeAName(_ word: String) -> Bool {
        word.contains { $0.isUppercase || "«“\"‘@".contains($0) } || word.dropLast().contains(".")
    }
}
