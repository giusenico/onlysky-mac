// OnlySkyCore — «scrivi ciao a tutti», «digita 1234»: what to write is said there, as it is (English: `EnglishTyping`).
//
// Not always: «scrivi la data di oggi» and «scrivi un riassunto» name a text that is not there, «scrivi che arrivo» tells it in other words,
// «scrivi scarpe rosse nella barra di ricerca» says where it goes, «scrivi buongiorno in francese» how. A model has to read those.
//
// What names or tells of a text has no verb of its own: «la mail di Marco», «per ringraziare Laura», «che arrivo tardi». With one it is a sentence, whatever it
// opens with: «la mail te la mando domani», «per me va bene», «in fondo hai ragione» (`ItalianVerbs`).
import Foundation

enum ItalianTyping {
    /// After «scrivi qui:», as after «scrivi:», what follows is the text, whatever it is.
    static func quoted(_ text: String) -> String? {
        guard let mark = text.range(of: #"^\s*(qui|qua|così|questo|esattamente|testualmente)?\s*:"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(text[mark.upperBound...])
    }

    /// «A domani», «a più tardi», «alla prossima»: to nobody, unlike «a Marco».
    static func takesLeave(_ words: [String]) -> Bool {
        words == ["alla", "prossima"] || words.count <= 4 && words[0] == "a" && words.count > 1
            && (["dopo", "presto", "tra", "fra", "piu", "dopodomani", "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica"].contains(words[1]) || OpenMicTables.timeWords.contains(words[1]))
    }

    /// `text`, said after «scrivi», is about what to write rather than the very words.
    static func describes(_ text: String) -> Bool {
        let marked = ItalianVerbs.marked(text)
        let words = TextNormalizer.words(marked)
        guard let first = words.first else { return false }
        if wholes.contains(words.joined(separator: " ")) { return true }
        if sayings.contains(where: { words.starts(with: $0) }) { return false }
        if first == "che" { return !text.contains(where: "?!".contains) && reports(words.dropFirst()) }
        if let answer = describes(fromOpening: words) { return answer }
        // «Qui il titolo»; «qui tutto bene» is a text.
        if ["qui", "qua"].contains(first), words.count > 1, namesText(words.dropFirst()) { return true }
        if first == "di" { return describesAfterOf(words.dropFirst(), isAsked: text.contains("?")) }
        // «La data, l'ora e il luogo»: a list has no verb of its first name.
        let clause = marked.split(separator: ",").first.map { TextNormalizer.words(String($0)) } ?? words
        return namesText(clause[...]) || opensWithPlace(words) || endsWithPlace(words) || endsWithLook(words)
    }

    /// Nil: it opens in no such way.
    private static func describes(fromOpening words: [String]) -> Bool? {
        func rest(_ count: Int) -> ArraySlice<String> { words.dropFirst(count) }
        if let opening = told.first(where: { words.starts(with: $0) }) { return !goesOn(rest(opening.count)) }
        if opensWithPlaceOrSize.contains(where: { words.starts(with: $0) }) { return true }
        let second = words.dropFirst().first ?? ""
        switch words[0] {
        case "qualcosa": return !hasVerb(rest(1))
        case "per" where ["favore", "piacere"].contains(second):
            // «Per favore rispondimi presto»; after «per favore ciao» only the greeting is to be written.
            let next = words.dropFirst(2).first ?? ""
            return !(next == "non" || ItalianVerbs.isImperativeWithPronoun(next) || ItalianVerbs.imperatives.contains(next) && next.count > 3)
        case "per" where second == "me": return namesText(rest(2)) || GrammarTables.typeRefusedFirstWords.contains(words.dropFirst(2).first ?? "") || !hasVerb(rest(2))
        case "per" where words.starts(with: ["per", "dire", "la", "verita"]) || words.starts(with: ["per", "dire", "il", "vero"]): return !hasVerb(rest(4))
        case "per" where purposes.contains(second): return true
        case "meglio" where determiners.contains(second) || second == "quest":
            guard let noun = rest(2).drop(while: qualities.contains).first else { return true }
            return nouns.contains(noun)
        case "tu" where determiners.contains(second) || second == "qualcosa": return namesText(rest(1)) || !hasVerb(rest(1))
        case "lo" where second == "stesso": return namesText(words[...]) || !hasVerb(rest(2))
        case "in" where second == "fondo":
            // «In fondo hai ragione»; «in fondo la firma» says where.
            return toThe.contains(words.dropFirst(2).first ?? "") || determiners.contains(words.dropFirst(2).first ?? "") || !hasVerb(rest(2))
        case "sotto", "sopra":
            // «Sopra il tavolo ci sono le chiavi» is of no page.
            guard determiners.contains(second), let noun = rest(2).first, !nouns.contains(noun), !boxes.contains(noun), !places.contains(noun), !inThePage.contains(noun) else { return true }
            return !hasVerb(rest(3))
        default: return nil
        }
    }

    /// A verb with its person, before anything that would depend on another.
    private static func hasVerb(_ words: ArraySlice<String>) -> Bool {
        words.first { ItalianVerbs.isFinite($0) || conjunctions.contains($0) }.map { !conjunctions.contains($0) } ?? false
    }

    /// «Quello che dici è vero»: past the verb of «che» there is another. «Quello che vedi e leggi» has two of the same.
    private static func goesOn(_ words: ArraySlice<String>) -> Bool {
        let words = words.prefix { !conjunctions.contains($0) }
        return words.indices.filter { ItalianVerbs.isFinite(words[$0]) && ($0 == words.startIndex || !["e", "ed", "o"].contains(words[$0 - 1])) }.count > 1
    }

    /// «La data di oggi», «un breve riassunto»; «la password è segreta» is a text.
    private static func namesText(_ words: ArraySlice<String>) -> Bool {
        guard let determiner = words.first, determiners.contains(determiner) else { return false }
        let rest = words.dropFirst().drop(while: qualities.contains)
        guard let noun = rest.first, nouns.contains(noun) else { return false }
        let after = rest.dropFirst()
        guard isOne.contains(determiner) else { return !isSaidOfIt(after, determiner) }
        // «Un messaggio così non l'ho mai ricevuto», «due messaggi non bastano»; «una nota chiama il dentista» says what to write in it.
        let next = after.drop { $0 == "cosi" }
        return !(next.first == "non" ? isItsVerb(next.dropFirst(), determiner) : next.count < after.count && isItsVerb(next, determiner))
    }

    /// «… te la mando domani», «… non mi convince», «… di Marco inizia alle dieci», of the text named before. Whatever has a subject of its own, is an order
    /// or comes after «a Marta» is what to write in it: «il messaggio a Marta la cena inizia alle otto». In doubt it is not typed: it would have to be taken away by hand.
    private static func isSaidOfIt(_ words: ArraySlice<String>, _ determiner: String) -> Bool {
        var rest = words
        while let first = rest.first {
            if ofWhat.contains(first), rest.count > 2 { rest = rest.dropFirst(2) } else if qualities.contains(first) { rest = rest.dropFirst() } else { break }
        }
        if let to = rest.first, GrammarTables.typeRefusedFirstWords.contains(to) {
            // «La mail a Marco la mando domani», «la lettera al mio capo l'ho scritta».
            return (2...3).contains { count in
                let sent = Array(rest.dropFirst(count).prefix(3))
                return sent.count > 1 && standsFor(determiner).contains(sent[0]) && (sending.contains(sent[1]) || sent.count > 2 && ["ho", "abbiamo"].contains(sent[1]) && isSent.contains(sent[2]))
            }
        }
        rest = rest.drop { ["gia", "ancora", "sempre"].contains($0) }
        return isItsVerb(rest.first == "non" ? rest.dropFirst() : rest, determiner)
    }

    /// The verb right there, and in the number of what is named: «le mail sono arrivate», not «il messaggio sono in ritardo».
    private static func isItsVerb(_ words: ArraySlice<String>, _ determiner: String, afterPronoun: Bool = false) -> Bool {
        guard let verb = words.first else { return false }
        let next = words.dropFirst().first ?? ""
        if standsFor(determiner).contains(verb) {
            // «La consegna», «lo studio» are no pronoun and verb; «le porto» is.
            let isNoun = nouns.contains(next) || ItalianVerbs.nounsAfterArticle.contains(next) && !(["la", "le", "li"].contains(verb) && next.hasSuffix("o"))
            return ItalianVerbs.isAnyForm(next) && !isNoun
        }
        if !afterPronoun, toWhom.contains(verb) { return isItsVerb(words.dropFirst(), determiner, afterPronoun: true) }
        guard ItalianVerbs.isThird(verb) || afterPronoun && verb.hasSuffix("e") && !ItalianVerbs.isAnyForm(verb), !ofNoText.contains(verb), verb.hasSuffix("no") == many.contains(determiner) else { return false }
        // «La nota manca il latte», «la nota chiama il dentista».
        if beforeSubject.contains(verb), determiners.contains(next) { return false }
        return !ItalianVerbs.imperatives.contains(verb) || ofThings.contains(verb) || verb == "parla" && ofWhat.contains(next)
    }

    /// «La mail *la* mando», «il codice te *lo* do», «il numero *l*'ho perso».
    private static func standsFor(_ determiner: String) -> Set<String> {
        switch determiner {
        case "la", "una", "questa", "quella": ["la", "l", "ne"]
        case "l": ["lo", "la", "l", "ne"]
        case "le", "queste", "quelle": ["le", "l", "ne"]
        case "i", "gli", "questi", "quei": ["li", "l", "ne"]
        case let word where many.contains(word): ["li", "le", "l", "ne"]
        default: ["lo", "l", "ne"]
        }
    }

    // MARK: - «Che…», «di…»

    /// «Che arrivo tardi» is to be put in other words; «che disastro», «che stai facendo» are said as they are.
    private static func reports(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return true }
        if exclaimed.contains(first) || asks(words) { return false }
        if reportedFirst.contains(first) || determiners.contains(first) || OpenMicTables.givenNames.contains(first) || OpenMicTables.timeWords.contains(first) { return true }
        // «Che arrivo», but «che regalo».
        if words.count == 1 { return ItalianVerbs.isFinite(first) || moving.contains(first) }
        return ItalianVerbs.isAnyForm(first) || words.contains(where: ItalianVerbs.isFinite)
    }

    /// «Hai», «stai facendo», «hai fatto ieri», «mi racconti», «ti serve», «voto hai preso», «traffico c'è»: after «che» a question, though nothing marks it.
    private static func asks(_ words: ArraySlice<String>) -> Bool {
        func ends(_ count: Int) -> Bool { words.dropFirst(count).allSatisfy { asides.contains($0) || OpenMicTables.timeWords.contains($0) } }
        let (first, second) = (words.first ?? "", words.dropFirst().first ?? "")
        if askedOfYou.contains(first), ends(1) { return true }
        switch first {
        case "stai", "state": return second.hasSuffix("ndo") && !["arrivando", "venendo", "tornando", "partendo", "uscendo", "andando", "dormendo", "lavorando"].contains(second) && ends(2)
        case "hai", "avete": return done.contains(second) && ends(2)
        case "vuoi", "volete", "devi", "dovete": return ["fare", "dire", "mangiare", "bere", "sapere", "vedere", "comprare"].contains(second) && ends(2)
        case "fu": return ["successo", "capitato", "accaduto", "stato"].contains(second) && ends(2)
        case "mi", "ci": return ["racconti", "dici", "consigli", "proponi", "porti", "offri", "prepari", "suggerisci", "raccontate", "dite", "consigliate", "proponete"].contains(second) && ends(2)
        case "ti", "vi": return ["serve", "servono", "prende", "manca", "succede", "sembra", "pare", "va"].contains(second) && ends(2) || ["fu", "sono"].contains(second) && ["successo", "preso", "capitato"].contains(words.dropFirst(2).first ?? "") && ends(3)
        case "si": return ["fa", "dice", "mangia"].contains(second) && ends(2)
        default:
            let isThing = !reportedFirst.contains(first) && !determiners.contains(first) && !OpenMicTables.givenNames.contains(first) && !OpenMicTables.timeWords.contains(first) && !ItalianVerbs.isFinite(first)
            return isThing && (second == "c" || ItalianVerbs.isSecond(second) || second.hasSuffix("iamo"))
        }
    }

    /// «Di nuovo l'oggetto», «di sì», «di venire alle nove» are not written; «di niente», «di dove sei», «di più non posso» are.
    private static func describesAfterOf(_ words: ArraySlice<String>, isAsked: Bool) -> Bool {
        guard let first = words.first else { return true }
        if ofThemselves.contains(first) { return false }
        if ["dove", "chi", "che"].contains(first), words.count > 1, isAsked || words.count <= 3 { return false }
        if ["nuovo", "si", "no"].contains(first) || ItalianVerbs.isInfinitive(first) || first == "non" { return true }
        return !hasVerb(words)
    }

    /// «Nel documento che…», «su Slack che…»; «nel pomeriggio ci sono» is a text.
    private static func opensWithPlace(_ words: [String]) -> Bool {
        guard words.count > 1 else { return false }
        if inTheWords.contains(words[0]) { return !(places.union(boxes)).isDisjoint(with: words[1..<min(4, words.count)]) }
        return ["in", "su"].contains(words[0]) && (GrammarTables.softwareNames.contains(words[1]) || ["note", "mail", "internet"].contains(words[1]))
    }

    /// «Scarpe rosse nella barra di ricerca». A document or a chat only after a few words, and never when it is where something is: «ho messo tutto nella chat».
    private static func endsWithPlace(_ words: [String]) -> Bool {
        if (3...6).contains(words.count), spots.contains(words.suffix(2).joined(separator: " ")) { return true }
        guard let start = words.lastIndex(where: inTheWords.contains), start > 0, words.count - start <= 6 else { return false }
        let place = words[(start + 1)...]
        guard !boxes.isDisjoint(with: place) || start <= 3 && place.count <= 2 && !places.isDisjoint(with: place) else { return false }
        return !isWhereItIs(words[..<start])
    }

    /// «Sono», «è tutto», «trovi tutto», «ho messo le foto»: what comes next is where. After «arrivo subito» it is where to write that.
    private static func isWhereItIs(_ words: ArraySlice<String>) -> Bool {
        if let helper = words.lastIndex(where: helpers.contains), words[(helper + 1)...].prefix(3).contains(where: put.contains) { return true }
        var words = words
        while let last = words.last, last == "scritto" || last == "scritta" || allOfIt.contains(last) { words = words.dropLast() }
        return words.last.map { beings.contains($0) || found.contains($0) } ?? false
    }

    /// «Buongiorno in francese», «il titolo in rosso»; «il conto è in rosso» is a text.
    private static func endsWithLook(_ words: [String]) -> Bool {
        guard words.count > 2, words[words.count - 2] == "in", looks.contains(words[words.count - 1]) else { return false }
        var before = words.dropLast(2)
        while let last = before.last, before.count > 1, last == "scritto" || last == "scritta" || allOfIt.contains(last) { before = before.dropLast() }
        return !(before.last.map { beings.contains($0) || speaking.contains($0) } ?? false)
    }

    private static func phrases(_ list: [String]) -> [[String]] { list.map { $0.split(separator: " ").map(String.init) } }

    private static let wholes: Set<String> = ["che", "di", "questo", "questa", "quello", "quella", "tutto", "tutto questo", "lo stesso", "la stessa cosa", "appunti", "qualcosa", "ancora", "meglio", "in italiano", "in inglese",
        "punto", "virgola", "due punti", "punto e virgola", "punto interrogativo", "punto di domanda", "punto esclamativo", "trattino", "chiocciola", "spazio"]
    /// Texts, though they open as something else does.
    private static let sayings = phrases([
        "in grande stile", "in alto i calici", "in alto mare", "sotto casa", "sotto pressione", "sotto controllo", "due punti di vista", "le idee chiare", "per me no", "per me si", "per me ok", "per me uguale", "per me niente",
    ])
    private static let told = phrases(["tutto quello che", "tutto quel che", "tutto cio che", "quello che", "quel che", "cio che"])
    private static let opensWithPlaceOrSize = phrases(["tutto quello", "tutto cio", "piu grande", "piu piccolo", "piu in grande", "in grande", "in piccolo", "in cima", "in alto", "in basso", "qui sotto", "qui sopra"])
    private static let purposes: Set<String> = ["ringraziare", "dire", "dirgli", "dirle", "chiedere", "confermare", "avvisare"]
    private static let toThe: Set<String> = ["al", "allo", "alla", "all", "ai", "agli", "alle"]
    private static let inThePage: Set<String> = ["foto", "immagine", "logo", "tabella", "linea", "video", "disegno", "grafico", "intestazione"]
    /// What follows has a verb of its own.
    private static let conjunctions: Set<String> = ["che", "chi", "cui", "dove", "quando", "come", "perche", "se"]
    /// «Che bello», «che ne dici», «che ore sono»: said as they are.
    private static let exclaimed: Set<String> = [
        "bello", "bella", "belli", "belle", "bel", "bell", "bei", "brutto", "brutta", "buono", "buona", "bravo", "brava", "bravi", "carino", "carina", "strano", "strana", "peccato", "noia", "caldo", "freddo", "fame", "sonno", "ridere", "gioia",
        "meraviglia", "sorpresa", "spettacolo", "giornata", "figata", "fortuna", "sfortuna", "emozione", "schifo", "palle", "roba", "dire", "ore", "ora", "giorno", "tempo", "ne", "fai", "fate", "fa", "dici", "dite", "vuoi", "volete", "succede", "combini", "cosa",
    ]
    /// Who or when it is about: a thing told, not a thing named.
    private static let reportedFirst: Set<String> = [
        "io", "tu", "lui", "lei", "noi", "voi", "loro", "mi", "ti", "ci", "vi", "si", "ne", "non", "se", "anche", "forse", "poi", "ora", "adesso", "qui", "qua", "li", "la", "sempre", "mai", "gia", "ancora", "tutto", "tutti", "tutte", "tutta", "nessuno", "niente", "nulla",
        "questo", "questa", "quello", "quella", "quando", "dopo", "prima", "presto", "tardi", "magari", "quindi", "insieme", "appena", "a", "ad", "al", "alle", "alla", "in", "per", "con", "su", "da", "dal", "di", "nel", "nella", "mamma", "papa", "nonna", "nonno", "purtroppo", "finalmente", "va", "vai",
        "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica", "dopodomani", "piu", "solo", "proprio", "pure", "comunque", "sicuramente", "probabilmente", "c",
    ]
    private static let moving: Set<String> = ["arrivo", "arrivi", "passo", "passi", "parto", "parti", "parte", "porto", "porti", "resto", "resti", "vivo", "salvo"]
    /// What they are asked without saying what: «che cerchi», not «che vieni».
    private static let askedOfYou: Set<String> = [
        "hai", "avete", "fai", "fate", "dici", "dite", "pensi", "pensate", "cerchi", "cercate", "vuoi", "volete", "mangi", "mangiate", "leggi", "leggete", "guardi", "guardate", "scrivi", "scrivete", "prendi", "prendete", "porti", "portate",
        "bevi", "bevete", "vedi", "vedete", "combini", "combinate", "aspetti", "aspettate", "cucini", "prepari", "studi", "ascolti", "consigli", "proponi", "succede",
    ]
    private static let done: Set<String> = [
        "fatto", "detto", "preso", "deciso", "combinato", "mangiato", "visto", "letto", "scelto", "comprato", "trovato", "capito", "risposto", "sognato", "ordinato", "preparato", "scritto", "sentito", "bevuto", "pensato",
    ]
    private static let asides: Set<String> = ["di", "bello", "buono", "nuovo", "ora", "adesso", "li", "la", "qui", "qua", "poi", "tu", "voi", "sera", "mattina", "pomeriggio", "notte", "questa", "questo", "weekend", "scorsa", "scorso", "nel", "tempo", "libero", "a", "cena", "pranzo", "colazione"]

    /// «Di nuovo l'oggetto», «di sì» are not written; «di niente» is.
    private static let ofThemselves: Set<String> = ["niente", "nulla", "sicuro", "certo", "solito", "corsa", "recente", "la", "qua", "qui", "fronte"]

    private static let determiners: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "dei", "delle", "degli", "due", "tre", "quattro", "cinque", "dieci", "qualche", "alcune", "alcuni", "questo", "questa", "questi", "queste", "quel", "quella", "quelle", "quei",
    ]
    private static let qualities: Set<String> = [
        "mio", "mia", "miei", "mie", "tuo", "tua", "suo", "sua", "nostro", "nostra", "altro", "altra", "altri", "altre", "stesso", "stessa", "solito", "solita", "nuovo", "nuova", "breve", "brevi", "lungo", "lunga", "corto", "corta", "piccolo", "piccola",
        "bel", "bell", "bella", "belle", "bello", "buon", "buona", "carina", "carino", "simpatico", "simpatica", "semplice", "veloce", "rapido", "rapida", "formale", "seguente", "primo", "prima", "ultimo", "ultima", "prossimo", "prossima",
    ]
    private static let nouns: Set<String> = [
        "data", "ora", "indirizzo", "nome", "cognome", "password", "codice", "numero", "telefono", "cellulare", "iban", "email", "mail", "messaggio", "messaggi", "risposta", "risposte", "lettera", "post", "commento", "commenti", "nota", "note", "tweet", "sms",
        "promemoria", "riassunto", "riepilogo", "sintesi", "lista", "elenco", "titolo", "titoli", "sottotitolo", "oggetto", "testo", "frase", "frasi", "parola", "parole", "righe", "riga", "paragrafo", "paragrafi", "punti", "idee", "poesia", "storia", "racconto",
        "favola", "canzone", "articolo", "saggio", "tema", "relazione", "report", "rapporto", "recensione", "descrizione", "didascalia", "introduzione", "conclusione", "conclusioni", "presentazione", "biografia", "curriculum", "discorso", "appunti", "auguri",
        "ringraziamento", "ringraziamenti", "saluti", "biglietto", "invito", "scuse", "ricetta", "programma", "script", "funzione", "formula", "comando", "traduzione", "resto", "seguito", "finale", "inizio", "bozza", "contenuto", "link", "firma", "utente", "username",
    ]
    private static let isOne: Set<String> = ["un", "uno", "una", "dei", "delle", "degli", "due", "tre", "quattro", "cinque", "dieci", "qualche", "alcune", "alcuni"]
    private static let many: Set<String> = ["i", "gli", "le", "questi", "queste", "quei", "quelle", "dei", "delle", "degli", "due", "tre", "quattro", "cinque", "dieci", "alcune", "alcuni"]
    private static let ofWhat: Set<String> = ["di", "d", "del", "dello", "della", "dell", "dei", "degli", "delle"]
    private static let toWhom: Set<String> = ["mi", "ti", "ci", "vi", "si", "gli", "me", "te", "ce", "ve", "se", "m", "t", "v", "s"]
    private static let sending: Set<String> = ["mando", "mandiamo", "invio", "inviamo", "scrivo", "scriviamo", "spedisco", "spediamo", "preparo"]
    private static let isSent: Set<String> = ["mandato", "mandata", "inviato", "inviata", "scritto", "scritta", "spedito", "spedita"]
    private static let ofNoText: Set<String> = ["piove", "nevica", "dispiace"]
    /// Their subject often comes after them.
    private static let beforeSubject: Set<String> = ["arriva", "parte", "viene", "esce", "manca", "inizia", "comincia", "finisce", "serve", "basta", "scade", "apre", "chiude"]
    /// Said of things; the others that sound like an order («chiama», «compra», «porta») are one.
    private static let ofThings: Set<String> = ["va", "fa", "sta", "inizia", "comincia", "arriva", "costa", "funziona", "manca", "basta", "sembra", "diventa", "dura", "spetta", "importa", "interessa", "riguarda", "significa"]

    private static let spots: Set<String> = ["in fondo", "in cima", "in alto", "in basso", "qui sotto", "qui sopra"]
    private static let inTheWords: Set<String> = ["nel", "nello", "nella", "nell", "sul", "sullo", "sulla", "sull"]
    private static let boxes: Set<String> = ["barra", "campo", "casella", "cella", "modulo", "oggetto", "titolo", "ricerca", "riga", "colonna"]
    private static let places: Set<String> = ["documento", "chat", "nota", "note", "foglio", "file", "terminale", "mail", "email", "messaggio", "finestra", "commento", "pagina", "testo", "corpo", "conversazione", "gruppo", "browser", "post"]
    private static let beings: Set<String> = ["fu", "sarebbe", "sono", "sei", "siamo", "siete", "era", "erano", "ero", "sta", "stanno", "resta", "saranno", "giochiamo", "giocano", "gioca"]
    private static let found: Set<String> = ["trovi", "trovate", "trova", "guarda", "guardate", "leggi", "leggete", "vedi", "vedete", "metto", "mettiamo", "lascio", "scrivo", "vediamo", "sentiamo"]
    private static let helpers: Set<String> = ["fu", "ho", "hai", "ha", "abbiamo", "avete", "hanno", "sono", "sei", "siamo", "avevo", "aveva"]
    private static let put: Set<String> = [
        "messo", "messa", "messi", "messe", "scritto", "scritta", "trovato", "letto", "visto", "lasciato", "lasciata", "mandato", "caricato", "salvato", "aggiunto", "inserito", "copiato", "risposto", "allegato", "inviato", "condiviso", "spiegato", "detto", "parlato",
    ]
    private static let allOfIt: Set<String> = ["tutto", "tutta", "tutti", "tutte", "gia", "ancora", "sempre", "solo", "anche", "pure", "completamente"]
    private static let speaking: Set<String> = ["parlo", "parli", "parla", "parliamo", "parlano", "parlato", "rispondo", "rispondi", "risposto", "scrivo", "detto", "canta", "cantano"]
    private static let looks: Set<String> = [
        "italiano", "inglese", "francese", "tedesco", "spagnolo", "portoghese", "giapponese", "cinese", "russo", "arabo", "olandese", "polacco", "greco", "turco", "coreano", "latino", "grassetto", "corsivo", "maiuscolo", "minuscolo", "stampatello", "rosso", "blu", "verde",
    ]
}
