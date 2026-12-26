// OnlySkyCore — whether what the owner said is to be done later, or only told. A model may ask for either: the owner's words decide.
import Foundation

extension AlertPhrases {
    /// `utterance`, which has something to wait for in it (`asks`), wants something done then: «quando finisce la build apri Safari», «stasera apri
    /// Spotify». One that asks to be told («avvisami quando Marco manda il file») does not, whatever its words can also order, but for what is to be
    /// told besides: «…, e avvisami». Nor does one where only the hour is said, which may be of the thing itself: «cerca treni alle otto». What a
    /// message for somebody says is not asked of OnlySky: «quando finisce la build scrivi a Marta fammi sapere».
    public static func asksToAct(_ utterance: String) -> Bool {
        var words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        if besides.contains(words.first ?? "") { words.removeFirst() }
        let own = beforeDictation(words)
        guard let telling = own.indices.first(where: { tells($0, own) }) else {
            // «When the build is done run the tests»: a verb that no list has. Who reads it knows.
            return isForLater(words.joined(separator: " ")) || saysDayThenOrder(words) || !happening.isDisjoint(with: words)
        }
        guard telling > 1, besides.contains(words[telling - 1]) else { return false }
        let order = Array(words[..<(telling - 1)])
        return isForLater(order.joined(separator: " ")) || saysDayThenOrder(order)
    }

    /// At `index` it is asked to be told.
    private static func tells(_ index: Int, _ words: [String]) -> Bool {
        let rest = words[index...]
        if tellings.opening(rest) != nil { return true }
        // Good manners have taken «voglio», «mi», "I want to" from before it.
        guard index > 0 else { return openings.opening(rest) != nil }
        // «Quando finisce la build dimmi qualcosa», "when the build ends say so"; not "when I say go", "when you hear a beep".
        if notAsked.contains(words[index - 1]) { return false }
        return plainTellings.opening(rest) != nil || plainSayings.opening(rest) != nil && !isForSomeone(rest.dropFirst())
    }

    /// «Dillo a Marta», "say hello to Marta".
    private static func isForSomeone(_ words: ArraySlice<String>) -> Bool {
        words.indices.dropLast().contains { ["a", "ad", "al", "alla", "to"].contains(words[$0]) && !["me", "us", "noi"].contains(words[$0 + 1]) }
    }

    private static func saysDayThenOrder(_ words: [String]) -> Bool {
        if ["piu tardi", "later"].contains(where: { words.joined(separator: " ").hasPrefix($0 + " ") }) { return true }
        guard let count = SpokenTime.farDay(words[...]) ?? SpokenTime.partOfDay(words[...])?.count, count < words.count else { return false }
        return isOrder(words[count...])
    }

    private static let happening: Set<String> = ["quando", "appena", "when", "whenever", "once", "soon"]
    private static let besides: Set<String> = ["e", "ed", "poi", "and", "then"]
    private static let tellings = PhraseIndex(PlainAlert.tellingVerbs.map(\.phrase) + PlainAlert.reminding + EnglishSpeech.phrases([
        "avvisaci", "avvertici", "notificarmi", "segnalami", "segnalarmi", "dirmelo", "dimmi quando", "dimmi appena", "dimmi non appena", "dimmi se", "dimmi qualcosa", "dirmi quando", "dirmi appena", "dirmi qualcosa",
        "mi dici quando", "mi dici appena", "mi dici qualcosa", "chiamami", "mi chiami", "mi notifichi", "mi segnali", "informami", "informarmi", "informaci", "mi informi", "aggiornami", "aggiornarmi", "mi aggiorni",
        "mettimi al corrente", "farmelo sapere", "mi fai sapere", "me lo fai sapere", "avverti mi", "call me when", "inform me", "update me", "let us know", "tell us", "ping us", "buzz me",
    ] + EnglishSpeech.each(["tienimi", "tenermi", "mi tieni"], ["aggiornato", "aggiornata", "informato", "informata", "al corrente"])
        + EnglishSpeech.each(["voglio", "vorrei", "devo", "mi piacerebbe", "ho bisogno di"], ["sapere", "saperlo"])
        + EnglishSpeech.each(["mandami", "mandarmi", "mi mandi", "inviami", "inviarmi", "mi invii", "dammi", "darmi", "mi dai"], ["una notifica", "un avviso", "un promemoria", "un segnale"])
        + EnglishSpeech.each(["fammi", "farmi", "mi fai", "fai"], ["un fischio", "uno squillo", "un segnale", "un cenno", "un suono", "un bip", "un beep"])
        + EnglishSpeech.each(["want to", "wanna", "like to", "need to"], ["know", "be told", "be notified", "be alerted"])
        + EnglishSpeech.each(["keep me", "keep us"], ["posted", "updated", "informed", "in the loop"])
        + EnglishSpeech.each(["give me a", "give us a"], ["heads up", "heads-up", "shout", "ring", "buzz"])
        + EnglishSpeech.each(["send me", "give me", "drop me"], ["a notification", "an alert", "a reminder", "a heads up"])
        + EnglishSpeech.each(["make a", "play a"], ["sound", "noise", "beep"])))
    /// What is left of «voglio sapere quando…», «mi avverti quando…», "I want to know when…".
    private static let openings = PhraseIndex(EnglishSpeech.phrases(
        ["sapere", "saperlo", "know", "be told", "be notified", "be alerted", "say so", "say something"]
            + EnglishSpeech.each(["avverti", "avvisi", "informi", "notifichi", "segnali", "aggiorni", "chiami", "fai sapere", "dici"], ["quando", "appena", "non appena", "se"])
    ))
    /// After what is waited for.
    private static let plainTellings = PhraseIndex(EnglishSpeech.phrases(["dimmi", "mi dici", "dicci", "beep", "shout"]))
    private static let plainSayings = PhraseIndex(EnglishSpeech.phrases(["dillo", "say"]))
    private static let notAsked: Set<String> = ["i", "you", "he", "she", "they", "we", "to", "people", "a", "the", "another"]
}
