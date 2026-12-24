// OnlySkyCore — taking away what OnlySky has drawn over the apps, in the owner's words («togli i segni», «pulisci lo schermo»).
//
// As with `BarPhrases` a sentence is one only when every word of it is of this small vocabulary: a verb that takes away and what is
// drawn, all of it. «Togli la freccia rossa», «cancella i disegni del bambino» are requests like any other. Whether anything is
// drawn now is for the session to know: with nothing up, «cancella i disegni» is about something else.

public enum DrawingPhrases {
    /// `utterance` asks to take away everything that is drawn.
    public static func clears(_ utterance: String) -> Bool {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        guard let verb = words.first, words.count <= maxWords, words.dropFirst().allSatisfy(vocabulary.contains) else { return false }
        let said = Set(words.dropFirst())
        if taking.contains(verb), !said.isDisjoint(with: drawn) { return true }
        // «Togli lo schermo» is nothing; «cancella quello che hai disegnato» is all of it.
        if cleaning.contains(verb), !said.isDisjoint(with: screen) { return true }
        return taking.contains(verb) && !said.isDisjoint(with: whatever) && !said.isDisjoint(with: made)
    }

    /// Nobody means the board's diagram by it, even while it draws: the marks or the screen are named.
    public static func isUnmistakable(_ utterance: String) -> Bool {
        clears(utterance) && !Set(TextNormalizer.words(utterance)).isDisjoint(with: screen.union(["segno", "segni", "mark", "marks"]))
    }

    // MARK: - Words

    private static let maxWords = 9
    private static let cleaning: Set<String> = ["pulisci", "pulire", "pulirmi", "puliscimi", "ripulisci", "ripulire", "clear", "clean"]
    private static let taking: Set<String> = cleaning.union([
        "togli", "togliere", "toglimi", "togliermi", "leva", "levare", "levami", "cancella", "cancellare", "cancellami", "elimina", "eliminare", "rimuovi", "rimuovere",
        "nascondi", "nascondere", "via", "remove", "erase", "hide", "delete",
    ])
    private static let drawn: Set<String> = ["segno", "segni", "disegno", "disegni", "annotazioni", "mark", "marks", "drawing", "drawings"]
    private static let screen: Set<String> = ["schermo", "screen"]
    private static let whatever: Set<String> = ["quello", "tutto", "cosa", "everything", "what"]
    private static let made: Set<String> = ["disegnato", "segnato", "drew", "drawn"]
    private static let vocabulary: Set<String> = drawn.union(screen).union(whatever).union(made).union([
        "i", "il", "lo", "gli", "quei", "quel", "questi", "questo", "tutti", "tuoi", "tuo", "dallo", "sullo", "che", "hai", "fatto", "messo",
        "the", "all", "your", "those", "from", "on", "you", "ve", "have", "made", "my",
    ])
}
