// OnlySkyCore — «continua a leggere»: the rest of a reply too long for the bar, in the owner's words. The whole sentence and nothing else; the
// caller knows whether there is such a reply. «Continua» alone takes up a task.

public enum ReadOnPhrases {
    public static func asks(_ utterance: String) -> Bool {
        let words = TextNormalizer.words(utterance)
        return italian.contains(BoardPhrases.withoutCourtesy(words).joined(separator: " "))
            || EnglishOwnWords.order(words).map { english.contains($0.joined(separator: " ")) } == true
    }

    private static let italian: Set<String> = [
        "continua a leggere", "continuare a leggere", "continua la lettura", "vai avanti a leggere", "leggi il resto", "leggere il resto",
        "fammi leggere il resto", "mostra il resto", "mostrami il resto", "fammi vedere il resto", "vedere il resto",
        "mostra il resto della risposta", "mostrami il resto della risposta", "fammi vedere il resto della risposta",
    ]
    private static let english: Set<String> = [
        "keep reading", "continue reading", "carry on reading", "go on reading", "read on", "read the rest", "show the rest", "show me the rest",
        "see the rest", "show the rest of the reply", "show me the rest of the reply", "show me the rest of the answer",
    ]
}
