// OnlySkyCore — tables that tell a request to OnlySky from what people in a room say to each other with the same words. Same form as `OpenMicTables`: normalised, no accents.
//
// Three uses. In an open conversation an imperative runs with no judge only for what is listed under "Only a Mac". What is
// listed as room speech is no imperative at all. And the verbs people use with each other all day ("guarda", "passa",
// "finisci") are heard as requests only in the shapes `roomVerbs` allows; in any other shape the sentence keeps the verdict
// it had when the verb was unknown.
extension OpenMicTables {
    // MARK: Soft words

    /// Dropped before a request like the soft `requestPrefixes`, but a sentence that needs them is never certain with no
    /// conversation open: "ma dimmi te!" is said to anyone.
    static let easedPrefixes: [(words: [String], kind: PrefixKind)] = (requestPrefixes + [
        "benissimo", "ottimo", "va bene", "va benissimo", "eppure", "oppure", "invece", "anzi", "vabbe", "va beh", "va be", "ah", "oh", "ma",
        "direi che", "facciamo che",
        // The answer to a «come va?»: «tutto bene, mi apri Keynote».
        "tutto bene", "tutto ok", "tutto okay", "tutto a posto", "sto bene", "bene grazie", "all good", "i m fine",
        "alright", "all right", "great", "perfect", "fine", "very good", "but", "well", "actually", "instead", "sorry", "i m good", "i m okay", "everything s fine",
        "good thanks", "go ahead and",
    ].map { (words: words($0), kind: PrefixKind.soft) }).sorted { $0.words.count > $1.words.count }

    /// A sentence that ends on one of these goes on.
    static let leadsOn: Set<String> = connectors.union(conjunctions).union([
        "che", "non", "mi", "ti", "ci", "vi", "se", "ma", "pero", "come", "quando", "dove", "perche", "mentre", "anche", "oppure", "quindi", "allora", "cioe", "tipo",
        "cui", "quale", "quali", "ogni", "molto", "piu", "ehm", "eh", "a", "that", "but", "if", "when", "because", "not", "like", "an", "the",
    ])

    /// How long an order with no mark at its end may be to sound whole: shorter ones are often still without their object, longer ones
    /// are told with pauses.
    static let wholeOrderWords = 4...12
    /// Stems of the verbs whose object is a text or a thing to describe: it may go on after any pause.
    static let openEndedVerbs = [
        "scriv", "rispond", "mand", "invi", "dett", "aggiung", "annot", "segn", "ricord", "cre", "fai", "fam", "fa", "prepar", "disegn", "gener", "traduc", "di", "spieg", "racconta",
        "write", "reply", "send", "add", "create", "make", "draw", "tell", "respond", "answer", "translat", "explain", "compose", "prepare", "generat", "remind",
    ]
    static let hereWords: Set<String> = ["qui", "qua", "li", "la", "un", "attimo", "pure", "subito", "here"]

    // MARK: Imperatives

    /// Forms that give an order: the bare imperative and its clitics. Not "-ti"/"-vi" ("alzati", "spostati": to a person's
    /// body), not the infinitive, not "digli" ("tell him"), not April.
    static let imperativeForms: Set<String> = {
        let attached = clitics.filter { !["ti", "vi", "telo", "tela"].contains($0) }
        let forms = italianVerbs.flatMap { verb in [verb.imperative] + attached.map { verb.imperative + $0 } }
        return Set(forms).union(["dimmi", "dicci", "dimmelo", "diccelo", "vacci"]).subtracting(["aprile"])
    }()
    /// An English verb gives an order only before one of these: in Italian speech "open", "download", "check" are nouns.
    static let englishObjectOpeners: Set<String> = [
        "the", "this", "that", "these", "those", "it", "an", "another", "my", "me", "some", "every", "for", "to", "on", "down", "back",
    ]
    /// Imperatives that are also everyday nouns ("mostra di Caravaggio", "premi Nobel", "taglia quarantadue"): an order only
    /// alone or before one of `objectOpeners`.
    static let nounVerbs: Set<String> = ["mostra", "stampa", "copia", "verifica", "modifica", "carica", "taglia", "ricarica", "premi", "leggi", "imposta"]
    static let objectOpeners: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "questo", "questa", "questi", "queste", "quello", "quella", "quelli",
        "quelle", "tutto", "tutta", "tutti", "tutte", "ogni", "solo", "anche", "se", "che", "quanto", "quali", "quale", "cosa", "pure",
        "subito", "adesso", "ora", "un", "due", "tre", "ancora",
    ]

    // MARK: Only a Mac

    /// Things nobody opens, closes or writes with their hands. Kept short on purpose: not "finestra", "documento", "foto", "video",
    /// "musica", "messaggio", "volume", which are also in a room or on a phone.
    static let onlyMacThings: Set<String> = [
        "tab", "tabs", "scheda", "schede", "link", "pagina", "pagine", "page", "file", "files", "pdf", "cartella", "cartelle", "folder", "folders", "sito", "website", "site",
        "mail", "email", "emails", "schermo", "schermata", "screen", "screenshot", "desktop", "browser", "app", "applicazione", "applicazioni", "internet", "web", "online",
        "links", "pages", "sites", "websites", "apps", "application", "applications", "screenshots", "pdfs", "inbox", "webpage", "homepage",
    ]
    static let onlyMacPhrases: [[String]] = (["speed test"] + (Array(GrammarTables.appAliases.keys) + EverydayTables.spokenNames.keys).filter { $0.contains(" ") }).map(words)
    static let computers: Set<String> = ["mac", "computer", "pc", "laptop"]
    static let computerParts: Set<String> = ["volume", "luminosita", "brightness", "audio", "sound"]
    /// Orders that only a screen can take.
    static let onlyMacVerbs: [[String]] = [
        "clicca", "cliccalo", "cliccala", "cliccaci", "fai clic", "fai doppio clic", "doppio clic", "clic su", "digita", "digitalo", "scorri", "scrolla", "fai scorrere",
        "click", "double click", "right click", "scroll",
    ].map(words)
    /// Orders that send, buy, delete or reach somebody: asked about even in the owner's voice.
    static let weightyVerbs: Set<String> = Set(["ordina", "manda", "invia", "spedisci", "inoltra", "rispondi", "cancella", "elimina", "rimuovi", "stampa", "condividi"].flatMap { verb in
        [verb] + clitics.map { verb + $0 }
    }).union(["compra", "comprami", "compralo", "compramelo", "prenota", "prenotami", "prenotalo", "paga", "pagalo", "chiama", "chiamami", "chiamalo", "send", "reply", "delete", "remove", "submit", "print", "share", "forward", "buy", "order", "call"])
    /// «Cancella», «cancellami», «cancellare».
    static let deletionStems = ["cancell", "elimin", "rimuov", "svuot", "delete", "erase", "remove", "empty"]
    /// OnlySky's own work, alone or with one of `ownWorkTails`.
    static let ownWorkVerbs: [[String]] = longestFirst(["continua", "prosegui", "riprova", "ferma", "fermati", "continue", "retry", "try again", "go on", "keep going", "carry on"])
    static let ownWorkTails: [[String]] = [
        "da dove", "da li", "da qui", "e piu", "ma piu", "piu", "from where", "from here", "from there",
        "but faster", "but slower", "faster", "slower", "a bit faster", "a bit slower", "where you left off",
    ].map(words)
    static let searchVerbs: Set<String> = ["cerca", "cercami", "cercalo", "cercala", "search", "find"]
    static let clauseOpeners: Set<String> = ["e", "ed", "poi", "ma", "o", "che", "perche", "cosi", "mentre", "quando", "se", "and", "then", "but", "or", "because", "while", "when", "if"]

    // MARK: Room speech

    /// Openings that are no request to a Mac whatever follows: "try to", "suppose", manners of speaking, somewhere to go.
    static let roomPhrases: [[String]] = [
        "metti che", "metti caso", "metti via", "metti giu", "metti a posto", "mettila cosi", "mettila via", "manda giu", "manda a dire",
        "vai via", "vai vai", "vai fuori", "vai dentro", "vai di", "vai piano", "vai tranquillo", "vai tranquilla", "vai che", "vai a quel",
        "vacci piano", "vacci tu", "torna presto", "torna qui", "torna qua", "torna da", "tocca a", "tocca ferro", "continua a piovere",
        "dimmi te", "dimmi tu", "dimmi tutto", "dimmi una cosa", "dimmi la verita", "dimmi un po", "abbassa la voce", "alza la voce", "rispondi tu", "rispondi quando", "suona bene", "suona male",
        "suona strano", "cambia poco", "cambia niente", "cambia nulla", "cambia aria", "trova pace", "ferma li", "go home", "go to bed",
        "go to sleep", "go away", "vai avanti tu", "vai pure avanti", "vai dritto", "vai sempre dritto", "vai dal", "vai dalla", "vai dai", "vai dallo",
        "torna alle", "torna all", "torna subito", "metti a bollire", "chiudi a chiave", "chiudi il becco", "manda un bacio", "manda un abbraccio",
        "suona la chitarra", "suona il piano", "lancia i dadi", "lancia la palla",
    ].map(words)
    /// Things of a house, a body, a day with other people. After a verb that moves, opens or switches things, they say that
    /// the sentence is for someone with hands.
    static let houseWords = italianHouseWords.union(OpenMicEnglish.houseWords)
    /// With the few English words an Italian sentence was always heard with. An English one is read with `OpenMicEnglish.houseWords` too.
    static let italianHouseWords: Set<String> = [
        "porta", "porte", "portone", "cancello", "garage", "luce", "luci", "lampada", "lampadario", "forno", "gas", "fuoco", "fornello", "fornelli", "candela",
        "frigo", "frigorifero", "freezer", "lavatrice", "lavastoviglie", "aspirapolvere", "tv", "tele", "televisione", "televisore", "termosifone", "termosifoni",
        "riscaldamento", "caldaia", "condizionatore", "ventilatore", "telefono", "citofono", "campanello", "macchina", "auto", "moto", "motore", "bici",
        "chiavi", "giacca", "cappotto", "maglia", "maglietta", "camicia", "scarpe", "calze", "pigiama", "borsa", "zaino", "valigia", "valigie", "ombrello",
        "tavola", "tavoli", "tende", "tapparella", "tapparelle", "piatto", "piatti", "bicchiere", "bicchieri", "bottiglia", "barattolo", "posate", "cucchiaio",
        "coltello", "forchetta", "acqua", "vino", "birra", "caffe", "te", "latte", "pane", "pasta", "sale", "zucchero", "olio", "pizza", "torta", "cena", "pranzo",
        "colazione", "merenda", "spesa", "compiti", "quaderno", "libro", "libri", "giornale", "letto", "letti", "divano", "cuscino", "coperta", "bagno",
        "doccia", "camera", "cameretta", "cucina", "salotto", "cantina", "balcone", "giardino", "spazzatura", "immondizia", "cane", "gatto", "bambini",
        "bambino", "bambina", "palla", "pallone", "giochi", "giocattoli", "sigaretta", "mani", "mano", "bocca", "occhi", "testa", "piedi", "denti", "capelli",
        "naso", "becco", "sedere", "sedia", "sedie", "pannolino", "maglione", "burro", "pepe",
        "parmigiano", "coperchio", "stufa", "telecomando", "mensola", "door", "light", "lights", "oven", "dishes", "dinner",
    ]
    /// How many words after the verb a thing of the house counts in ("apri subito la porta").
    static let houseWindow = 3
    /// Where a person goes, after "vai" and "torna".
    static let placeWords: Set<String> = [
        "casa", "scuola", "lavoro", "palestra", "mare", "cinema", "supermercato", "negozio", "farmacia", "dottore", "medico", "mamma", "papa", "nonna",
        "nonno", "stanza", "ufficio",
    ]
    static let goingVerbs: Set<String> = ["vai", "torna", "vacci"]
    /// Verbs whose object may well be a thing of the house and the request still for the Mac ("cerca una macchina usata").
    static let houseFreeVerbs: Set<String> = [
        "cerca", "trova", "mostra", "crea", "aggiungi", "traduci", "spiega", "descrivi", "elenca", "riassumi", "compila", "ordina", "dimmi", "search", "find",
        "show", "translate", "explain",
    ]
    /// The other person's own things, or what was sent or said to them.
    static let othersWords: Set<String> = ["tuo", "tua", "tuoi", "tue", "vostro", "vostra", "vostri", "vostre"]
    /// Left to OnlySky's taste: nobody's own things ("una ricetta a tuo piacere").
    static let tastePhrases: [[String]] = ["a tuo piacere", "a tuo piacimento", "a tuo gusto", "a tua scelta", "a tua discrezione"].map(words)
    static let othersPhrases: [[String]] = ["che ti ho", "che ti ha", "che ti avevo", "che vi ho", "che fa freddo", "che fa caldo"].map(words)
    /// Names called at the end of a request with no comma ("apri la mail Marco"), where a capital alone may be a title.
    static let givenNames: Set<String> = [
        "marco", "luca", "andrea", "matteo", "francesco", "alessandro", "lorenzo", "davide", "simone", "antonio", "giovanni", "roberto", "stefano",
        "paolo", "mario", "luigi", "carlo", "franco", "bruno", "angelo", "salvatore", "vincenzo", "pietro", "domenico", "raffaele", "riccardo", "federico",
        "filippo", "tommaso", "leonardo", "gabriele", "edoardo", "emanuele", "michele", "nicola", "fabio", "claudio", "massimo", "mauro", "maurizio", "enrico",
        "giorgio", "sergio", "alberto", "daniele", "cristian", "christian", "diego", "samuele", "jacopo", "giacomo", "alessio", "valerio", "dario", "gianluca",
        "gianni", "gino", "pino", "beppe", "giulia", "anna", "maria", "sara", "laura", "chiara", "francesca", "martina", "elena", "valentina", "alice",
        "giorgia", "federica", "alessia", "silvia", "paola", "roberta", "simona", "monica", "barbara", "cristina", "daniela", "patrizia", "antonella", "angela",
        "teresa", "lucia", "carla", "claudia", "ilaria", "eleonora", "camilla", "beatrice", "aurora", "sofia", "emma", "greta", "noemi", "veronica", "michela",
        "manuela", "sabrina", "stefania", "serena", "marta", "irene", "caterina", "elisa", "arianna", "rita", "giovanna",
        "mark", "john", "james", "robert", "michael", "david", "william", "richard", "thomas", "charles", "daniel", "matthew", "anthony", "steven", "stephen", "paul", "andrew",
        "joshua", "kevin", "brian", "george", "edward", "jason", "jeffrey", "ryan", "jacob", "nicholas", "eric", "jonathan", "justin", "scott", "brandon", "benjamin", "samuel",
        "gregory", "patrick", "peter", "henry", "adam", "nathan", "zachary", "kyle", "ethan", "jeremy", "sean", "luke", "harry", "oliver", "charlie", "steve", "mike", "tom", "tim",
        "ben", "sam", "joe", "dave", "chris", "matt", "greg", "jeff", "simon", "mary", "patricia", "jennifer", "linda", "elizabeth", "susan", "jessica", "sarah", "karen", "lisa",
        "nancy", "sandra", "ashley", "emily", "michelle", "amanda", "melissa", "deborah", "stephanie", "rebecca", "cynthia", "kathleen", "amy", "helen", "nicole", "samantha",
        "katherine", "rachel", "julia", "julie", "olivia", "hannah", "megan", "sophie", "charlotte", "lucy", "kate", "jane",
    ]

    // MARK: Verbs of every day

    /// A verb that people also say to each other all day, and the shapes in which it is a request.
    struct RoomVerb: Sendable {
        let imperative: String
        /// What may be attached to it: "eseguilo", "sistemami i file". Never "passami" ("passami il sale").
        var clitics: [String] = []
        /// One of these among the words that follow (`thingWindow`), or an app's or a website's name. Empty: anything.
        var needs: Set<String> = []
        /// A figure will do instead ("calcola 15 per 8").
        var figures = false
        /// The word right after the verb must be one of these. Empty: any.
        var next: Set<String> = []
        /// Not when one of these follows the verb.
        var never: [String] = []
    }

    static let thingWindow = 7
    /// Things that are only on a computer. Not "foto", "video", "messaggio", "finestra": those are shown on a phone, or opened on a wall.
    static let macThings: Set<String> = [
        "file", "files", "cartella", "cartelle", "documento", "documenti", "pdf", "mail", "email", "pagina", "sito", "scheda", "schede", "tab", "app",
        "applicazione", "applicazioni", "browser", "desktop", "schermo", "schermata", "screenshot", "tabella", "grafico", "codice", "script", "formula", "cella",
        "celle", "colonna", "colonne", "link", "testo", "modulo", "bozza", "presentazione", "download", "cronologia", "estensioni", "estensione", "internet", "web",
        "online", "playlist", "bluetooth", "wifi", "pulsante", "report",
    ]
    private static let toWords: Set<String> = ["a", "ad", "al", "alla", "all", "allo", "ai", "alle", "agli"]
    private static let discourse = ["che", "un po", "tu", "te", "caso", "come", "quanto", "quanta", "quanti", "dove", "chi", "cosa", "quale", "qui", "qua", "di", "me"]
    static let roomVerbs: [RoomVerb] = [
        RoomVerb(imperative: "esegui", clitics: ["mi", "lo", "la", "li", "le"], never: ["gli ordini"]),
        RoomVerb(imperative: "installa", clitics: ["mi", "lo", "la", "li", "le"]),
        RoomVerb(imperative: "riavvia", clitics: ["mi", "lo", "la"]),
        RoomVerb(imperative: "filtra", clitics: ["mi", "lo", "la", "li", "le"]),
        RoomVerb(imperative: "correggi", clitics: ["lo", "la", "li", "le"], never: ["se"]),
        // An adjective before a noun ("completa fiducia"), a verb before an article.
        RoomVerb(imperative: "completa", clitics: ["lo", "la", "li", "le"], next: objectOpeners),
        // Not "gioca la Juve stasera", "gioca con tuo fratello", "gioca bene quel ragazzo".
        RoomVerb(imperative: "gioca", next: ["tu", "a", "ad", "al", "per", "una", "un", "ancora", "da", "questa", "questo", "e", "contro"], never: [
            "a calcio", "a pallone", "a palla", "a tennis", "a basket", "a carte", "a nascondino",
        ]),
        RoomVerb(imperative: "guarda", needs: macThings, never: discourse),
        RoomVerb(imperative: "vedi", needs: macThings, never: discourse),
        RoomVerb(imperative: "prova", needs: macThings, next: ["a", "ad", "con", "su", "sul", "sulla", "in", "nel", "nella"]),
        RoomVerb(imperative: "usa", needs: macThings, never: ["e"]),
        // One of those on the screen; not "prendi i documenti", "prendi il telefono".
        RoomVerb(imperative: "prendi", needs: ["video", "risultato", "link", "pagina", "sito", "scheda", "canale", "playlist", "screenshot"], never: ["tu"]),
        RoomVerb(imperative: "passa", needs: macThings, next: toWords),
        RoomVerb(imperative: "prepara", clitics: ["mi"], needs: macThings.union(["riassunto", "relazione", "elenco", "risposta"]), never: ["tu"]),
        RoomVerb(imperative: "organizza", clitics: ["mi"], needs: macThings.union(["foto", "appunti", "calendario", "finestre"]), never: ["tu"]),
        RoomVerb(imperative: "calcola", clitics: ["mi"], needs: macThings.union([
            "totale", "somma", "percentuale", "media", "differenza", "importo", "iva", "sconto", "interessi", "radice",
        ]), figures: true, never: ["che", "tu", "bene"]),
        RoomVerb(imperative: "registra", needs: macThings.union(["audio", "voce", "nota"]), never: ["tu"]),
        RoomVerb(imperative: "spegni", needs: ["bluetooth", "wifi", "wi", "musica", "notifiche", "hotspot"]),
        RoomVerb(imperative: "accendi", needs: ["bluetooth", "wifi", "wi", "musica", "notifiche", "hotspot"]),
        RoomVerb(imperative: "unisci", needs: macThings.union(["foto", "immagini", "video", "finestre", "righe"])),
        RoomVerb(imperative: "dividi", needs: macThings.union(["righe"]), figures: true),
        // A noun ("sistema operativo") unless an article follows.
        RoomVerb(imperative: "sistema", clitics: ["mi"], needs: macThings.union(["foto", "finestre", "righe", "icone"]), next: objectOpeners),
        RoomVerb(imperative: "finisci", needs: macThings, never: ["che", "tu"]),
    ]
    /// Each form of `roomVerbs` and its rule.
    static let roomVerbForms: [String: RoomVerb] = {
        var forms: [String: RoomVerb] = [:]
        for verb in roomVerbs {
            for form in [""] + verb.clitics { forms[verb.imperative + form] = verb }
        }
        return forms
    }()
    /// Measures of what people reckon aloud ("calcola due ore di strada"): a figure before one is no sum to do.
    static let reckonedUnits: Set<String> = ["ora", "ore", "minuto", "minuti", "giorno", "giorni", "settimana", "settimane", "persone", "km", "chilometri"]
}
