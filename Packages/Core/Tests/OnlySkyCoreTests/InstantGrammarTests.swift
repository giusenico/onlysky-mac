import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private func key(_ modifiers: Set<Modifier>, _ key: String) -> [Action] { [.key(chord(modifiers, key))] }

@Suite("InstantGrammar — mandatory table")
struct InstantGrammarTableTests {
    @Test("dirty transcripts of scroll down", arguments: ["Scorri giù.", "scorri giu", "SCROLL DOWN"])
    func scrollDown(_ utterance: String) {
        #expect(grammar.match(utterance) == [.scroll(.down, amount: 3)])
    }

    @Test("open Safari", arguments: ["apri Safari", "open safari"])
    func openSafari(_ utterance: String) {
        #expect(grammar.match(utterance) == [.open(app: "Safari")])
    }

    @Test("new tab", arguments: ["nuova scheda", "new tab"])
    func newTab(_ utterance: String) {
        #expect(grammar.match(utterance) == key([.cmd], "t"))
    }

    @Test("type text")
    func typeText() {
        #expect(grammar.match("scrivi ciao a tutti") == [.type(element: nil, text: "ciao a tutti")])
        #expect(grammar.match("type hello") == [.type(element: nil, text: "hello")])
    }

    @Test("stop phrases", arguments: ["fermati", "stop", "basta"])
    func stop(_ utterance: String) {
        #expect(grammar.isStop(utterance))
    }

    @Test("out-of-grammar sentence")
    func outOfGrammar() {
        #expect(grammar.match("manda una mail a Luca") == nil)
    }
}

@Suite("InstantGrammar — coverage IT/EN")
struct InstantGrammarCoverageTests {
    static let coverageCases: [(String, [Action])] = [
        // scroll
        ("scorri su", [.scroll(.up, amount: 3)]),
        ("scroll up", [.scroll(.up, amount: 3)]),
        ("vai giù", [.scroll(.down, amount: 3)]),
        ("scendi", [.scroll(.down, amount: 3)]),
        ("scorri verso il basso", [.scroll(.down, amount: 3)]),
        ("scorri in giù", [.scroll(.down, amount: 3)]),
        ("scorri verso l'alto", [.scroll(.up, amount: 3)]),
        ("vai su", [.scroll(.up, amount: 3)]),
        ("sali", [.scroll(.up, amount: 3)]),
        ("go down", [.scroll(.down, amount: 3)]),
        ("scorri a destra", [.scroll(.right, amount: 3)]),
        ("scroll left", [.scroll(.left, amount: 3)]),
        ("pagina giù", [.key(chord([], "pagedown"))]),
        ("pagina su", [.key(chord([], "pageup"))]),
        ("page down", [.key(chord([], "pagedown"))]),
        ("page up", [.key(chord([], "pageup"))]),
        ("vai in cima", [.key(chord([.cmd], "up"))]),
        ("go to the bottom", [.key(chord([.cmd], "down"))]),
        // tabs and windows
        ("apri una nuova scheda", [.key(chord([.cmd], "t"))]),
        ("open a new tab", [.key(chord([.cmd], "t"))]),
        ("chiudi scheda", [.key(chord([.cmd], "w"))]),
        ("chiudi la scheda", [.key(chord([.cmd], "w"))]),
        ("close tab", [.key(chord([.cmd], "w"))]),
        ("riapri la scheda", [.key(chord([.cmd, .shift], "t"))]),
        ("riapri l'ultima scheda chiusa", [.key(chord([.cmd, .shift], "t"))]),
        ("reopen closed tab", [.key(chord([.cmd, .shift], "t"))]),
        ("scheda successiva", [.key(chord([.ctrl], "tab"))]),
        ("prossima scheda", [.key(chord([.ctrl], "tab"))]),
        ("next tab", [.key(chord([.ctrl], "tab"))]),
        ("scheda precedente", [.key(chord([.ctrl, .shift], "tab"))]),
        ("previous tab", [.key(chord([.ctrl, .shift], "tab"))]),
        ("nuova finestra", [.key(chord([.cmd], "n"))]),
        ("new window", [.key(chord([.cmd], "n"))]),
        // navigation
        ("indietro", [.key(chord([.cmd], "["))]),
        ("torna indietro", [.key(chord([.cmd], "["))]),
        ("go back", [.key(chord([.cmd], "["))]),
        ("vai avanti", [.key(chord([.cmd], "]"))]),
        ("go forward", [.key(chord([.cmd], "]"))]),
        ("ricarica", [.key(chord([.cmd], "r"))]),
        ("ricarica la pagina", [.key(chord([.cmd], "r"))]),
        ("aggiorna la pagina", [.key(chord([.cmd], "r"))]),
        ("reload", [.key(chord([.cmd], "r"))]),
        ("refresh the page", [.key(chord([.cmd], "r"))]),
        // editing
        ("copia", [.key(chord([.cmd], "c"))]),
        ("copy", [.key(chord([.cmd], "c"))]),
        ("incolla", [.key(chord([.cmd], "v"))]),
        ("paste", [.key(chord([.cmd], "v"))]),
        ("taglia", [.key(chord([.cmd], "x"))]),
        ("cut", [.key(chord([.cmd], "x"))]),
        ("annulla", [.key(chord([.cmd], "z"))]),
        ("undo", [.key(chord([.cmd], "z"))]),
        ("rifai", [.key(chord([.cmd, .shift], "z"))]),
        ("redo", [.key(chord([.cmd, .shift], "z"))]),
        ("salva", [.key(chord([.cmd], "s"))]),
        ("save", [.key(chord([.cmd], "s"))]),
        ("salva con nome", [.key(chord([.cmd, .shift], "s"))]),
        ("save as", [.key(chord([.cmd, .shift], "s"))]),
        ("seleziona tutto", [.key(chord([.cmd], "a"))]),
        ("select all", [.key(chord([.cmd], "a"))]),
        ("trova", [.key(chord([.cmd], "f"))]),
        ("cerca nella pagina", [.key(chord([.cmd], "f"))]),
        ("find", [.key(chord([.cmd], "f"))]),
        // view
        ("zoom avanti", [.key(chord([.cmd], "="))]),
        ("ingrandisci", [.key(chord([.cmd], "="))]),
        ("zoom in", [.key(chord([.cmd], "="))]),
        ("zoom indietro", [.key(chord([.cmd], "-"))]),
        ("rimpicciolisci", [.key(chord([.cmd], "-"))]),
        ("zoom out", [.key(chord([.cmd], "-"))]),
        ("schermo intero", [.key(chord([.ctrl, .cmd], "f"))]),
        ("a schermo intero", [.key(chord([.ctrl, .cmd], "f"))]),
        ("full screen", [.key(chord([.ctrl, .cmd], "f"))]),
        ("fullscreen", [.key(chord([.ctrl, .cmd], "f"))]),
        // keys
        ("premi invio", [.key(chord([], "return"))]),
        ("invio", [.key(chord([], "return"))]),
        ("press enter", [.key(chord([], "return"))]),
        ("press return", [.key(chord([], "return"))]),
        ("premi tab", [.key(chord([], "tab"))]),
        ("press tab", [.key(chord([], "tab"))]),
        ("premi esc", [.key(chord([], "escape"))]),
        ("premi escape", [.key(chord([], "escape"))]),
        ("press escape", [.key(chord([], "escape"))]),
        ("premi spazio", [.key(chord([], "space"))]),
        ("press space", [.key(chord([], "space"))]),
    ]

    @Test("every command family in Italian and English", arguments: coverageCases)
    func coverage(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected, "\(utterance)")
    }

    @Test("open-app verbs and app names", arguments: [
        ("avvia safari", "Safari"),
        ("lancia Safari", "Safari"),
        ("launch safari", "Safari"),
        ("passa a Safari", "Safari"),
        ("switch to safari", "Safari"),
        ("apri visual studio code", "Visual Studio Code"),
        ("Apri Safari.", "Safari"),
        ("apri safari per favore", "Safari"),
        ("apri la calcolatrice", "Calculator"),
        ("apri calcolatrice", "Calculator"),
        ("apri le note", "Notes"),
        ("apri impostazioni di sistema", "System Settings"),
        ("apri il terminale", "Terminal"),
        ("apri la mail", "Mail"),
        ("open google chrome", "Google Chrome"),
        ("apri Final Cut Pro", "Final Cut Pro"),
        ("apri iTerm", "iTerm"),
        ("apri 1Password", "1Password"),
    ])
    func openApp(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == [.open(app: app)], "\(utterance)")
    }

    @Test("open is refused when the object is not plainly an app", arguments: [
        "apri", "open", "apri il file budget", "apri la mail di Luca", "apri google.com", "apri safari e cerca pizza",
        "apri un nuovo documento", "open the document from yesterday", "apri la cartella delle foto",
        "apri una cosa che ho visto ieri sul sito della banca", "open new document",
    ])
    func openRefused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil, "\(utterance)")
    }

    @Test("a new window or tab in an app: the app comes to the front first", arguments: [
        ("apri una finestra in Safari", "Safari", "n"),
        ("Apri una nuova finestra su Chrome.", "Google Chrome", "n"),
        ("apri nuova finestra con il terminale", "Terminal", "n"),
        ("nuova finestra in Finder", "Finder", "n"),
        ("Apri una nuova scheda in Safari", "Safari", "t"),
        ("apri una nuova scheda su chrome per favore", "Google Chrome", "t"),
        ("per favore apri un nuovo tab in Arc", "Arc", "t"),
        ("nuova scheda in Safari", "Safari", "t"),
        ("nuova scheda su Brave Browser", "Brave Browser", "t"),
        ("open a new tab in Chrome", "Google Chrome", "t"),
        ("new tab in safari", "Safari", "t"),
        ("open a new window in Safari", "Safari", "n"),
        ("new window in the Finder", "Finder", "n"),
    ])
    func newInApp(_ utterance: String, _ app: String, _ key: String) {
        #expect(grammar.match(utterance) == [.open(app: app), .key(chord([.cmd], key))], "\(utterance)")
    }

    @Test("not a new window or tab in an app: more words, private windows, places on screen, websites", arguments: [
        "apri una nuova scheda in Safari e cerca il meteo", "nuova scheda in Safari, cerca voli", "nuova scheda in Safari con il meteo di domani",
        "apri una nuova scheda in", "nuova finestra su", "nuova scheda su google.com",
        "apri una nuova finestra privata in Safari", "nuova finestra in incognito", "nuova finestra in incognito su Chrome",
        "apri una finestra in modalità incognito", "apri una finestra in navigazione privata", "new window in private mode",
        "open a new incognito window in Chrome", "new tab in incognito", "apri una finestra in background", "nuova scheda in fondo",
        "nuova finestra in primo piano", "nuova finestra in alto a destra", "apri una nuova scheda su YouTube", "nuova scheda con Google",
        "open a new tab with Gmail",
    ])
    func newInAppRefused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil, "\(utterance)")
    }

    @Test("scroll amounts", arguments: [
        ("scorri giù di 5", Action.scroll(.down, amount: 5)),
        ("scorri giù 5", Action.scroll(.down, amount: 5)),
        ("scorri giù di cinque", Action.scroll(.down, amount: 5)),
        ("scorri su di due volte", Action.scroll(.up, amount: 2)),
        ("scroll down 10", Action.scroll(.down, amount: 10)),
        ("scroll down by 4", Action.scroll(.down, amount: 4)),
        ("scroll down five times", Action.scroll(.down, amount: 5)),
        ("scorri giù un po'", Action.scroll(.down, amount: 3)),
        ("scorri giù di molto", Action.scroll(.down, amount: 10)),
        ("scroll down a lot", Action.scroll(.down, amount: 10)),
        ("scorri giù di 1000", Action.scroll(.down, amount: InstantGrammar.maxScrollAmount)),
    ])
    func scrollAmounts(_ utterance: String, _ expected: Action) {
        #expect(grammar.match(utterance) == [expected], "\(utterance)")
    }

    @Test("zero scroll does not match")
    func zeroScroll() {
        #expect(grammar.match("scorri giù di 0") == nil)
    }

    @Test("type keeps the original text after the verb", arguments: [
        ("Scrivi Ciao A Tutti!", "Ciao A Tutti!"),
        ("scrivi: ciao", "ciao"),
        ("digita la password è segreta", "la password è segreta"),
        ("type  Hello, World.", "Hello, World."),
        ("scrivi città 🚀", "città 🚀"),
        ("ok scrivi ciao", "ciao"),
    ])
    func typeOriginal(_ utterance: String, _ text: String) {
        #expect(grammar.match(utterance) == [.type(element: nil, text: text)], "\(utterance)")
    }

    @Test("A second instruction after open or type is refused", arguments: [
        "apri Safari, cerca meteo", "apri Safari; poi Mail", "apri Safari ed esci", "apri Safari o Chrome",
        "scrivi ciao e vai a capo", "type hello and hit enter", "scrivi ciao, poi invia", "scrivi ciao e clicca invia",
        "type hello then press enter", "scrivi ciao poi premi invio",
    ])
    func secondInstruction(_ utterance: String) {
        #expect(grammar.match(utterance) == nil, "\(utterance)")
    }

    @Test("Ordinary conjunctions inside dictated text are kept", arguments: [
        ("scrivi pane e vino", "pane e vino"), ("type salt and pepper", "salt and pepper"), ("scrivi Tom e Jerry", "Tom e Jerry"),
    ])
    func conjunctionKept(_ utterance: String, _ text: String) {
        #expect(grammar.match(utterance) == [.type(element: nil, text: text)], "\(utterance)")
    }

    @Test("type is refused when it reads like a request to compose something", arguments: [
        "scrivi", "type", "scrivi   ", "scrivi una mail a Luca", "scrivi a Luca che arrivo", "write an email to Bob",
        "scrivi ciao e poi premi invio", "type hello and then press enter", "type an email to Bob",
    ])
    func typeRefused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil, "\(utterance)")
    }

    @Test("politeness fillers are ignored around fixed commands", arguments: [
        "scorri giù per favore", "per favore scorri giù", "ok, scorri giù", "please scroll down", "scroll down please",
    ])
    func fillers(_ utterance: String) {
        #expect(grammar.match(utterance) == [.scroll(.down, amount: 3)], "\(utterance)")
    }

    @Test("whole utterances only: a longer sentence containing a command does not match", arguments: [
        "puoi scorrere giù finché trovi il prezzo e poi cliccarlo",
        "scorri giù finché trovi il prezzo",
        "copia il secondo paragrafo",
        "salva il file come bozza e chiudi",
        "nuova scheda con il meteo di domani",
        "cerca voli per Parigi",
        "premi il pulsante blu",
        "dimmi cosa vedi",
    ])
    func wholeUtterance(_ utterance: String) {
        #expect(grammar.match(utterance) == nil, "\(utterance)")
    }

    @Test("empty, whitespace, emoji and very long input do not match")
    func degenerate() {
        #expect(grammar.match("") == nil)
        #expect(grammar.match("   \n\t") == nil)
        #expect(grammar.match("🚀🚀") == nil)
        #expect(grammar.match(String(repeating: "scorri giù ", count: 2_000)) == nil)
        #expect(grammar.match("...") == nil)
    }

    @Test("bare 'avanti' and 'forward' are not navigation (Next button; forwarding an email)")
    func bareAvanti() {
        #expect(grammar.match("avanti") == nil)
        #expect(grammar.match("forward") == nil)
    }
}

@Suite("InstantGrammar.isStop")
struct InstantGrammarStopTests {
    @Test("stop phrases as whole utterances", arguments: [
        "Fermati!", "Stop.", "BASTA", "basta così", "ferma tutto", "fermo", "smettila", "interrompi",
        "stop stop", "basta basta basta", "stop it", "halt", "abort", "ok basta",
    ])
    func stops(_ utterance: String) {
        #expect(grammar.isStop(utterance), "\(utterance)")
    }

    @Test("sentences that merely contain a stop word are not stops", arguments: [
        "non fermarti", "stop motion tutorial", "basta con le notifiche di slack", "fermati alla seconda pagina",
        "", "   ", "scorri giù", "🛑", "cancella la mail",
    ])
    func notStops(_ utterance: String) {
        #expect(!grammar.isStop(utterance), "\(utterance)")
    }

    @Test("'annulla' and 'cancel' are stops only while something runs")
    func whileRunning() {
        #expect(grammar.isStop("annulla", whileRunning: true))
        #expect(grammar.isStop("Cancel.", whileRunning: true))
        #expect(!grammar.isStop("annulla", whileRunning: false))
        #expect(!grammar.isStop("annulla"))
        #expect(!grammar.isStop("cancel"))
        #expect(grammar.isStop("stop", whileRunning: false))
        #expect(grammar.isStop("basta", whileRunning: true))
        #expect(!grammar.isStop("annulla l'ultima azione", whileRunning: true))
        #expect(grammar.match("annulla") == [.key(chord([.cmd], "z"))])
    }

    @Test("a stop phrase is never an instant command")
    func stopIsNotCommand() {
        #expect(grammar.match("stop") == nil)
        #expect(grammar.match("basta") == nil)
    }
}
