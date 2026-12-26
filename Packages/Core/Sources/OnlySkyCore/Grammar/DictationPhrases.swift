// OnlySkyCore — the words of a dictation that goes on («inizia a dettare» … «fine dettatura»), in both languages: what starts it, what ends it,
// and what a sentence heard meanwhile says besides its text («a capo», «virgola», «cancella l'ultima parola»).
//
// Everything else said is text, written as it is. The model that transcribes writes most punctuation by itself, so a mark said by name counts
// only alone or at the end, and not where it is what the sentence is about («a quel punto», «abbiamo vinto due punti», "a two week period"), unless
// a pause stands before it. A line break counts wherever a pause stands before it.
import Foundation

public enum DictatedPiece: Equatable, Sendable {
    case text(String)
    /// Takes the place of the one the transcriber had put there.
    case mark(String)
    case newLine
    case newParagraph
    case deleteWord
    case deleteSentence
    case undo
    /// «…cordiali saluti. Fine dettatura.»
    case end

    public var isText: Bool { if case .text = self { true } else { false } }
}

public enum DictationPhrases {
    /// The whole sentence asks to start, or goes on with the first words to write («inizia a dettare: caro Marco…»), which are returned; "": none.
    public static func opening(_ utterance: String) -> String? {
        let said = OnlySkyName.dropped(from: utterance)
        let words = InstantGrammar.stripFillers(TextNormalizer.words(said)).joined(separator: " ")
        if starting.contains(words) || alone.contains(words) && OnlySkyName.isSaid(in: utterance) { return "" }
        guard let match = openingForm.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)), let rest = Range(match.range(at: 1), in: said),
              !TextNormalizer.words(String(said[rest])).isEmpty else { return nil }
        return String(said[rest]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Only while it is on, with any stop word.
    public static func ends(_ utterance: String) -> Bool {
        ending.contains(InstantGrammar.stripFillers(TextNormalizer.words(OnlySkyName.dropped(from: utterance))).joined(separator: " "))
    }

    /// The sentence begins by calling OnlySky: a request, not text.
    public static func isRequest(_ utterance: String) -> Bool {
        OnlySkyName.dropped(from: utterance) != utterance
    }

    /// Whole sentences that nobody dictated: what the transcriber makes of a noise.
    public static func isNoise(_ sentence: String) -> Bool {
        let words = TextNormalizer.words(sentence)
        return words.isEmpty || OpenMicFilter.starts(words[...], withAnyOf: OpenMicTables.noisePrefixes) || words.allSatisfy(hesitations.contains)
    }

    /// Nothing but orders: the sentence need not be waited for to its last silence.
    public static func isOrder(_ sentence: String) -> Bool {
        ends(sentence) || !pieces(in: sentence).contains(where: \.isText)
    }

    public static func pieces(in sentence: String) -> [DictatedPiece] {
        let sentence = sentence.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).replacingOccurrences(of: "...", with: "…")
            .trimmingCharacters(in: .whitespaces)
        let words = TextNormalizer.words(sentence)
        guard !words.isEmpty else { return [] }
        if let order = orders[words.joined(separator: " ")] { return [order] }
        let (body, last) = trailing(sentence)
        return broken(body) + last
    }

    /// The marks and line breaks said at the end, one after the other («…saluti, punto, a capo»), and what stands before them.
    private static func trailing(_ sentence: String) -> (String, [DictatedPiece]) {
        var (body, found) = (sentence, [DictatedPiece]())
        while let match = trailingForm.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let range = Range(match.range(at: 1), in: body), let pieces = spoken[TextNormalizer.normalize(String(body[range]))] {
            let before = body[..<range.lowerBound]
            // A pause before it leaves no doubt.
            let follows = before.last(where: { !$0.isWhitespace }).map { $0.isLetter || $0.isNumber } ?? false
            if follows {
                let words = before.split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() }
                if let word = words.last, nouns(for: pieces).contains(word) || isCounted(pieces, after: words) { break }
            }
            found = pieces + found
            body = String(before).trimmingCharacters(in: .whitespaces)
        }
        return (body, found)
    }

    /// «Ciao Marco, a capo, come stai?»: the line breaks said among the words.
    private static func broken(_ sentence: String) -> [DictatedPiece] {
        var (rest, found) = (sentence, [DictatedPiece]())
        while let match = innerBreakForm.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
              let whole = Range(match.range, in: rest), let range = Range(match.range(at: 1), in: rest),
              let pieces = spoken[TextNormalizer.normalize(String(rest[range]))] {
            found += text(rest[..<range.lowerBound]) + pieces
            rest = String(rest[whole.upperBound...])
        }
        return found + text(rest[...])
    }

    private static func text(_ part: Substring) -> [DictatedPiece] {
        let part = part.trimmingCharacters(in: .whitespaces)
        return TextNormalizer.words(part).isEmpty ? [] : [.text(part)]
    }

    // MARK: - Words

    private static let starting = Set([
        "inizia a dettare", "comincia a dettare", "inizio a dettare", "comincio a dettare", "inizia la dettatura", "inizia dettatura", "inizio dettatura", "comincia la dettatura",
        "avvia la dettatura", "avvia dettatura", "attiva la dettatura", "attiva dettatura", "modalita dettatura", "scrivi sotto dettatura", "scrivi quello che dico",
        "scrivi quello che ti dico", "scrivi tutto quello che dico", "scrivi mentre parlo", "voglio dettare", "voglio dettarti un testo", "ti detto un testo", "fammi dettare",
        "start dictating", "start dictation", "begin dictation", "begin dictating", "start the dictation", "turn on dictation", "dictation mode", "take dictation",
        "take a dictation", "type what i say", "write what i say", "write down what i say", "type while i talk", "write while i talk", "let me dictate", "i want to dictate",
    ].flatMap(withoutFillers))
    /// One word may be about anything, unless OnlySky is called.
    private static let alone: Set<String> = ["dettatura", "dictation", "detto", "dettare"]
    private static let ending = Set([
        "fine dettatura", "fine della dettatura", "basta dettare", "basta dettatura", "basta con la dettatura", "finisci la dettatura", "finisci dettatura", "finita la dettatura",
        "dettatura finita", "ferma la dettatura", "ferma dettatura", "termina la dettatura", "termina dettatura", "chiudi la dettatura", "chiudi dettatura", "interrompi la dettatura",
        "disattiva la dettatura", "disattiva dettatura", "smetti di scrivere", "smettila di scrivere", "ho finito di dettare", "stop dettatura",
        "stop dictating", "stop dictation", "stop the dictation", "end dictation", "end of dictation", "end the dictation", "finish dictation", "finish dictating",
        "turn off dictation", "stop typing", "stop writing", "i m done dictating", "done dictating",
    ].flatMap(withoutFillers))
    /// Said right after the last words, in one breath.
    private static let endingInside = [
        "fine dettatura", "fine della dettatura", "basta dettare", "stop dettatura", "stop dictating", "stop dictation", "end dictation", "end of dictation",
    ]

    private static let orders: [String: DictatedPiece] = {
        var table: [String: DictatedPiece] = [:]
        func add(_ piece: DictatedPiece, _ phrases: [String]) { phrases.forEach { table[$0] = piece } }
        add(.deleteWord, [
            "cancella l ultima parola", "elimina l ultima parola", "togli l ultima parola", "cancella ultima parola", "cancella la parola", "cancella parola",
            "delete the last word", "delete last word", "remove the last word", "erase the last word", "delete that word", "delete word",
        ])
        add(.deleteSentence, [
            "cancella l ultima frase", "elimina l ultima frase", "togli l ultima frase", "cancella ultima frase", "cancella la frase", "cancella frase",
            "delete the last sentence", "delete last sentence", "remove the last sentence", "erase the last sentence", "delete that sentence", "delete sentence", "scratch that",
        ])
        add(.undo, ["annulla", "annulla l ultima", "annullalo", "undo", "undo that", "undo it"])
        return table
    }()

    private static let marks: [(String, [String])] = [
        (",", ["virgola", "comma"]), (".", ["punto", "punto fermo", "full stop", "period"]),
        ("?", ["punto interrogativo", "punto di domanda", "question mark"]), ("!", ["punto esclamativo", "exclamation mark", "exclamation point"]),
        (":", ["due punti", "colon"]), (";", ["punto e virgola", "semicolon"]), ("…", ["puntini di sospensione", "tre puntini", "puntini puntini", "ellipsis"]),
    ]
    private static let breaks: [(DictatedPiece, [String])] = [
        (.newLine, ["a capo", "accapo", "e a capo", "poi a capo", "vai a capo", "e vai a capo", "nuova riga", "nuova linea", "new line", "newline", "next line"]),
        (.newParagraph, ["nuovo paragrafo", "paragrafo nuovo", "nuovo capoverso", "new paragraph", "next paragraph"]),
    ]
    private static let spoken: [String: [DictatedPiece]] = {
        var table: [String: [DictatedPiece]] = [:]
        for (mark, names) in marks { names.forEach { table[$0] = [.mark(mark)] } }
        for (piece, names) in breaks { names.forEach { table[$0] = [piece] } }
        for phrase in ["punto e a capo", "punto e accapo", "punto a capo", "punto accapo"] { table[phrase] = [.mark("."), .newLine] }
        endingInside.forEach { table[$0] = [.end] }
        return table
    }()

    /// After one of these it is what the sentence is about: «a quel punto», «Marco è a capo», "in that period", «il secondo comma».
    private static func nouns(for pieces: [DictatedPiece]) -> Set<String> {
        switch pieces.last {
        case .newLine, .newParagraph: beforeBreak
        case .end: beforeEnd
        default: beforeMark
        }
    }
    private static let articles: Set<String> = [
        "il", "lo", "la", "i", "gli", "le", "un", "uno", "una", "del", "dello", "della", "dei", "al", "alla", "ai", "dal", "dalla", "nel", "nella", "sul", "sulla", "quel", "quella",
        "questo", "questa", "di", "da", "per", "the", "a", "an", "this", "that", "of", "in", "on", "each", "every", "one",
    ]
    private static let beforeMark = articles.union([
        "che", "certo", "tal", "tale", "buon", "bel", "stesso", "primo", "secondo", "terzo", "quarto", "quinto", "ultimo", "altro", "ogni", "qualche", "ho", "hai", "ha", "vale", "fatto",
        "preso", "perso", "segnato", "guadagnato", "long", "short", "same", "first", "second", "third", "last", "time", "trial", "grace", "whole", "difficult",
        "notice", "waiting", "probation", "incubation",
    ])

    /// «Abbiamo vinto due punti», «ci sono altri due punti», "a busy period", "clean your colon", «il tuo punto».
    private static func isCounted(_ pieces: [DictatedPiece], after words: [String]) -> Bool {
        guard case .mark(let mark)? = pieces.last, let last = words.last else { return false }
        let previous = words.dropLast().last ?? ""
        if owners.contains(last) || ownersWithArticle.contains(last) && articles.contains(previous) { return true }
        switch mark {
        case ":":
            if beforePoints.contains(last) || last == "sono" && ["ci", "vi", "ce", "ne"].contains(previous) { return true }
            // «Il guadagno due punti» is a heading.
            return !articles.contains(previous) && scoring.firstMatch(in: last, range: NSRange(last.startIndex..., in: last)) != nil
        case ".":
            return lengths.contains(last) && (Int(previous) != nil || counts.contains(previous)) || kindsOfPeriod.contains(last) && articles.contains(previous)
        default: return false
        }
    }
    private static let owners: Set<String> = ["my", "your", "his", "her", "our", "their", "its"]
    private static let ownersWithArticle: Set<String> = ["mio", "tuo", "suo", "nostro", "vostro", "loro", "miei", "tuoi", "suoi", "nostri", "vostri"]
    private static let beforePoints: Set<String> = [
        "con", "su", "tra", "fra", "meno", "più", "solo", "soli", "almeno", "circa", "altri", "primi", "ultimi", "questi", "quei", "nei", "sui", "dai",
        "abbiamo", "avete", "hanno", "avevamo", "avevano", "erano", "fa", "fanno", "dà", "danno",
    ]
    private static let scoring: NSRegularExpression = form(
        "^(?:vinc(?:e|ono|iamo|evano)|vint[oaie]|segn(?:a|ano|iamo|ato|ati|ava|avano)|perd(?:e|ono|iamo|uto|uti|evano)|pers[oi]|guadagn(?:a|ano|iamo|ato|ati)|totalizzat[oi]"
            + "|recuper(?:a|ano|iamo|ato|ati)|conquist(?:a|ano|iamo|ato|ati)|otten(?:gono|iamo|uto|uti)|ottiene|aggiung(?:e|ono|iamo)|val(?:gono|eva|evano)|manca(?:no|vano)"
            + "|serv(?:ono|ivano)|basta(?:no|vano)|resta(?:no|vano)|riman(?:gono|evano))$"
    )
    private static let lengths: Set<String> = ["minute", "hour", "day", "week", "month", "year"]
    private static let counts: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "twelve", "thirty", "sixty", "ninety"]
    private static let kindsOfPeriod: Set<String> = [
        "busy", "quiet", "early", "late", "free", "new", "bad", "good", "hard", "tough", "brief", "limited", "certain", "given", "entire", "holiday", "transition", "test", "rest",
    ]
    private static let beforeBreak = articles.union([
        "è", "sono", "sei", "siamo", "siete", "era", "erano", "essere", "stato", "stata", "sta", "stanno", "stare", "messo", "messa", "mettere", "is", "whole", "brand",
    ])
    private static let beforeEnd: Set<String> = ["la", "alla", "della", "the"]

    private static let trailingForm: NSRegularExpression = form(#"(?:^|[^\p{L}\p{N}])("# + alternatives(Array(spoken.keys)) + #")[^\p{L}\p{N}]*$"#)
    /// Not when it goes on as a sentence of its own («A capo di tutto c'è…», "New line of products").
    private static let innerBreakForm: NSRegularExpression = form(
        #"(?:^|[.,;:!?…])\s*("# + alternatives(breaks.flatMap(\.1) + spoken.keys.filter { $0.hasPrefix("punto") && $0.hasSuffix("capo") })
            + #")(?:\s*[.,;:!?…]+\s*|\s+(?!(?:d|di|del|dello|della|dei|degli|delle|per|che|è|in|su|of|for|in|is|to)\b))"#
    )
    private static let openingForm: NSRegularExpression = form(
        #"^\W*(?:(?:ok|okay|allora|now|so|per favore|please)\W+)?(?:"# + alternatives(starting.filter { $0.contains("dett") || $0.contains("dict") }) + #")\s*[,.:;…]\s*(.+)$"#
    )

    private static let hesitations: Set<String> = ["mm", "mmm", "mh", "mhm", "mmh", "hm", "hmm", "ehm", "ehmm", "uhm", "um", "umm", "uh", "uhh", "er", "erm"]

    /// As `opening` and `ends` compare them, and as they are.
    private static func withoutFillers(_ phrase: String) -> [String] {
        [phrase, InstantGrammar.stripFillers(TextNormalizer.words(phrase)).joined(separator: " ")]
    }

    private static func alternatives(_ phrases: [String]) -> String {
        phrases.sorted { $0.count > $1.count }.map { $0.replacingOccurrences(of: " ", with: #"[\s'’]+"#) }.joined(separator: "|")
    }

    private static func form(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }
}
