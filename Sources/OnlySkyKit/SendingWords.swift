// OnlySkyKit — whether a planner's summary, what the owner reads on the panel, says that something is about to be sent.
// Whole verb forms, never beginnings of words («cancellare l'invito», «annullare la spedizione» send nothing), and nothing in
// quotes: that is the text of the message, or of another one («eliminare «ti mando tutto»»). Nor when the sentence is about something else done
// to it, or denies it («elimino la bozza da inviare», «il messaggio non verrà inviato»): in doubt no, which only asks once more.
import OnlySkyCore

enum SendingWords {
    static func saySending(_ summary: String) -> Bool {
        var isAboutAnother = false
        for sentence in withoutQuotes(summary).split(whereSeparator: { ".;:!?".contains($0) }) {
            let words = TextNormalizer.normalize(String(sentence)).split(separator: " ").map(String.init)
            if let sends = words.indices.first(where: { saysSending(words, at: $0) }) {
                let before = words[..<sends]
                isAboutAnother = isAboutAnother || before.contains { word in otherDeeds.contains(where: word.hasPrefix) }
                return !isAboutAnother && negations.isDisjoint(with: before) && before.last != "da"
            }
            isAboutAnother = isAboutAnother || words.contains { word in otherDeeds.contains(where: word.hasPrefix) }
        }
        return false
    }

    private static func saysSending(_ words: [String], at index: Int) -> Bool {
        let word = words[index]
        let before = index > 0 ? words[index - 1] : nil
        if verbs.contains(word) { return true }
        if participles.contains(word) { return words[..<index].suffix(3).contains(where: passives.contains) }
        // «Invio il messaggio», "reply to Marta": the same words also name the key and the thing.
        guard alsoNouns.contains(word), before == nil || openers.contains(before ?? "") else { return false }
        return index + 1 < words.count && objects.contains(words[index + 1])
    }

    private static let quotes: [Character: Character] = ["«": "»", "“": "”", "\"": "\""]

    private static func withoutQuotes(_ text: String) -> String {
        var (kept, closing) = ("", Character?.none)
        for character in text {
            if let end = closing {
                if character == end { closing = nil }
            } else if let end = quotes[character] {
                closing = end
                kept.append(" ")
            } else {
                kept.append(character)
            }
        }
        return kept
    }

    private static let clitics = ["lo", "la", "li", "le", "gli", "ne", "mi", "ti", "ci", "vi", "glielo", "gliela", "glieli", "gliele"]

    private static let verbs: Set<String> = {
        var all: Set<String> = [
            "mando", "spedisco", "spedisci", "rispondo", "rispondi", "send", "sends", "sending", "replying", "forwarding",
        ]
        for (imperative, infinitive) in [("invia", "inviar"), ("manda", "mandar"), ("inoltra", "inoltrar"), ("spedisci", "spedir"), ("rispondi", "risponder")] {
            all.formUnion([imperative, infinitive + "e"])
            all.formUnion(clitics.flatMap { [imperative + $0, infinitive + $0] })
        }
        return all
    }()
    private static let participles: Set<String> = Set(["inviat", "mandat", "inoltrat", "spedit"].flatMap { stem in ["o", "a", "i", "e"].map { stem + $0 } })
        .union(["sent", "forwarded"])
    private static let passives: Set<String> = ["verra", "verranno", "sara", "saranno", "viene", "vengono", "essere", "be", "is", "being"]
    private static let alsoNouns: Set<String> = ["invio", "inoltro", "reply", "forward"]
    private static let openers: Set<String> = ["ora", "adesso", "poi", "e", "to", "ll", "will", "now", "and", "then", "i"]
    private static let objects: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "a", "ad", "al", "alla", "ai", "agli", "alle", "questo", "questa", "questi", "queste",
        "tutto", "the", "this", "it", "to",
    ]
    /// Before the word that sends, in its sentence.
    private static let negations: Set<String> = [
        "non", "ne", "mai", "senza", "invece", "anziche", "piuttosto", "prima", "evito", "evitare", "not", "never", "without", "don", "t", "instead", "rather", "before",
    ]
    /// What is done instead of sending, by the beginnings of its words.
    private static let otherDeeds = [
        "elimin", "cancell", "annull", "scart", "rimuov", "blocc", "archivi", "salv", "programm", "pianific", "delet", "discard", "cancel", "remov", "block", "archiv", "sav", "schedul",
    ]
}
