// OnlySkyCore — times as they are said: «un quarto d'ora», «un'ora e mezza», «alle sette meno dieci», "half past seven", "an hour and a half". Read whole or
// not at all: «qualche minuto» is no time to set a timer to.
import Foundation

/// An hour of the day, as somebody says it: «alle sette» may be two of them.
public struct SpokenClock: Equatable, Sendable {
    public enum Part: Sendable { case morning, afternoon, evening }

    public var hour: Int
    public var minute: Int
    public var part: Part?
    public var isTomorrow: Bool

    public init(hour: Int, minute: Int = 0, part: Part? = nil, isTomorrow: Bool = false) {
        self.hour = hour
        self.minute = minute
        self.part = part
        self.isTomorrow = isTomorrow
    }

    /// The next time a 24-hour clock shows it, or tomorrow's.
    public func date(after now: Date, calendar: Calendar) -> Date? {
        guard isTomorrow else { return calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime) }
        return calendar.date(byAdding: .day, value: 1, to: now).flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
    }

    /// The next time it is that hour. Of the two that a bare hour may mean, the nearest: tomorrow, the one people are about in; to wake up, the
    /// morning's.
    public func next(after now: Date, wakes: Bool, calendar: Calendar) -> Date? {
        let hours: [Int] = switch (hour, part) {
        case (13..., _), (0, _): [hour]
        case (12, .morning?): [0]
        case (12, .evening?): [0]
        case (12, _): [12]
        case (_, .morning?): [hour]
        // «Le due di notte» is not said with these.
        case (_, .afternoon?), (_, .evening?): [hour + 12]
        case (4...11, nil) where wakes: [hour]
        case (_, nil) where isTomorrow: [hour < 7 && !wakes ? hour + 12 : hour]
        case (_, nil): [hour, hour + 12]
        }
        return hours.compactMap { SpokenClock(hour: $0, minute: minute, isTomorrow: isTomorrow).date(after: now, calendar: calendar) }.min()
    }
}

enum SpokenTime {
    static let longest = 86_400

    // MARK: - How long

    /// The time that `words` begin with, and how many of them say it.
    static func duration(_ words: ArraySlice<String>) -> (seconds: Int, count: Int)? {
        guard let (first, unit, count) = piece(words) else { return nil }
        var (seconds, used, last) = (first, count, unit)
        while let (more, unit, count) = nextPiece(words.dropFirst(used), after: last) {
            (seconds, used, last) = (seconds + more, used + count, unit)
        }
        return (1...longest).contains(seconds) ? (seconds, used) : nil
    }

    private static func piece(_ words: ArraySlice<String>) -> (seconds: Int, unit: Int, count: Int)? {
        for (phrase, seconds) in fixed where words.starts(with: phrase) { return (seconds, 3_600, phrase.count) }
        for phrase in couples where words.starts(with: phrase) {
            return words.dropFirst(phrase.count).first.flatMap { units[$0] }.map { (2 * $0, $0, phrase.count + 1) }
        }
        guard let (value, count) = number(words) else { return nil }
        var rest = words.dropFirst(count)
        // "One and a half hours"
        let half = rest.starts(with: ["and", "a", "half"]) ? 3 : 0
        rest = rest.dropFirst(half)
        guard let unit = rest.first.flatMap({ units[$0] }) else { return nil }
        return (value * unit + (half > 0 ? unit / 2 : 0), unit, count + half + 1)
    }

    /// «E mezza», «e un quarto», «e dieci», «e trenta secondi», «trenta secondi».
    private static func nextPiece(_ words: ArraySlice<String>, after unit: Int) -> (seconds: Int, unit: Int, count: Int)? {
        guard unit > 1 else { return nil }
        let joined = ["e", "and"].contains(words.first ?? "") ? 1 : 0
        let rest = words.dropFirst(joined)
        if joined == 1 {
            for (phrase, quarters) in parts where rest.starts(with: phrase) && (quarters == 2 || unit == 3_600) { return (unit * quarters / 4, 1, 1 + phrase.count) }
        }
        if let (seconds, smaller, count) = piece(rest), smaller < unit { return (seconds, smaller, joined + count) }
        // «Un'ora e dieci»
        guard joined == 1, unit == 3_600, let (value, count) = number(rest), (5...59).contains(value) else { return nil }
        return (value * 60, 1, 1 + count)
    }

    // MARK: - What time

    /// The hour that `words` begin with, after «alle»: «sette e mezza», «17 30», "half past seven", with the part of the day that follows it.
    static func clock(_ words: ArraySlice<String>) -> (clock: SpokenClock, count: Int)? {
        guard var (clock, count) = hourAndMinute(words) else { return nil }
        while let (part, isTomorrow, more) = partOfDay(words.dropFirst(count)) {
            guard clock.part == nil || part == nil, !(clock.isTomorrow && isTomorrow) else { return nil }
            clock.part = clock.part ?? part
            clock.isTomorrow = clock.isTomorrow || isTomorrow
            count += more
        }
        // «Le 17 di mattina»
        return clock.part == .morning && clock.hour > 12 ? nil : (clock, count)
    }

    /// «Domani mattina», «stasera», "p.m.", "in the evening": before the hour or after it.
    static func partOfDay(_ words: ArraySlice<String>) -> (part: SpokenClock.Part?, isTomorrow: Bool, count: Int)? {
        partsOfDay.first { words.starts(with: $0.phrase) }.map { ($0.part, $0.isTomorrow, $0.phrase.count) }
    }

    /// The words for a day after tomorrow that `words` begin with, and how many: no hour of it is known here.
    static func farDay(_ words: ArraySlice<String>) -> Int? {
        if let phrase = farPhrases.first(where: { words.starts(with: $0) }) { return phrase.count }
        let opener = ["on", "next", "this"].contains(words.first ?? "") ? 1 : 0
        guard weekdays.contains(words.dropFirst(opener).first ?? "") else { return nil }
        return opener + 1 + (opener == 0 && ["prossimo", "prossima", "mattina", "pomeriggio", "sera"].contains(words.dropFirst(1).first ?? "") ? 1 : 0)
    }

    private static func hourAndMinute(_ words: ArraySlice<String>) -> (SpokenClock, Int)? {
        for (phrase, hour) in noons where words.starts(with: phrase) {
            let (minute, more) = minutes(words.dropFirst(phrase.count), isWord: true) ?? (0, 0)
            guard minute >= 0 else { return nil }
            return (SpokenClock(hour: hour, minute: minute, part: hour == 12 ? .afternoon : nil), phrase.count + more)
        }
        // "Half past seven", "ten to five"
        if let (minute, before) = englishMinutes(words), let (hour, count) = number(words.dropFirst(before)), (1...12).contains(hour) {
            return (minute >= 0 ? SpokenClock(hour: hour, minute: minute) : SpokenClock(hour: hour == 1 ? 12 : hour - 1, minute: 60 + minute), before + count)
        }
        // "At a meeting"
        guard !["a", "an", "un", "uno"].contains(words.first ?? ""), let (hour, count) = number(words), (0...24).contains(hour) else { return nil }
        let isWord = words.first?.first?.isNumber == false
        guard let (minute, more) = minutes(words.dropFirst(count), isWord: isWord) else { return (SpokenClock(hour: hour % 24), count) }
        return minute >= 0 ? (SpokenClock(hour: hour % 24, minute: minute), count + more) : (SpokenClock(hour: hour == 1 ? 12 : (hour + 23) % 24, minute: 60 + minute), count + more)
    }

    /// «E mezza», «e dieci», «meno un quarto», «30», «trenta», "o'clock". Below zero: before the hour.
    private static func minutes(_ words: ArraySlice<String>, isWord: Bool) -> (Int, Int)? {
        for phrase in [["o", "clock"], ["oclock"], ["in", "punto"], ["sharp"]] where words.starts(with: phrase) { return (0, phrase.count) }
        if let sign = words.first, ["e", "meno"].contains(sign) {
            let rest = words.dropFirst(), factor = sign == "e" ? 1 : -1
            for (phrase, quarters) in parts where rest.starts(with: phrase) && (factor == 1 || quarters == 1) { return (factor * quarters * 15, 1 + phrase.count) }
            guard let (value, count) = number(rest), (1...59).contains(value), !["minuti", "ore", "secondi"].contains(rest.dropFirst(count).first ?? "") else { return nil }
            return (factor * value, 1 + count)
        }
        guard let (value, count) = number(words), value <= 59, isWord ? value >= 10 : words.first?.count == 2 else { return nil }
        return (value, count)
    }

    private static func englishMinutes(_ words: ArraySlice<String>) -> (Int, Int)? {
        let (minute, count): (Int, Int)
        if words.first == "half" { (minute, count) = (30, 1) }
        else if words.first == "quarter" { (minute, count) = (15, 1) }
        else if words.starts(with: ["a", "quarter"]) { (minute, count) = (15, 2) }
        else if let read = number(words), (1...29).contains(read.value) { (minute, count) = read.count < words.count && ["minutes", "minute"].contains(words.dropFirst(read.count).first ?? "") ? (read.value, read.count + 1) : (read.value, read.count) }
        else { return nil }
        switch words.dropFirst(count).first {
        case "past", "after": return (minute, count + 1)
        case "to", "before", "of": return minute < 30 ? (-minute, count + 1) : nil
        default: return nil
        }
    }

    // MARK: - Numbers

    /// The number that `words` begin with, in figures or in either language.
    static func number(_ words: ArraySlice<String>) -> (value: Int, count: Int)? {
        guard let first = words.first else { return nil }
        if first.first?.isNumber == true { return first.count <= 3 ? Int(first).map { ($0, 1) } : nil }
        if let ten = englishTens[first] {
            guard let unit = words.dropFirst().first.flatMap({ englishUnits.firstIndex(of: $0) }), (1...9).contains(unit) else { return (ten, 1) }
            return (ten + unit, 2)
        }
        return (one[first] ?? englishUnits.firstIndex(of: first) ?? italian[first]).map { ($0, 1) }
    }

    private static let one = ["un": 1, "uno": 1, "una": 1, "a": 1, "an": 1]
    private static let englishUnits = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ]
    private static let englishTens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    /// «Due»… «novantanove», and the hundreds of a long timer.
    private static let italian: [String: Int] = {
        let small = ["zero", "uno", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci", "undici", "dodici", "tredici", "quattordici", "quindici", "sedici", "diciassette", "diciotto", "diciannove"]
        var numbers = Dictionary(uniqueKeysWithValues: small.enumerated().map { ($1, $0) })
        for (index, ten) in ["venti", "trenta", "quaranta", "cinquanta", "sessanta", "settanta", "ottanta", "novanta"].enumerated() {
            numbers[ten] = 20 + index * 10
            // «Ventuno», «ventotto»
            for unit in 1...9 { numbers[(unit == 1 || unit == 8 ? String(ten.dropLast()) : ten) + small[unit]] = 20 + index * 10 + unit }
        }
        for (name, value) in numbers where value > 0 { numbers["cento" + name] = 100 + value }
        numbers["cento"] = 100
        return numbers
    }()

    // MARK: - Words

    private static let units: [String: Int] = [
        "secondo": 1, "secondi": 1, "sec": 1, "second": 1, "seconds": 1, "secs": 1, "minuto": 60, "minuti": 60, "min": 60, "minute": 60, "minutes": 60, "mins": 60, "ora": 3_600, "ore": 3_600, "oretta": 3_600, "hour": 3_600, "hours": 3_600,
    ]
    /// A piece of an hour with a name of its own.
    private static let fixed: [([String], Int)] = [
        (["una", "mezz", "ora"], 1_800), (["mezz", "ora"], 1_800), (["una", "mezzora"], 1_800), (["mezzora"], 1_800), (["mezz", "oretta"], 1_800), (["una", "mezz", "oretta"], 1_800),
        (["un", "quarto", "d", "ora"], 900), (["tre", "quarti", "d", "ora"], 2_700),
        (["half", "an", "hour"], 1_800), (["a", "half", "an", "hour"], 1_800), (["a", "half", "hour"], 1_800), (["half", "hour"], 1_800),
        (["a", "quarter", "of", "an", "hour"], 900), (["quarter", "of", "an", "hour"], 900), (["three", "quarters", "of", "an", "hour"], 2_700),
    ]
    private static let couples: [[String]] = [["un", "paio", "di"], ["un", "paio", "d"], ["a", "couple", "of"], ["a", "couple"]]
    /// In quarters.
    private static let parts: [([String], Int)] = [
        (["mezza"], 2), (["mezzo"], 2), (["un", "quarto"], 1), (["tre", "quarti"], 3), (["a", "half"], 2), (["a", "quarter"], 1), (["three", "quarters"], 3),
    ]
    private static let farPhrases = [["dopodomani"], ["dopo", "domani"], ["the", "day", "after", "tomorrow"], ["la", "settimana", "prossima"], ["next", "week"]]
    static let weekdays: Set<String> = [
        "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    private static let noons: [([String], Int)] = [(["mezzogiorno"], 12), (["mezzanotte"], 0), (["noon"], 12), (["midday"], 12), (["midnight"], 0)]
    private static let partsOfDay: [(phrase: [String], part: SpokenClock.Part?, isTomorrow: Bool)] = {
        let parts: [(String, SpokenClock.Part?, Bool)] = [
            ("domani mattina", .morning, true), ("domattina", .morning, true), ("domani pomeriggio", .afternoon, true), ("domani sera", .evening, true), ("domani", nil, true), ("di domani mattina", .morning, true), ("di domattina", .morning, true), ("di domani pomeriggio", .afternoon, true), ("di domani sera", .evening, true), ("di domani", nil, true),
            ("di stasera", .evening, false), ("di oggi", nil, false), ("oggi pomeriggio", .afternoon, false), ("oggi", nil, false),
            ("stamattina", .morning, false), ("stasera", .evening, false), ("di mattina", .morning, false), ("del mattino", .morning, false), ("della mattina", .morning, false),
            ("di pomeriggio", .afternoon, false), ("del pomeriggio", .afternoon, false), ("di sera", .evening, false), ("della sera", .evening, false),
            ("tomorrow morning", .morning, true), ("tomorrow afternoon", .afternoon, true), ("tomorrow evening", .evening, true), ("tomorrow night", .evening, true), ("tomorrow", nil, true), ("today", nil, false),
            ("this morning", .morning, false), ("this afternoon", .afternoon, false), ("this evening", .evening, false), ("tonight", .evening, false),
            ("in the morning", .morning, false), ("in the afternoon", .afternoon, false), ("in the evening", .evening, false), ("at night", .evening, false),
            ("a m", .morning, false), ("am", .morning, false), ("p m", .afternoon, false), ("pm", .afternoon, false),
        ]
        return parts.map { (TextNormalizer.words($0.0), $0.1, $0.2) }
    }()
}
