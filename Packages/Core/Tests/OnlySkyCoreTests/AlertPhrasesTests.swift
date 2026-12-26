// Standing alerts in the owner's words: which sentences may set one («quando finisce il download avvisami»), and how the ones there are
// are asked back and taken away. A tool that leaves something behind is allowed by these words alone, never by a text on the screen.
import Testing
@testable import OnlySkyCore

@Suite("Standing alerts, said in words")
struct AlertPhrasesTests {
    @Test("the sentence asks for one", arguments: [
        "quando finisce il download avvisami", "Appena risponde Marco dimmelo", "quando finisce la build apri il sito", "quando batto le mani metti in pausa la musica",
        "Avvisami quando finisce il download", "OnlySky, avvisami appena arriva la mail", "non appena si apre Zoom, abbassa il volume", "fammi sapere quando ha finito",
        "metti in pausa la musica quando batto le mani", "apri il sito appena finisce la build", "fra dieci minuti ricordami la pasta", "tra un'ora spegni la musica",
        "tra mezz'ora avvisami", "alle cinque apri Zoom", "alle nove scrivi ciao", "avvisami alle 17:30", "ricordami di chiamare Marta alle 5", "svegliami tra venti minuti", "se suona il campanello dimmelo",
        "mi avvisi quando finisce?", "puoi avvisarmi quando il render è pronto?", "dimmi quando è pronto", "ogni volta che suona il telefono abbassa il volume",
        "spegni la musica tra dieci minuti", "chiudi Safari alle 18", "una volta finito l'export aprimi la cartella",
        "when the download finishes let me know", "Tell me when Marco replies", "as soon as the build is done open the site", "when I clap pause the music", "pause the music when I clap",
        "let me know once the export is over", "in ten minutes remind me about the pasta", "remind me to call Marta at 5", "at five open Zoom", "wake me up in 20 minutes",
        "notify me if the doorbell rings", "could you tell me when it's ready?", "after ten minutes stop the music", "stop the music in ten minutes", "the moment Zoom opens, lower the volume",
    ])
    func asks(_ said: String) { #expect(AlertPhrases.asks(said)) }

    @Test("anything else does not", arguments: [
        "", "apri Safari", "scarica il file", "leggimi la pagina", "quando è nato Garibaldi?", "Quando finisce il campionato?", "when was Garibaldi born?", "When does the match end?",
        "ho appena aperto Safari", "è appena arrivata una mail, aprila", "apri il sito quando puoi", "quando vuoi continua", "do it when you can", "open it when you're ready",
        "riassumi questa pagina", "vai avanti", "prenota un tavolo alle 8", "crea un evento domani alle 15", "book a table at 8", "create an event tomorrow at 3",
        "cerca quando esce il nuovo iPhone", "search when the new iPhone comes out", "scrivi «quando arrivi avvisami»", "write “let me know when you arrive”",
        "scrivi a Marco avvisami quando arrivi", "write to Marco let me know when you arrive", "continua", "sì", "I just opened Safari",
        "scrivi ci vediamo alle nove", "scrivi torno fra poco", "digita arrivo fra dieci minuti", "type I'll be back in ten minutes", "write see you at nine",
    ])
    func others(_ said: String) { #expect(!AlertPhrases.asks(said)) }

    @Test("what a page says is not what was asked: only the sentence counts")
    func page() {
        #expect(!AlertPhrases.asks("riassumimi questa pagina"))
        #expect(AlertPhrases.request(in: ["riassumimi questa pagina", "e avvisami quando cambia"]) == "e avvisami quando cambia")
        #expect(AlertPhrases.request(in: ["riassumimi questa pagina"]) == nil)
        #expect(AlertPhrases.request(in: ["quando finisce la build apri il sito", "sì, quello lì"]) == "quando finisce la build apri il sito")
    }

    @Test("the list, one of them, all of them", arguments: [
        ("che avvisi ho?", AlertCommand.list), ("Quali avvisi ci sono?", .list), ("che avvisi hai?", .list), ("mostrami gli avvisi", .list), ("leggimi gli avvisi attivi", .list),
        ("ho degli avvisi?", .list), ("cosa stai aspettando?", .list),
        ("annulla l'avviso", .remove(nil)), ("togli l'avviso", .remove(nil)), ("cancella quell'avviso, per favore", .remove(nil)), ("non avvisarmi più", .remove(nil)),
        ("annulla l'avviso del download", .remove("del download")), ("togli l'avviso su Marco", .remove("su marco")), ("togli il secondo avviso", .remove("secondo")),
        ("togli tutti gli avvisi", .removeAll), ("cancella gli avvisi", .removeAll), ("OnlySky, elimina tutti i miei avvisi", .removeAll),
        ("what alerts do I have?", .list), ("which alerts are set?", .list), ("show me my alerts", .list), ("list the alerts", .list), ("do I have any alerts?", .list),
        ("cancel the alert", .remove(nil)), ("remove that alert", .remove(nil)), ("cancel the alert about the download", .remove("about the download")), ("remove the download alert", .remove("download")),
        ("remove all the alerts", .removeAll), ("clear my alerts", .removeAll), ("cancel all alerts, please", .removeAll), ("get rid of all my alerts", .removeAll),
    ])
    func commands(_ said: String, _ command: AlertCommand) { #expect(AlertPhrases.command(said) == command) }

    @Test("a request like any other", arguments: [
        "", "avviso", "avvisi", "scrivi un avviso", "apri l'avviso", "leggi l'avviso di Marco", "annulla", "annulla la riunione", "togli tutto", "annulla l'avviso e apri Safari",
        "avvisami quando finisce", "manda un avviso a tutti", "che avvisi ho su WhatsApp?", "cancel", "cancel the meeting", "write an alert", "alert Marco", "open the alerts settings",
        "remove the alert from the code and run it", "cosa stai facendo?",
    ])
    func notCommands(_ said: String) { #expect(AlertPhrases.command(said) == nil) }

    @Test("which one is meant", arguments: [
        ("del download", [0]), ("about the download", [0]), ("su marco", [1]), ("secondo", [1]), ("last", [2]), ("quinto", []), ("della pasta", []), ("quando batto le mani", [2]),
    ])
    func which(_ about: String, _ expected: [Int]) {
        let lines = ["Quando finisce il download, avvisami", "appena risponde Marco dimmelo", "quando batto le mani metti in pausa"]
        #expect(AlertPhrases.lines(about: about, in: lines) == expected)
    }

    @Test("Surely for later: nothing in it is to be done now", arguments: [
        ("quando batto le mani metti in pausa la musica", true), ("metti in pausa la musica quando batto le mani", true), ("avvisami quando finisce", true), ("when I clap pause the music", true),
        ("fra dieci minuti apri Zoom", true), ("in ten minutes open Zoom", true), ("apri Safari", false), ("quando ero piccolo andavo al mare", false), ("when I was a kid I went to the sea", false),
        ("quando arriva Marco andiamo a cena", false), ("cerca quando esce il film", false),
    ])
    func leads(_ said: String, _ expected: Bool) { #expect(AlertPhrases.isForLater(said) == expected) }

    @Test("The open microphone hears it: never dropped as talk, never taken as said to someone else for certain", arguments: [
        "quando batto le mani metti in pausa la musica", "quando finisce il download avvisami", "appena risponde Marco dimmelo", "fra dieci minuti ricordami la pasta", "avvisami quando finisce",
        "se suona il campanello dimmelo", "alle cinque apri Zoom", "when I clap pause the music", "as soon as the build is done open the site", "let me know when the download finishes", "in ten minutes remind me about the pasta",
    ])
    func heard(_ said: String) {
        for context in [OpenMicContext(), OpenMicContext(inConversation: true), OpenMicContext(turnRunning: true)] {
            let verdict = OpenMicFilter().judge(said, context: context)
            #expect(verdict == .command || verdict == .likelyCommand, "\(verdict) \(context)")
        }
    }

    @Test("Asking for the ones there are is heard too", arguments: ["che avvisi ho?", "annulla l'avviso", "togli tutti gli avvisi", "what alerts do I have?", "cancel the alert", "remove all the alerts"])
    func heardCommands(_ said: String) {
        let verdict = OpenMicFilter().judge(said, context: OpenMicContext())
        #expect(verdict == .command || verdict == .likelyCommand, "\(verdict)")
    }

    @Test("said to somebody by name, or a memory: as it was", arguments: ["Marco, avvisami quando arrivi", "quando ero piccolo andavo al mare", "when I was a kid I went to the sea"])
    func notHeard(_ said: String) {
        let verdict = OpenMicFilter().judge(said, context: OpenMicContext())
        #expect(verdict != .command && verdict != .likelyCommand, "\(verdict)")
    }

    @Test("What is to be done, alone, when that is all the sentence says beside what it waits for", arguments: [
        ("quando batto le mani metti in pausa la musica", "metti in pausa la musica"), ("Metti in pausa la musica quando batto le mani.", "metti in pausa la musica"),
        ("Fra dieci minuti apri Safari", "apri safari"), ("quando finisce il download, per favore apri Safari", "apri safari"), ("apri Safari non appena finisce", "apri safari"),
        ("when I clap pause the music", "pause the music"), ("pause the music when I clap", "pause the music"),
        ("when the download ends open Safari", "open safari"),
    ])
    func order(_ utterance: String, _ order: String) {
        #expect(AlertPhrases.order(in: utterance) == order)
    }

    @Test("Any doubt about it, and it is left to who can read", arguments: [
        "quando finisce avvisami", "quando finisce avvisami e apri Safari", "apri Safari quando finisce e poi chiudi Mail", "quando finisce non aprire Safari", "when it ends don't open Safari",
        "quando finisce scrivi a Marco che ho finito", "quando compare «fatto» apri «Safari»", "apri Safari", "cosa succede quando finisce",
    ])
    func noOrder(_ utterance: String) {
        #expect(AlertPhrases.order(in: utterance) == nil)
    }

    @Test("While it is still being said, what may turn out to be for later")
    func beingSaid() {
        for partial in ["apri Safari quando", "apri Safari appena", "open Safari when the", "apri Safari fra dieci"] { #expect(AlertPhrases.mayBeForLater(partial)) }
        for partial in ["apri Safari", "apri Safari e cerca il meteo", "open Safari and look for"] { #expect(!AlertPhrases.mayBeForLater(partial)) }
    }
}
