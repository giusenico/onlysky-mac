// Instant commands as people say them ("aprimi un attimo Notion", "ciao, mi apri una nuova finestra su Safari"), web
// searches, and what must stay with the planner or with the people in the room.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()

@Suite("Everyday commands — opening apps")
struct EverydayOpenTests {
    @Test("fillers, greetings and soft words around «apri»", arguments: [
        ("Aprimi un attimo Notion", "Notion"), ("Aprimi un attimo Clade.", "Clade"), ("Apri un attimo Claude", "Claude"), ("Apri Claude un attimo", "Claude"),
        ("Apri pure Spotify", "Spotify"), ("Apri subito Safari", "Safari"), ("Apri velocemente Firefox", "Firefox"), ("Apri, per favore, Safari", "Safari"),
        ("Apri Safari, dai", "Safari"), ("Ora apri Safari", "Safari"), ("Adesso apri Safari", "Safari"), ("Apri Safari adesso", "Safari"), ("Apri Safari ora", "Safari"),
        ("Un favore: apri Safari", ""), ("Apri un momento il terminale", "Terminal"), ("Ciao, mi apri Spotify?", "Spotify"), ("Ciao, apri Safari", "Safari"),
        ("Benissimo, dai, aprimi Firefox", "Firefox"), ("mi apri YouTube", "YouTube"), ("puoi aprirmi Google", "Google"), ("Eppure lanciami Xcode", "Xcode"), ("Ma apri Safari", "Safari"), ("Anzi, apri Chrome", "Google Chrome"),
        ("Invece apri Chrome", "Google Chrome"), ("Vabbè, apri Slack", "Slack"), ("Oh, apri Safari", "Safari"), ("No, apri Safari", "Safari"),
        ("OnlySky, mi apri Slack", "Slack"), ("Buongiorno, puoi aprirmi Mail?", "Mail"),
    ].filter { !$0.1.isEmpty })
    func fillers(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == [.open(app: app)])
    }

    @Test("«mi apri», «puoi aprirmi», «riesci ad aprire» are «apri»", arguments: [
        ("Mi apri Safari", "Safari"), ("mi apri la calcolatrice", "Calculator"), ("Mi apri Final Cut Pro?", "Final Cut Pro"), ("Mi apri Clade?", "Clade"),
        ("Puoi aprirmi Visual Studio?", "Visual Studio"), ("Puoi aprire Spotify", "Spotify"), ("Potresti aprirmi le note?", "Notes"), ("Mi puoi aprire Spotify?", "Spotify"),
        ("Riesci ad aprire Safari?", "Safari"), ("Riesci ad aprirmi WhatsApp?", "WhatsApp"), ("Mi avvii Spotify?", "Spotify"), ("Aprimi Safari", "Safari"),
        ("Puoi passare a Slack?", "Slack"), ("Passa un attimo a Slack", "Slack"), ("Can you open Spotify?", "Spotify"), ("Avvia pure Spotify", "Spotify"),
        ("Lanciami Xcode", "Xcode"), ("Lanciami iCloud un attimo", "iCloud"), ("Mi apri iCloud?", "iCloud"), ("Apri iCloud", "iCloud"),
    ])
    func asks(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == [.open(app: app)])
    }

    @Test("two tasks, a thing that is no app, a website: left to the planner", arguments: [
        "apri Safari e cerca meteo", "Ora apri Safari e cerca meteo", "aprimi un attimo Safari e cerca pizza", "Mi apri Safari e poi Mail?", "mi apri Safari, cerca meteo",
        "Eppure lanciami Xcode e controlla se i miei test sono passati.", "mi apri la mail di Luca", "aprimi quella foto", "mi apri il file del preventivo?",
        "aprimi un attimo il documento", "aprimi il sito della banca", "mi apri google.com", "mi apri Safari quando puoi",
        "puoi aprire", "aprimi", "aprimi un attimo", "apri pure", "apri subito", "mi apri un nuovo documento", "aprimelo", "mi apri questa pagina?",
    ])
    func refused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }

    @Test("said to a person in the room", arguments: [
        "Apri un attimo la porta", "Apri subito la porta", "Apri subito bocca", "Apri un attimo, Marco", "Aprimi un attimo, Marco", "Aprimi, Marco", "Ma apri Marco!", "Apri pure tu", "Apri pure Marco",
        "Mi apri la porta?", "Mi apri un attimo la finestra?", "Mi apri una finestra?", "Aprimi una finestra", "Puoi aprire una finestra?", "Riesci ad aprire la finestra?",
        "Riesci ad aprire il barattolo?", "Mi apri il barattolo?", "Mi apri quella bottiglia?", "Dai, mi apri Marco?", "Adesso apri i libri", "Apri un attimo la posta", "Ora apri i libri a pagina dieci",
        "Apri una finestra in cucina", "Apri una finestra in camera", "Mi apri una finestra in bagno?", "Apri una finestra che fa caldo", "Apri una scheda di allenamento",
        "Passa un attimo a prendermi", "Passa subito a casa", "Passa pure a salutarci", "Passa un attimo a Claudia il telefono", "Lancia subito la palla", "Avvia pure la macchina",
        "Se mi apri Safari ti faccio vedere", "Quando mi apri Safari", "Non aprire Safari", "Non mi apri mai Safari",
    ])
    func roomSpeech(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
        #expect(grammar.webSearch(utterance) == nil)
    }
}

@Suite("Everyday commands — a window or a tab in an app")
struct EverydayWindowTests {
    @Test("the app first, then ⌘N or ⌘T", arguments: [
        ("apri una finestra in Chrome", "Google Chrome", "n"), ("Ciao, mi apri una nuova finestra su Safari.", "Safari", "n"), ("mi apri una nuova finestra su Safari", "Safari", "n"),
        ("apri una finestra su Safari", "Safari", "n"), ("apri una finestra di Chrome", "Google Chrome", "n"), ("apri una nuova finestra di Safari", "Safari", "n"),
        ("apri una nuova finestra con Safari", "Safari", "n"), ("aprimi una nuova finestra in Chrome", "Google Chrome", "n"), ("apri un'altra finestra di Firefox", "Firefox", "n"),
        ("apri una finestra nuova in Firefox", "Firefox", "n"), ("mi apri una scheda in Safari", "Safari", "t"), ("mi apri una nuova scheda su Chrome?", "Google Chrome", "t"),
        ("puoi aprire una nuova scheda in Safari", "Safari", "t"), ("puoi aprirmi una scheda su Firefox?", "Firefox", "t"), ("riesci ad aprire una finestra in Firefox?", "Firefox", "n"),
        ("apri un attimo una nuova scheda in Safari", "Safari", "t"), ("apri una finestra nuova in Safari subito", "Safari", "n"), ("apri una finestra del terminale", "Terminal", "n"),
        ("mi apri una nuova finestra su Brave Browser", "Brave Browser", "n"), ("open a window in Firefox", "Firefox", "n"), ("ora nuova scheda in Safari", "Safari", "t"),
    ])
    func newInApp(_ utterance: String, _ app: String, _ key: String) {
        #expect(grammar.match(utterance) == [.open(app: app), .key(chord([.cmd], key))])
    }

    @Test("without an app: only a new one", arguments: [
        ("mi apri una nuova finestra", "n"), ("Ciao, apri una nuova scheda", "t"), ("puoi aprirmi una nuova scheda?", "t"), ("apri un attimo una nuova finestra", "n"),
    ])
    func newHere(_ utterance: String, _ key: String) {
        #expect(grammar.match(utterance) == [.key(chord([.cmd], key))])
    }

    @Test("private windows, websites, places, a second task: not instant", arguments: [
        "mi apri una finestra privata in Safari", "mi apri una finestra in incognito", "apri una finestra di Chrome in incognito", "mi apri una finestra in Incognito",
        "mi apri una scheda su YouTube", "apri una scheda con Gmail", "mi apri una nuova finestra su Safari e cerca il meteo", "mi apri una nuova finestra su Safari, cerca il meteo",
        "mi apri una finestra a destra", "apri una scheda di memoria", "mi apri una scheda su google.com", "apri la scheda di Marco", "mi apri la finestra di Firefox",
    ])
    func refused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }
}

@Suite("Everyday commands — fixed phrases and scrolling")
struct EverydayFixedTests {
    @Test("fillers around commands that name something of the Mac", arguments: [
        ("chiudi pure la scheda", [Action.key(chord([.cmd], "w"))]), ("Ora chiudi la scheda", [.key(chord([.cmd], "w"))]), ("ricarica un attimo la pagina", [.key(chord([.cmd], "r"))]),
        ("Ciao, ricarica la pagina", [.key(chord([.cmd], "r"))]), ("riapri subito la scheda", [.key(chord([.cmd, .shift], "t"))]), ("scorri un attimo giù", [.scroll(.down, amount: 3)]),
        ("ora scorri giù", [.scroll(.down, amount: 3)]), ("scorri giù adesso", [.scroll(.down, amount: 3)]), ("scorri subito giù di 5", [.scroll(.down, amount: 5)]),
        ("Adesso a schermo intero", [.key(chord([.ctrl, .cmd], "f"))]),
    ])
    func fixed(_ utterance: String, _ actions: [Action]) {
        #expect(grammar.match(utterance) == actions)
    }

    @Test("the same words are said to people: fillers do not make them commands", arguments: [
        "Scendi subito!", "Ma scendi!", "Scendi un attimo", "Adesso scendi", "Sali pure", "Sali un attimo", "Vai su subito", "Vai giù un attimo", "Oh, vai giù", "Vai subito in fondo",
        "Vai pure avanti", "Vai avanti pure", "Torna subito indietro", "Ma torna indietro!", "Adesso indietro", "Ripeti un attimo", "Ripeti pure", "Ma ripeti!", "Copia pure", "Taglia pure", "Ora taglia",
        "Taglia subito", "Salva subito", "Cerca un attimo", "Cerca pure", "Ma cerca!", "Trova subito", "Annulla pure", "Ora copia questo", "Adesso premi invio", "Premi subito invio", "Ma invio",
        "Ferma un attimo", "Fermati un attimo", "Ma basta!", "Adesso basta", "Ma fermati",
    ])
    func roomSpeech(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }

    @Test("stop words are exactly what they were: a filler neither makes one nor unmakes one")
    func stops() {
        for utterance in ["Fermati un attimo", "Ma basta", "Adesso basta", "Ferma pure", "Oh, stop"] { #expect(!grammar.isStop(utterance, whileRunning: true), "\(utterance)") }
        for utterance in ["Basta", "Ok, basta", "Fermati subito", "Basta, dai", "Stop, per favore"] {
            #expect(grammar.isStop(utterance, whileRunning: true) == (utterance != "Basta, dai"), "\(utterance)")
        }
    }

    @Test("dictated text is kept whole: fillers in it are text", arguments: [
        ("scrivi vengo subito", "vengo subito"), ("scrivi un attimo che arrivo", "un attimo che arrivo"), ("Scrivi ora non posso", "ora non posso"),
    ])
    func typed(_ utterance: String, _ text: String) {
        #expect(grammar.match(utterance) == [.type(element: nil, text: text)])
    }

    @Test("an app's name never swallows a filler", arguments: ["apri Safari quando vuoi adesso", "apri subito quella", "apri pure"])
    func fillerNames(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }

    @Test("isPlainCommand: only politeness around the command, so certain for anyone who hears it")
    func plain() {
        for utterance in ["Apri Safari", "Ok, apri Safari per favore", "Scorri giù", "nuova scheda in Safari", "scrivi ciao"] { #expect(grammar.isPlainCommand(utterance), "\(utterance)") }
        for utterance in ["Ora apri Safari", "Apri un attimo Safari", "Mi apri Safari?", "chiudi pure la scheda", "cerca voli su Google", "", "ciao"] {
            #expect(!grammar.isPlainCommand(utterance), "\(utterance)")
        }
    }
}

@Suite("Web search — webSearch(_:)")
struct WebSearchTests {
    @Test("the query, as spoken", arguments: [
        ("Vai sul web e cerca ventuno grammi il film.", "ventuno grammi il film"), ("Vai sul web e cerca 1917 il film", "1917 il film"),
        ("cerca voli per Roma su internet", "voli per Roma"), ("Cerca voli per Roma su Google", "voli per Roma"), ("cerca Dante Alighieri sul web", "Dante Alighieri"),
        ("cerca le previsioni di domani online", "le previsioni di domani"), ("cercami un regalo per mamma su internet", "un regalo per mamma"),
        ("Mi cerchi un hotel a Milano su Google?", "un hotel a Milano"), ("Puoi cercare il numero dell'idraulico su internet?", "il numero dell'idraulico"),
        ("Riesci a cercarmi un volo online?", "un volo"), ("Vai su Google e cerca Tom e Jerry", "Tom e Jerry"), ("vai subito su internet e cercami le scarpe blu", "le scarpe blu"),
        ("Vai sul web, cerca il meteo", "il meteo"), ("cerca su internet la ricetta della carbonara", "la ricetta della carbonara"), ("Cerca su Google: Roma antica", "Roma antica"),
        ("cerca pasta e fagioli su internet", "pasta e fagioli"), ("cerca un attimo gli orari dei treni su internet, grazie", "gli orari dei treni"),
        ("Ciao, cerca il meteo su internet per favore", "il meteo"), ("cerca subito   ristoranti a Roma  su Google adesso", "ristoranti a Roma"),
        ("vai sul web e cerca che ore sono adesso a Tokyo", "che ore sono adesso a Tokyo"), ("vai sul web e cerca il meteo di adesso", "il meteo di adesso"),
        ("cerca ora legale 2027 su internet", "ora legale 2027"), ("vai sul web e cerca Dr. House", "Dr. House"), ("OnlySky, cerca il meteo su internet", "il meteo"),
        ("Benissimo, vai sul web e cerca il gioco Tetris", "il gioco Tetris"), ("search for flights to Rome on Google", "flights to Rome"), ("search the web for cheap flights", "cheap flights"),
        ("go to Google and search for cheap flights", "cheap flights"),
    ])
    func query(_ utterance: String, _ expected: String) {
        #expect(grammar.webSearch(utterance) == expected)
        #expect(grammar.match(utterance) == nil, "not a fixed list of actions")
    }

    @Test("a second request after the query is for the planner", arguments: [
        "vai sul web e cerca Dante e dimmi quando è nato", "cerca Dante su internet e dimmi quando è nato", "vai sul web e cerca voli per Roma e apri il primo",
        "cerca Dante e dimmi quando è nato su internet", "cerca voli su Google e apri il primo", "vai su internet, cerca un hotel e prenotalo", "vai sul web e cerca un hotel e prenota",
        "vai sul web e cerca un hotel, prendi il primo", "vai sul web e cerca un hotel poi confronta i prezzi", "vai sul web e cerca Dante. Dimmi quando è nato",
        "vai sul web e cerca Dante dimmi quando è nato", "cerca Dante su internet, apri il primo", "vai sul web e cerca voli e quanto costano", "vai sul web e cerca il meteo e poi torna qui",
        "vai su Google e cerca un ristorante e mandami il numero", "vai sul web e cerca un volo e voglio partire domani", "search for flights on Google and open the first one",
    ])
    func secondTask(_ utterance: String) {
        #expect(grammar.webSearch(utterance) == nil)
        #expect(grammar.match(utterance) == nil)
    }

    @Test("not a web search: no place, another site or app, something on screen, nothing to search", arguments: [
        "cerca", "cerca voli per Roma", "cerca il file del preventivo", "cerca nella pagina", "cerca un video su YouTube", "cerca scarpe su Amazon", "vai su YouTube e cerca i Nirvana",
        "cerca ristoranti su Google Maps", "cerca su Google Maps un ristorante", "vai su Google Maps e cerca un ristorante", "vai sul web e cerca i Beatles su YouTube",
        "vai su internet", "cerca su internet", "vai sul web e cerca", "cerca su Google", "apri Safari e cerca meteo", "apri internet e cerca il meteo",
        // Somebody is called, not searched.
        "cerca su internet, Marco", "cerca su Google, Giulia, per favore",
        "cerca questo su internet", "cerca quello che ho copiato su internet", "vai sul web e cerca questa parola", "cercalo su Google", "cerca se domani piove su internet",
        "trova un volo su internet", "", "   ", "...", "cerca " + String(repeating: "a ", count: 200) + "su internet",
    ])
    func notAWebSearch(_ utterance: String) {
        #expect(grammar.webSearch(utterance) == nil)
    }

    @Test("said about or to a person", arguments: [
        "Ho cercato voli su internet", "Lui cerca sempre tutto su internet", "Cerca sempre tutto su internet", "Marco, cerca il meteo su internet", "Cerca il meteo su internet, Marco",
        "Cerca di capire su internet", "Non cercare voli su internet", "Vai su internet troppo spesso", "Dovresti cercare lavoro online", "Compra tutto online",
    ])
    func roomSpeech(_ utterance: String) {
        #expect(grammar.webSearch(utterance) == nil)
    }

    @Test("the query is one clean line")
    func oneLine() {
        #expect(grammar.webSearch("cerca voli\nper Roma\t su internet") == "voli per Roma")
    }
}
