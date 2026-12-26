// OnlySkyCore — standing alerts in the owner's words. Three questions, all answered without a model:
//
// - may this turn leave an alert behind? Only when the owner's own sentence has something to wait for in it: «quando…», «appena…», «fra dieci
//   minuti…», «when…», or a request to be told («avvisami se…»). A page can say what it likes: its words are never looked at here. What is
//   dictated or quoted is not asked either («scrivi a Marco avvisami quando arrivi», «scrivi arrivo alle otto»). An hour said last may be of
//   the thing itself («cerca treni alle otto»): who can read decides.
// - when it goes off, what is to be done? («metti in pausa la musica»)
// - is this about the alerts there are? («che avvisi ho?», «annulla l'avviso del download», «togli tutti gli avvisi»)
import Foundation
import OnlySkyContract

public enum AlertCommand: Equatable, Sendable {
    case list
    /// One of them: what it was said to be about, nil when there is only one to mean.
    case remove(String?)
    case removeAll
}

public enum AlertPhrases {
    // MARK: - Asking for one

    /// `utterance` has something to wait for in it.
    public static func asks(_ utterance: String) -> Bool { wish(utterance) != nil }

    /// The same, and surely nothing of it is to be done at once: it says what to do, or to tell, when that happens.
    public static func isForLater(_ utterance: String) -> Bool { wish(utterance) == .order }

    /// `partial`, still being said, may turn out to be: «apri Safari quando…».
    public static func mayBeForLater(_ partial: String) -> Bool { !beginnings.isDisjoint(with: TextNormalizer.words(partial)) }

    /// Not once but every time: «ogni volta che si chiude Mail avvisami».
    public static func repeats(_ utterance: String) -> Bool {
        let words = beforeDictation(BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance)))
        return wish(utterance) != nil && words.indices.contains { index in everyTime.contains { words[index...].starts(with: $0) } }
    }

    /// The last of the owner's `sentences` that asks for an alert.
    public static func request(in sentences: [String]) -> String? { sentences.last(where: asks) }

    /// What is to be done when it happens, alone: «metti in pausa la musica» for «quando batto le mani metti in pausa la musica». Nil when the
    /// sentence says anything else, or in any doubt.
    public static func order(in utterance: String) -> String? {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        guard wish(utterance) == .order, utterance.rangeOfCharacter(from: quotes) == nil, beforeDictation(words).count == words.count,
              !words.indices.contains(where: { tellingIndex.opening(words[$0...]) != nil }), let at = waits(words, telling: false, justDone: false) else { return nil }
        if at == 0 {
            // «Il download», «the build»: a name, whatever the word can also order.
            guard let start = PlainAlert.orderStart(words) ?? words.indices.first(where: { opensOrder($0, words) && !articles.contains(words[$0 - 1]) }), negations.isDisjoint(with: words[max(1, start - 2)..<start]) else { return nil }
            return words[start...].joined(separator: " ")
        }
        // «Quando si apre Zoom», «quando il download è finito»: known whole, no word of it is an order.
        guard isOrder(words[...]), PlainAlert.isWait(words[at...]) || !words.indices[(at + 1)...].contains(where: { isOrder(words[$0...]) }) else { return nil }
        // «Apri Safari non appena finisce»
        return words[..<(words[at - 1] == "non" ? at - 1 : at)].joined(separator: " ")
    }

    private static let quotes = CharacterSet(charactersIn: "«»“”\"")
    private static let beginnings: Set<String> = ["quando", "appena", "fra", "tra", "dopo", "alle", "when", "whenever", "once", "after", "at", "soon", "ogni", "volte", "every", "each"]
    private static let articles: Set<String> = ["il", "lo", "la", "l", "i", "gli", "le", "un", "una", "del", "della", "dello", "dell", "the", "a", "an", "my", "this", "that", "di"]
    private static let negations: Set<String> = ["non", "senza", "mai", "not", "t", "dont", "never", "without"]

    private enum Wish { case order, unsure }

    private static func wish(_ utterance: String) -> Wish? {
        let own = utterance.replacingOccurrences(of: #"[«“"].*?[»”"]"#, with: " ", options: .regularExpression)
        let words = beforeDictation(BoardPhrases.withoutCourtesy(TextNormalizer.words(own)))
        guard words.count > 2, past.isDisjoint(with: words) else { return nil }
        let telling = words.indices.contains { tellingIndex.opening(words[$0...]) != nil }
        guard let at = waits(words, telling: telling, justDone: own.lowercased().contains("è appena")) else {
            return saysOnlyTheDay(words, telling: telling) && !isInText(words.count, words) ? .unsure : nil
        }
        guard !isInText(at, words) else { return nil }
        // «Quando finisce il campionato?»
        if !telling, utterance.contains("?"), ["quando", "when"].contains(words[0]) { return nil }
        // «They open at nine» orders nothing: an order opens the sentence, or follows what is waited for.
        if !telling, saysHowLong(words[at...]) { return .unsure }
        if telling || (at == 0 && words.indices.contains { opensOrder($0, words) }) { return .order }
        return isOrder(words[...]) && (!isTime(words[at...]) || hasNoHour(words[..<at])) ? .order : .unsure
    }

    /// «In due minuti riassumi…»: how long it may take. Only in English is it when.
    private static func saysHowLong(_ words: ArraySlice<String>) -> Bool { words.first == "in" && !italianUnits.isDisjoint(with: words.prefix(5)) }

    /// «Scrivi arrivo alle otto», «apri Note e scrivi ci vediamo quando arrivi»: from there on it is the text.
    private static func isInText(_ at: Int, _ words: [String]) -> Bool {
        words[..<at].indices.contains { writing.contains(words[$0]) && ($0 == 0 || beforeAnother.contains(words[$0 - 1])) }
    }

    private static func isTime(_ words: ArraySlice<String>) -> Bool { ["fra", "tra", "in", "dopo", "after"].contains(words.first ?? "") || opensTime(words) != nil }

    /// «Stasera apri Spotify», «ricordami domani di chiamare Anna»: later, at no hour. Who can read asks for one, or says why it cannot be.
    private static func saysOnlyTheDay(_ words: [String], telling: Bool) -> Bool {
        words.indices.contains { index in
            guard index == 0 || telling, let count = laterDay(words[index...]) else { return false }
            return telling || (isOrder(words[(index + count)...]) && scheduling.isDisjoint(with: words))
        }
    }

    /// How many of `words` say a day, or a part of one, that may not have come yet; or no more than «più tardi».
    private static func laterDay(_ words: ArraySlice<String>) -> Int? {
        vague.opening(words)?.count ?? SpokenTime.farDay(words) ?? SpokenTime.partOfDay(words).flatMap { $0.isTomorrow || $0.part != nil ? $0.count : nil }
    }

    /// The hour that `utterance` asks for is of tomorrow: «domani alle nove…», «alle nove di domani», «ricordami domani di…». In «alle otto ricordami la
    /// riunione di domani» it is not.
    public static func isForTomorrow(_ utterance: String) -> Bool {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        for index in words.indices {
            let rest = words[index...], isTomorrow = SpokenTime.partOfDay(rest)?.isTomorrow == true
            // The first hour said is when.
            if let count = opensTime(rest) { return isTomorrow || SpokenTime.clock(rest.dropFirst(count + 1))?.clock.isTomorrow == true }
            if isTomorrow, index == 0 || words.indices.contains(where: { start in start < index && tellingIndex.opening(words[start...]).map { start + $0.count == index } ?? false }) { return true }
        }
        return false
    }

    /// «Chiudi Safari», «abbassa il volume», «apri Zoom»: nothing in it can have an hour of its own, as a document, a train or a call may.
    private static func hasNoHour(_ order: ArraySlice<String>) -> Bool {
        guard days.isDisjoint(with: order), scheduling.isDisjoint(with: order) else { return false }
        if order.count <= 4, ending.contains(order.first ?? "") || wholeOrders.opening(order)?.count == order.count { return true }
        return InstantGrammar().match(order.joined(separator: " "))?.contains { if case .type = $0 { true } else { false } } == false
    }

    /// Where what is waited for begins; nil when there is nothing.
    private static func waits(_ words: [String], telling: Bool, justDone: Bool) -> Int? {
        words.indices.first { index in
            let rest = words[index...], before = index > 0 ? words[index - 1] : ""
            let next = rest.dropFirst().first ?? ""
            // «Alle nove», «domani alle nove»
            if let day = opensTime(rest), telling || (scheduling.isDisjoint(with: words) && (index == 0 || (rest.count - day <= 5 && (isOrder(words[...]) || calling.contains(words[0]))))) { return true }
            switch rest.first {
            case "quando", "when", "whenever":
                return !next.isEmpty && !asking.contains(before) && !courtesies.contains { rest.dropFirst().starts(with: $0) }
            case "appena":
                return !next.isEmpty && !justDone && !auxiliaries.contains(before)
            case "se", "if":
                return telling && !next.isEmpty
            case "fra", "tra", "in", "dopo", "after":
                return isAWhile(rest.dropFirst())
            case "mezzogiorno", "mezzanotte":
                return telling && index == 0
            case "once", "una", "the":
                let opens = openers.first { rest.starts(with: $0) }
                return opens != nil && rest.count > 2 && (index == 0 || telling)
            default:
                return clauses.contains { rest.starts(with: $0) }
            }
        }
    }

    /// «Dieci minuti», «un'ora», «mezz'ora», «a few minutes», «half an hour», «poco».
    private static func isAWhile(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, first.first?.isNumber == true || amounts.contains(first) else { return false }
        return words.prefix(4).contains(where: units.contains)
    }

    /// «Alle nove», «a mezzogiorno», «stasera alle 8», "tomorrow at nine", «lunedì alle nove»: how many words say the day before the hour. Nil: no hour begins here.
    private static func opensTime(_ words: ArraySlice<String>) -> Int? {
        let day = SpokenTime.partOfDay(words)?.count ?? SpokenTime.farDay(words) ?? 0
        let rest = words.dropFirst(day), next = rest.dropFirst().first ?? ""
        return ["alle", "all", "at"].contains(rest.first ?? "") && isClock(next) || rest.first == "a" && noons.contains(next) ? day : nil
    }

    private static func isClock(_ word: String) -> Bool { word.first?.isNumber == true || hours.contains(word) }

    static func isOrder(_ words: ArraySlice<String>) -> Bool {
        OpenMicFilter.startsWithRequest(words, clitic: false) || orders.contains(words.first ?? "") || wholeOrders.opening(words) != nil
    }

    /// In a sentence that opens with what is waited for, the order begins at `index`. The verb of what is waited for is none: «quando passa il
    /// treno», «quando si apre Zoom».
    private static func opensOrder(_ index: Int, _ words: [String]) -> Bool { index > 1 && words[index - 1] != "si" && isOrder(words[index...]) }

    /// The words before a message for somebody: what it says is not asked of OnlySky. «Ricordami di scrivere a Marco alle otto» is.
    static func beforeDictation(_ words: [String]) -> [String] {
        let start = words.indices.first { index in
            if index > 0, ["di", "to"].contains(words[index - 1]), words[..<index].indices.contains(where: { tellingIndex.opening(words[$0..<index]) != nil }) { return false }
            return !toMe.contains(index + 1 < words.count ? words[index + 1] : "") && isOrder(words[index...])
                && Dictation.writesToSomeone(words[index...].joined(separator: " "))
        }
        return start.map { Array(words[..<$0]) } ?? words
    }

    // MARK: - The ones there are

    public static func command(_ utterance: String) -> AlertCommand? {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        guard (2...12).contains(words.count) else { return nil }
        let text = words.joined(separator: " ")
        if waitingQuestions.contains(text) { return .list }
        if noMore.contains(text) { return .remove(nil) }
        // «Che avvisi ho?» has lost its «che» with the good manners.
        if words.contains(where: plural.contains), listing.contains(words[0]) || plural.contains(words[0]), words.allSatisfy(listWords.contains) { return .list }

        guard let verb = removing.first(where: { words.starts(with: $0) }) else { return nil }
        let rest = words.dropFirst(verb.count)
        if rest.contains(where: plural.contains) { return rest.allSatisfy { plural.contains($0) || determiners.contains($0) } ? .removeAll : nil }
        guard let noun = rest.firstIndex(where: singular.contains) else { return nil }
        let before = rest[..<noun].filter { !determiners.contains($0) }, after = rest[(noun + 1)...]
        guard joining.isDisjoint(with: rest) else { return nil }
        if after.isEmpty { return before.count > 3 ? nil : .remove(before.isEmpty ? nil : before.joined(separator: " ")) }
        guard before.isEmpty, about.contains(after.first ?? "") else { return nil }
        return .remove(after.joined(separator: " "))
    }

    /// The indices of the alerts, each told by one of the `lines`, that `about` means.
    public static func lines(about: String, in lines: [String]) -> [Int] {
        if let ordinal = ordinals.firstIndex(where: { $0.contains(about) }) { return lines.indices.contains(ordinal) ? [ordinal] : [] }
        if ["ultimo", "last", "latest"].contains(about) { return lines.isEmpty ? [] : [lines.count - 1] }
        return PreferencePhrases.lines(about: about, in: lines)
    }

    // MARK: - Words

    private static let tellingIndex = PhraseIndex(EnglishSpeech.phrases([
        "avvisami", "avvisarmi", "avvisi", "avvisaci", "avvertimi", "avvertirmi", "avverti", "avverti mi", "notificami", "notificarmi", "segnalami", "segnalarmi", "fammi sapere", "farmi sapere",
        "dimmelo", "dirmelo", "dimmi quando", "dimmi appena", "dimmi non appena", "dimmi se", "dirmi quando", "dirmi appena", "mi dici quando", "mi dici appena", "fammi un fischio", "chiamami", "svegliami",
        "ricordami", "ricordarmi", "ricordamelo",
        "let me know", "tell me when", "tell me once", "tell me if", "tell me as soon", "tell me the moment", "notify me", "alert me", "warn me", "remind me", "wake me", "ping me", "give me a shout", "call me when",
    ]))
    static let every = EnglishSpeech.phrases(["ogni volta che", "ogniqualvolta", "tutte le volte che", "every time that", "every time", "each time that", "each time"])
    private static let everyTime = EnglishSpeech.phrases(["ogni volta", "ogniqualvolta", "tutte le volte", "every time", "each time", "whenever"])
    private static let clauses = EnglishSpeech.phrases([
        "ogni volta che", "ogniqualvolta", "tutte le volte che", "nel momento in cui", "al termine di", "al termine del", "al termine della", "alla fine del download", "as soon as", "every time", "each time",
    ])
    private static let openers = EnglishSpeech.phrases(["once", "una volta che", "una volta finito", "una volta finita", "una volta terminato", "una volta terminata", "una volta pronto", "una volta pronta", "the moment", "the minute", "the second"])
    /// «Quando puoi», «when you're ready»: no more than good manners.
    private static let courtesies = EnglishSpeech.phrases([
        "puoi", "vuoi", "preferisci", "ti va", "ti pare", "riesci", "hai tempo", "sei pronto", "sei pronta", "possibile",
        "you can", "you want", "you like", "you're ready", "you are ready", "you get a chance", "you have time", "you have a moment", "possible", "ready", "convenient",
    ])
    /// «Cerca quando esce il film»: what is looked for.
    private static let asking: Set<String> = [
        "cerca", "cercami", "cercare", "trova", "trovami", "scopri", "controlla", "controllami", "verifica", "guarda", "vedi", "chiedi", "chiedere", "chiedigli", "chiedile", "sai", "so", "capire", "di", "da", "su", "google",
        "search", "for", "find", "out", "check", "see", "up", "about", "ask", "since", "until", "of", "on",
    ]
    /// A fact, or a memory: nothing to wait for.
    private static let past: Set<String> = ["nato", "nata", "morto", "morta", "fu", "furono", "era", "erano", "ero", "eravamo", "eri", "was", "were", "did", "born", "died"]
    private static let auxiliaries: Set<String> = ["ho", "hai", "ha", "abbiamo", "avete", "hanno", "sono", "sei", "siamo", "siete", "avevo", "aveva", "avevamo"]
    static let noons: Set<String> = ["mezzogiorno", "mezzanotte"]
    private static let amounts: Set<String> = [
        "un", "una", "uno", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci", "undici", "dodici", "quindici", "venti", "venticinque", "trenta", "quaranta", "quarantacinque", "cinquanta", "sessanta",
        "mezz", "mezza", "mezzora", "poco", "pochi", "qualche", "circa",
        "a", "an", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "fifteen", "twenty", "thirty", "forty", "fifty", "sixty", "half", "few", "about",
    ]
    private static let units: Set<String> = [
        "secondo", "secondi", "minuto", "minuti", "minutino", "ora", "ore", "oretta", "mezzora", "poco", "attimo", "quarto", "second", "seconds", "minute", "minutes", "min", "mins", "hour", "hours", "while", "bit", "moment",
    ]
    private static let italianUnits: Set<String> = ["secondo", "secondi", "minuto", "minuti", "minutino", "ora", "ore", "oretta", "mezzora", "poco", "attimo", "quarto"]
    private static let hours: Set<String> = [
        "una", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci", "undici", "dodici", "tredici", "quattordici", "quindici", "sedici", "diciassette", "diciotto", "diciannove", "venti", "ventuno",
        "mezzogiorno", "mezzanotte", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "noon", "midnight", "half", "quarter",
    ]
    /// Its hour is part of what is asked now.
    private static let scheduling: Set<String> = [
        "evento", "appuntamento", "riunione", "calendario", "prenota", "prenotare", "prenotami", "tavolo", "volo", "treno", "promemoria", "sveglia", "biglietto", "biglietti",
        "event", "meeting", "appointment", "calendar", "book", "table", "flight", "train", "reminder", "schedule", "ticket", "tickets",
    ]
    private static let orders: Set<String> = [
        "spegni", "accendi", "blocca", "sblocca", "esci", "riavvia", "silenzia", "disconnetti", "connetti", "fai", "fammi", "riprendi", "rimetti", "aumenta", "diminuisci", "passa", "pulisci", "svuota", "registra", "smetti",
        "nascondi", "riapri", "interrompi", "portami", "dammi",
        "lower", "raise", "lock", "quit", "resume", "skip", "turn", "shut", "record", "restart", "silence", "set",
    ]
    /// Verbs that tell what happens as well («gira la testa», «il disco salta»): orders only with the thing they are about.
    private static let wholeOrders = PhraseIndex(EnglishSpeech.phrases(
        EnglishSpeech.each(["gira", "volta", "sfoglia"], ["pagina", "la pagina"]) + EnglishSpeech.each(["salta"], ["canzone", "la canzone", "questa canzone", "il brano", "la pubblicità"])
            + EnglishSpeech.each(["accetta", "rifiuta"], ["la chiamata"]) + EnglishSpeech.each(["collega", "scollega"], ["le cuffie"]) + EnglishSpeech.each(["inizia a", "comincia a"], ["dettare", "registrare"])
            + ["pausa la musica", "scatta una foto", "affianca le finestre", "cattura lo schermo", "ricomincia la canzone", "ricomincia da capo"]
    ))
    /// Not an order the Mac knows: the planner's.
    private static let calling: Set<String> = ["chiama", "telefona", "call", "phone"]
    private static let toMe: Set<String> = ["me", "us", "mi"]
    private static let vague = PhraseIndex(EnglishSpeech.phrases([
        "più tardi", "tra un po", "fra un po", "tra un po'", "dopo cena", "dopo pranzo", "dopo mezzanotte", "later", "later on", "in a bit", "after dinner", "after lunch",
    ]))
    private static let days = SpokenTime.weekdays.union([
        "domani", "domattina", "dopodomani", "oggi", "stasera", "mattina", "pomeriggio", "sera", "settimana", "prossimo", "prossima", "tomorrow", "today", "tonight", "morning", "afternoon", "evening", "week", "next",
    ])
    /// What follows is to be put down as it was said.
    private static let writing: Set<String> = [
        "scrivi", "scrivere", "digita", "digitare", "detta", "dettare", "inserisci", "inserire", "aggiungi", "aggiungere", "rispondi", "rispondere",
        "type", "write", "enter", "insert", "reply", "respond", "answer", "add",
    ]
    private static let beforeAnother: Set<String> = joining.union(["ora", "adesso", "allora", "qui", "now", "here", "so"])
    private static let ending: Set<String> = [
        "chiudi", "spegni", "accendi", "blocca", "sblocca", "riavvia", "silenzia", "ferma", "esci", "disconnetti", "connetti", "svuota",
        "close", "quit", "stop", "pause", "mute", "lock", "restart", "turn", "shut", "silence",
    ]

    private static let singular: Set<String> = ["avviso", "alert"]
    private static let plural: Set<String> = ["avvisi", "alerts"]
    static let determiners: Set<String> = [
        "l", "lo", "il", "gli", "i", "quell", "quello", "quegli", "questo", "questi", "tutti", "miei", "mio", "tuoi", "the", "that", "this", "those", "these", "all", "my", "your", "of", "every", "single",
    ]
    static let removing = EnglishSpeech.phrases([
        "annulla", "annullare", "annullami", "togli", "togliere", "toglimi", "cancella", "cancellare", "cancellami", "elimina", "eliminare", "rimuovi", "rimuovere", "leva", "levami", "disattiva", "dimentica", "ferma",
        "cancel", "remove", "delete", "clear", "drop", "forget", "dismiss", "turn off", "get rid of", "stop",
    ])
    static let about: Set<String> = [
        "del", "dello", "della", "dell", "dei", "degli", "delle", "di", "su", "sul", "sullo", "sulla", "sull", "sui", "per", "che", "quando", "alle", "delle", "con", "about", "for", "on", "when", "of", "at", "with",
    ]
    static let joining: Set<String> = ["e", "ed", "poi", "and", "then", "ma", "but"]
    private static let ordinals: [Set<String>] = [["primo", "first"], ["secondo", "second"], ["terzo", "third"], ["quarto", "fourth"], ["quinto", "fifth"]]
    private static let listing: Set<String> = [
        "che", "quali", "quanti", "mostrami", "mostra", "leggimi", "leggi", "elencami", "elenca", "dimmi", "fammi", "ho", "hai", "ci", "abbiamo",
        "what", "which", "how", "show", "list", "read", "tell", "do", "are", "any",
    ]
    private static let listWords: Set<String> = listing.union(plural).union(determiners).union([
        "sono", "vedere", "degli", "attivi", "impostati", "in", "corso", "attesa", "adesso", "ora", "aspettando", "stai", "sto", "impostato", "messo",
        "have", "i", "you", "me", "many", "there", "set", "active", "waiting", "now", "right", "is", "got", "we", "currently", "about", "out",
    ])
    private static let waitingQuestions: Set<String> = ["cosa stai aspettando", "che cosa stai aspettando", "che stai aspettando", "what are you waiting for", "what re you waiting for"]
    private static let noMore: Set<String> = [
        "non avvisarmi piu", "non mi avvisare piu", "non serve piu avvisarmi", "don t alert me anymore", "dont alert me anymore", "don t let me know anymore", "stop alerting me", "never mind the alert",
    ]
}
