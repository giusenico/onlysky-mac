// Alerts whose words leave no doubt: timers, reminders, and the few things the Mac can tell by itself. Set with no model; whatever is not surely
// one of them is nil, and goes to the planner.
import Foundation
import Testing
@testable import OnlySkyCore

@Suite("Alerts that need no model")
struct PlainAlertTests {
    private static let ten = PlainAlert.Wait.after(seconds: 600)

    @Test("Timers", arguments: [
        ("timer di dieci minuti", 600, nil), ("Timer dieci minuti", 600, nil), ("OnlySky, metti un timer di dieci minuti", 600, nil), ("mettimi un timer da 5 minuti per favore", 300, nil),
        ("fai partire un timer di un'ora e mezza", 5_400, nil), ("imposta un timer per 90 secondi", 90, nil), ("avvia un timer di mezz'ora", 1_800, nil), ("puoi mettere un timer di venticinque minuti?", 1_500, nil),
        ("timer di 10 minuti per la pasta", 600, "per la pasta"), ("Conto alla rovescia di due minuti e mezzo", 150, nil), ("un timer di tre quarti d'ora", 2_700, nil),
        ("set a timer for ten minutes", 600, nil), ("Set a ten-minute timer, please", 600, nil), ("start a 90 second timer", 90, nil), ("timer for an hour and a half", 5_400, nil),
        ("can you set a timer for twenty five minutes?", 1_500, nil), ("set a timer for ten minutes for the pasta", 600, "for the pasta"), ("a timer for half an hour", 1_800, nil), ("countdown of two and a half minutes", 150, nil),
        ("give me a timer for one hour and ten minutes", 4_200, nil),
    ])
    func timers(_ said: String, _ seconds: Int, _ label: String?) {
        #expect(PlainAlert(said) == PlainAlert(wait: .after(seconds: seconds), purpose: .timer(seconds: seconds, label: label)))
    }

    @Test("Reminders, with the words as they were said", arguments: [
        ("fra un quarto d'ora ricordami di chiamare Anna", 900, "chiamare Anna"), ("Ricordami di chiamare Anna fra un quarto d'ora.", 900, "chiamare Anna"), ("ricordami fra un'ora che devo uscire", 3_600, "devo uscire"),
        ("fra dieci minuti ricordami la pasta", 600, "la pasta"), ("tra due ore ricordami della riunione con Marco", 7_200, "la riunione con Marco"), ("puoi ricordarmi tra 20 minuti dell'appuntamento?", 1_200, "l'appuntamento"),
        ("remind me in half an hour to call Anna", 1_800, "call Anna"), ("Remind me to call Anna in half an hour", 1_800, "call Anna"), ("in ten minutes remind me about the pasta", 600, "the pasta"),
        ("can you remind me in an hour that I have to leave?", 3_600, "I have to leave"), ("remind me in a minute to breathe", 60, "breathe"),
    ])
    func reminders(_ said: String, _ seconds: Int, _ what: String) {
        #expect(PlainAlert(said) == PlainAlert(wait: .after(seconds: seconds), purpose: .reminder(what)))
    }

    @Test("Told after a while, or at a time", arguments: [
        ("avvisami fra dieci minuti", ten, PlainAlert.Purpose.tell), ("tra mezz'ora avvisami", .after(seconds: 1_800), .tell), ("let me know in ten minutes", ten, .tell),
        ("svegliami fra venti minuti", .after(seconds: 1_200), .wake), ("wake me up in 20 minutes", .after(seconds: 1_200), .wake),
        ("svegliami alle sette", .at(SpokenClock(hour: 7)), .wake), ("Svegliami domani mattina alle 7:30", .at(SpokenClock(hour: 7, minute: 30, part: .morning, isTomorrow: true)), .wake),
        ("alle sette e mezza svegliami", .at(SpokenClock(hour: 7, minute: 30)), .wake), ("wake me up at half past seven", .at(SpokenClock(hour: 7, minute: 30)), .wake),
        ("wake me at 6 a.m.", .at(SpokenClock(hour: 6, part: .morning)), .wake), ("avvisami alle 17:30", .at(SpokenClock(hour: 17, minute: 30)), .tell),
        ("alle cinque ricordami di chiamare Marta", .at(SpokenClock(hour: 5)), .reminder("chiamare Marta")), ("ricordami di chiamare Marta alle 5", .at(SpokenClock(hour: 5)), .reminder("chiamare Marta")),
        ("ricordami alle otto di sera di buttare la spazzatura", .at(SpokenClock(hour: 8, part: .evening)), .reminder("buttare la spazzatura")),
        ("stasera alle nove ricordami le medicine", .at(SpokenClock(hour: 9, part: .evening)), .reminder("le medicine")), ("a mezzogiorno ricordami il pranzo", .at(SpokenClock(hour: 12, part: .afternoon)), .reminder("il pranzo")),
        ("remind me to call Marta at quarter to five", .at(SpokenClock(hour: 4, minute: 45)), .reminder("call Marta")), ("tomorrow at 9 remind me to buy milk", .at(SpokenClock(hour: 9, isTomorrow: true)), .reminder("buy milk")),
        ("remind me at 7 pm to call mom", .at(SpokenClock(hour: 7, part: .afternoon)), .reminder("call mom")),
    ])
    func times(_ said: String, _ wait: PlainAlert.Wait, _ purpose: PlainAlert.Purpose) {
        #expect(PlainAlert(said) == PlainAlert(wait: wait, purpose: purpose))
    }

    @Test("What the Mac can tell by itself", arguments: [
        ("quando finisce il download avvisami", PlainAlert.Wait.downloadFinishes, PlainAlert.Purpose.tell), ("Avvisami quando il download è finito", .downloadFinishes, .tell), ("appena ha finito di scaricare dimmelo", .downloadFinishes, .tell),
        ("when the download finishes let me know", .downloadFinishes, .tell), ("let me know once the download is done", .downloadFinishes, .tell), ("quando finisce il download apri Safari", .downloadFinishes, .act),
        ("avvisami quando si chiude Mail", .appQuits("Mail"), .tell), ("quando Mail si chiude avvisami", .appQuits("Mail"), .tell), ("tell me when Final Cut Pro quits", .appQuits("Final Cut Pro"), .tell),
        ("quando si apre Zoom abbassa il volume", .appOpens("Zoom"), .act), ("when Zoom opens let me know", .appOpens("Zoom"), .tell),
        ("quando batto le mani metti in pausa la musica", .sound(.clap), .act), ("metti in pausa la musica quando batto le mani", .sound(.clap), .act), ("when I clap pause the music", .sound(.clap), .act),
        ("se suona il campanello dimmelo", .sound(.doorbell), .tell), ("tell me when the doorbell rings", .sound(.doorbell), .tell), ("avvisami se bussano", .sound(.knock), .tell),
        ("quando il bambino piange avvisami", .sound(.babyCrying), .tell), ("let me know if the baby cries", .sound(.babyCrying), .tell), ("quando squilla il telefono abbassa il volume", .sound(.phone), .act),
        ("fra dieci minuti apri Zoom", ten, .act), ("spegni la musica tra dieci minuti", ten, .act), ("in ten minutes open Zoom", ten, .act), ("stop the music in ten minutes", ten, .act), ("alle cinque apri Zoom", .at(SpokenClock(hour: 5)), .act),
        ("Apri Zoom alle cinque", .at(SpokenClock(hour: 5)), .act), ("alza il volume fra dieci minuti", ten, .act), ("pause the music in ten minutes", ten, .act), ("open Zoom at five", .at(SpokenClock(hour: 5)), .act), ("fra dieci minuti scrivi ciao", ten, .act),
        ("quando si chiude Mail ricordami di uscire", .appQuits("Mail"), .reminder("uscire")),
    ])
    func checks(_ said: String, _ wait: PlainAlert.Wait, _ purpose: PlainAlert.Purpose) {
        #expect(PlainAlert(said) == PlainAlert(wait: wait, purpose: purpose))
    }

    @Test("«Ogni volta che…» opens what is waited for like «quando»", arguments: [
        ("ogni volta che si chiude Mail avvisami", PlainAlert(wait: .appQuits("Mail"), purpose: .tell)), ("avvisami ogni volta che finisce il download", PlainAlert(wait: .downloadFinishes, purpose: .tell)),
        ("ogni volta che batto le mani metti in pausa la musica", PlainAlert(wait: .sound(.clap), purpose: .act)), ("tutte le volte che suona il campanello abbassa il volume", PlainAlert(wait: .sound(.doorbell), purpose: .act)),
        ("every time I clap pause the music", PlainAlert(wait: .sound(.clap), purpose: .act)), ("let me know whenever the doorbell rings", PlainAlert(wait: .sound(.doorbell), purpose: .tell)),
    ])
    func everyTime(_ said: String, _ alert: PlainAlert) { #expect(PlainAlert(said) == alert && AlertPhrases.repeats(said)) }

    @Test("Whether the owner said «ogni volta»", arguments: [
        ("avvisami ogni volta che risponde Marco", true), ("quando compare un errore avvisami, ogni volta", true), ("tell me whenever Marco answers", true), ("avvisami quando risponde Marco", false),
        ("quando finisce la build scrivi a Marco che ogni volta è lenta", false), ("ogni volta è la stessa storia", false),
    ])
    func saysEveryTime(_ said: String, _ repeats: Bool) { #expect(AlertPhrases.repeats(said) == repeats) }

    @Test("In any doubt, it is for who can read", arguments: [
        "", "timer", "apri il timer", "metti un timer", "timer di qualche minuto", "timer di dieci minuti e poi apri Safari", "un timer alle sette", "apri Safari", "quanto dura il timer di dieci minuti del forno?",
        "ricordami di chiamare Anna", "ricordami di chiamare Anna domani", "ricordami lunedì alle 9 di chiamare Anna", "ricordami di chiamare Anna quando arrivo", "ricordami cosa ho fatto alle 9",
        "fra poco avvisami", "fra dieci minuti ricordami di uscire e apri Zoom", "fra dieci minuti ricordami di uscire quando piove", "fra tre giorni avvisami", "ricordami fra dieci minuti cosa dovevo fare",
        "quando finisce la build avvisami", "quando finisce il download del film avvisami", "quando finiscono i download avvisami", "quando finisce il download avvisami e apri Safari", "quando finisce il download non aprire Safari",
        "avvisami quando risponde Marco", "quando si apre", "quando batto le mani due volte apri Safari", "avvisami quando finisce", "quando finisce il campionato?", "svegliami", "svegliami quando arriva Marco",
        "scrivi a Marco avvisami fra dieci minuti", "scrivi «timer di dieci minuti»", "crea un evento domani alle 15", "prenota un tavolo alle 8", "metti la sveglia alle sette", "alle cinque ho il dentista",
        "set a timer", "timer for a few minutes", "remind me to call Anna", "remind me on Monday at 9 to call Anna", "when the build is done let me know", "remind me what I did in ten minutes", "book a table at 8", "open the timer",
        "when I was at the door I clapped", "ten minutes", "dieci minuti",
        // The time is part of what is asked now, or may be.
        "scrivi ci vediamo alle nove", "scrivi che arrivo fra dieci minuti", "type I'll be back in ten minutes", "write see you at nine", "cerca un ristorante aperto alle nove", "cerca cosa danno in tv alle nove", "leggi la mail arrivata alle nove",
        "mostrami le foto di ieri alle nove", "apri la mail di ieri alle nove", "traduci ci vediamo alle nove", "aggiungi pranzo con Anna alle nove", "imposta l'ora alle nove", "find a restaurant open at nine", "translate see you at nine",
        "add lunch with Anna at noon", "set the alarm at seven", "search flights at nine",
    ])
    func doubts(_ said: String) { #expect(PlainAlert(said) == nil) }

    @Test("«Quanto manca?», «ferma il timer», «annulla la sveglia»", arguments: [
        ("quanto manca?", TimerCommand.howLong), ("Quanto manca al timer?", .howLong), ("quanto tempo resta?", .howLong), ("OnlySky, a che punto è il timer?", .howLong),
        ("how long is left on the timer?", .howLong), ("how much time is left?", .howLong), ("how much longer?", .howLong),
        ("ferma il timer", .remove(.timer, nil)), ("annulla il timer", .remove(.timer, nil)), ("togli il timer della pasta", .remove(.timer, "della pasta")), ("ferma tutti i timer", .removeAll(.timer)),
        ("annulla la sveglia", .remove(.wake, nil)), ("togli il promemoria", .remove(.reminder, nil)), ("cancella i promemoria", .removeAll(.reminder)),
        ("stop the timer", .remove(.timer, nil)), ("cancel the ten minute timer", .remove(.timer, "ten minute")), ("cancel all timers", .removeAll(.timer)), ("turn off the alarm", .remove(.wake, nil)), ("cancel the reminder", .remove(.reminder, nil)),
    ])
    func commands(_ said: String, _ command: TimerCommand) { #expect(TimerCommand(said) == command) }

    @Test("A first word that may be about one of them, still being said")
    func opening() {
        for word in ["annulla", "Annulla", "OnlySky, annulla", "cancel"] { #expect(TimerCommand.mayOpen(word, hasTimer: false), "\(word)") }
        for word in ["ferma", "stop"] { #expect(TimerCommand.mayOpen(word, hasTimer: true) && !TimerCommand.mayOpen(word, hasTimer: false), "\(word)") }
        for word in ["basta", "fermati", "stop stop", "ferma tutto", "annulla tutto", ""] { #expect(!TimerCommand.mayOpen(word, hasTimer: true), "\(word)") }
    }

    @Test("Anything else is not about them", arguments: [
        "", "timer", "quanto manca a Natale?", "quanto manca alla fine del film?", "quanto costa?", "ferma", "annulla", "annulla la riunione", "ferma il timer e apri Safari", "apri il timer", "how long is the film?", "stop", "stop the music",
    ])
    func notCommands(_ said: String) { #expect(TimerCommand(said) == nil) }
}

@Suite("Times, said in words")
struct SpokenTimeTests {
    @Test("How long", arguments: [
        ("dieci minuti", 600), ("un minuto", 60), ("mezz'ora", 1_800), ("mezzora", 1_800), ("una mezz'ora", 1_800), ("un'ora", 3_600), ("un'ora e mezza", 5_400), ("un'ora e un quarto", 4_500), ("un'ora e dieci", 4_200), ("due ore e venti minuti", 8_400),
        ("un quarto d'ora", 900), ("tre quarti d'ora", 2_700), ("un paio d'ore", 7_200), ("un paio di minuti", 120), ("quarantacinque secondi", 45), ("trentuno minuti", 1_860), ("un minuto e mezzo", 90), ("due minuti e trenta secondi", 150),
        ("ten minutes", 600), ("half an hour", 1_800), ("a quarter of an hour", 900), ("an hour and a half", 5_400), ("one and a half hours", 5_400), ("an hour and ten minutes", 4_200), ("forty five minutes", 2_700), ("a couple of hours", 7_200), ("2 min", 120),
    ])
    func durations(_ said: String, _ seconds: Int) {
        let words = TextNormalizer.words(said)
        let read = SpokenTime.duration(words[...])
        #expect(read?.seconds == seconds && read?.count == words.count)
    }

    @Test("No time at all", arguments: ["poco", "qualche minuto", "tre giorni", "a few minutes", "cento ore", "zero minuti", "minuti", "due"])
    func notDurations(_ said: String) {
        let words = TextNormalizer.words(said)
        #expect(SpokenTime.duration(words[...])?.count != words.count)
    }

    @Test("The hour that comes next: of the two a bare one may mean, the nearest; to wake up, the morning's", arguments: [
        // Now: a Wednesday, 10:15.
        (SpokenClock(hour: 7), false, "3 19:00"), (SpokenClock(hour: 7), true, "4 07:00"), (SpokenClock(hour: 11), false, "3 11:00"), (SpokenClock(hour: 10), false, "3 22:00"), (SpokenClock(hour: 17, minute: 30), false, "3 17:30"),
        (SpokenClock(hour: 9, part: .evening), false, "3 21:00"), (SpokenClock(hour: 9, isTomorrow: true), false, "4 09:00"), (SpokenClock(hour: 3, isTomorrow: true), false, "4 15:00"), (SpokenClock(hour: 6, isTomorrow: true), true, "4 06:00"),
        (SpokenClock(hour: 12), false, "3 12:00"), (SpokenClock(hour: 0), false, "4 00:00"), (SpokenClock(hour: 2), true, "3 14:00"), (SpokenClock(hour: 8, part: .morning), false, "4 08:00"),
    ])
    func next(_ clock: SpokenClock, _ wakes: Bool, _ expected: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 3, hour: 10, minute: 15)))
        let parts = calendar.dateComponents([.day, .hour, .minute], from: try #require(clock.next(after: now, wakes: wakes, calendar: calendar)))
        #expect("\(parts.day!) \(String(format: "%02d:%02d", parts.hour!, parts.minute!))" == expected)
    }
}
