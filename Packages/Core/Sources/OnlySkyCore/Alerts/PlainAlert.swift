// OnlySkyCore — the alerts whose words leave no doubt, set by the Mac at once with no model: «timer di dieci minuti», «fra un quarto d'ora ricordami di
// chiamare Anna», «quando finisce il download avvisami», «quando batto le mani metti in pausa la musica».
//
// A sentence is read whole or not at all: what is waited for, and what is to follow, with nothing left over. Whatever else is in it (a day, a
// second order, a condition) makes it nil, and the planner's.
import Foundation

public enum AlertPurpose: Equatable, Sendable {
    /// Say that it has happened.
    case tell
    /// Do what the owner's sentence says.
    case act
    case timer(seconds: Int, label: String?)
    /// What to say then, in the owner's words.
    case reminder(String)
    case wake
}

public struct PlainAlert: Equatable, Sendable {
    public typealias Purpose = AlertPurpose

    public enum Wait: Equatable, Sendable {
        case after(seconds: Int)
        case at(SpokenClock)
        case downloadFinishes
        case appOpens(String)
        case appQuits(String)
        case sound(AwaitedSound)
    }

    public let wait: Wait
    public let purpose: Purpose

    init(wait: Wait, purpose: Purpose) {
        self.wait = wait
        self.purpose = purpose
    }

    public init?(_ utterance: String) {
        guard utterance.rangeOfCharacter(from: Self.quotes) == nil, let said = Said(utterance), let read = Self.timer(said) ?? Self.told(said, utterance) ?? Self.done(said, utterance) else { return nil }
        self = read
    }

    private static let quotes = CharacterSet(charactersIn: "«»“”\"")

    // MARK: - The sentence

    /// Its words without the courtesies around them, each with its place in what was said.
    struct Said {
        let tokens: UtteranceTokens
        let words: ArraySlice<String>

        init?(_ utterance: String) {
            tokens = UtteranceTokens(utterance)
            let all = tokens.words.map(\.text)
            guard (3...30).contains(all.count) else { return nil }
            // Those in front alone: "in a minute" is no courtesy here.
            let rest = BoardPhrases.withoutCourtesy(all + ["."])
            guard rest.count > 1, all.suffix(rest.count - 1).elementsEqual(rest.dropLast()) else { return nil }
            var words = all[(all.count - rest.count + 1)...]
            while let courtesy = closing.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) { words = words.dropLast(courtesy.count) }
            self.words = words
        }

        /// The words of `range` as they were said.
        func original(_ range: Range<Int>) -> String {
            guard let first = range.first, let last = range.last else { return "" }
            let text = tokens.original, start = tokens.originalText(fromWord: first), rest = tokens.originalText(afterWord: last)
            let piece = text[text.index(text.endIndex, offsetBy: -start.count)..<text.index(text.endIndex, offsetBy: -rest.count)]
            return piece.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        }
    }

    // MARK: - Timers

    private static func timer(_ said: Said) -> PlainAlert? {
        var rest = said.words
        if let verb = settingVerbs.first(where: { rest.starts(with: $0) }) { rest = rest.dropFirst(verb.count) }
        if ["un", "il", "a", "the", "my"].contains(rest.first ?? ""), SpokenTime.duration(rest) == nil { rest = rest.dropFirst() }
        // "Ten minute timer", "a 90 second timer"
        if let (seconds, count) = SpokenTime.duration(rest) ?? SpokenTime.duration(rest.dropFirst()).map({ ($0.seconds, $0.count + 1) }), rest.dropFirst(count).first == "timer" {
            return timer(said, seconds, rest.dropFirst(count + 1))
        }
        guard let noun = timerNouns.first(where: { rest.starts(with: $0) }) else { return nil }
        rest = rest.dropFirst(noun.count)
        if ["di", "da", "per", "for", "of"].contains(rest.first ?? "") { rest = rest.dropFirst() }
        return SpokenTime.duration(rest).flatMap { timer(said, $0.seconds, rest.dropFirst($0.count)) }
    }

    /// With what it is for: «per la pasta».
    private static func timer(_ said: Said, _ seconds: Int, _ rest: ArraySlice<String>) -> PlainAlert? {
        guard !rest.isEmpty else { return PlainAlert(wait: .after(seconds: seconds), purpose: .timer(seconds: seconds, label: nil)) }
        guard ["per", "for"].contains(rest.first ?? ""), (2...5).contains(rest.count), isOnlyText(rest) else { return nil }
        return PlainAlert(wait: .after(seconds: seconds), purpose: .timer(seconds: seconds, label: said.original(rest.startIndex..<rest.endIndex)))
    }

    // MARK: - Told, reminded, woken

    private static func told(_ said: Said, _ utterance: String) -> PlainAlert? {
        guard AlertPhrases.isForLater(utterance) else { return nil }
        let words = said.words
        for start in words.indices {
            let rest = words[start...]
            if let verb = tellingVerbs.first(where: { rest.starts(with: $0.phrase) }) {
                return told(verb.purpose, before: words[..<start], after: rest.dropFirst(verb.phrase.count))
            }
            if let verb = reminding.first(where: { rest.starts(with: $0) }) {
                return reminded(said, before: words[..<start], after: rest.dropFirst(verb.count))
            }
        }
        return nil
    }

    private static func told(_ purpose: Purpose, before: ArraySlice<String>, after: ArraySlice<String>) -> PlainAlert? {
        guard before.isEmpty != after.isEmpty, let wait = wait(before.isEmpty ? after : before) else { return nil }
        if purpose == .wake { guard wait.isTime else { return nil } }
        return PlainAlert(wait: wait, purpose: purpose)
    }

    private static func reminded(_ said: Said, before: ArraySlice<String>, after: ArraySlice<String>) -> PlainAlert? {
        var (wait, what) = (before.isEmpty ? nil : wait(before), after)
        guard before.isEmpty || wait != nil else { return nil }
        if wait == nil {
            // «Ricordami fra un'ora di…», or «ricordami di… fra un'ora».
            if let (read, count) = time(after) {
                (wait, what) = (read, after.dropFirst(count))
            } else if let start = after.indices.first(where: { time(after[$0...])?.count == after.endIndex - $0 }) {
                (wait, what) = (time(after[start...])?.wait, after[..<start])
                guard !isReported(what) else { return nil }
            }
        }
        guard let wait else { return nil }
        guard !what.isEmpty else { return PlainAlert(wait: wait, purpose: .tell) }
        guard what.count <= 20, isOnlyText(what), !questions.contains(what.first ?? ""), !what.indices.contains(where: { time(what[$0...]) != nil }) else { return nil }
        let text = withoutPreposition(said.original(what.startIndex..<what.endIndex))
        return text.isEmpty ? nil : PlainAlert(wait: wait, purpose: .reminder(text))
    }

    /// «Di dire a Marco che arrivo alle otto»: the hour may be of what is to be said.
    private static func isReported(_ words: ArraySlice<String>) -> Bool {
        words.firstIndex(where: saying.contains).map { !reporting.isDisjoint(with: words[($0 + 1)...]) } ?? false
    }

    /// «Di chiamare Anna» → «chiamare Anna»; «della riunione» → «la riunione».
    private static func withoutPreposition(_ text: String) -> String {
        for (preposition, article) in prepositions where text.lowercased().hasPrefix(preposition) { return article + text.dropFirst(preposition.count) }
        return text
    }

    /// Nothing in it is an order, or another thing to wait for.
    private static func isOnlyText(_ words: ArraySlice<String>) -> Bool {
        waiting.isDisjoint(with: words) && !words.indices.contains { ["e", "ed", "poi", "and", "then"].contains(words[$0]) && AlertPhrases.isOrder(words[($0 + 1)...]) }
    }

    // MARK: - Done

    private static func done(_ said: Said, _ utterance: String) -> PlainAlert? {
        guard let order = AlertPhrases.order(in: utterance).map({ $0.split(separator: " ").map(String.init) }), order.count < said.words.count else { return nil }
        let words = said.words
        let condition: ArraySlice<String>
        if words.starts(with: order) { condition = words.dropFirst(order.count) }
        else if words.suffix(order.count).elementsEqual(order) { condition = words.dropLast(order.count) }
        else { return nil }
        return wait(condition).map { PlainAlert(wait: $0, purpose: .act) }
    }

    /// Where the order begins after something the Mac can wait for, whole: in «quando suona il campanello abbassa il volume», «suona» is none.
    static func orderStart(_ words: [String]) -> Int? {
        words.indices.dropFirst(2).first { AlertPhrases.isOrder(words[$0...]) && wait(words[..<$0]) != nil }
    }

    // MARK: - What is waited for

    /// `words`, whole, are something the Mac can wait for.
    static func isWait(_ words: ArraySlice<String>) -> Bool { wait(words) != nil }

    /// The whole of `words`.
    private static func wait(_ words: ArraySlice<String>) -> Wait? {
        if let (wait, count) = time(words) { return count == words.count ? wait : nil }
        guard let opener = openers.first(where: { words.starts(with: $0) }) else { return nil }
        let clause = Array(words.dropFirst(opener.count)), text = clause.joined(separator: " ")
        if let sound = sounds[text] { return .sound(sound) }
        if downloads.contains(text) { return .downloadFinishes }
        // «Quando sono le nove»; «se», «ogni volta che sono le nove» ask for something else.
        if !["se", "if"].contains(opener[0]), !AlertPhrases.every.contains(opener), let hour = hourOpeners.first(where: { clause.starts(with: $0) }),
           let (clock, count) = SpokenTime.clock(clause[hour.count...]), hour.count + count == clause.count { return .at(clock) }
        for (pattern, opens) in apps {
            guard clause.count > pattern.before.count + pattern.after.count, clause.starts(with: pattern.before), clause.suffix(pattern.after.count).elementsEqual(pattern.after) else { continue }
            var name = clause.dropFirst(pattern.before.count).dropLast(pattern.after.count)
            if ["l", "app"].contains(name.first ?? "") { name = name.drop { ["l", "app", "applicazione"].contains($0) } }
            guard (1...4).contains(name.count), notNames.isDisjoint(with: name) else { return nil }
            // The name is looked up among the apps, whatever its capitals.
            return opens ? .appOpens(name.map(\.capitalized).joined(separator: " ")) : .appQuits(name.map(\.capitalized).joined(separator: " "))
        }
        return nil
    }

    /// «Fra dieci minuti», «alle sette e mezza», «domani alle nove».
    private static func time(_ words: ArraySlice<String>) -> (wait: Wait, count: Int)? {
        if ["fra", "tra", "in", "dopo", "after"].contains(words.first ?? "") {
            return SpokenTime.duration(words.dropFirst()).map { (.after(seconds: $0.seconds), $0.count + 1) }
        }
        let day = SpokenTime.partOfDay(words)
        let rest = words.dropFirst(day?.count ?? 0)
        // «A mezzogiorno» that opens the sentence has lost its «a» with the courtesies.
        let isBare = AlertPhrases.noons.contains(rest.first ?? ""), isNoon = rest.first == "a" && AlertPhrases.noons.contains(rest.dropFirst().first ?? "")
        let opener = isBare ? 0 : 1
        guard isBare || isNoon || ["alle", "all", "at"].contains(rest.first ?? ""), let (said, count) = SpokenTime.clock(rest.dropFirst(opener)) else { return nil }
        var clock = said
        if let day {
            guard day.part == nil || clock.part == nil, !clock.isTomorrow, !(day.part == .morning && clock.hour > 12) else { return nil }
            clock.part = clock.part ?? day.part
            clock.isTomorrow = day.isTomorrow
        }
        return (.at(clock), (day?.count ?? 0) + opener + count)
    }
}

extension PlainAlert.Wait {
    var isTime: Bool {
        switch self {
        case .after, .at: true
        case .downloadFinishes, .appOpens, .appQuits, .sound: false
        }
    }
}
