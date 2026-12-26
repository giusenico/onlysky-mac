// OnlySkyCore — «cerca pasta in questa pagina»: ⌘F, then the words, in the apps whose ⌘F is known to look in what is open. Never Return.
//
// Only what is to be found as it is said. «Cerca il prezzo in questa pagina», «trova gli errori nel documento» describe it: those need
// somebody who reads, and are the planner's; unless they say that it is a word («cerca la parola prezzo»).
import Foundation
import OnlySkyContract

public enum FindInPage {
    static let bundleIDs: Set<String> = SafetyPolicy.defaultBrowserBundleIDs.union([
        "com.apple.Preview", "com.apple.TextEdit", "com.apple.Notes", "com.apple.iWork.Pages", "com.microsoft.Word",
    ])

    static func actions(_ utterance: String, in snapshot: UISnapshot) -> [Action]? {
        guard SafetyPolicy.matches(snapshot.bundleID, anyOf: bundleIDs), let words = words(in: utterance) else { return nil }
        return [.key(InstantGrammar.findKey), .type(element: nil, text: words)]
    }

    /// The words of `actions`, when they are the ones above.
    public static func words(of actions: [Action]) -> String? {
        guard actions.count == 2, actions[0] == .key(InstantGrammar.findKey), case .type(nil, let words) = actions[1] else { return nil }
        return words
    }

    /// What `utterance`, whole, asks to find in what is open, as spoken.
    static func words(in utterance: String) -> String? {
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?")))
        guard text.count <= maxLength else { return nil }
        for pattern in patterns {
            guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let said = Range(match.range(at: 2), in: text) else { continue }
            return literal(String(text[said]), isWord: match.range(at: 1).location != NSNotFound)
        }
        return nil
    }

    /// `said` if it can be looked for as it is.
    private static func literal(_ said: String, isWord: Bool) -> String? {
        let words = said.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",;:«»\"“”'‘’")))
        let normal = TextNormalizer.words(words)
        guard let first = normal.first, normal.count <= maxWords, !words.contains(where: ",;:".contains) else { return nil }
        if isWord { return words }
        return describing.contains(first) || normal.contains(where: joining.contains) || normal.contains(where: judged.contains) ? nil : words
    }

    private static let maxWords = 5
    private static let maxLength = 120

    /// The words to find are in the second group; the first is there when they are said to be words.
    private static let patterns: [NSRegularExpression] = {
        let lead = #"^(?:(?:only ?sky|ehi|hey|ok|okay|allora|puoi|potresti|per favore|please|can you|could you|now|adesso|ora)[\s,]+)*"#
        let place = #"(?:in quest[ao]|nell[ao]|nel|in|sull[ao]|su quest[ao])\s+(?:pagina|documento|testo|nota|file|pdf)"#
        let verb = #"(?:cerca|cercami|cercare|cercarmi|trova|trovami|trovare|trovarmi)\s+"#
        let word = #"(la parola |le parole |la scritta |la frase )?(\S.*?)"#
        let englishPlace = #"(?:this|the) (?:page|document|text|note|file|pdf)"#
        let englishWord = #"(the words? |the phrase )?(\S.*?)"#
        return [
            lead + verb + place + #"\s+"# + word + "$",
            lead + verb + word + #"\s+"# + place + "$",
            lead + #"(?:find|search for|look for)\s+"# + englishWord + #"\s+(?:on|in)\s+"# + englishPlace + "$",
            lead + #"search\s+"# + englishPlace + #"\s+for\s+"# + englishWord + "$",
        ].compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()

    /// What opens a description, or a question, rather than the words themselves.
    private static let describing: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "dei", "delle", "degli", "del", "della", "dello", "dell", "dove", "come", "quando", "quanto", "quanti", "quante", "quale",
        "quali", "chi", "che", "cosa", "se", "tutti", "tutte", "tutto", "tutta", "qualcosa", "qualche", "qualcuno", "questo", "questa", "questi", "queste", "quello", "quella", "quelli", "quelle", "altri", "altre", "ogni", "anche", "ancora", "meglio", "bene",
        "the", "a", "an", "where", "what", "how", "when", "who", "which", "if", "all", "any", "some", "something", "someone", "every", "my", "this", "that", "these", "those", "it", "them", "other", "more", "out", "mio", "mia", "miei", "mie", "ci", "lì", "li",
    ]
    /// More than one thing to do, or to find.
    private static let joining: Set<String> = ["e", "ed", "o", "oppure", "poi", "and", "or", "then"]
    /// What only somebody who reads can find.
    private static let judged: Set<String> = [
        "errori", "errore", "refusi", "refuso", "sbagli", "sbaglio", "problemi", "informazioni", "informazione", "info", "notizie", "dettagli", "errors", "error", "typos", "typo", "mistakes", "mistake", "problems",
        "issues", "information", "details", "news", "google", "immagini", "foto", "images", "pictures", "links",
    ]
}
