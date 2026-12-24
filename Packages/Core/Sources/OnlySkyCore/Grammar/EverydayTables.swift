// OnlySkyCore — words of the everyday forms of the instant commands and of the web searches, normalised.
enum EverydayTables {
    private static func phrases(_ list: [String]) -> [[String]] { OpenMicTables.longestFirst(list) }

    // MARK: Words that carry nothing

    /// Ignored inside and after a command ("aprimi un attimo Notion", "apri Safari, dai").
    static let fillers = phrases([
        "un attimo", "un attimino", "un momento", "un momentino", "pure", "subito", "velocemente", "per favore", "per piacere", "dai", "ora", "adesso",
        "grazie", "ok", "please", "thanks", "thank you", "now", "quickly",
    ])
    /// The ones that cannot belong to what is searched ("che ore sono adesso a Tokyo", "ora legale").
    static let queryFillers = phrases([
        "un attimo", "un attimino", "un momento", "un momentino", "pure", "subito", "velocemente", "per favore", "per piacere", "grazie", "please", "thanks", "thank you",
    ])
    static let fillerWords: Set<String> = ["pure", "subito", "velocemente", "dai", "ora", "adesso", "attimo", "attimino", "momento", "momentino"]
    /// Asks the open microphone does not take as polite ones: said to people as often ("riesci ad aprire il barattolo?").
    static let looseModals = phrases(["riesci ad", "riusciresti ad"])

    // MARK: Opening

    /// How a form of "apri" may be used: as it is, only after "puoi" and the like, only after "mi".
    enum OpenForm { case plain, firstPerson, afterModal, afterClitic }
    static let openForms: [String: [OpenForm]] = [
        "apri": [.plain, .afterClitic], "avvia": [.plain], "lancia": [.plain], "open": [.plain], "launch": [.plain],
        "aprimi": [.firstPerson], "avviami": [.firstPerson], "lanciami": [.firstPerson],
        "aprire": [.afterModal], "aprirmi": [.afterModal], "avviare": [.afterModal], "avviarmi": [.afterModal], "lanciare": [.afterModal], "lanciarmi": [.afterModal],
        "avvii": [.afterClitic], "avvi": [.afterClitic], "lanci": [.afterClitic],
    ]
    static let switchPhrases = phrases(["passa a"])
    static let switchAfterModal = phrases(["passare a"])

    static let newArticles: Set<String> = ["un", "una", "a", "an"]
    static let otherWords: Set<String> = ["altra", "altro", "another"]
    static let newWords: Set<String> = ["nuova", "nuovo", "new"]
    static let newNouns: [String: String] = ["finestra": "n", "window": "n", "scheda": "t", "tab": "t"]
    static let inWords: Set<String> = ["in", "su", "con", "di", "on", "with", "of"]
    /// The same with an article: a common name follows ("una finestra del terminale").
    static let inTheWords: Set<String> = ["nel", "nella", "sul", "sulla", "del", "della", "col"]

    /// Spoken names that the aliases do not have and that are surely software.
    static let spokenNames: [String: String] = ["visual studio": "Visual Studio", "icloud": "iCloud"]
    /// Aliases that are also things on a table: "adesso apri i libri" is for a class. Only after "mi" or "puoi".
    static let tableThings: Set<String> = ["libri", "posta"]
    static let demonstratives: Set<String> = ["quello", "quella", "quelli", "quelle", "questo", "questa", "questi", "queste"]

    // MARK: Fixed phrases

    /// Fixed phrases that name one of these are about the Mac with other words around too. The rest are not: "scendi
    /// subito", "torna indietro adesso", "taglia pure", "ora premi invio" are said to people.
    static let screenNouns: Set<String> = ["scheda", "tab", "finestra", "pagina", "schermo", "zoom", "window", "page", "screen"]
    static let keyVerbs: Set<String> = ["premi", "press", "hit"]
    static let scrollVerbs: Set<String> = ["scorri", "scrolla", "scroll"]

    // MARK: Web searches

    static let goVerbs = phrases(["vai", "go"])
    static let goAfterModal = phrases(["andare", "go"])
    static let goPlaces = phrases(["su internet", "in internet", "su google", "sul web", "online", "in rete", "to google", "on google", "on the internet", "on the web", "online"])
    static let webPlaces = phrases(["su internet", "in internet", "su google", "sul web", "nel web", "online", "on line", "in rete", "on google", "on the web", "on the internet"])
    static let searchVerbs = phrases(["cerca", "cercami", "search", "search for", "look up"])
    static let searchAfterModal = phrases(["cercare", "cercarmi", "search", "search for", "look up"])
    static let searchAfterClitic = phrases(["cerchi"])
    static let englishEngines = phrases(["google for", "the web for", "the internet for", "online for"])
    static let goJoiners = phrases(["e", "ed", "and", "poi", "e poi", "and then", "then"])
    /// "Su Google Maps", "su Google Chrome": another place.
    static let googleProducts: Set<String> = [
        "maps", "mappe", "chrome", "drive", "foto", "photos", "docs", "documenti", "calendar", "play", "earth", "translate", "traduttore", "meet", "news",
        "scholar", "immagini", "images", "fogli", "sheets",
    ]
    static let maxQueryLength = 200
    /// A query that starts so is an answer wanted, a manner of speaking or a habit: not a search to type.
    static let queryRefusedFirstWords: Set<String> = ["di", "sempre", "mai", "se", "tutto"]
    /// Words that point at the screen or the clipboard: Core cannot tell what they stand for.
    static let pointingWords: Set<String> = OpenMicTables.nearDeictics.subtracting(["here"]).union([
        "quello", "quella", "quelli", "quelle", "selezionato", "selezionata", "evidenziato", "evidenziata", "copiato", "copiata",
    ])
    static let joiners: Set<String> = ["e", "ed", "and"]
    static let sequenceWords: Set<String> = ["poi", "then"]
    /// After "e": at most this many words that are no name continue the query ("pasta e fagioli").
    static let maxJoinedWords = 2
    /// What a person asks for besides the verbs the open microphone lists.
    static let taskVerbs: Set<String> = [
        "prendi", "prenota", "compra", "confronta", "acquista", "paga", "chiama", "segna", "segnati", "dammi", "fammi", "fai", "scegli", "guarda", "vedi", "usa", "calcola",
        "iscriviti", "scopri", "vediamo", "vorrei", "voglio", "book", "buy", "compare", "get", "give", "let",
    ]
    /// What may follow a search in the same sentence: another request, or a question about the results.
    static let nextTaskWords: Set<String> = taskVerbs.union([
        "quando", "quanto", "quanta", "quanti", "quante", "come", "dove", "chi", "cosa", "che", "quale", "quali", "perche", "se",
    ])

    // MARK: A command at the end of a sentence

    /// After a comma these open a clause of their own; they are dropped.
    static let clauseJoiners: Set<String> = ["pero", "ma", "quindi", "allora", "but", "so", "however", "anyway"]
    /// "If …, then …".
    static let thenJoiners: Set<String> = ["allora", "so"]
    /// Orders, waits and answers that no other table lists. "Il volume è troppo alto" asks to lower it.
    static let otherOrders: Set<String> = [
        "aspetta", "wait", "aiuto", "help", "ricorda", "ricordami", "ricordati", "remind", "smetti", "lascia", "lasciami", "evita", "conferma", "confermo", "confermalo",
        "approva", "approvo", "procedi", "fallo", "falla", "confirm", "approve", "proceed", "troppo", "troppa", "troppi", "troppe", "too",
        "remember", "forget", "hold", "avoid", "stay",
    ]
    /// Asks of more than one word, anywhere in what comes before.
    static let askPhrases: [[String]] = OpenMicTables.requestCues + OpenMicTables.talkAsks + looseModals + phrases(["mi servono", "mi servirebbero"])
        + OpenMicTables.requestPrefixes.filter { $0.kind == .modal || $0.kind == .polite }.map(\.words)
    /// Starts that tell something and ask for nothing: the speaker's own state, how things are. After "e" too.
    static let statingOpeners: [[String]] = OpenMicTables.remarkOpeners + OpenMicTables.smallTalkOpeners + phrases([
        "devo", "dovevo", "dobbiamo", "stiamo", "vado", "torno", "arrivo", "esco", "c sono", "c era", "c erano", "ci sono", "non", "perche", "fa",
        // "Mi piace", "mi sento": `said` drops the "mi".
        "piace", "piacciono", "sento", "annoio", "bello", "bella", "brutto", "brutta",
        "it is", "this is", "that is", "that s", "there is", "there s", "there are",
    ])
    /// Starts that tell something only with one of `statingVerbs` after them: "la mail è pronta", not "la musica".
    static let subjects: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "questo", "questa", "questi", "queste", "quello", "quella", "quelli", "quelle", "qui", "qua", "tutto",
        "the", "this", "that", "these", "those", "everything",
    ]
    /// "Sono" stands for "è" too.
    static let statingVerbs: Set<String> = [
        "sono", "era", "erano", "ho", "ha", "hanno", "abbiamo", "aveva", "sto", "sta", "stanno", "stava", "non", "is", "was", "are", "were", "has", "have",
    ]
    static let sequels: Set<String> = ["e", "ed", "poi", "and", "then"]
    static let hesitations: Set<String> = ["tipo", "insomma", "cioe", "ecco"]
    /// "Perché devo consegnarlo?": the speech model hears a question where the speaker explains.
    static let explainingVerbs: Set<String> = ["devo", "dovevo", "dobbiamo", "sto", "stavo", "stiamo"]
    static let conditions: Set<String> = ["se", "quando", "appena", "qualora", "finche", "if", "when", "whenever", "until", "unless"]
    static let conditionOpeners = phrases([
        "se", "quando", "appena", "non appena", "dopo che", "prima", "qualora", "nel caso", "ogni volta", "una volta che", "finche", "mentre", "tra", "fra",
        "if", "when", "whenever", "once", "until", "unless", "after", "before", "as soon as", "while", "in case",
    ])
    static let conditionEndings = phrases([
        "se", "quando", "appena", "dopo che", "dopo", "prima", "non ora", "non adesso", "non ancora", "if", "when", "before", "until", "later", "not now", "not yet",
    ])
    /// The words that follow are, or may be, somebody else's, or said to somebody else.
    static let reportingWords: Set<String> = [
        "detto", "dice", "dicono", "diceva", "dicevano", "disse", "dico", "dicevo", "chiesto", "chiede", "risposto", "risponde", "ripete", "ripeto", "ripeteva", "urla", "grida",
        "said", "says", "say", "told", "asked", "asks", "tells", "wrote", "writes", "texted", "texts", "messaged", "emailed", "replied", "mentioned", "yelled", "shouted", "whispered",
    ]
    static let reportingPhrases = phrases(["c era scritto", "c e scritto", "ha scritto", "hanno scritto", "mi fa", "gli fa", "le fa", "ci fa", "mi fanno"])
    static let quotes: Set<Character> = ["«", "»", "\"", "“", "”", "„", "‹", "›"]

    // MARK: "L'app X"

    static let appNouns: Set<String> = ["app", "applicazione"]
}
