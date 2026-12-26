// «Rifai quello di ieri»: which day the owner speaks of, and only when they speak of what was asked or done then.
import Foundation
import Testing
@testable import OnlySkyCore

@Suite("An earlier day, for what was asked then")
struct EarlierDayTests {
    /// A Thursday, 15:30.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        calendar.firstWeekday = 2
        return calendar
    }()
    private static func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private static let now = at(24, 15, 30)

    @Test("The day it names", arguments: [
        ("Rifai quello di ieri", 23, 24), ("Ripeti quello che hai fatto ieri mattina.", 23, 24), ("Fai come ieri", 23, 24),
        ("Fai la stessa cosa di ieri sera", 23, 24), ("Cosa ti ho chiesto ieri?", 23, 24),
        ("Rifai quello dell'altro ieri", 22, 23), ("Rifai il lavoro di lunedì", 21, 22), ("rifallo come giovedì", 17, 18),
        ("Ripeti quello della settimana scorsa", 14, 21), ("Rifai quello dell'altro giorno", 17, 24), ("rifai quello di tre giorni fa", 17, 24),
        ("Do what you did yesterday", 23, 24), ("Repeat yesterday's workflow", 23, 24), ("Do the same as last night", 23, 24),
        ("Redo what I asked you on Monday", 21, 22), ("Do the same thing as last week", 14, 21), ("Do it again like the other day", 17, 24),
        ("What did I ask you yesterday?", 23, 24), ("Repeat the day before yesterday's", 22, 23),
    ])
    func names(_ sentence: String, from: Int, to: Int) {
        #expect(EarlierDay.interval(sentence, now: Self.now, calendar: Self.calendar) == DateInterval(start: Self.at(from), end: Self.at(to)))
    }

    @Test("Earlier today, up to now", arguments: ["Rifai quello di stamattina", "Ripeti quello che ti ho chiesto oggi", "Do the same as this morning", "Repeat what I asked earlier today"])
    func today(_ sentence: String) {
        #expect(EarlierDay.interval(sentence, now: Self.now, calendar: Self.calendar) == DateInterval(start: Self.at(24), end: Self.now))
    }

    @Test("A day in a request of its own, or no day at all", arguments: [
        "Cerca la partita di ieri", "Apri la mail di ieri", "Com'è finita la partita ieri?", "Cosa ha fatto la Juve ieri?", "Rifai", "Ripeti",
        "Rifai la tabella", "Metti un appuntamento lunedì", "Rispondi a Marco che ieri non c'ero", "Play yesterday's news", "What happened yesterday?",
        "Redo", "Do it again", "Open the file from yesterday", "Set a reminder for Monday",
    ])
    func other(_ sentence: String) {
        #expect(EarlierDay.interval(sentence, now: Self.now, calendar: Self.calendar) == nil)
    }
}
