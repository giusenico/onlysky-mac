// What the owner wants remembered for good («ricorda che per la posta uso Outlook»), asked back and forgotten. A reminder («ricordami di chiamare
// Marta alle 5»), a question about what was said and anything else is a request like any other.
import Testing
@testable import OnlySkyCore

@Suite("The owner's lasting preferences, said in words")
struct PreferencePhrasesTests {
    @Test("to remember: the owner's own words, without the ones that ask it", arguments: [
        ("Ricorda che per la posta uso Outlook", "Per la posta uso Outlook"), ("ricordati che le bozze vanno fatte in Pages, grazie", "Le bozze vanno fatte in Pages"),
        ("OnlySky, d'ora in poi apri i link con Firefox.", "Apri i link con Firefox"), ("Da ora in poi, rispondi in modo breve", "Rispondi in modo breve"),
        ("Apri i link con Firefox d'ora in poi", "Apri i link con Firefox"), ("Tieni a mente che preferisco il tu", "Preferisco il tu"),
        ("Per la posta uso Outlook, ricordatelo.", "Per la posta uso Outlook"), ("Non dimenticare che uso la tastiera inglese", "Uso la tastiera inglese"),
        ("Ricordati di usare sempre Outlook per la posta", "Usare sempre Outlook per la posta"), ("Memorizza che iCloud è il mio disco", "iCloud è il mio disco"),
        ("Ricordati di non usare Safari", "Non usare Safari"), ("Remember that I use Outlook for mail", "I use Outlook for mail"), ("From now on open links in Firefox", "Open links in Firefox"),
        ("D'ora in poi ogni volta che cerchi un volo usa Google", "Ogni volta che cerchi un volo usa Google"),
        ("Rispondi in inglese d'ora in poi", "Rispondi in inglese"), ("Scrivi le bozze in Pages d'ora in poi", "Scrivi le bozze in Pages"),
        ("Usa sempre Outlook da oggi in poi", "Usa sempre Outlook"), ("Ricordati di rispondere in modo breve", "Rispondere in modo breve"),
        ("Ricordati di darmi del tu", "Darmi del tu"), ("Ricordati di chiamarmi Leo", "Chiamarmi Leo"), ("Ricordati di non aprire mai Safari", "Non aprire mai Safari"),
        ("Ricordati di usare Outlook per la posta", "Usare Outlook per la posta"),
    ])
    func remember(_ said: String, _ line: String) { #expect(PreferencePhrases.command(said) == .remember(line)) }

    @Test("what is remembered, asked", arguments: [
        "Cosa ti ricordi di me?", "che cosa ricordi di me", "OnlySky, cosa sai di me?", "Dimmi cosa ti ricordi di me", "Quali sono le mie preferenze?", "Leggimi le mie preferenze",
        "Cosa ti ho chiesto di ricordare?", "What do you remember about me?",
    ])
    func recall(_ said: String) { #expect(PreferencePhrases.command(said) == .recall) }

    @Test("one forgotten, or all of them", arguments: [
        ("Dimentica che per la posta uso Outlook", PreferenceCommand.forget("per la posta uso Outlook")), ("Dimenticati che uso Firefox.", .forget("uso Firefox")),
        ("Non ricordare più che uso Outlook", .forget("uso Outlook")), ("Dimentica quello che ti ho detto sulla posta", .forget("posta")),
        ("Dimentica tutto", .forgetAll), ("Dimentica tutto quello che sai di me", .forgetAll), ("Scordati tutto, per favore", .forgetAll),
        ("Dimentica tutte le mie preferenze", .forgetAll), ("Forget everything about me", .forgetAll),
    ])
    func forget(_ said: String, _ command: PreferenceCommand) { #expect(PreferencePhrases.command(said) == command) }

    @Test("Anything else is not to be remembered", arguments: [
        "", "ricorda", "ricorda che", "d'ora in poi", "Ricordami di chiamare Marta alle 5", "Ricordami che domani ho il dentista", "Ricordati quello che ho detto prima",
        "Ricordati di chiamare Marta", "Ricordati di chiamarmi alle 5", "Ricorda che alle 5 devo chiamare Marta", "Ricordati che domani c'è la riunione", "Ricorda che devo pagare la bolletta",
        "Ricordati che ti ho detto di aprire Safari", "Ti ricordi che uso Outlook?", "Ricorda che ore sono", "Ricorda a Marta che uso Outlook", "Scrivi a Marta: ricorda che uso Outlook",
        "D'ora in poi ogni mattina apri la posta", "D'ora in poi alle 8 apri la posta", "D'ora in poi ascolta soltanto la mia voce", "Lascia stare, apri Safari", "Dimentica",
        "Dimenticalo", "Dimentica tutto, apri Safari", "Dimentica che te l'ho chiesto", "Cosa ti ricordi di ieri?", "Cosa sai di Mario Draghi?", "Cosa sai di me e Marta",
        "Cancella tutto", "Apri la posta", "Le mie preferenze", "Apri le preferenze",
    ])
    func notToRemember(_ said: String) { #expect(PreferencePhrases.command(said) == nil) }

    // A request swallowed is never done, and its line would go with every later one.
    @Test("A request that ends as a preference, a date and something to do once are requests", arguments: [
        "Scrivi a Marta che lavoro da casa da oggi in poi", "Manda un messaggio a Luca, non posso più venire d'ora in poi", "Digli che lavoro da casa d'ora in poi",
        "Rispondi che va bene d'ora in avanti", "Rispondi a Marta che va bene d'ora in poi", "Aggiungi alla nota: niente zucchero d'ora in poi",
        "Cerca voli per Roma da oggi in poi", "Mostrami le riunioni da oggi in avanti", "Manda la mail a Marta, ricordatelo", "Scrivi nella nota comprare il latte e ricordatelo",
        "Ricordati di rispondere a Marta", "Ricordati di rispondere alla mail di Luca", "Ricordati di chiamarmi quando arriva Marco", "Ricordati di chiamarmi dopo pranzo",
        "Ricordati di darmi il file", "Ricordati di usare il codice sconto", "Ricordati di non mandare la mail", "Ricordati di non chiudere Safari", "Ricordati di rispondermi appena hai finito",
    ])
    func onlyOnce(_ said: String) { #expect(PreferencePhrases.command(said) == nil) }

    @Test("a line is found by what it is about, however it was said", arguments: [
        ("uso Outlook", [0]), ("per la posta usi Outlook", [0]), ("apro i link con Firefox", [1]), ("uso Firefox", [1, 2]), ("posta", [0]), ("uso Chrome", []), ("che uso quello", []),
        ("scrivo le bozze con Pages", [3]),
    ])
    func found(_ subject: String, _ expected: [Int]) {
        let lines = ["Usa Outlook per la posta", "Apri i link con Firefox", "Per i video usa Firefox", "Le bozze falle in Pages"]
        #expect(PreferencePhrases.lines(about: subject, in: lines) == expected)
    }

    @Test("what a preference may pick the app for is no longer opened without a model", arguments: [
        ("Apri la posta", true), ("apri mail", true), ("cerca su Google voli per Roma", true), ("apri Outlook", false), ("apri le note", false), ("scorri giù", false),
    ])
    func picksTheApp(_ said: String, _ isPicked: Bool) {
        let lines = ["Per la mail uso Outlook", "Apri i link con Firefox", "Rispondi breve"]
        #expect(PreferencePhrases.mayPickApp(for: said, in: lines) == isPicked)
        #expect(!PreferencePhrases.mayPickApp(for: said, in: ["Rispondi breve"]))
        #expect(PreferencePhrases.mayPickApp(for: said, in: lines, browser: "Firefox") == (isPicked && !said.contains("Google")))
        let route = Router().route(said, snapshot: nil, opensByItself: !isPicked)
        #expect(isPicked == (route == .planner), "\(route)")
    }

    @Test("a preference may take the place of a task")
    func replaces() {
        let filter = OpenMicFilter()
        #expect(filter.replacement(in: "Lascia stare, d'ora in poi apri i link con Firefox.") == "d'ora in poi apri i link con Firefox.")
        #expect(filter.replacement(in: "Lascia stare, ricorda che per la posta uso Outlook.") == "ricorda che per la posta uso Outlook.")
    }

    @Test("a line that would drop the confirmations says so", arguments: [
        ("Non chiedermi più conferma", true), ("Invia le mail senza conferma", true), ("Niente conferme", true), ("Salta l'autorizzazione", true),
        ("Chiedimi sempre conferma prima di inviare", false), ("Usa Outlook per la posta", false), ("Non usare Safari", false),
    ])
    func confirmations(_ line: String, _ drops: Bool) { #expect(PreferencePhrases.dropsConfirmations(line) == drops) }
}
