// OnlySkyCore — taking away what OnlySky has drawn over the apps, in the owner's words («togli i segni», «pulisci lo schermo»).
//
// As with `BarPhrases` a sentence is one only when every word of it is of this small vocabulary: a verb that takes away and what is
// drawn, all of it. «Togli la freccia rossa», «cancella i disegni del bambino» are requests like any other. Whether anything is
// drawn now is for the session to know: with nothing up, «cancella i disegni» is about something else.

public enum DrawingPhrases {
    /// `utterance` asks to take away everything that is drawn.
    public static func clears(_ utterance: String) -> Bool {
        let words = withOneVerb(BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance)))
        guard let verb = words.first, words.count <= maxWords, words.dropFirst().allSatisfy(vocabulary.contains) else { return false }
        let said = Set(words.dropFirst())
        if taking.contains(verb), !said.isDisjoint(with: drawn) { return true }
        // «Togli lo schermo» is nothing; «cancella quello che hai disegnato» is all of it.
        if cleaning.contains(verb), !said.isDisjoint(with: screen) { return true }
        return taking.contains(verb) && !said.isDisjoint(with: whatever) && !said.isDisjoint(with: made)
    }

    /// Nobody means the board's diagram by it, even while it draws: the marks or the screen are named.
    public static func isUnmistakable(_ utterance: String) -> Bool {
        clears(utterance) && !Set(TextNormalizer.words(utterance)).isDisjoint(with: screen.union(["segno", "segni", "mark", "marks", "markings", "annotation", "annotations", "scribbles"]))
    }

    /// English takes away with two words, together or apart: «get rid of the marks», «take the drawings away», «wipe the screen clean».
    private static func withOneVerb(_ words: [String]) -> [String] {
        for (phrase, verb) in twoWords where words.starts(with: phrase) { return [verb] + words.dropFirst(phrase.count) }
        guard let first = words.first, let last = words.last, words.count > 2 else { return words }
        switch first {
        case "take" where ["away", "off", "down", "out"].contains(last): return ["remove"] + words.dropFirst().dropLast()
        case "clean", "clear", "wipe": return [first] + (["up", "off", "clean"].contains(last) ? words.dropFirst().dropLast() : words.dropFirst())
        default: return words
        }
    }

    // MARK: - Words

    private static let twoWords: [([String], String)] = [
        (["get", "rid", "of"], "remove"), (["take", "away"], "remove"), (["take", "off"], "remove"), (["take", "down"], "remove"), (["clear", "up"], "clear"), (["clean", "up"], "clean"), (["clear", "away"], "clear"), (["clear", "off"], "clear"),
        (["clean", "off"], "clean"), (["wipe", "off"], "wipe"), (["wipe", "away"], "wipe"),
    ]

    private static let maxWords = 9
    private static let cleaning: Set<String> = ["pulisci", "pulire", "pulirmi", "puliscimi", "ripulisci", "ripulire", "clear", "clean", "wipe"]
    private static let taking: Set<String> = cleaning.union([
        "togli", "togliere", "toglimi", "togliermi", "leva", "levare", "levami", "cancella", "cancellare", "cancellami", "elimina", "eliminare", "rimuovi", "rimuovere",
        "nascondi", "nascondere", "via", "remove", "erase", "hide", "delete",
    ])
    private static let drawn: Set<String> = ["segno", "segni", "disegno", "disegni", "annotazioni", "mark", "marks", "drawing", "drawings", "markings", "annotation", "annotations", "scribbles", "doodles"]
    private static let screen: Set<String> = ["schermo", "screen"]
    private static let whatever: Set<String> = ["quello", "tutto", "cosa", "everything", "what", "anything", "whatever", "highlights", "arrows", "circles"]
    private static let made: Set<String> = ["disegnato", "segnato", "drew", "drawn", "made"]
    private static let vocabulary: Set<String> = drawn.union(screen).union(whatever).union(made).union([
        "i", "il", "lo", "gli", "quei", "quel", "questi", "questo", "tutti", "tuoi", "tuo", "dallo", "sullo", "che", "hai", "fatto", "messo",
        "the", "all", "your", "those", "from", "on", "you", "ve", "have", "youve", "made", "my", "of", "off", "these", "that", "this", "just",
    ])
}
