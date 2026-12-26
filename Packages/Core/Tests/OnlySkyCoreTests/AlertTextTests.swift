// A time in the text to write, or in what is looked for, is not when to do it: only a sentence that is surely for later may leave an order behind.
import Testing
@testable import OnlySkyCore

@Suite("A time that belongs to something else")
struct AlertTextTests {
    @Test("What is to be written asks for no alert, from the Mac or from the planner", arguments: [
        "scrivi arrivo alle otto", "scrivi ci vediamo alle 9", "digita arrivo tra dieci minuti", "scrivi ti chiamo tra un'ora", "scrivi la riunione comincia alle 9 e mezza", "scrivi ci vediamo quando arrivi", "scrivi torno appena finisco",
        "scrivi avvisami quando arrivi", "detta ci sentiamo alle cinque", "inserisci pranzo alle 13", "aggiungi dentista alle nove", "rispondi arrivo fra dieci minuti", "OnlySky, scrivi arrivo alle otto", "puoi scrivere arrivo alle otto?",
        "apri Note e scrivi arrivo alle otto", "adesso scrivi ci vediamo quando arrivi",
        "type I'll be there at eight", "type see you when you arrive", "write back in ten minutes", "enter lunch at one", "reply I'll be there at nine", "add dentist at nine", "please type I'll be there at eight", "open Notes and type I'll call at five",
    ])
    func text(_ said: String) {
        #expect(!AlertPhrases.asks(said) && !AlertPhrases.isForLater(said) && AlertPhrases.order(in: said) == nil && PlainAlert(said) == nil)
    }

    @Test("Unless the time, or what is waited for, comes first", arguments: [
        ("alle otto scrivi buongiorno", "scrivi buongiorno"), ("fra dieci minuti scrivi ci vediamo alle nove", "scrivi ci vediamo alle nove"), ("quando finisce il download scrivi ho finito", "scrivi ho finito"),
        ("at eight type good morning", "type good morning"), ("in ten minutes type see you at nine", "type see you at nine"),
    ])
    func timeFirst(_ said: String, _ order: String) {
        #expect(AlertPhrases.isForLater(said) && AlertPhrases.order(in: said) == order && PlainAlert(said)?.purpose == .act)
    }

    @Test("An hour that may be of the thing itself: never set by the Mac alone, the planner reads it", arguments: [
        "cerca treni alle otto", "apri il documento ordine del giorno alle nove", "mostrami i voli alle nove", "chiama Marco alle otto", "riassumi la pagina fra dieci minuti", "crea un evento tra un'ora", "in due minuti riassumi questa pagina",
        "search trains at eight", "show me the flights at nine", "call Marco at eight",
    ])
    func unsure(_ said: String) {
        #expect(AlertPhrases.asks(said) && !AlertPhrases.isForLater(said) && AlertPhrases.order(in: said) == nil && PlainAlert(said) == nil)
    }

    @Test("An hour that is the thing's own asks for nothing", arguments: ["metti un evento alle nove", "prenota un tavolo alle otto", "apri il documento «riunione alle nove»", "book a table at eight", "open the document “meeting at nine”"])
    func ofTheThing(_ said: String) { #expect(!AlertPhrases.asks(said) && PlainAlert(said) == nil) }

    @Test("What can have no hour of its own is surely for then", arguments: [
        ("spegni la musica tra dieci minuti", "spegni la musica"), ("chiudi Safari alle 18", "chiudi safari"), ("abbassa il volume alle otto", "abbassa il volume"), ("apri Zoom alle 18", "apri zoom"), ("chiudi tutto alle 6", "chiudi tutto"),
        ("stop the music in ten minutes", "stop the music"), ("open Zoom at five", "open zoom"), ("close Safari at six", "close safari"),
    ])
    func certain(_ said: String, _ order: String) { #expect(AlertPhrases.order(in: said) == order && PlainAlert(said)?.purpose == .act) }

    @Test("Nor is it in a reminder what somebody is to be told", arguments: [
        "ricordami di dire a Marco che arrivo alle otto", "ricordami di scrivere ad Anna di venire alle nove", "remind me to tell Marco that I'll be there at eight",
    ])
    func reported(_ said: String) { #expect(PlainAlert(said) == nil && AlertPhrases.asks(said)) }

    @Test("A message to be written at a time is a reminder like any other")
    func written() { #expect(PlainAlert("ricordami di scrivere a Marco alle otto")?.purpose == .reminder("scrivere a Marco")) }

    @Test("An hour said last is how long, not the «ora» of courtesy", arguments: [
        ("spegni la musica tra un'ora", 3_600, .act), ("chiudi Safari fra mezz'ora", 1_800, .act), ("svegliami tra un'ora", 3_600, .wake), ("avvisami fra un'ora", 3_600, .tell), ("ricordami di chiamare Anna fra un'ora", 3_600, .reminder("chiamare Anna")),
    ] as [(String, Int, AlertPurpose)])
    func anHour(_ said: String, _ seconds: Int, _ purpose: AlertPurpose) {
        #expect(PlainAlert(said) == PlainAlert(wait: .after(seconds: seconds), purpose: purpose) && AlertPhrases.isForLater(said))
    }
}
