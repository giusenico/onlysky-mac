// OnlySkyCore — words the owner gives to be written («rispondi a … dicendo riportalo domani» must not become «Ciao …, te lo rendo presto!»). What is dictated is written as it was said; a text is composed only when they ask for one.
//
// `words(in:)` knows only the forms that leave no doubt («dicendo …», «con scritto …», «scrivi esattamente …», «scrivi … e basta»):
// «scrivi una mail» names a text, it does not say it. «Dicendo che arrivo tardi» reports the words, which change person: not
// compared, the model is told how to turn them.
import Foundation

public enum Dictation {
    /// A message for a person, in any app: «rispondi a Luca …», «scrivigli …», «manda una mail a …», «digli che …». Which chat is
    /// open, who it is for and what was said before are on the screen, not in the table of its elements.
    public static func writesToSomeone(_ utterance: String) -> Bool {
        let marked = utterance.replacingOccurrences(of: #"(?i)\s(?:e|ed|poi|and|then)\s"#, with: ";", options: .regularExpression)
        return marked.split(whereSeparator: { ".,;:?!".contains($0) }).contains { clause in
            let words = OpenMicFilter.stripRequestPrefixes(TextNormalizer.words(String(clause))[...], OpenMicTables.easedPrefixes).rest
            guard let verb = words.first else { return false }
            let after = words.dropFirst()
            if answering.contains(verb) || toThem.contains(verb) { return true }
            guard writing.contains(verb), after.count > 1 else { return false }
            if verb == "text" || verb == "message" { return true }
            // «Scrivi a Luca», «manda un messaggio alla mamma»: the person within the first words, before what is said.
            let head = after.prefix(5).prefix { !quoting.contains($0) }
            guard let to = head.firstIndex(where: toPerson.contains), to + 1 < words.endIndex else { return false }
            return to == after.startIndex ? !places.contains(words[to + 1]) : !head[..<to].allSatisfy { !messages.contains($0) }
        }
    }

    /// The words to write, as they were said; nil when none are given for certain.
    public static func words(in utterance: String) -> String? {
        for form in forms {
            guard let match = form.firstMatch(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)),
                  let range = Range(match.range(at: 1), in: utterance) else { continue }
            let said = trimmed(String(utterance[range]))
            let first = TextNormalizer.words(said).first
            guard let first, first != "che", first != "that" else { continue }
            return said
        }
        return nil
    }

    /// `typed` says something else than `dictated`, or more. A word put right and what else is typed on the way (a name looked for,
    /// an address) are not that.
    public static func isReworded(_ typed: String, from dictated: String, said utterance: String) -> Bool {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains(where: \.isWhitespace) else { return false }
        let written = TextNormalizer.words(text)
        let wanted = TextNormalizer.words(dictated)
        guard written.count > 1, !wanted.isEmpty else { return false }
        var left = Dictionary(wanted.map { ($0, 1) }, uniquingKeysWith: +)
        var added = 0
        for word in written {
            if let count = left[word], count > 0 { left[word] = count - 1 } else { added += 1 }
        }
        if added == written.count, Set(written).isSubset(of: TextNormalizer.words(utterance)) { return false }
        let slips = written.count / 5
        return added > (written.count > wanted.count ? slips : max(1, slips))
    }

    private static let answering: Set<String> = [
        "rispondi", "rispondigli", "rispondile", "rispondere", "rispondergli", "risponderle", "risponda", "rispondiamo", "reply", "answer",
    ]
    private static let toThem: Set<String> = [
        "scrivigli", "scrivile", "scrivergli", "scriverle", "digli", "dille", "dirgli", "dirle", "mandagli", "mandale", "mandargli", "mandarle",
        "inviagli", "inviale", "inviargli", "inviarle",
    ]
    private static let writing: Set<String> = [
        "scrivi", "scrivere", "manda", "mandare", "invia", "inviare", "write", "send", "text", "message",
    ]
    private static let toPerson: Set<String> = ["a", "ad", "al", "allo", "alla", "ai", "agli", "alle", "all", "to"]
    /// «Scrivi al centro», «scrivi a capo»: a place on the page.
    private static let places: Set<String> = [
        "capo", "centro", "inizio", "fine", "fondo", "fianco", "lato", "destra", "sinistra", "mano", "macchina", "posto", "termine", "margine",
        "schermo", "tutto", "stampa", "dormire",
    ]
    private static let messages: Set<String> = [
        "messaggio", "messaggino", "messaggi", "mail", "email", "risposta", "sms", "whatsapp", "nota", "vocale", "message", "reply", "text", "note",
    ]
    private static let quoting: Set<String> = ["che", "dicendo", "scrivendo", "con", "scritto", "that", "saying"]

    private static let forms: [NSRegularExpression] = {
        let write = "scriv(?:i|igli|ile|ici|imi)|rispond(?:i|igli|ile)|digli|dille|write|reply"
        return [
            #"(?i)\b(?:\#(write))\s*,?\s+(?:esattamente|testualmente|letteralmente|testuali parole|exactly)\b[\s,:]*(.+)$"#,
            #"(?i)\b(?:\#(write))\s+(?!un[ao']?\b|qualcosa\b|a\b|al\b|alla\b)(.+?),?\s+e\s+basta\b"#,
            #"(?i)\b(?:dicendo(?:gli|le)?|scrivendo(?:gli|le)?|con\s+(?:su\s+)?scritto|con\s+il\s+testo|col\s+testo|saying)\b[\s,:]*(.+)$"#,
        ].map { try! NSRegularExpression(pattern: $0, options: [.dotMatchesLineSeparators]) }
    }()

    /// Without the quotes around it and the courtesy or the «e basta» after it.
    private static func trimmed(_ text: String) -> String {
        var said = text
        let endings = #"(?i)[\s,]+(?:e\s+basta|per\s+favore|per\s+piacere|grazie|please)[\s.!]*$"#
        while let range = said.range(of: endings, options: .regularExpression) { said.removeSubrange(range) }
        return said.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t«»\"“”:,"))
    }
}
