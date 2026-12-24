// OnlySkyCore — the name of an element in an English click: "could you hit Send", "click the button that says Log In", "press OK".
//
// The noun of the element comes after its name ("the General tab") and may be part of it ("New Tab"): the whole is looked for first.
// "The first link" counts what is on the screen, and Core does not see the order: a model does that.
import Foundation

enum EnglishLabel {
    private static let verbs: Set<String> = ["click", "press", "tap", "select", "hit", "push", "choose", "pick"]
    private static let nouns: Set<String> = [
        "button", "link", "icon", "field", "box", "tab", "menu", "option", "checkbox", "item", "key", "toggle", "switch", "entry", "textbox",
    ]
    private static let nounPhrases = OpenMicTables.longestFirst(["menu item", "check box", "text field", "text box", "radio button", "drop down", "dropdown menu", "search field"])
    private static let saying = EnglishSpeech.phrases(["that says", "which says", "saying", "called", "named", "labelled", "labeled", "marked", "with the text", "that reads"])
    private static let ordinals: Set<String> = [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "last", "1st", "2nd", "3rd", "4th", "5th", "top", "bottom", "left", "right", "other",
    ]

    static func isClick(_ words: [String]) -> Bool { words.first.map(verbs.contains) ?? false }

    /// The names the utterance may mean, best first; nil when it is not a click in English.
    static func queries(_ utterance: String) -> [String]? {
        // "Click OK": the courtesy at the end may be the name.
        let texts = [EnglishRequest.Trailing.none, .label, .all].map { TextNormalizer.words(EnglishRequest(utterance, trailing: $0).text) }
        guard texts.contains(where: isClick) else { return nil }
        var found: [String] = []
        for words in texts where isClick(words) {
            for name in names(words.dropFirst()) {
                let query = name.joined(separator: " ")
                if !query.isEmpty, query.count <= ElementMatcher.maxQueryLength, !found.contains(query) { found.append(query) }
            }
        }
        return found
    }

    private static func names(_ words: ArraySlice<String>) -> [ArraySlice<String>] {
        var rest = words
        if rest.first == "on", rest.count > 1 { rest = rest.dropFirst() }
        for lead in [["where", "it", "says"], ["what", "says"]] where rest.starts(with: lead) { return [rest.dropFirst(lead.count)] }
        let hasArticle = rest.first == "the" || rest.first == "that"
        if hasArticle { rest = rest.dropFirst() }
        // "The button that says Send".
        if let noun = noun(at: rest), let phrase = saying.first(where: { rest.dropFirst(noun).starts(with: $0) }) { return [rest.dropFirst(noun + phrase.count)] }
        guard let end = trailingNoun(rest) else { return [rest] }
        let name = rest.dropLast(end)
        if let first = name.first, name.count == 1, ordinals.contains(first) { return [] }
        return [rest, name]
    }

    private static func noun(at words: ArraySlice<String>) -> Int? {
        if let phrase = nounPhrases.first(where: { words.starts(with: $0) }) { return phrase.count }
        return words.first.map(nouns.contains) == true ? 1 : nil
    }

    private static func trailingNoun(_ words: ArraySlice<String>) -> Int? {
        if let phrase = nounPhrases.first(where: { words.count >= $0.count && words.suffix($0.count).elementsEqual($0) }) { return phrase.count }
        return words.last.map(nouns.contains) == true ? 1 : nil
    }

    // MARK: - Spelling

    /// `ElementMatcher.score`, for names that English writes in more ways: "login" and "Log In", "color" and "Colour", "terms and
    /// conditions" and "Terms & Conditions".
    static func score(query: String, label: String) -> Double {
        let plain = ElementMatcher.score(query: query, label: label)
        if plain == 1 { return 1 }
        let (said, shown) = (written(query), written(label))
        return said.joined() == shown.joined() ? 1 : max(plain, ElementMatcher.score(query: said.joined(separator: " "), label: shown.joined(separator: " ")))
    }

    private static func written(_ text: String) -> [String] {
        let words = text.split(separator: " ").map { spellings[String($0)] ?? String($0) }
        return words.count > 1 ? words.filter { $0 != "and" } : words
    }

    private static let spellings = [
        "okay": "ok", "colour": "color", "colours": "colors", "favourite": "favorite", "favourites": "favorites", "centre": "center", "grey": "gray", "organise": "organize", "customise": "customize", "synchronise": "synchronize",
        "authorise": "authorize", "minimise": "minimize", "maximise": "maximize", "licence": "license", "catalogue": "catalog", "dialogue": "dialog", "cancelled": "canceled", "personalise": "personalize", "optimise": "optimize",
    ]
}
