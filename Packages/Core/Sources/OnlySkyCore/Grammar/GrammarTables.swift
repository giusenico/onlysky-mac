// OnlySkyCore — phrase tables of the instant grammar (Italian and English). All keys are already in
// `TextNormalizer.normalize` form: lowercase, no accents, no punctuation.
import OnlySkyContract

enum GrammarTables {
    private static func key(_ modifiers: Set<Modifier>, _ key: String) -> [Action] {
        [.key(KeyChord(modifiers: modifiers, key: key))]
    }

    /// A new tab or window: alone in the app in front, or followed by "in", "su", "con" and an app's name.
    static let newTabPhrases = [
        "nuova scheda", "nuovo tab", "nuova tab", "apri una nuova scheda", "apri nuova scheda", "apri un nuovo tab", "new tab",
        "open a new tab", "open new tab",
    ]
    static let newWindowPhrases = [
        "nuova finestra", "apri una nuova finestra", "apri nuova finestra", "new window", "open a new window", "open new window",
    ]

    /// Whole-utterance commands with a fixed result.
    static let fixedPhrases: [String: [Action]] = {
        var table: [String: [Action]] = [:]
        func add(_ phrases: [String], _ actions: [Action]) {
            for phrase in phrases {
                precondition(table[phrase] == nil, "duplicate grammar phrase: \(phrase)")
                table[phrase] = actions
            }
        }
        // Page and document scrolling.
        add(["pagina giu", "pagina in giu", "una pagina giu", "scorri di una pagina", "scorri una pagina",
             "page down", "one page down"], key([], "pagedown"))
        add(["pagina su", "pagina in su", "una pagina su", "page up", "one page up"], key([], "pageup"))
        add(["vai in cima", "torna in cima", "inizio pagina", "vai all inizio", "go to top", "go to the top",
             "scroll to top", "scroll to the top", "back to top"], key([.cmd], "up"))
        add(["vai in fondo", "fine pagina", "vai alla fine", "go to bottom", "go to the bottom",
             "scroll to bottom", "scroll to the bottom"], key([.cmd], "down"))
        // Tabs and windows.
        add(newTabPhrases, key([.cmd], "t"))
        add(["chiudi scheda", "chiudi la scheda", "chiudi questa scheda", "chiudi tab", "chiudi il tab",
             "close tab", "close the tab", "close this tab"], key([.cmd], "w"))
        add(["riapri scheda", "riapri la scheda", "riapri l ultima scheda", "riapri la scheda chiusa",
             "riapri l ultima scheda chiusa", "riapri scheda chiusa", "reopen tab", "reopen the tab",
             "reopen closed tab", "reopen the closed tab", "reopen last tab", "reopen the last tab"],
            key([.cmd, .shift], "t"))
        add(["scheda successiva", "prossima scheda", "scheda dopo", "tab successivo", "next tab"], key([.ctrl], "tab"))
        add(["scheda precedente", "scheda prima", "tab precedente", "previous tab"], key([.ctrl, .shift], "tab"))
        add(newWindowPhrases, key([.cmd], "n"))
        // History navigation. Bare "avanti" is left out on purpose (it is also the label of "Next" buttons), and
        // so is bare "forward" (in Mail it means forwarding a message).
        add(["indietro", "torna indietro", "vai indietro", "pagina precedente", "back", "go back"], key([.cmd], "["))
        add(["vai avanti", "go forward"], key([.cmd], "]"))
        add(["ricarica", "ricarica la pagina", "ricarica pagina", "aggiorna la pagina", "aggiorna pagina",
             "reload", "reload the page", "reload page", "refresh", "refresh the page", "refresh page"], key([.cmd], "r"))
        // Editing.
        add(["copia", "copia questo", "copy", "copy this", "copy that"], key([.cmd], "c"))
        add(["incolla", "incolla qui", "paste", "paste here"], key([.cmd], "v"))
        add(["taglia", "cut"], key([.cmd], "x"))
        add(["annulla", "annulla l ultima azione", "undo"], key([.cmd], "z"))
        add(["ripeti", "rifai", "redo"], key([.cmd, .shift], "z"))
        add(["salva", "salva il file", "save", "save the file", "save file"], key([.cmd], "s"))
        add(["salva con nome", "save as"], key([.cmd, .shift], "s"))
        add(["seleziona tutto", "select all"], key([.cmd], "a"))
        add(["trova", "cerca", "cerca nella pagina", "trova nella pagina", "find", "find in page", "search"], key([.cmd], "f"))
        // View.
        add(["zoom avanti", "ingrandisci", "aumenta lo zoom", "aumenta zoom", "zoom in"], key([.cmd], "="))
        add(["zoom indietro", "rimpicciolisci", "riduci lo zoom", "riduci zoom", "diminuisci lo zoom", "zoom out"], key([.cmd], "-"))
        add(["zoom normale", "dimensione reale", "dimensioni reali", "reimposta lo zoom", "reset zoom", "actual size"], key([.cmd], "0"))
        add(["schermo intero", "a schermo intero", "tutto schermo", "a tutto schermo", "esci da schermo intero",
             "esci dallo schermo intero", "full screen", "fullscreen", "go full screen", "exit full screen"], key([.ctrl, .cmd], "f"))
        // Single keys.
        add(["premi invio", "invio", "premi enter", "premi return", "press enter", "press return", "hit enter", "enter"],
            key([], "return"))
        add(["premi tab", "tab", "press tab", "hit tab"], key([], "tab"))
        add(["premi esc", "premi escape", "esc", "escape", "press escape", "press esc", "hit escape"], key([], "escape"))
        add(["premi spazio", "press space", "hit space"], key([], "space"))
        return table
    }()

    /// Scroll phrases; an optional amount may follow ("scorri giù di 5", "scroll down 5 times").
    static let scrollPhrases: [(phrase: [String], direction: ScrollDirection)] = {
        let table: [(String, ScrollDirection)] = [
            ("scorri giu", .down), ("scorri in giu", .down), ("scorri verso il basso", .down), ("scorri in basso", .down),
            ("scorri verso giu", .down), ("vai giu", .down), ("scendi", .down), ("scorri", .down), ("scrolla giu", .down), ("scrolla", .down),
            ("scroll down", .down), ("scroll", .down), ("go down", .down),
            ("scorri su", .up), ("scorri in su", .up), ("scorri verso l alto", .up), ("scorri in alto", .up),
            ("scorri verso su", .up), ("vai su", .up), ("sali", .up), ("scroll up", .up), ("go up", .up),
            ("scorri a sinistra", .left), ("scorri verso sinistra", .left), ("scorri sinistra", .left), ("scroll left", .left),
            ("scorri a destra", .right), ("scorri verso destra", .right), ("scorri destra", .right), ("scroll right", .right),
        ]
        // Longest first, so "scorri giu" wins over bare "scorri".
        return table.map { (phrase: $0.0.split(separator: " ").map(String.init), direction: $0.1) }
            .sorted { $0.phrase.count > $1.phrase.count }
    }()

    static let smallAmountPhrases: Set<String> = ["un po", "un poco", "un pochino", "poco", "a bit", "a little", "a little bit"]
    static let largeAmountPhrases: Set<String> = ["molto", "di molto", "tanto", "di piu", "parecchio", "a lot", "much more", "more"]
    static let largeScrollAmount = 10
    static let amountLeadWords: Set<String> = ["di", "by", "of"]
    static let amountTrailWords: Set<String> = ["volte", "volta", "tacche", "times", "time", "notches", "clicks"]

    static let numberWords: [String: Int] = [
        "uno": 1, "un": 1, "una": 1, "due": 2, "tre": 3, "quattro": 4, "cinque": 5, "sei": 6, "sette": 7,
        "otto": 8, "nove": 9, "dieci": 10, "venti": 20,
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "twenty": 20,
    ]

    // MARK: - Fillers

    /// Politeness words dropped at the start of an utterance (single words or word pairs).
    static let leadingFillers: [[String]] = [["per", "favore"], ["per", "piacere"], ["ok"], ["okay"], ["ehi"], ["hey"],
                                             ["dai"], ["allora"], ["please"]]
    /// Politeness words dropped at the end of an utterance.
    static let trailingFillers: [[String]] = [["per", "favore"], ["per", "piacere"], ["thank", "you"], ["grazie"],
                                              ["please"], ["thanks"], ["ok"]]

    // MARK: - Stop

    /// Single words that mean "stop" on their own; an utterance made only of these is a stop.
    static let stopWords: Set<String> = ["fermati", "ferma", "fermo", "stop", "stoppa", "basta", "smettila", "interrompi",
                                         "alt", "halt", "abort"]
    /// Stop words only while a task is running; when idle "annulla" is Undo and "cancel" goes to the model.
    static let runningStopWords: Set<String> = ["annulla", "cancel"]
    static let stopPhrases: Set<String> = ["ferma tutto", "fermati subito", "basta cosi", "lascia stare", "lascia perdere",
                                           "stop it", "stop everything", "stop now", "never mind"]

    // MARK: - Typing

    static let typeVerbsItalian: Set<String> = ["scrivi", "digita"]
    static let typeVerbsEnglish: Set<String> = ["type"]
    /// After "scrivi"/"digita", a remainder starting like this is a request to compose, not text to type.
    static let typeRefusedFirstWordsItalian: Set<String> = ["a", "ad", "al", "allo", "alla", "ai", "agli", "alle"]
    static let typeRefusedFirstWordsEnglish: Set<String> = ["to"]
    static let typeRefusedPrefixes: [String] = [
        "una mail", "un email", "una email", "un e mail", "una e mail", "un messaggio", "un sms", "una risposta",
        "una lettera", "un post", "un commento", "un tweet", "una nota", "un promemoria",
        "an email", "an e mail", "a message", "a reply", "a letter", "a note", "a post", "a comment", "a tweet",
    ]
    /// A remainder where one of these is followed by an imperative verb (or by "poi"/"then") chains a second
    /// instruction ("scrivi ciao e vai a capo", "type hello and hit enter"): refused. "pane e vino" is kept.
    static let typeChainConjunctions: Set<String> = ["e", "ed", "poi", "quindi", "and", "then"]
    static let typeChainFollowers: Set<String> = [
        "poi", "then",
        "vai", "premi", "clicca", "tocca", "invia", "manda", "scrivi", "digita", "apri", "chiudi", "salva", "cerca",
        "seleziona", "copia", "incolla", "cancella", "elimina", "scorri", "torna", "spedisci", "pubblica", "conferma",
        "fai",
        "go", "hit", "press", "click", "tap", "send", "type", "write", "open", "close", "save", "search", "select",
        "copy", "paste", "delete", "scroll", "submit", "enter",
    ]

    // MARK: - Opening apps

    static let openVerbs: [[String]] = [["passa", "a"], ["switch", "to"], ["apri"], ["avvia"], ["lancia"], ["open"], ["launch"]]
    static let articles: Set<String> = ["il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "the", "a", "an",
                                        "my", "mio", "mia"]
    /// Words that show the object is not simply an app name ("apri il file", "apri safari e cerca").
    static let openRefusedWords: Set<String> = [
        "e", "ed", "and", "poi", "then", "quindi", "o", "oppure", "or", "di", "del", "della", "dello", "dei", "degli", "delle", "da", "dal", "dalla",
        "of", "from", "in", "con", "with", "per", "for", "su", "sul", "sulla", "on", "file", "cartella", "documento",
        "documenti", "pagina", "sito", "link", "messaggio", "email", "scheda", "tab", "finestra", "window", "nuovo",
        "nuova", "new", "document", "folder", "page", "website", "site", "url", "cosa", "quello", "quella", "quelli", "quelle", "questo", "questa", "questi", "queste", "this",
        "that", "it",
    ]
    static let maxAppNameWords = 4

    /// "apri una nuova scheda in …", "new window in …": the words before the app's name.
    static let newTabInApp = inApp(newTabPhrases)
    static let newWindowInApp = inApp(newWindowPhrases)
    private static func inApp(_ phrases: [String]) -> [[String]] {
        phrases.flatMap { phrase in ["in", "su", "con", "on", "with"].map { phrase.split(separator: " ").map(String.init) + [$0] } }
    }
    /// Websites spoken like an app's name.
    static let websiteNames: Set<String> = [
        "google", "youtube", "gmail", "amazon", "facebook", "instagram", "netflix", "twitter", "reddit", "wikipedia", "ebay",
        "booking", "linkedin", "github", "tiktok",
    ]
    /// Names of apps and websites that are no everyday words: said after a verb of every day, they mean the Mac ("usa Firefox").
    static let softwareNames: Set<String> = Set(appAliases.keys.filter { !$0.contains(" ") }).union(websiteNames).subtracting([
        "posta", "note", "notes", "foto", "photos", "musica", "music", "mappe", "maps", "messaggi", "messages", "contatti", "contacts",
        "calendario", "calendar", "promemoria", "reminders", "orologio", "libri", "meteo", "weather", "anteprima", "preview", "calcolatrice",
        "calculator", "impostazioni", "settings", "podcast", "podcasts", "word", "pages", "numbers", "arc", "teams", "booking",
    ])
    /// After "nuova scheda in …" these are not an app: private windows (never opened from here), places on screen, and
    /// websites («nuova scheda su YouTube» is left to the planner, which can go there).
    static let newInAppRefusedWords: Set<String> = websiteNames.union([
        "incognito", "privata", "privato", "private", "inprivate", "anonima", "anonimo", "navigazione", "modalita", "mode",
        "background", "foreground", "sottofondo", "primo", "secondo", "piano", "alto", "basso", "cima", "fondo", "front", "back",
        "sinistra", "destra", "left", "right", "schermo", "screen", "full",
    ])

    /// Spoken names (Italian or English, normalised) → the app's real name on disk.
    static let appAliases: [String: String] = [
        "safari": "Safari", "finder": "Finder", "mail": "Mail", "posta": "Mail",
        "calcolatrice": "Calculator", "calculator": "Calculator", "calendario": "Calendar", "calendar": "Calendar",
        "note": "Notes", "notes": "Notes", "promemoria": "Reminders", "reminders": "Reminders",
        "impostazioni": "System Settings", "impostazioni di sistema": "System Settings",
        "preferenze di sistema": "System Settings", "system settings": "System Settings", "settings": "System Settings",
        "mappe": "Maps", "maps": "Maps", "foto": "Photos", "photos": "Photos", "musica": "Music", "music": "Music",
        "apple music": "Music", "apple mail": "Mail", "apple maps": "Maps", "apple note": "Notes", "apple notes": "Notes",
        "apple podcast": "Podcasts", "apple podcasts": "Podcasts",
        "messaggi": "Messages", "messages": "Messages", "terminale": "Terminal", "terminal": "Terminal",
        "anteprima": "Preview", "preview": "Preview", "contatti": "Contacts", "contacts": "Contacts",
        "app store": "App Store", "facetime": "FaceTime", "textedit": "TextEdit", "text edit": "TextEdit",
        "monitoraggio attivita": "Activity Monitor", "activity monitor": "Activity Monitor",
        "comandi rapidi": "Shortcuts", "shortcuts": "Shortcuts", "meteo": "Weather", "weather": "Weather",
        "orologio": "Clock", "libri": "Books", "podcast": "Podcasts", "podcasts": "Podcasts",
        "chrome": "Google Chrome", "google chrome": "Google Chrome", "firefox": "Firefox", "arc": "Arc",
        "vscode": "Visual Studio Code", "vs code": "Visual Studio Code", "visual studio code": "Visual Studio Code",
        "xcode": "Xcode", "iterm": "iTerm", "slack": "Slack", "spotify": "Spotify", "whatsapp": "WhatsApp",
        "telegram": "Telegram", "word": "Microsoft Word", "excel": "Microsoft Excel", "powerpoint": "Microsoft PowerPoint",
        "outlook": "Microsoft Outlook", "teams": "Microsoft Teams", "keynote": "Keynote", "pages": "Pages",
        "numbers": "Numbers", "notion": "Notion", "figma": "Figma", "discord": "Discord", "claude": "Claude",
        "chatgpt": "ChatGPT", "1password": "1Password",
    ]
}
