// OnlySkyCore — "e aprimi il calendario": words that add something to the running task and change nothing of it.
//
// While a task runs, the owner's words stop the action about to be done, because they may correct it. Words that only add another
// request leave it right. Any doubt is a no: a correction, a negation, a condition, something said of what is being done.
import Foundation

extension OpenMicFilter {
    /// True if the sentence only adds a request to what is already being done ("e aprimi il calendario", "poi chiudi Safari"): the
    /// step in progress stays right.
    public func isAddition(_ transcript: String) -> Bool {
        let said = TextNormalizer.words(transcript)
        guard let opener = Self.additionOpeners.first(where: { said.starts(with: $0) }), said.dropFirst(opener.count).allSatisfy({ !Self.additionDoubts.contains($0) && !OpenMicTables.leaningForms.contains($0) }) else { return false }
        // "È aperta la pagina?" is normalised to an "e" too.
        guard transcript.first(where: \.isLetter).map({ !"èÈ".contains($0) }) == true else { return false }
        // The same words without the opener, as written: the tokens are the ones between spaces.
        var left = opener.count
        let tokens = transcript.split(whereSeparator: \.isWhitespace).drop { token in
            guard left > 0 else { return false }
            left -= TextNormalizer.words(String(token)).count
            return true
        }
        guard left == 0, !tokens.isEmpty else { return false }
        let request = tokens.joined(separator: " ")
        let words = TextNormalizer.words(request)
        let sentence = analyse(request, words: words)
        guard !sentence.callsPerson, !sentence.long, !sentence.stop, !sentence.correction else { return false }
        return sentence.imperative || sentence.verdict == .command
    }

    /// True if a sentence, still being said or whole, may correct what is being done now ("no, quello sotto", "chiudila"): the next action
    /// waits for it. Anything else said meanwhile (another request, a question) lets the work go on, and is taken after it.
    public func mayCorrect(_ transcript: String) -> Bool {
        TextNormalizer.words(transcript).contains { Self.corrections.contains($0) || OpenMicTables.leaningForms.contains($0) } || replacement(in: transcript) != nil
    }

    /// `additionDoubts` without the words of any new request ("vedi se…", "chiudi tutto").
    private static let corrections = additionDoubts.subtracting(["se", "if", "tutto", "tutti", "tutte", "all", "everything", "posto", "first", "back"])

    private static let additionOpeners = OpenMicTables.longestFirst([
        "e", "ed", "poi", "e poi", "e dopo", "dopo", "e anche", "e pure", "e intanto", "intanto", "nel frattempo", "e nel frattempo", "inoltre", "and", "and then", "then", "also", "and also",
        "after that", "and after that", "afterwards", "meanwhile", "and meanwhile", "in the meantime", "and in the meantime", "while you re at it",
    ])
    /// Somewhere in the sentence, these say that what is being done may not be right as it is: a denial, a way back ("e torna
    /// indietro"), a word for what is there now. The same for a pronoun on the verb ("e chiudila": `leaningForms`).
    private static let additionDoubts: Set<String> = [
        "non", "no", "mai", "invece", "anzi", "aspetta", "ferma", "fermati", "basta", "lascia", "annulla", "smetti", "prima", "ma", "pero", "piuttosto", "meglio", "solo", "soltanto", "senza", "tranne",
        "torna", "indietro", "riprova", "ripeti", "rifai", "cambia", "cambiami", "modifica", "correggi", "togli", "togliti", "tutto", "tutti", "tutte", "posto", "anziche",
        "fallo", "falla", "falli", "falle", "se", "quello", "quella", "quelli", "quelle", "questo", "questa", "questi", "queste", "altro", "altra",
        "not", "don", "instead", "rather", "wait", "stop", "cancel", "before", "first", "but", "only", "without", "except", "back", "undo", "redo", "retry", "again", "change", "all", "everything", "it", "if", "that", "this", "other",
        "never", "leave", "forget", "actually", "better", "repeat", "edit", "modify", "fix", "correct", "remove", "them", "these", "those", "unless", "doesn", "didn", "isn",
    ]
}
