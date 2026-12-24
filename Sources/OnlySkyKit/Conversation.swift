// OnlySkyKit — talking with OnlySky: which sentences ask to be answered rather than acted on.
//
// Routing rule (every input path: open microphone, push-to-talk, typed): after the grammar (stop words,
// background requests and instant commands keep their routes), a sentence that asks for an answer goes to the
// planner, which answers in writing, never to the element matcher or the Haiku executor. It asks for an answer
// when it is
// - a question (Core's `OpenMicFilter.isQuestion`: it ends with "?" or is a screen question or an opinion ask,
//   and does not open with a request verb: «che ore sono?», «cosa c'è scritto qui», «il file è salvato?»), or a
//   sentence that opens with an interrogative word, as speech recognition does not always write the "?" («che
//   ore sono», «scusa, dove sono i download», «sai che ore sono»);
// - an explanation, summary, translation or description request («spiegami questo errore», «riassumi la
//   pagina», «traducilo», «dimmi cosa c'è scritto», «explain this»): one of `answerVerbForms` within the first
//   `answerVerbWindow` words, or after «e» / «poi» anywhere («apri la mail e dimmi chi ha scritto»);
// - a request to read, check, compare, look at or report something, in any app or page (`asksToBeTold`: «controlla il
//   calendario», «apri la chat, vedi se mi ha risposto»);
// - a request to be shown or taught how or where, or to mark something on the screen (`asksToBeShown`: «mostrami dove si attiva…»,
//   «insegnami a…», «cerchia gli errori»): only the planner points and draws. «Mostrami le foto» opens them, as ever;
// - conversation (Core's `OpenMicFilter.isTalk`, or an acknowledgement: «ieri ho visto un bel sito», «grazie
//   mille»), OnlySky's name in front ignored.
// Before that, what only wants words (`wantsOnlyWords`: talk, a general question) gets a quick written reply with no
// screen read (`Session+Talk`).
// A request phrased as a question stays a request («puoi aprire la mail?»). A sentence wrongly taken for a question
// costs a planner request; a question wrongly taken for a command would reach the executor, which cannot answer.
import Foundation
import OnlySkyCore

enum Conversation {
    private static let filter = OpenMicFilter()

    static func asksForAnswer(_ utterance: String) -> Bool {
        if filter.isQuestion(utterance) { return true }
        let unnamed = withoutName(utterance)
        let words = TextNormalizer.normalize(unnamed).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return false }
        let opening = opened(words).prefix(2)
        if let first = opening.first, interrogatives.contains(first), opening.count > 1 || first != "che" { return true }
        let head = Array(words.prefix(answerVerbWindow))
        if head.contains(where: answerVerbForms.contains) { return true }
        if zip(words, words.dropFirst()).contains(where: { joiners.contains($0) && answerVerbForms.contains($1) }) { return true }
        if zip(head, head.dropFirst()).contains(where: { $0 == "tell" && $1 == "me" }) { return true }
        if asksToBeTold(unnamed) || asksToBeShown(words) { return true }
        if filter.isTalk(unnamed) { return true }
        return filter.judge(unnamed, context: OpenMicContext(inConversation: true)) == .ignore(.acknowledgement)
    }

    /// What was asked for is what will be found, in any app or page: the executor could open it, but not say it. In any clause
    /// - telling: «… e se riesci dimmi chi li ha scritti», «fammi sapere chi ha scritto», «fammi un riassunto»;
    /// - reading and checking, first in it: «leggi l'ultimo messaggio», «controlla il calendario», «analizza questo documento»;
    /// - looking at something: «vedi un attimo le notifiche», «guarda se è arrivato». «Guarda, apri Safari» looks at nothing.
    private static func asksToBeTold(_ utterance: String) -> Bool {
        let marked = utterance.replacingOccurrences(of: #"(?i)\s(?:e|ed|poi|and|then)\s"#, with: ";", options: .regularExpression)
        return marked.split(whereSeparator: { ".,;:?!".contains($0) }).contains { clause in
            let words = TextNormalizer.normalize(String(clause)).split(separator: " ").map(String.init)
            for (index, word) in words.enumerated() {
                let after = words[(index + 1)...]
                if tellingVerbs.contains(word) || EnglishPhrases.findsOut(words, at: index), let next = after.first,
                   next == "se" || next == "if" || interrogatives.contains(next) && next != "che" { return true }
                if givingVerbs.contains(word), after.drop(while: { $0 == "me" }).prefix(3).contains(where: reports.contains) { return true }
            }
            let said = EnglishPhrases.look(asked(words))
            guard let verb = said.first else { return false }
            if readingVerbs.contains(verb) { return said.count > 1 || verb.count > 7 }
            guard lookingVerbs.contains(verb) else { return false }
            guard let next = said.dropFirst().drop(while: softWords.contains).first else { return false }
            return pointers.contains(next) || interrogatives.contains(next)
        }
    }

    /// `words`: normalized, without OnlySky's name.
    static func asksToBeShown(_ words: [String]) -> Bool {
        let said = asked(words)
        guard let verb = said.first else { return false }
        let after = said.dropFirst()
        if EnglishPhrases.asksToBeShown(verb, after) { return true }
        if !after.isEmpty, ["guidami", "guidarmi"].contains(verb) || markingVerbs.contains(verb) { return true }
        // «Insegnami a…», not «insegnami una poesia».
        if teachingVerbs.contains(verb), let next = after.first(where: { $0 != "me" }), ["a", "ad", "come", "dove"].contains(next) { return true }
        if drawingVerbs.contains(verb), after.prefix(4).contains(where: markNames.contains) { return true }
        if after.prefix(5).contains(where: keptOnScreen.contains), givingVerbs.contains(verb) || keepingVerbs.contains(verb) { return true }
        // «Fammi vedere dove…», «mostrami come…», «show me where…».
        var shown = after
        if givingVerbs.contains(verb), after.first == "vedere" { shown = after.dropFirst() } else if !showingVerbs.contains(verb) { return false }
        return shown.drop { softWords.contains($0) || $0 == "me" }.first.map { ["dove", "come", "where", "how"].contains($0) } ?? false
    }

    /// It opens with something only an app can be told to do («clicca…», «scorri…»), and names none of OnlySky's own drawings («copia la freccia»).
    static func isSurelyForAnApp(_ utterance: String) -> Bool {
        let words = TextNormalizer.normalize(withoutName(utterance)).split(separator: " ").map(String.init)
        return markNames.union(keptOnScreen).isDisjoint(with: words) && asked(words).first.map(appVerbs.contains) ?? false
    }

    /// `words` from the question on: without what only leads to it.
    private static func opened(_ words: [String]) -> ArraySlice<String> {
        let said = words.drop { leadIns.contains($0) }
        // «So how…», «so what…»; «so che…» in Italian knows it already.
        guard said.first == "so", let next = said.dropFirst().first, englishInterrogatives.contains(next) else { return said }
        return said.dropFirst()
    }

    /// `words` from the verb of the request on.
    private static func asked(_ words: [String]) -> ArraySlice<String> {
        EnglishPhrases.withoutPreamble(words.drop { leadIns.contains($0) || softWords.contains($0) })
    }

    private static let appVerbs: Set<String> = [
        "apri", "aprimi", "clicca", "cliccare", "premi", "scorri", "seleziona", "copia", "incolla", "cerca", "vai", "torna", "scarica", "salva",
        "open", "click", "press", "scroll", "select", "copy", "paste", "search", "go", "download", "save", "type",
    ]

    private static let showingVerbs: Set<String> = ["mostrami", "mostrarmi", "mostri", "indicami", "indicarmi", "indichi", "show"]
    private static let teachingVerbs: Set<String> = ["insegnami", "insegnarmi", "insegni"]
    private static let markingVerbs: Set<String> = [
        "cerchia", "cerchiami", "cerchiare", "cerchiarmi", "cerchiamelo", "cerchialo", "cerchiali", "cerchi", "sottolinea", "sottolineami", "sottolineare",
        "sottolinearmi", "sottolinealo", "sottolinei", "evidenzia", "evidenziami", "evidenziare", "evidenziarmi", "evidenzialo", "evidenziali", "evidenzi",
    ]
    private static let drawingVerbs: Set<String> = ["disegna", "disegnami", "disegnare", "disegnarmi", "metti", "mettimi", "mettere", "fai", "fammi", "draw"]
    private static let markNames: Set<String> = ["freccia", "frecce", "cerchio", "cerchi", "riquadro", "arrow", "arrows", "circle", "circles"]
    private static let keepingVerbs: Set<String> = ["tieni", "tienimi", "tenere", "segna", "segnami", "crea", "creami", "prepara", "preparami", "metti", "mettimi", "keep", "make"]
    private static let keptOnScreen: Set<String> = ["checklist", "punteggio", "scoreboard"]

    private static let tellingVerbs: Set<String> = [
        "dire", "dirmi", "dimmi", "dici", "sapere", "capire", "raccontami", "raccontarmi", "know", "tell", "me",
    ]
    private static let givingVerbs: Set<String> = ["fammi", "farmi", "dammi", "darmi", "fai", "fare", "give", "make"]
    private static let reports: Set<String> = [
        "riassunto", "sintesi", "elenco", "lista", "analisi", "panoramica", "confronto", "punto", "resoconto", "summary", "overview",
        "rundown", "recap", "breakdown", "comparison", "analysis", "list",
    ]
    private static let readingVerbs: Set<String> = [
        "leggi", "leggere", "rileggi", "analizza", "analizzare", "analizzami", "controlla", "controllare", "controllami", "verifica",
        "verificare", "esamina", "esaminare", "confronta", "confrontare", "valuta", "valutare", "read", "check", "analyze", "analyse",
        "review", "compare", "identifica", "identificare", "individua", "individuare", "studia", "studiare", "esplora", "esplorare", "verify", "examine", "inspect",
        "identify", "evaluate", "list",
    ]
    private static let lookingVerbs: Set<String> = ["vedi", "vedere", "guarda", "guardare", "guardami", "look", "see"]
    /// Between the verb and what is looked at, or before the verb («puoi», «mi»).
    private static let softWords: Set<String> = [
        "un", "attimo", "attimino", "po", "momento", "pure", "adesso", "ora", "subito", "bene", "anche", "per", "favore", "piacere", "mi",
        "puoi", "potresti", "riesci", "vorrei", "voglio", "che", "tu", "a", "ad", "inizia", "comincia", "prova", "please", "can", "could", "you", "now", "just",
    ]
    /// What is looked at begins so: an article, a possessive, a demonstrative, a preposition, «se».
    private static let pointers: Set<String> = [
        "se", "il", "lo", "la", "l", "i", "gli", "le", "mie", "miei", "mia", "mio", "questo", "questa", "questi", "queste", "quel", "quello", "quella",
        "quei", "quelli", "quelle", "tra", "fra", "in", "nel", "nella", "nei", "nelle", "nell", "sul", "sulla", "sui", "sulle", "su", "if", "at",
        "the", "my", "this", "these", "whether",
    ]

    /// «Aprilo», «benissimo, mandamelo su Telegram», «apri quello»: what it stands for was named before, not in this sentence. It is an
    /// order among the first words, so that «scrivi aprilo nel campo Nome» is not one.
    static func leansOnEarlier(_ utterance: String) -> Bool {
        let words = TextNormalizer.normalize(withoutName(utterance)).split(separator: " ").map(String.init)
        if EnglishPhrases.handlesEarlier(EnglishPhrases.withoutPreamble(words.drop { leadIns.contains($0) || softWords.contains($0) || assents.contains($0) })) {
            return true
        }
        guard let at = words.prefix(answerVerbWindow).firstIndex(where: { pronounOrders.contains($0) || handlingVerbs.contains($0) }),
              words[..<at].allSatisfy({ leadIns.contains($0) || softWords.contains($0) || assents.contains($0) }) else { return false }
        return pronounOrders.contains(words[at]) || (words.count == at + 2 && ["quello", "quella", "quelli", "quelle"].contains(words[at + 1]))
    }

    private static let assents: Set<String> = [
        "benissimo", "perfetto", "bene", "ottimo", "si", "dai", "va", "okay", "poi", "grazie", "invece", "no",
        "great", "perfect", "good", "nice", "excellent", "awesome", "yes", "yeah", "alright", "then", "thanks", "instead",
    ]
    private static let handling: [(imperative: String, infinitive: String)] = [
        ("apri", "aprir"), ("riapri", "riaprir"), ("chiudi", "chiuder"), ("manda", "mandar"), ("invia", "inviar"), ("inoltra", "inoltrar"), ("salva", "salvar"),
        ("elimina", "eliminar"), ("cancella", "cancellar"), ("copia", "copiar"), ("sposta", "spostar"), ("rinomina", "rinominar"), ("scarica", "scaricar"),
        ("condividi", "condivider"), ("stampa", "stampar"), ("prendi", "prender"), ("togli", "toglier"), ("metti", "metter"), ("modifica", "modificar"),
        ("cambia", "cambiar"), ("aggiungi", "aggiunger"), ("correggi", "corregger"), ("ripeti", "ripeter"), ("rifai", "rifar"), ("mostra", "mostrar"),
        ("allega", "allegar"), ("scrivi", "scriver"), ("cerca", "cercar"), ("seleziona", "selezionar"), ("usa", "usar"),
    ]
    private static let handlingVerbs = Set(handling.map(\.imperative)).subtracting(["scrivi", "cerca"])
    private static let pronounOrders: Set<String> = Set(handling.flatMap { verb in
        ["lo", "la", "li", "le", "melo", "mela", "meli", "mele", "glielo", "gliela", "glieli", "gliele"].flatMap { [verb.imperative + $0, verb.infinitive + $0] }
    })

    /// A question that points at something in front of the owner: «come ti sembra questa pagina?», «ti piace questa foto?».
    static func asksAboutTheScreen(_ utterance: String) -> Bool {
        guard filter.isQuestion(utterance) else { return false }
        let words = Set(TextNormalizer.normalize(utterance).split(separator: " ").map(String.init))
        return !words.isDisjoint(with: atHand) && !words.isDisjoint(with: macWords) || !words.isDisjoint(with: ["schermo", "schermata", "screen"])
    }

    private static let atHand: Set<String> = ["questo", "questa", "questi", "queste", "quest", "qui", "qua", "this", "these", "here"]

    // MARK: - Only words

    /// For a sentence certainly said to OnlySky: it only wants words, and nothing of the Mac, of a task or of what was
    /// said before could be needed for them. Talk (Core's `isTalk`) or a general question. In doubt false: the planner
    /// answers, as for every question. A wrong true costs little: the responder says when the Mac is needed.
    static func wantsOnlyWords(_ utterance: String) -> Bool {
        let unnamed = withoutName(utterance)
        // «Insegnami a usare i livelli» is shown on the screen.
        if asksToBeShown(TextNormalizer.normalize(unnamed).split(separator: " ").map(String.init)) { return false }
        return filter.isTalk(unnamed) || isGeneralQuestion(unnamed)
    }

    /// «Che ore sono?», «Chi ha scritto la Divina Commedia?»: opens with an interrogative word (after `leadIns` but
    /// «e» and «quindi», which lean on what came before), is long enough to say what it is about, names nothing of
    /// `macWords` or `leaningWords`, and asks nothing else beside the question.
    private static func isGeneralQuestion(_ utterance: String) -> Bool {
        let words = TextNormalizer.normalize(utterance).split(separator: " ").map(String.init)
        var said = EnglishPhrases.withoutDoYouKnow(Array(words.drop { leadIns.contains($0) && !["e", "quindi", "and", "then"].contains($0) }))
        if let first = said.first, first == "sai" || first == "sapresti" { said.removeFirst() }
        guard let first = said.first, interrogatives.contains(first) || first == "in" else { return false }
        guard !asksMore(utterance) else { return false }
        if clockQuestions.contains(said.joined(separator: " ")) || EnglishPhrases.clockQuestions.contains(said.joined(separator: " ")) { return true }
        guard interrogatives.contains(first), said.count >= minGeneralQuestionWords else { return false }
        if englishInterrogatives.contains(first) {
            said = EnglishPhrases.withoutEmptyPronouns(said)
            if EnglishPhrases.leans(said) { return false }
        }
        if said.contains(where: { macWords.contains($0) || leaningWords.contains($0) }) { return false }
        // «chi l'ha scritto?»: the pronoun stands for something already named.
        return !zip(said, said.dropFirst()).contains { pronouns.contains($0) && auxiliaries.contains($1) }
    }

    /// Another sentence, or one joined by «e» / «poi», that Core's filter takes as a request («che ore sono e apri
    /// Safari»).
    private static func asksMore(_ utterance: String) -> Bool {
        let parts = utterance.replacingOccurrences(of: #"(?i)\s(?:e|ed|poi|and|then)\s"#, with: ";", options: .regularExpression)
            .split(whereSeparator: { ".,;:?!".contains($0) })
        return parts.dropFirst().contains { part in
            switch filter.judge(String(part), context: OpenMicContext()) {
            case .command, .likelyCommand: return true
            case .ignore, .unsure: return false
            }
        }
    }

    /// Fewer words say too little about what is asked («quanto costa?», «perché non funziona?»).
    static let minGeneralQuestionWords = 4

    /// The date and time, which the responder is told.
    private static let clockQuestions: Set<String> = [
        "che ore sono", "che ora e", "che ore sono adesso", "che ora e adesso", "che giorno e", "che giorno e oggi",
        "quanti ne abbiamo", "quanti ne abbiamo oggi", "che data e", "che data e oggi", "che mese e", "in che anno siamo",
        "in che mese siamo",
    ]

    /// What only the Mac, a task or live information can tell.
    private static let macWords: Set<String> = [
        "schermo", "schermata", "finestra", "finestre", "scheda", "schede", "tab", "pagina", "pagine", "sito", "siti", "app",
        "applicazione", "applicazioni", "programma", "programmi", "file", "cartella", "cartelle", "documento", "documenti", "foglio",
        "fogli", "mail", "email", "posta", "messaggio", "messaggi", "chat", "notifica", "notifiche", "calendario", "appuntamento",
        "appuntamenti", "riunione", "riunioni", "evento", "eventi", "agenda", "promemoria", "nota", "note", "foto", "immagine",
        "immagini", "video", "canzone", "musica", "brano", "playlist", "volume", "luminosita", "batteria", "wifi", "wi", "bluetooth",
        "rete", "connessione", "internet", "mac", "computer", "desktop", "scrivania", "dock", "menu", "pulsante", "pulsanti", "bottone",
        "tasto", "campo", "modulo", "link", "cursore", "mouse", "tastiera", "download", "scaricato", "scaricati", "stampante", "disco",
        "aggiornamento", "aggiornamenti", "impostazioni", "password", "safari", "chrome", "firefox", "finder", "spotify", "terminale",
        "codice", "errore", "errori", "progetto", "test", "build", "task", "attivita", "compito", "testo", "riga", "colonna", "tabella",
        "cella", "paragrafo", "commento", "commenti", "funziona", "funzionano", "succede", "successo", "finito", "salvato", "bloccato",
        "aperto", "aperta", "aperti", "chiuso", "chiusa", "apre", "chiude", "meteo", "tempo", "previsioni", "notizie", "partita",
        "risultato", "prezzo", "costa", "costano", "traffico", "orari", "treno", "treni", "volo", "voli", "borsa",
        "screen", "window", "windows", "page", "website", "folder", "document", "message", "messages", "meeting", "calendar", "photo",
        "picture", "song", "music", "battery", "button", "field", "form", "cursor", "keyboard", "error", "code", "project", "weather",
        "news", "price", "cost", "score", "flight", "train", "working", "happening", "happened",
    ]

    /// Words that point at the screen, at the owner or at what was said before.
    private static let leaningWords: Set<String> = [
        "questo", "questa", "questi", "queste", "quello", "quella", "quelli", "quelle", "quei", "quegli", "qui", "qua", "sopra", "sotto",
        "adesso", "oggi", "ieri", "domani", "stasera", "ora", "altro", "altra", "altri", "altre", "mi", "mio", "mia", "miei", "mie", "ho",
        "abbiamo", "devo", "dovrei", "posso", "faccio", "ti", "tuo", "tua", "stai", "hai", "fai", "vedi", "leggi", "vedo", "ne",
        "this", "that", "these", "those", "here", "there", "now", "today", "yesterday", "tomorrow", "tonight", "it", "my", "me", "i",
        "you", "your", "other",
    ]
    private static let pronouns: Set<String> = ["l", "lo", "la", "li", "le"]
    private static let auxiliaries: Set<String> = ["ha", "hanno", "aveva", "avevano", "fa", "fanno"]

    /// «No», «no grazie», «non serve» to «Vuoi che guardi lo schermo?».
    static func isRefusal(_ utterance: String) -> Bool {
        let words = TextNormalizer.normalize(utterance).replacingOccurrences(of: "thank you", with: "thanks").split(separator: " ").map(String.init)
            .filter { !["onlysky", "ok", "grazie", "thanks", "please"].contains($0) }
        let said = words.joined(separator: " ")
        return refusals.contains(said) || EnglishPhrases.refusals.contains(said)
    }

    /// «Sì», «guarda pure», «ok» to «Vuoi che guardi lo schermo?»: the whole sentence, with nothing else in it but
    /// OnlySky's name and a courtesy.
    static func isPlainYes(_ utterance: String) -> Bool {
        var said = " \(TextNormalizer.normalize(utterance)) "
        for extra in ["only sky", "open sky", "onlysky", "per favore", "per piacere", "grazie"] + EnglishPhrases.courtesies {
            said = said.replacingOccurrences(of: " \(extra) ", with: " ")
        }
        said = said.trimmingCharacters(in: .whitespaces)
        return affirmations.contains(said) || EnglishPhrases.affirmations.contains(said) || EnglishPhrases.isPleaseDo(said, in: utterance)
    }

    private static let affirmations: Set<String> = [
        "si", "si si", "si guarda", "si guarda pure", "guarda", "guarda pure", "guardalo", "si guardalo", "guarda lo schermo",
        "si guarda lo schermo", "ok", "okay", "ok guarda", "ok guarda pure", "si ok", "va bene", "si va bene", "va bene guarda",
        "certo", "si certo", "certo guarda", "certo che si", "certamente", "dai", "si dai", "dai guarda", "d accordo", "volentieri",
        "si volentieri", "fai pure", "si fai pure",
    ]

    private static let refusals: Set<String> = [
        "no", "no no", "non serve", "no non serve", "non importa", "no non importa", "non guardare", "no non guardare", "meglio di no",
        "lascia stare", "no lascia stare", "lascia perdere", "no lascia perdere", "niente",
    ]

    /// An answer verb counts within the first words («per favore spiegami», «puoi riassumere»).
    static let answerVerbWindow = 4

    /// Words that open a question (normalized: no accents), and «sai» / «sapresti» («sai che ore sono»).
    static let interrogatives = Set([
        "che", "cosa", "chi", "come", "dove", "quando", "quanto", "quanta", "quanti", "quante", "perche", "quale",
        "quali", "qual", "sai", "sapresti",
    ]).union(englishInterrogatives)
    private static let englishInterrogatives: Set<String> = ["what", "who", "how", "where", "when", "why", "which", "whose"]

    /// Skipped before the interrogative word («scusa, dove…», «ma come…»).
    static let leadIns: Set<String> = [
        "scusa", "scusami", "senti", "ehi", "hey", "ciao", "ok", "allora", "ma", "e", "quindi", "sorry", "hi", "hello", "well", "but", "and", "then",
    ]

    /// An answer verb right after one of these counts anywhere («… e dimmi chi ha scritto»).
    static let joiners: Set<String> = ["e", "poi", "and", "then"]

    /// Explaining, summarizing, translating, describing, listing and telling: imperative, infinitive and the
    /// "-are" present after «mi», with attached pronouns («spiegamelo», «riassumerlo», «traducimi»), plus English.
    static let answerVerbForms: Set<String> = {
        let verbs: [(imperative: String, infinitiveStem: String, present: String)] = [
            ("spiega", "spiegar", "spieghi"), ("riassumi", "riassumer", "riassumi"), ("traduci", "tradur", "traduci"),
            ("descrivi", "descriver", "descrivi"), ("elenca", "elencar", "elenchi"),
        ]
        let clitics = ["", "mi", "melo", "mela", "meli", "mele", "lo", "la", "li", "le", "ci", "celo", "cela", "ne", "mene"]
        var forms: Set<String> = [
            "dimmi", "dimmelo", "dicci", "diccelo", "dirmi", "dirmelo", "dirci", "leggimi", "leggimelo", "leggermi",
            "explain", "summarize", "summarise", "translate", "describe",
        ]
        for verb in verbs {
            forms.insert(verb.infinitiveStem + "e")
            forms.insert(verb.present)
            for clitic in clitics {
                forms.insert(verb.imperative + clitic)
                if !clitic.isEmpty { forms.insert(verb.infinitiveStem + clitic) }
            }
        }
        forms.insert("tradurre")
        return forms
    }()

    /// OnlySky's name is somewhere in the sentence.
    static func saysName(_ utterance: String) -> Bool {
        OnlySkyName.isSaid(in: utterance)
    }

    /// The sentence without OnlySky's name in front («OnlySky, ieri…» → «, ieri…»), so a remark addressed by name
    /// is judged on what it says.
    static func withoutName(_ utterance: String) -> String {
        OnlySkyName.dropped(from: utterance)
    }
}
