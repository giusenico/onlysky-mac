// OnlySkyCore — web searches in English: "google cheap flights", "look train times up online", "do a quick Google search for…".
//
// As in Italian the web must be named: "search for shoes" may mean the app in front. "Google" is also a company, its products and
// another assistant ("hey Google…"), so as a verb it is taken only before something to look for.
import Foundation

extension InstantGrammar {
    func englishWebSearch(_ utterance: String) -> String? {
        let all = TextNormalizer.words(utterance)
        guard !zip(all, all.dropFirst()).contains(where: { ["hey", "ok", "okay", "hi", "hello"].contains($0) && $1 == "google" }) else { return nil }
        let request = EnglishRequest(utterance, trailing: .courtesy)
        guard !request.text.isEmpty else { return nil }
        var cursor = UtteranceCursor(request.text)
        var placed = false
        if cursor.take(EnglishWebTables.goOnline) {
            let paused = !cursor.isAtEnd && cursor.tokens.endsClause(afterWord: cursor.index - 1)
            guard cursor.take(EnglishWebTables.goJoiners) || paused else { return nil }
            placed = true
        }
        if cursor.take(EnglishWebTables.placedVerbs) {
            placed = true
        } else if cursor.take([["google"]]) {
            guard !cursor.isAtEnd, !cursor.tokens.endsClause(afterWord: cursor.index - 1), !EnglishWebTables.isAboutGoogle(cursor.texts[cursor.index...]) else { return nil }
            placed = true
        } else if !cursor.take(EnglishWebTables.verbs) {
            return Self.splitLookUp(cursor)
        }
        return Self.query(cursor, placed: placed)
    }

    /// "Look train times up online".
    private static func splitLookUp(_ cursor: UtteranceCursor) -> String? {
        var cursor = cursor
        guard cursor.take([["look"]]), let up = cursor.texts.lastIndex(of: "up"), up > cursor.index,
              EverydayTables.webPlaces.contains(where: { cursor.texts[(up + 1)...].elementsEqual($0) }) else { return nil }
        let tokens = cursor.tokens
        let range = tokens.tokenRanges[tokens.words[cursor.index].token].lowerBound..<tokens.tokenRanges[tokens.words[up - 1].token].upperBound
        return query(UtteranceCursor(String(tokens.original[range])), placed: true)
    }
}

enum EnglishWebTables {
    private static func each(_ lists: [String]...) -> [String] {
        lists.dropFirst().reduce(lists[0]) { EnglishSpeech.each($0, $1) }
    }

    /// They name the web themselves.
    static let placedVerbs = OpenMicTables.longestFirst(
        each(["do a", "run a", "do"], ["", "quick"], ["google", "web", "internet", "online"], ["search"], ["for", "on", "about"])
            + each(["search", "look"], ["google", "the web", "the internet", "online", "on google", "on the web", "on the internet", "on line"], ["for", "about"]).filter { !$0.hasPrefix("look google") && !$0.hasPrefix("look the") }
            + ["google search for", "google for", "web search for"]
    )
    /// The web is named after what is searched, or was before.
    static let verbs = OpenMicTables.longestFirst(["search for", "search up", "search", "look up", "look for", "do a search for", "do a search on", "do a quick search for", "do a quick search on", "run a search for"])
    static let goOnline = OpenMicTables.longestFirst(each(["go", "hop", "get", "jump"], ["online", "on line", "on google", "to google", "on the internet", "on the web"]))
    static let goJoiners = OpenMicTables.longestFirst(["and", "and then", "then", "to"])

    /// Nobody searches the web for these alone, or for what starts with them: they stand for something else.
    static let pronouns: Set<String> = ["it", "them", "him", "her", "me", "us", "you", "something", "anything", "everything", "someone", "that", "those", "my", "your"]

    /// After "Google": the company does something, one of its products, or an Italian sentence about it.
    static func isAboutGoogle(_ words: ArraySlice<String>) -> Bool {
        guard let next = words.first else { return true }
        return EverydayTables.googleProducts.contains(next) || afterTheCompany.contains(next) || !italianWords.isDisjoint(with: words)
    }

    private static let afterTheCompany: Set<String> = [
        "is", "isn", "was", "are", "has", "had", "have", "hasn", "will", "won", "would", "can", "cannot", "could", "should", "does", "doesn", "did", "didn", "do", "says", "said", "just", "and", "or", "s", "it", "that", "this", "them",
        "me", "these", "those", "knows", "thinks", "wants", "needs", "bought", "made", "makes", "announced", "released", "launched", "called", "told", "sent", "gave", "gives", "found", "search", "searches", "account", "home", "assistant",
        "pixel", "ads", "cloud", "classroom", "forms", "slides", "keep", "pay", "wallet", "one", "workspace", "sites", "groups", "voice", "chat", "gemini", "lens", "doodle", "analytics", "stock", "shares", "employees", "engineers", "books",
        "finance", "flights", "shopping", "messages", "fonts", "please", "stop", "play",
    ]
    private static let italianWords: Set<String> = ["non", "che", "il", "di", "una", "della", "del", "sono", "mi", "perche", "dove", "quando", "dice", "ha", "ti", "si", "ci"]
}
