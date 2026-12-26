// The day before the hour: «domani alle nove apri Spotify», «stasera alle 8 abbassa il volume». What is asked for tomorrow is never set for today.
import Testing
@testable import OnlySkyCore

@Suite("Alerts with a day in them")
struct AlertDayTests {
    @Test("The day, or the part of it, before the hour or after it: set by the Mac alone", arguments: [
        ("domani alle nove apri Spotify", SpokenClock(hour: 9, isTomorrow: true), "apri spotify"), ("stasera alle 8 abbassa il volume", SpokenClock(hour: 8, part: .evening), "abbassa il volume"),
        ("domani mattina alle sette e mezza apri Spotify", SpokenClock(hour: 7, minute: 30, part: .morning, isTomorrow: true), "apri spotify"), ("stasera alle 20 apri Spotify", SpokenClock(hour: 20, part: .evening), "apri spotify"),
        ("domani a mezzogiorno apri Spotify", SpokenClock(hour: 12, part: .afternoon, isTomorrow: true), "apri spotify"), ("apri Spotify domani alle nove", SpokenClock(hour: 9, isTomorrow: true), "apri spotify"),
        ("apri Spotify alle nove di domani", SpokenClock(hour: 9, isTomorrow: true), "apri spotify"), ("abbassa il volume stasera alle 8", SpokenClock(hour: 8, part: .evening), "abbassa il volume"),
        ("alle otto di stasera apri Spotify", SpokenClock(hour: 8, part: .evening), "apri spotify"),
        ("tomorrow at nine open Spotify", SpokenClock(hour: 9, isTomorrow: true), "open spotify"), ("tonight at eight lower the volume", SpokenClock(hour: 8, part: .evening), "lower the volume"),
        ("open Spotify tomorrow at nine", SpokenClock(hour: 9, isTomorrow: true), "open spotify"), ("open Spotify at nine tomorrow morning", SpokenClock(hour: 9, part: .morning, isTomorrow: true), "open spotify"),
    ])
    func acts(_ said: String, _ clock: SpokenClock, _ order: String) {
        #expect(PlainAlert(said) == PlainAlert(wait: .at(clock), purpose: .act))
        #expect(AlertPhrases.isForLater(said) && AlertPhrases.order(in: said) == order)
    }

    @Test("A later day, or no hour: asked for, but the planner's to settle", arguments: [
        "lunedì alle nove apri Spotify", "dopodomani alle nove apri Spotify", "apri Spotify lunedì alle nove", "domani apri Spotify", "stasera metti in pausa la musica", "ricordami domani di chiamare Anna", "ricordami lunedì alle 9 di chiamare Anna",
        "più tardi apri Spotify", "on Monday at nine open Spotify", "tomorrow open Spotify", "remind me tomorrow to call Anna", "open Spotify on Monday at nine", "the day after tomorrow at nine open Spotify",
    ])
    func planner(_ said: String) { #expect(AlertPhrases.asks(said) && PlainAlert(said) == nil) }

    @Test("A day alone asks for nothing", arguments: ["domani andiamo al mare", "crea un evento domani alle 9", "domani crea un evento alle 15", "che tempo fa domani?", "cerca il meteo di domani", "oggi apri Spotify", "what's the weather tomorrow", "scrivi ci vediamo domani alle nove"])
    func nothing(_ said: String) { #expect(!AlertPhrases.asks(said) && PlainAlert(said) == nil) }

    @Test("Whether the hour asked for is tomorrow's", arguments: [
        ("domani alle nove apri Spotify", true), ("ricordami domani alle 23 di chiamare Anna", true), ("ricordami domani di chiamare Anna", true), ("avvisami alle nove di domani", true), ("ricordami la riunione di domani alle nove", true),
        ("apri Spotify domani alle nove", true), ("tomorrow at nine open Spotify", true), ("remind me at nine tomorrow to call Anna", true), ("remind me tomorrow to call Anna", true),
        ("alle otto ricordami la riunione di domani", false), ("ricordami alle otto di preparare la riunione di domani", false), ("ricordami alle otto la riunione di domani alle nove", false), ("alle nove apri Spotify", false), ("stasera alle 8 apri Spotify", false),
        ("remind me at eight to prepare tomorrow's meeting", false),
    ])
    func tomorrow(_ said: String, _ expected: Bool) { #expect(AlertPhrases.isForTomorrow(said) == expected) }
}
