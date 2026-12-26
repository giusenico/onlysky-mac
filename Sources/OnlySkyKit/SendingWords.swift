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
                return !isAboutAnother && negations.isDisjoint(with: before) && before.last != "da" && !isStillToSend(before) && !isForTheOwner(before)
            }
            isAboutAnother = isAboutAnother || words.contains { word in otherDeeds.contains(where: word.hasPrefix) }
        }
        return false
    }

    /// A button with this name sends what is written.
    static func names(_ label: String) -> Bool {
        let words = TextNormalizer.normalize(label).split(separator: " ").map(String.init)
        return words.count <= 4 && words.first.map { first in verbs.contains(first) || alsoNouns.contains(first) && first != "pubblico" } == true
    }

    private static func saysSending(_ words: [String], at index: Int) -> Bool {
        let word = words[index]
        let before = index > 0 ? words[index - 1] : nil
        // «The send button», «Send Later»: the name of a thing.
        if word == "send" { return !(before.map(nounMarks.contains) ?? false) && !(index + 1 < words.count && things.contains(words[index + 1])) }
        if verbs.contains(word) { return true }
        if participles.contains(word) { return words[..<index].suffix(3).contains(where: passives.contains) }
        // «Invio il messaggio», "reply to Marta": the same words also name the key and the thing.
        guard alsoNouns.contains(word), before == nil || openers.contains(before ?? "") else { return false }
        return index + 1 < words.count && objects.contains(words[index + 1])
    }

    /// «The email to send», as «la mail da inviare»; not «about to send», «press Return to send».
    private static func isStillToSend(_ before: ArraySlice<String>) -> Bool {
        before.last == "to" && before.dropLast().last.map { messages.contains($0) || ["ready", "waiting", "unable"].contains($0) } ?? false
    }

    /// «So you can send it», «ready for you to send», «così puoi inviarlo»: left to them.
    private static func isForTheOwner(_ before: ArraySlice<String>) -> Bool {
        !Set(before.suffix(2)).isDisjoint(with: ["you", "puoi", "potrai", "potresti"])
    }

    private static let messages: Set<String> = ["email", "emails", "mail", "message", "messages", "draft", "drafts", "reply", "text", "file", "files", "one", "ones", "it", "them"]
    private static let nounMarks: Set<String> = ["the", "a", "this", "that", "of"]
    private static let things: Set<String> = ["button", "key", "later", "option", "command", "shortcut"]

    private static let quotes: [Character: Character] = ["«": "»", "“": "”", "\"": "\"", "‘": "’", "'": "'"]

    private static func withoutQuotes(_ text: String) -> String { parts(of: text).kept }

    /// What stands in quotes, each by itself.
    static func quoted(in text: String) -> [String] { parts(of: text).quoted }

    private static func parts(of text: String) -> (kept: String, quoted: [String]) {
        var (kept, quoted, inside, closing) = ("", [String](), "", Character?.none)
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            // An apostrophe is written like a single quote: it opens only where a word begins, and closes only where one ends.
            let isInWord = character == "'" && index > 0 && !characters[index - 1].isWhitespace
            if let end = closing {
                if character == end, !("'’".contains(end) && index + 1 < characters.count && characters[index + 1].isLetter) {
                    quoted.append(inside)
                    (inside, closing) = ("", nil)
                } else {
                    inside.append(character)
                }
            } else if let end = quotes[character], !isInWord {
                closing = end
                kept.append(" ")
            } else {
                kept.append(character)
            }
        }
        // One that the summary was cut in.
        if closing != nil { quoted.append(inside) }
        return (kept, quoted)
    }

    private static let clitics = ["lo", "la", "li", "le", "gli", "ne", "mi", "ti", "ci", "vi", "glielo", "gliela", "glieli", "gliele"]

    private static let verbs: Set<String> = {
        var all: Set<String> = [
            "mando", "spedisco", "spedisci", "rispondo", "rispondi", "twitto", "send", "sends", "sending", "replying", "forwarding", "publish", "publishes", "publishing",
            "submit", "submits", "submitting", "posting", "tweeting",
        ]
        for (imperative, infinitive) in [("pubblica", "pubblicar"), ("posta", "postar"), ("twitta", "twittar"), ("invia", "inviar"), ("manda", "mandar"), ("inoltra", "inoltrar"), ("spedisci", "spedir"), ("rispondi", "risponder")] {
            all.formUnion([imperative, infinitive + "e"])
            all.formUnion(clitics.flatMap { [imperative + $0, infinitive + $0] })
        }
        // «La posta», «una pagina pubblica».
        return all.subtracting(["posta", "pubblica"])
    }()
    private static let participles: Set<String> = Set(["inviat", "mandat", "inoltrat", "spedit", "pubblicat", "postat", "twittat"].flatMap { stem in ["o", "a", "i", "e"].map { stem + $0 } })
        .union(["sent", "forwarded", "published", "posted", "submitted", "tweeted"])
    private static let passives: Set<String> = ["verra", "verranno", "sara", "saranno", "viene", "vengono", "essere", "be", "is", "being"]
    private static let alsoNouns: Set<String> = ["invio", "inoltro", "posto", "pubblico", "posta", "pubblica", "reply", "forward", "post", "tweet"]
    private static let openers: Set<String> = ["ora", "adesso", "poi", "e", "to", "ll", "will", "now", "and", "then", "i"]
    private static let objects: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "a", "ad", "al", "alla", "ai", "agli", "alle", "questo", "questa", "questi", "queste",
        "tutto", "the", "this", "it", "to",
    ]
    /// Before the word that sends, in its sentence.
    private static let negations: Set<String> = [
        "non", "ne", "mai", "senza", "invece", "anziche", "piuttosto", "prima", "evito", "evitare", "not", "never", "without", "don", "t", "instead", "rather", "before",
        "no", "nothing", "nobody", "none", "cannot", "nessun", "nessuna", "nessuno", "nulla", "niente",
    ]
    /// What is done instead of sending, by the beginnings of its words.
    private static let otherDeeds = [
        "elimin", "cancell", "annull", "scart", "rimuov", "blocc", "archivi", "salv", "programm", "pianific", "delet", "discard", "cancel", "remov", "block", "archiv", "sav", "schedul", "stop", "refus", "avoid", "paus", "postpon", "delay", "hold", "replac", "report", "smett", "rifiut", "evit", "rimand", "sostitu", "segnal",
        "prevent", "undo", "unsend", "eras", "disabl",
    ]
}
