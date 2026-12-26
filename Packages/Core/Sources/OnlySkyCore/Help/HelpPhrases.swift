// OnlySkyCore — «cosa posso dire?»: the list of what OnlySky understands, asked for by voice, and the words for its pages while it is up.
//
// Whole sentences and nothing else: «cosa posso dire a Marta?», «come faccio a …?» are questions like any other.

public enum HelpCommand: Equatable, Sendable {
    case open
    /// The next page.
    case turn
    case close
}

public enum HelpPhrases {
    /// `isUp`: the list is on the screen. Only then are «avanti» and «chiudi» about it.
    public static func command(_ utterance: String, isUp: Bool) -> HelpCommand? {
        let text = plain(utterance)
        if asking.contains(text) || cries.contains(text) { return .open }
        guard isUp else { return nil }
        if turning.contains(text) || ReadOnPhrases.asks(utterance) { return .turn }
        return closing.contains(text) ? .close : nil
    }

    /// «Aiuto!»: a person may shout it to somebody else.
    public static func isCry(_ utterance: String) -> Bool { cries.contains(plain(utterance)) }

    /// Without OnlySky's name and the good manners, on both sides.
    private static func plain(_ utterance: String) -> String {
        var words = InstantGrammar.stripFillers(TextNormalizer.words(utterance))
        while let name = names.first(where: { words.count > $0.count && (words.starts(with: $0) || words.suffix($0.count).elementsEqual($0)) }) {
            words = InstantGrammar.stripFillers(Array(words.starts(with: name) ? words.dropFirst(name.count) : words.dropLast(name.count)))
        }
        return words.joined(separator: " ")
    }

    private static let names = OnlySkyName.spoken.map { $0.split(separator: " ").map(String.init) }

    private static let cries: Set<String> = ["aiuto", "help"]

    private static let asking = Set(
        EnglishSpeech.each(["", "dimmi", "mi dici", "mostrami", "fammi vedere"], [
            "cosa posso dire", "che cosa posso dire", "che posso dire", "cosa posso dirti", "che cosa posso dirti", "cosa ti posso dire", "cosa posso chiedere", "cosa posso chiederti",
            "che cosa posso chiederti", "cosa ti posso chiedere", "cosa puoi fare", "che cosa puoi fare", "che puoi fare", "cosa puoi fare per me", "cosa sai fare", "che cosa sai fare", "che sai fare",
            "quali comandi ci sono", "che comandi ci sono", "quali comandi posso usare", "che comandi posso usare", "quali comandi conosci", "che comandi conosci", "quali comandi capisci",
            "che comandi capisci", "quali sono i comandi", "quali sono i tuoi comandi",
        ])
        + EnglishSpeech.each(["mostra", "mostrami", "fammi vedere", "elenca", "elencami", "dimmi"], ["i comandi", "tutti i comandi", "i tuoi comandi", "la lista dei comandi", "l elenco dei comandi"])
        + ["lista dei comandi", "elenco dei comandi"]
        + EnglishSpeech.each(["", "tell me", "show me"], [
            "what can i say", "what i can say", "what can i say to you", "what i can say to you", "what can i ask", "what can i ask you", "what i can ask you", "what can you do", "what you can do",
            "what can you do for me", "what commands are there", "which commands are there", "what are the commands", "what are your commands", "what commands can i use", "which commands can i use",
            "what commands do you know", "what commands do you understand",
        ])
        + EnglishSpeech.each(["show", "show me", "list"], ["the commands", "commands", "all commands", "all the commands", "your commands", "the list of commands"])
    )
    /// With those of a reply too long for the bar (`ReadOnPhrases`). Not «continua», which takes up a task, nor «vai avanti», which is a browser's.
    private static let turning = Set(
        ["ancora", "avanti", "altri", "gli altri", "prossima pagina", "pagina successiva", "vai alla prossima pagina", "vai alla pagina successiva"]
        + EnglishSpeech.each(["", "mostra", "mostrami"], ["altri comandi", "altri esempi", "gli altri comandi"])
        + ["more", "next", "next page", "the next page", "go to the next page"] + EnglishSpeech.each(["show", "show me"], ["more"]) + EnglishSpeech.each(["", "show", "show me"], ["more commands"])
    )
    private static let closing = Set(
        EnglishSpeech.each(["chiudi", "nascondi", "togli"], ["", "i comandi", "la lista", "l elenco", "l aiuto", "la lista dei comandi", "l elenco dei comandi"])
        + ["chiudilo", "chiudila", "chiudili", "nascondili"]
        + EnglishSpeech.each(["close", "hide", "dismiss"], ["", "it", "them", "the commands", "commands", "the list", "the list of commands", "the help"])
    )
}
