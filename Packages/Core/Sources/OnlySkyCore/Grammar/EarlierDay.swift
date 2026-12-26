// OnlySkyCore — «rifai quello di ieri», "do what you did on Monday": the day whose requests the owner speaks of.
import Foundation

/// Only a sentence that speaks of what was asked of OnlySky, or done by it: «cerca la partita di ieri» is a request of its own.
public enum EarlierDay {
    public static func interval(_ utterance: String, now: Date, calendar: Calendar = .current) -> DateInterval? {
        let said = " " + TextNormalizer.normalize(utterance) + " "
        func says(_ phrases: [String]) -> Bool { phrases.contains { said.contains(" \($0) ") } }
        guard asksAgain(said), says(again) || likenesses.contains(where: { like in days.contains { said.contains(" \(like) \($0)") } }) else { return nil }

        let today = calendar.startOfDay(for: now)
        func day(_ back: Int, lasting count: Int = 1) -> DateInterval? {
            guard let start = calendar.date(byAdding: .day, value: -back, to: today), let end = calendar.date(byAdding: .day, value: count, to: start) else { return nil }
            return DateInterval(start: start, end: end)
        }
        if says(["altro ieri", "altroieri", "avantieri", "day before yesterday"]) { return day(2) }
        if says(["ieri", "yesterday", "last night"]) { return day(1) }
        if says(["settimana scorsa", "scorsa settimana", "last week"]) {
            guard let week = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
                  let start = calendar.date(byAdding: .day, value: -7, to: week) else { return nil }
            return DateInterval(start: start, end: week)
        }
        if says(["altro giorno", "altra sera", "altra mattina", "giorni fa", "other day", "other night", "days ago"]) { return day(7, lasting: 7) }
        if let weekday = weekdays.firstIndex(where: says) {
            let back = (calendar.component(.weekday, from: now) - (weekday + 1) + 7) % 7
            return day(back == 0 ? 7 : back)
        }
        if says(["stamattina", "stamani", "oggi", "this morning", "earlier today", "today"]), now > today { return DateInterval(start: today, end: now) }
        return nil
    }

    /// The sentence itself asks to do or to tell, and is no message to write, thing to make or music to play that only mentions the day.
    private static func asksAgain(_ said: String) -> Bool {
        let words = said.split(separator: " ").map(String.init).drop { lead.contains($0) }
        guard let first = words.first else { return false }
        if replays.contains(first), !played.isDisjoint(with: words) { return false }
        return openings.contains(first)
    }

    private static let lead: Set<String> = [
        "onlysky", "ehi", "hey", "ok", "okay", "per", "favore", "please", "puoi", "potresti", "can", "could", "you", "allora", "ora", "adesso", "now", "e",
        "poi", "then", "mi", "vorrei", "voglio", "che", "tu", "i", "want", "to", "d", "would", "like",
    ]
    private static let openings: Set<String> = [
        "rifai", "rifammi", "rifallo", "rifalla", "rifalli", "rifalle", "rifare", "rifacciamo", "rifacessi", "ripeti", "ripetimi", "ripetilo", "ripetere",
        "fai", "fammi", "fa", "facciamo", "fare", "esegui", "cosa", "cos", "quali", "quale", "dimmi", "ricordami", "riprendi", "continua", "come", "lo",
        "la", "stessa", "redo", "repeat", "do", "what", "which", "tell", "remind", "same", "run", "again", "the", "let", "continue", "resume",
    ]
    private static let replays: Set<String> = ["ripeti", "repeat"]
    private static let played: Set<String> = ["canzone", "brano", "musica", "playlist", "video", "puntata", "episodio", "song", "track", "music", "episode"]

    /// From Sunday, as `Calendar` counts them.
    private static let weekdays = [
        ["domenica", "sunday"], ["lunedi", "monday"], ["martedi", "tuesday"], ["mercoledi", "wednesday"], ["giovedi", "thursday"],
        ["venerdi", "friday"], ["sabato", "saturday"],
    ]
    private static let days = ["ieri", "altro ieri", "l altro", "stamattina", "la settimana", "last", "yesterday", "this morning", "the other", "on "]
        + weekdays.joined()
    /// «Come ieri», "like last week": right before the day.
    private static let likenesses = ["come", "like", "as"]
    /// What asks for it once more, or asks what it was.
    private static let again = [
        "rifai", "rifammi", "rifallo", "rifalla", "rifalli", "rifalle", "rifare", "rifacciamo", "ripeti", "ripetimi", "ripetilo", "ripetere",
        "stessa cosa", "stesse cose", "lo stesso", "la stessa", "gli stessi", "le stesse", "hai fatto", "abbiamo fatto", "ho chiesto", "avevo chiesto",
        "ho fatto fare", "ho detto di fare", "redo", "repeat", "do again", "the same", "same thing", "you did", "we did", "i asked", "did i ask",
        "i told you",
    ]
}
