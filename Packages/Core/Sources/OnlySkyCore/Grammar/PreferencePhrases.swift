// OnlySkyCore — what the owner wants remembered for good («ricorda che per la posta uso Outlook», «d'ora in poi apri i link con Firefox»), asked
// back («cosa ti ricordi di me?») and forgotten («dimentica che uso Outlook», «dimentica tutto»).
//
// The sentence must begin (or end) with one of the listed ways to ask it. What has a time in it, is still to be done or was already said is
// not for good: «ricordami di chiamare Marta alle 5», «ricordati quello che ho detto prima» are requests like any other. So is an order that
// only ends that way («scrivi a Marta che lavoro da casa da oggi in poi»): taken for a preference it would never be done.

public enum PreferenceCommand: Equatable, Sendable {
    /// One line to keep, in the owner's own words.
    case remember(String)
    /// What is remembered, to hear.
    case recall
    /// The lines about this (`PreferencePhrases.lines(about:in:)`).
    case forget(String)
    case forgetAll
}

public enum PreferencePhrases {
    /// What `utterance` asks; nil when it is about anything else.
    public static func command(_ utterance: String) -> PreferenceCommand? {
        if let english = EnglishPreferences.command(utterance) { return english }
        let all = TextNormalizer.words(utterance)
        let words = BoardPhrases.withoutCourtesy(all)
        guard !words.isEmpty, let start = all.indices.first(where: { all[$0...].starts(with: words) }) else { return nil }
        let text = words.joined(separator: " ")
        if recalls.contains(words.first.map(telling.contains) == true ? words.dropFirst().joined(separator: " ") : text) { return .recall }
        if forgetsAll.contains(text) { return .forgetAll }
        /// As written, the words after the first `front` and before the last `back` ones.
        func written(_ front: Int, back: Int = 0) -> String? {
            Self.written(utterance, words: start + front..<start + words.count - back)
        }
        if let lead = lead(of: words, in: forgets) {
            let rest = words.dropFirst(lead)
            return rest.isEmpty || !reported.isDisjoint(with: rest) ? nil : written(lead).map(PreferenceCommand.forget)
        }

        guard !utterance.contains("?") else { return nil }
        let line: String?
        let rest: ArraySlice<String>
        var isForGood = true
        if let lead = lead(of: words, in: fromNowOn) {
            (line, rest) = (written(lead), words.dropFirst(lead))
        } else if let tail = tail(of: words, in: fromNowOn) {
            (line, rest) = (written(0, back: tail), words.dropLast(tail))
            // «Cerca voli da oggi in poi»: a date.
            let isADate = words.suffix(tail).contains("oggi") && habitual.isDisjoint(with: rest)
            guard let line, !isADate, !isDoneOnce(line) else { return nil }
        } else {
            isForGood = false
            if let lead = lead(of: words, in: remembers) {
                (line, rest) = (written(lead), words.dropFirst(lead))
            } else if let lead = lead(of: words, in: remembersTo), isHabit(words.dropFirst(lead)) {
                (line, rest) = (written(lead), words.dropFirst(lead))
            } else if let tail = tail(of: words, in: rememberIt) {
                (line, rest) = (written(0, back: tail), words.dropLast(tail))
                guard let line, !isDoneOnce(line) else { return nil }
            } else {
                return nil
            }
        }
        guard let line, rest.count > 1, commanding.isDisjoint(with: rest), !isAtATime(Array(rest)) else { return nil }
        guard isForGood || (moments.isDisjoint(with: rest) && toDo.isDisjoint(with: rest) && reported.isDisjoint(with: rest) && !asking.contains(rest.first ?? "")) else { return nil }
        return .remember(capitalised(line))
    }

    /// The indices of the `lines` that `subject` is about: all those with every word of it that says something, or else the one nearest to it.
    public static func lines(about subject: String, in lines: [String]) -> [Int] {
        let wanted = roots(subject)
        guard !wanted.isEmpty else { return [] }
        let shared = lines.map { wanted.intersection(roots($0)).count }
        let whole = shared.indices.filter { shared[$0] == wanted.count }
        guard whole.isEmpty else { return whole }
        guard let most = shared.max(), most * 5 >= wanted.count * 3 else { return [] }
        let nearest = shared.indices.filter { shared[$0] == most }
        return nearest.count == 1 ? nearest : []
    }

    /// One of the `lines` may say which app `utterance` needs («per la posta uso Outlook»; «apri la posta»): what opens an app without asking a model
    /// must then leave it to one. A line with the `browser` in use says nothing new about the web.
    public static func mayPickApp(for utterance: String, in lines: [String], browser: String? = nil) -> Bool {
        guard !lines.isEmpty else { return false }
        let browser = Set(TextNormalizer.words(browser ?? "").suffix(1))
        let grammar = InstantGrammar()
        let said = Set(TextNormalizer.words(utterance))
        let isForTheWeb = grammar.webSearch(utterance) != nil || grammar.leadsToTheWeb(utterance)
        let asked = kinds.indices.filter { !said.isDisjoint(with: kinds[$0]) || ($0 == 0 && isForTheWeb) }
        return lines.contains { line in
            let words = Set(TextNormalizer.words(line))
            return asked.contains { !words.isDisjoint(with: kinds[$0]) && ($0 != 0 || browser.isDisjoint(with: words)) }
        }
    }

    /// It asks for no more confirmations: that is not a preference.
    public static func dropsConfirmations(_ line: String) -> Bool {
        if EnglishPreferences.asksForThem(line) { return false }
        if EnglishPreferences.dropsConfirmations(line) { return true }
        let words = TextNormalizer.words(line)
        return words.contains { word in approvals.contains(where: word.hasPrefix) } && !denials.isDisjoint(with: words)
    }

    /// «Tieni presente che…», «non dimenticare che…»: said while something is being done, it is about that; «ricorda che…», «d'ora in poi…» are for good.
    public static func isForWhatIsDone(_ utterance: String) -> Bool {
        if EnglishPreferences.isForWhatIsDone(utterance) { return true }
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        return lead(of: words, in: remembers).map { _ in !["ricorda", "ricordati", "memorizza"].contains(words.first ?? "") } ?? false
    }

    /// «Dimentica tutto di me», «dimentica le mie preferenze»; not «dimentica tutto» alone.
    public static func namesTheOwner(_ utterance: String) -> Bool {
        !Set(TextNormalizer.words(utterance)).isDisjoint(with: ["me", "preferenze", "preferences", "ricordare", "remember"])
    }

    // MARK: - Pieces

    private static func lead(of words: [String], in leads: [[String]]) -> Int? {
        leads.first { words.starts(with: $0) }?.count
    }

    private static func tail(of words: [String], in tails: [[String]]) -> Int? {
        tails.first { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }?.count
    }

    /// `utterance` as written between two of its normalized words, without the punctuation around; nil when one of them ends inside a token.
    static func written(_ utterance: String, words range: Range<Int>) -> String? {
        var kept: [Substring] = []
        var index = 0
        for token in utterance.split(whereSeparator: \.isWhitespace) {
            let end = index + TextNormalizer.words(String(token)).count
            defer { index = end }
            if end <= range.lowerBound || index >= range.upperBound { continue }
            guard index >= range.lowerBound, end <= range.upperBound else { return nil }
            kept.append(token)
        }
        let edges: (Character) -> Bool = { !$0.isLetter && !$0.isNumber && !"«»\"“”()".contains($0) }
        let text = kept.joined(separator: " ").drop(while: edges)
        let end = text.lastIndex { !edges($0) }
        return end.map { String(text[...$0]) }
    }

    /// «iCloud» stays as it is.
    static func capitalised(_ line: String) -> String {
        let first = line.prefix { !$0.isWhitespace }
        return first.contains(where: \.isUppercase) ? line : line.prefix(1).uppercased() + line.dropFirst()
    }

    /// «Di usare sempre Outlook», «di non usare Safari», «di darmi del tu»; not «di chiamare Marta», «di chiamarmi quando arriva», «di darmi il file».
    private static func isHabit(_ words: ArraySlice<String>) -> Bool {
        if words.contains("sempre") || words.contains("mai") { return true }
        let rest = Array(words.first == "non" ? words.dropFirst() : words)
        guard let verb = rest.first, habits.contains(verb), rest.count > 1, onceOnly.isDisjoint(with: rest) else { return false }
        return switch verb {
        case "usare", "use": !articles.contains(rest[1]) || rest.contains("per") || rest.contains("for")
        case "rispondere", "answer": !toSomeone.contains(rest[1])
        case "darmi": rest[1] == "del"
        default: true
        }
    }

    /// Something to write to somebody or in a place («rispondi che va bene», «aggiungi alla nota…»), not a way of doing things («rispondi in inglese»).
    private static func isDoneOnce(_ line: String) -> Bool {
        let words = TextNormalizer.words(line)
        guard let verb = words.first else { return false }
        let next = words.dropFirst().first ?? ""
        if ["rispondi", "rispondere", "reply", "answer"].contains(verb) { return next == "che" || toSomeone.contains(next) }
        return Dictation.writesToSomeone(line) || (writingDown.contains(verb) && (toSomeone.contains(next) || inPlaces.contains(next)))
    }

    /// «Alle 5», «tra 10 minuti», «ogni mattina».
    private static func isAtATime(_ words: [String]) -> Bool {
        zip(words, words.dropFirst()).contains { word, next in
            if clock.contains(word) { return next.first?.isNumber == true || hours.contains(next) }
            return word == "ogni" && (days.contains(next) || moments.contains(next) || next.first?.isNumber == true)
        }
    }

    /// The words that say something, without their last vowels («apro», «apri»).
    private static func roots(_ text: String) -> Set<String> {
        Set(TextNormalizer.words(text).filter { !fillers.contains($0) }.map { spoken in
            // An English plural ("links", "drafts").
            let word = spoken.count > 3 && spoken.hasSuffix("s") && !spoken.hasSuffix("ss") ? String(spoken.dropLast()) : spoken
            let root = word.reversed().drop { "aeiou".contains($0) }.reversed()
            return root.count > 1 ? String(root) : word
        })
    }

    // MARK: - Words

    private static func split(_ phrases: [String]) -> [[String]] { phrases.map { $0.split(separator: " ").map(String.init) } }

    private static let fromNowOn = split([
        "d ora in poi", "d ora in avanti", "da ora in poi", "da ora in avanti", "da adesso in poi", "da adesso in avanti", "da oggi in poi", "da oggi in avanti", "da questo momento in poi",
    ])
    private static let remembers = split([
        "ricorda che", "ricordati che", "tieni a mente che", "tieni presente che", "tieni conto che", "memorizza che", "non dimenticare che", "non dimenticarti che", "non ti dimenticare che",
        "non scordare che", "non scordarti che", "non ti scordare che",
    ])
    private static let remembersTo = split(["ricorda di", "ricordati di"])
    private static let rememberIt = split(["ricordatelo", "ricordalo", "tienilo a mente", "memorizzalo"])
    private static let habitual: Set<String> = ["sempre", "mai", "usa", "usare", "uso", "always", "never", "use"]
    private static let writingDown: Set<String> = ["scrivi", "aggiungi", "segna", "annota", "inserisci", "metti", "appunta", "write", "add", "put"]
    private static let toSomeone: Set<String> = ["a", "ad", "al", "allo", "alla", "all", "ai", "agli", "alle", "to"]
    private static let inPlaces: Set<String> = ["nel", "nello", "nella", "nell", "nei", "negli", "nelle", "sul", "sullo", "sulla", "sull", "sui", "sulle"]
    private static let articles: Set<String> = ["il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "quel", "quello", "quella", "questo", "questa", "the", "a", "this", "that"]
    private static let onceOnly: Set<String> = ["quando", "appena", "se", "dopo", "prima", "finche", "subito", "presto", "when", "if", "after", "before"]
    private static let habits: Set<String> = ["usare", "rispondere", "rispondermi", "parlarmi", "chiamarmi", "darmi", "use", "answer"]
    private static let recalls: Set<String> = Set([
        "cosa ti ricordi di me", "cosa ricordi di me", "cosa sai di me", "cosa sai su di me", "cosa ti ho chiesto di ricordare", "cosa ti ho detto di ricordare", "cosa hai memorizzato",
        "cosa hai memorizzato di me", "quali sono le mie preferenze", "quali preferenze ricordi", "le mie preferenze che ricordi",
    ] + ["leggimi", "ripetimi", "ricordami", "mostrami"].map { "\($0) le mie preferenze" })
    /// «Dimmi cosa…», «(mi) dici cosa…».
    private static let telling: Set<String> = ["dimmi", "dici", "dirmi"]
    private static let forgets = split([
        "dimentica che", "dimenticati che", "scorda che", "scordati che", "non ricordare piu che", "non ricordarti piu che", "non tenere piu a mente che",
    ] + ["dimentica", "dimenticati", "scorda", "scordati"].flatMap { verb in
        ["su", "sul", "sulla", "sullo", "sui", "sulle", "sugli", "di", "del", "della", "dei", "delle"].map { "\(verb) quello che ti ho detto \($0)" }
    })
    private static let forgetsAll: Set<String> = Set(["dimentica", "dimenticati", "scorda", "scordati"].flatMap { verb in
        [
            "tutto", "di tutto", "tutto di me", "tutto su di me", "tutto quello che sai di me", "quello che sai di me", "tutto quello che ricordi di me", "tutto quello che ti ho detto di ricordare",
            "le mie preferenze", "tutte le mie preferenze",
        ].map { "\(verb) \($0)" }
    } + ["cancella le mie preferenze", "cancella tutte le mie preferenze"])

    /// Things done in one app or another, each by all its names; the web first.
    private static let kinds: [Set<String>] = [
        ["browser", "internet", "web", "sito", "siti", "link", "links", "pagina", "pagine", "ricerca", "ricerche", "website", "websites", "site", "sites", "webpage", "webpages"], ["posta", "mail", "email", "mails", "emails", "inbox"],
        ["nota", "note", "appunti", "notes"], ["musica", "canzoni", "canzone", "music", "song", "songs", "playlist", "playlists"], ["foto", "immagini", "photos", "photo", "picture", "pictures"], ["mappe", "mappa", "maps", "map", "directions"],
        ["messaggi", "messaggio", "messages", "message", "texts"], ["calendario", "agenda", "calendar", "schedule"], ["promemoria", "reminders", "reminder"], ["contatti", "rubrica", "contacts", "contact"],
        ["documento", "documenti", "bozza", "bozze", "testi", "document", "documents", "draft", "drafts"], ["terminale", "terminal"], ["video", "videos"], ["podcast", "podcasts"], ["libri", "books"],
    ]
    /// Who may command has its own words (`SpeakerMode`).
    private static let commanding: Set<String> = ["ascolta", "ascoltare", "ascoltarmi", "ascolti", "obbedisci", "obbedire", "retta"]
    private static let clock: Set<String> = ["alle", "all", "ore", "tra", "fra", "entro", "dopo", "at", "in"]
    private static let hours: Set<String> = [
        "una", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci", "undici", "dodici", "mezzogiorno", "mezzanotte", "mezz", "mezzora", "un", "qualche", "poco",
    ]
    private static let days: Set<String> = ["giorno", "mattina", "mattino", "pomeriggio", "sera", "notte", "ora", "settimana", "mese", "anno"]
    private static let moments: Set<String> = [
        "oggi", "domani", "dopodomani", "ieri", "stasera", "stamattina", "stamani", "stanotte", "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica",
        "today", "tomorrow", "tonight", "yesterday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    /// Still to be done once, not a way of doing things.
    private static let toDo: Set<String> = ["devo", "dobbiamo", "dovrei", "dovremmo", "appuntamento", "compleanno", "riunione", "scadenza", "scade", "must"]
    private static let reported: Set<String> = ["detto", "chiesto", "parlato", "dicevo", "dicevamo", "parlavo", "parlavamo", "said", "told", "asked"]
    /// «Ricorda che ore sono», «che cosa».
    private static let asking: Set<String> = ["ora", "ore", "cosa", "giorno", "tempo"]
    private static let approvals = ["conferm", "autorizz", "permess", "approv", "confirm"]
    private static let denials: Set<String> = [
        "non", "no", "senza", "mai", "niente", "nessuna", "nessun", "smetti", "smettila", "basta", "salta", "saltare", "evita", "evitare", "togli", "without", "never", "don", "skip", "stop",
    ]
    private static let fillers: Set<String> = [
        "a", "ad", "al", "allo", "alla", "ai", "alle", "in", "nel", "nella", "di", "da", "del", "della", "dei", "delle", "il", "lo", "la", "le", "l", "i", "gli", "un", "uno", "una", "su",
        "sul", "sulla", "con", "col", "per", "e", "ed", "o", "che", "chi", "mi", "ti", "me", "te", "si", "se", "quello", "quella", "questo", "questa", "come", "sempre", "mai", "non", "piu",
        "uso", "usa", "usi", "usare", "usiamo", "voglio", "vorrei", "preferisco", "sono", "vanno", "va", "ho", "hai", "mio", "mia", "miei", "mie", "tutto", "tutti", "tutte", "fai", "falle", "falli",
        "fare", "the", "use", "my", "for", "to", "and",
        "is", "are", "am", "m", "s", "t", "on", "of", "an", "at", "with", "that", "this", "it", "what", "about", "you", "your", "when", "always", "never", "not", "don", "dont", "do", "prefer", "like", "want", "using", "uses", "used", "we", "our",
        "opening", "open", "everything", "all", "from",
    ]
}
