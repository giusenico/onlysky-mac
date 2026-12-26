// OnlySkyCore — what is asked of the text the owner has selected («traduci questo in inglese», «accorcialo», «tutto maiuscolo»), in both
// languages. Whole sentences only: with anything more in them they are the planner's, as they are when no text is selected.
import Foundation

public enum SelectedTextOrder: Equatable, Sendable {
    public enum LetterCase: Equatable, Sendable { case upper, lower, initials }
    public enum Unit: Equatable, Sendable { case words, characters }

    /// The language's name in English.
    case translate(into: String)
    case shorten, formal, informal, simplify, correct
    /// These answer and change nothing.
    case summarize, readAloud, count(Unit)
    /// What the Mac does by itself.
    case replace(String, with: String)
    case letterCase(LetterCase)
}

public enum SelectedTextPhrases {
    public static func order(in utterance: String) -> SelectedTextOrder? {
        let said = OnlySkyName.dropped(from: utterance)
        let words = InstantGrammar.stripFillers(TextNormalizer.words(said)).joined(separator: " ")
        guard !words.isEmpty, words.count <= maxLength else { return nil }
        for (form, order) in forms {
            guard let match = form.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) else { continue }
            let found = match.numberOfRanges > 1 ? Range(match.range(at: 1), in: words).map { String(words[$0]) } ?? "" : ""
            if let order = order(found) { return order }
        }
        return replacement(in: said)
    }

    /// Whether it says which text it is about («mettilo», «questo messaggio»): «maiuscole» alone, with nothing selected, may be about anything.
    public static func namesText(in utterance: String) -> Bool {
        let words = TextNormalizer.words(OnlySkyName.dropped(from: utterance)).joined(separator: " ")
        return namedText.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) != nil
    }

    private static let namedText = try! NSRegularExpression(
        pattern: #"\b(?:(?:metti|scrivi|trasforma|rendi|fai|fa)l?l[oa]|quest[oa]|quell[oa]|testo|paragrafo|frase|selezione|parte|messaggio|che ho|this|that|it|text|sentence|paragraph|selection|message|what i)\b"#
    )

    /// As it was said: the two words are looked for and written with their accents and capitals. With a place, a second order or which one of them
    /// it is meant for, nil: only the planner can do what was said, and here those words would end up in the owner's text.
    private static func replacement(in said: String) -> SelectedTextOrder? {
        guard let match = replaceForm.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)),
              let old = Range(match.range(at: 1), in: said).flatMap({ part(said[$0]) }), let new = Range(match.range(at: 2), in: said).flatMap({ part(said[$0]) }) else { return nil }
        let (what, by) = (TextNormalizer.words(old.text), TextNormalizer.words(new.text))
        guard old.isQuoted || what.count < 2 || whichOne.isDisjoint(with: what.prefix(2)),
              new.isQuoted || by.count <= maxBareWords && moreToDo.isDisjoint(with: by.dropFirst()) else { return nil }
        return .replace(old.text, with: new.text)
    }

    /// One of the two, without the quotes around it. Nil: nothing, or it goes on after them or after a comma.
    private static func part(_ said: Substring) -> (text: String, isQuoted: Bool)? {
        let text = said.trimmingCharacters(in: .whitespaces)
        guard let first = text.first else { return nil }
        if let closing = quotes[first], text.count > 1 {
            let inside = text.dropFirst().dropLast()
            guard let last = text.last, closing.contains(last), !inside.contains(where: closing.contains) || first == "'" || first == "‘" else { return nil }
            let words = inside.trimmingCharacters(in: .whitespaces)
            return words.isEmpty ? nil : (words, true)
        }
        guard !text.contains(where: { quotes[$0] != nil && !"'‘".contains($0) }), text.range(of: #"[,;:.!?…](?:\s|$)"#, options: .regularExpression) == nil else { return nil }
        return (text, false)
    }

    private static let quotes: [Character: String] = ["\"": "\"", "“": "”\"", "«": "»", "„": "“”", "‘": "’'", "'": "'’"]
    /// Of a new text with no quotes around it, more than this may be about something else.
    private static let maxBareWords = 3
    private static let whichOne: Set<String> = [
        "primo", "prima", "primi", "prime", "secondo", "seconda", "terzo", "terza", "quarto", "quarta", "quinto", "quinta", "ultimo", "ultima", "ultimi", "ultime", "penultimo",
        "penultima", "prossimo", "prossima", "solo", "soltanto", "first", "second", "third", "fourth", "fifth", "last", "next", "only",
    ]
    /// After the first word of the new text: where, when, how many times, what else.
    private static let moreToDo: Set<String> = [
        "e", "ed", "o", "oppure", "ma", "poi", "quindi", "che", "in", "nel", "nello", "nella", "nell", "nei", "negli", "nelle", "a", "al", "allo", "alla", "all", "ai", "agli", "alle",
        "su", "sul", "sullo", "sulla", "sull", "sui", "sugli", "sulle", "da", "dal", "dalla", "per", "con", "tra", "fra", "quando", "se", "dove", "ogni", "tutto", "tutta", "tutti",
        "tutte", "ovunque", "dovunque", "dappertutto", "sempre", "subito", "adesso", "ora", "anche", "solo", "soltanto", "qui", "qua", "prima", "dopo", "volta", "volte",
        "and", "or", "but", "then", "that", "at", "on", "into", "to", "from", "for", "with", "by", "when", "if", "where", "everywhere", "throughout", "every", "each", "all", "always",
        "now", "also", "only", "here", "there", "before", "after", "once", "twice", "time", "times",
    ]

    private static let maxLength = 120

    // MARK: - Forms

    /// «Lo», «questo», «la frase», «quello che ho selezionato»: never «la pagina» or «la mail», which are what is on the screen.
    private static let clitic = "(?:lo|la|melo|mela)"
    private static let italian = #"(?:quest[oa]|quello|(?:il|questo|quel) (?:testo|paragrafo)(?: (?:selezionato|evidenziato))?|(?:la|questa|quella) (?:frase|selezione|parte)(?: (?:selezionata|evidenziata))?|(?:quello|cio|la parte) che (?:ho|e) (?:selezionat|evidenziat)[oa])"#
    private static let english = #"(?:this|that|it|(?:the|this|that) (?:selected |highlighted )?(?:text|sentence|paragraph|selection)|what i(?: ve| have)? (?:selected|highlighted)|what s (?:selected|highlighted))"#

    private static let forms: [(NSRegularExpression, @Sendable (String) -> SelectedTextOrder?)] = {
        let languageNames = "(" + languages.keys.joined(separator: "|") + ")"
        let (it, en) = (italian, english)
        @Sendable func into(_ name: String) -> SelectedTextOrder? { languages[name].map { .translate(into: $0) } }
        @Sendable func become(_ tone: String) -> SelectedTextOrder? { tones[tone] }
        let tone = "(" + tones.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
        let mistakesIn = "(?: (?:in|di|a|nel testo|del testo)(?: \(it))?)?"
        let aloud = "(?: ad alta voce| a voce alta)"
        let turning = "(?:(?:make|put|turn|convert|change|write)(?: (?:\(en)|(?:the|this|my) message))? )?"
        let table: [(String, @Sendable (String) -> SelectedTextOrder?)] = [
            ("traduci(?:mi|\(clitic))?(?: \(it))? in \(languageNames)(?: \(it))?", into),
            ("(?:riscrivi|metti)(?:\(clitic)| \(it)) in \(languageNames)", into),
            ("translate(?: \(en))? (?:in|into|to) \(languageNames)", into),
            ("(?:put|rewrite) \(en) (?:in|into) \(languageNames)", into),
            ("(?:rendi|fai|fa|riscrivi)(?:[lm]?\(clitic)| \(it)) (?:in modo |con un tono )?(?:un po )?\(tone)", become),
            ("(?:make|rewrite) \(en) (?:sound )?(?:in an? )?(?:a bit |a little )?\(tone)(?: tone| way| style)?", become),
            ("accorcia\(clitic)?(?: \(it))?(?: un po)?", { _ in .shorten }),
            ("shorten(?: \(en))?(?: a bit| a little)?|cut \(en) down", { _ in .shorten }),
            ("semplifica\(clitic)?(?: \(it))?|simplify(?: \(en))?", { _ in .simplify }),
            ("correggi(?:\(clitic)| \(it))|(?:correct|proofread) \(en)", { _ in .correct }),
            ("(?:correggi|sistema|togli)(?:mi)? (?:gli errori|gli sbagli)(?: di (?:battitura|ortografia|grammatica)| ortografici| grammaticali)?\(mistakesIn)", { _ in .correct }),
            ("(?:correggi|sistema)(?:mi)? (?:l ortografia|la grammatica|la punteggiatura)\(mistakesIn)", { _ in .correct }),
            ("(?:fix|correct) (?:the |any |all the |my )?(?:mistakes|errors|typos|spelling|grammar|punctuation)(?: (?:in|of) \(en))?", { _ in .correct }),
            ("riassumi(?:mi|\(clitic))?(?: \(it))?(?: in (?:breve|poche parole))?", { _ in .summarize }),
            ("(?:fammi|fanne|dammi|fammene) un riassunto(?: di \(it))?", { _ in .summarize }),
            ("summari[sz]e(?: \(en))?(?: for me| briefly)?|sum (?:\(en) up|up \(en))|(?:give me|make) a summary(?: of \(en))?", { _ in .summarize }),
            ("leggi(?:(?:mi|\(clitic))\(aloud)|\(clitic)|(?:mi)? \(it)\(aloud)?|\(aloud)(?: \(it))?)", { _ in .readAloud }),
            ("read (?:me )?\(en)(?: to me)?(?: out loud| aloud)?|read (?:out loud|aloud)(?: \(en))?", { _ in .readAloud }),
            ("(?:quante parole|conta(?:mi)? le parole)\(countEnd(it))|how many words\(countEnd(en))|count the words(?: (?:in|of) \(en))?", { _ in .count(.words) }),
            ("(?:quanti caratteri|conta(?:mi)? i caratteri)\(countEnd(it))|how many characters\(countEnd(en))|count the characters(?: (?:in|of) \(en))?", {
                _ in .count(.characters)
            }),
            ("(?:\(toCase) )?(?:tutt[oa] )?(?:in |a )?(?:lettere )?(maiuscol[oae]|minuscol[oae])(?: (?:\(it)|(?:il|questo) messaggio))?", { .letterCase($0.hasPrefix("maiuscol") ? .upper : .lower) }),
            ("(?:\(toCase) )?(?:con )?(?:le )?iniziali maiuscole(?: (?:\(it)|(?:il|questo) messaggio))?", { _ in .letterCase(.initials) }),
            ("\(turning)(?:all )?(?:in |into |to )?(?:all )?(uppercase|upper case|caps|capital letters|capitals|lowercase|lower case|small letters)", {
                .letterCase($0.hasPrefix("lower") || $0.hasPrefix("small") ? .lower : .upper)
            }),
            ("\(turning)(?:in |into |to )?title case|capitali[sz]e (?:\(en)|each word|every word)", { _ in .letterCase(.initials) }),
        ]
        return table.map { (try! NSRegularExpression(pattern: "^(?:\($0.0))$"), $0.1) }
    }()

    private static let toCase = "(?:metti|scrivi|trasforma|rendi|fai|fa)(?:l?\(clitic)| \(italian)| (?:il|questo) messaggio)"

    /// «… ci sono in questo testo», "… does this have".
    private static func countEnd(_ object: String) -> String {
        "(?: (?:sono|ci sono|e|ha|contiene|are there|is|are|does|has))?(?: (?:in |di |del |nel )?(?:qui|testo|here|\(object)))?(?: have)?"
    }

    /// The selected text itself is no other place.
    private static let inThisText = #"(?:\s+(?:in (?:quest[oa]|quel|quella) (?:testo|paragrafo|frase|parte|selezione|messaggio)|nel testo(?: (?:selezionato|evidenziato))?|nella selezione|in (?:the|this|that) (?:(?:selected|highlighted) )?(?:text|sentence|paragraph|selection|message)|qui|here))?"#

    private static let replaceForm = try! NSRegularExpression(
        pattern: #"^\W*(?:(?:ok|okay|per favore|please)\W+)?(?:sostituisci|rimpiazza|replace)\s+(?:(?:ogni|la parola|tutte le parole|every|the word)\s+)?(.+?)\s+(?:con|with)\s+(?:(?:la parola|the word)\s+)?(.+?)"# + inThisText
            + #"(?:[\s,]+(?:per favore|grazie|please|thanks))?[\s.!?]*$"#,
        options: [.caseInsensitive]
    )

    private static let tones: [String: SelectedTextOrder] = {
        var table: [String: SelectedTextOrder] = [:]
        func add(_ order: SelectedTextOrder, _ phrases: String...) { phrases.forEach { table[$0] = order } }
        add(.shorten, "piu corto", "piu corta", "piu breve", "piu conciso", "piu concisa", "piu sintetico", "piu sintetica", "meno lungo", "meno lunga", "shorter", "briefer", "more concise")
        add(.formal, "piu formale", "piu professionale", "piu educato", "piu educata", "piu cortese", "formale", "more formal", "more formally", "more professional", "more polite", "formal")
        add(.informal, "meno formale", "piu informale", "piu amichevole", "piu colloquiale", "informale", "less formal", "more casual", "more informal", "friendlier", "more friendly", "casual", "informal")
        add(.simplify, "piu semplice", "piu chiaro", "piu chiara", "piu facile da leggere", "simpler", "clearer", "more clear", "easier to read")
        return table
    }()

    private static let languages: [String: String] = {
        var table: [String: String] = [:]
        for (name, spoken) in [
            ("English", "inglese"), ("Italian", "italiano"), ("French", "francese"), ("Spanish", "spagnolo"), ("German", "tedesco"), ("Portuguese", "portoghese"),
            ("Dutch", "olandese"), ("Russian", "russo"), ("Ukrainian", "ucraino"), ("Polish", "polacco"), ("Romanian", "rumeno"), ("Greek", "greco"), ("Turkish", "turco"),
            ("Chinese", "cinese"), ("Japanese", "giapponese"), ("Korean", "coreano"), ("Arabic", "arabo"), ("Hebrew", "ebraico"), ("Hindi", "hindi"), ("Swedish", "svedese"),
            ("Danish", "danese"), ("Norwegian", "norvegese"), ("Finnish", "finlandese"), ("Czech", "ceco"), ("Hungarian", "ungherese"), ("Croatian", "croato"),
            ("Albanian", "albanese"), ("Catalan", "catalano"), ("Latin", "latino"),
        ] {
            table[spoken] = name
            table[name.lowercased()] = name
        }
        return table
    }()
}
