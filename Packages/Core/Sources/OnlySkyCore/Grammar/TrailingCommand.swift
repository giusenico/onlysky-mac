// OnlySkyCore — a command at the end of a longer sentence: "… devo consegnarlo, però aprimi una nuova finestra su Firefox".
//
// It is for a sentence that is already known to be for OnlySky, and only spares the planner. So it takes no risk. It only opens
// something: what acts on the app in front ("… quindi chiudi la scheda") may be about another app that the sentence names. And what
// comes before must be told in words Core can vouch for (`EverydayTables.statingOpeners`): any other verb there may be a first
// request ("firma il documento"), and then the planner reads all of it.
import Foundation
import OnlySkyContract

extension InstantGrammar {
    /// The actions of the last clause of `utterance`, when that alone is an instant command (`match`) that opens an app (a new
    /// window or tab in it included) and the clauses before it ask for nothing; otherwise nil, also when the whole utterance is a
    /// command. A clause ends at . ? ! … or before ", però", ", ma", ", quindi", ", allora", ", but", ", so". It says what the
    /// sentence means, never whom it is for: not for the filter, nor for the Router.
    public func trailingCommand(_ utterance: String) -> [Action]? {
        guard match(utterance) == nil, webSearch(utterance) == nil, !isStop(utterance), Router.backgroundTask(utterance) == nil else { return nil }
        let clauses = Self.clauses(utterance)
        // "… Apri Safari. Grazie!"
        guard let index = clauses.lastIndex(where: { !Self.stripFillers($0.words).isEmpty }), index > 0 else { return nil }
        let last = String(clauses[index].text)
        let before = clauses[..<index]
        guard let actions = match(last), case .open(let app)? = actions.first, Self.isSurelyNamed(app, in: last), !last.contains(where: EverydayTables.quotes.contains),
              utterance[..<clauses[index].range.lowerBound].count(where: EverydayTables.quotes.contains).isMultiple(of: 2),
              before.allSatisfy({ Self.onlyStates($0) && !Self.asks($0) }) else { return nil }
        // A condition counts right before, whatever "ok" is in between.
        guard let previous = before.last(where: { !Self.said($0.words[...]).isEmpty }) else { return actions }
        return Self.isCondition(previous, then: clauses[index].joiner.map(EverydayTables.thenJoiners.contains) ?? false) ? nil : actions
    }

    // MARK: - Clauses

    private struct Clause {
        let range: Range<String.Index>
        let text: Substring
        let words: [String]
        /// The word that joined it to the clause before, not in `words`.
        let joiner: String?
        var isQuestion: Bool { text.contains("?") }
        /// Between commas.
        var parts: [ArraySlice<String>] { Self.parts(text) }
        /// The same with "è" as "sono": without its accent it would be "and".
        var statedParts: [ArraySlice<String>] {
            Self.parts(text.replacing(#/(^|[^\p{L}])(?:[èÈ]|[eE]['’](?=\s))(?!\p{L})/#) { "\($0.1)sono" })
        }

        private static func parts(_ text: some StringProtocol) -> [ArraySlice<String>] {
            text.split(whereSeparator: { ",;–—".contains($0) }).map { TextNormalizer.words(String($0))[...] }.filter { !$0.isEmpty }
        }
    }

    private static func clauses(_ utterance: String) -> [Clause] {
        var clauses: [Clause] = []
        func add(_ range: Range<String.Index>) {
            var start = range.lowerBound
            let skipped = utterance[range].prefix { $0.isWhitespace || ",;".contains($0) }
            start = skipped.endIndex
            var joiner: String?
            if !clauses.isEmpty, let word = joinerWord(utterance[start..<range.upperBound]) {
                joiner = TextNormalizer.normalize(String(word))
                start = utterance[word.endIndex..<range.upperBound].prefix { $0.isWhitespace || ",;".contains($0) }.endIndex
            }
            let text = utterance[start..<range.upperBound]
            let words = TextNormalizer.words(String(text))
            if !words.isEmpty { clauses.append(Clause(range: start..<range.upperBound, text: text, words: words, joiner: joiner)) }
        }
        var start = utterance.startIndex
        var index = start
        while index < utterance.endIndex {
            let next = utterance.index(after: index)
            // Not the dot of "google.com".
            let endsSentence = ".?!…".contains(utterance[index]) && (next == utterance.endIndex || utterance[next].isWhitespace)
            if endsSentence || (utterance[index] == "," && joinerWord(utterance[next...].drop(while: \.isWhitespace)) != nil) {
                add(start..<(endsSentence ? next : index))
                start = next
            }
            index = next
        }
        add(start..<utterance.endIndex)
        return clauses
    }

    /// The first word of `text`, if it joins two clauses.
    private static func joinerWord(_ text: Substring) -> Substring? {
        let word = text.prefix { $0.isLetter }
        let ends = word.endIndex == text.endIndex || text[word.endIndex].isWhitespace || text[word.endIndex] == ","
        return ends && EverydayTables.clauseJoiners.contains(TextNormalizer.normalize(String(word))) ? word : nil
    }

    // MARK: - What comes before

    /// Every part of the clause, also after "e", starts in a way that tells something. Any other word may be a verb that orders
    /// ("firma", "allega"), a time ("domani", "alle cinque") or a thing wanted ("la musica").
    private static func onlyStates(_ clause: Clause) -> Bool {
        guard !clause.text.contains(":"), !reports(clause) else { return false }
        return clause.statedParts.allSatisfy { part in
            let first = said(part)
            guard !first.isEmpty else { return true }
            return first.split(whereSeparator: EverydayTables.sequels.contains).allSatisfy { piece in
                let told = said(piece).drop(while: OpenMicTables.timeWords.contains)
                if mayOrderLater(told) { return false }
                if OpenMicFilter.starts(told, withAnyOf: EverydayTables.statingOpeners) { return true }
                guard let opener = told.first else { return false }
                return (EverydayTables.subjects.contains(opener) || OpenMicTables.givenNames.contains(opener)) && told.dropFirst().contains(where: EverydayTables.statingVerbs.contains)
            }
        }
    }

    /// "Sono stanco firma il documento", with no comma heard: a word that may be an imperative, before an article. Not a participle
    /// ("è arrivata la posta").
    private static func mayOrderLater(_ words: ArraySlice<String>) -> Bool {
        zip(words.dropFirst(), words.dropFirst(2)).contains { word, next in
            (word.hasSuffix("a") || word.hasSuffix("i")) && word.count > 3 && GrammarTables.articles.contains(next)
                && !["ata", "ati", "uta", "uti", "ita", "iti"].contains(where: word.hasSuffix)
        }
    }

    /// The clause asks for something anywhere in it: an action, an answer, or that something not be done.
    private static func asks(_ clause: Clause) -> Bool {
        let words = clause.words
        for index in words.indices {
            let word = words[index]
            if isTaskVerb(word) || OpenMicTables.secondPersonForms.contains(word), !isExpectation(words, at: index), !isOwnMove(words, at: index) { return true }
            if OpenMicTables.talkAskForms.contains(word) || EverydayTables.otherOrders.contains(word) { return true }
            if word == "mi", index + 1 < words.count, OpenMicTables.talkPresentForms.contains(words[index + 1]) { return true }
            // "Non installare niente", "non lo eseguire".
            if word == "non", let next = words[(index + 1)...].first(where: { !OpenMicTables.clitics.contains($0) }), OpenMicFilter.isInfinitive(next) { return true }
            if OpenMicFilter.starts(words[index...], withAnyOf: EverydayTables.askPhrases) { return true }
        }
        guard clause.isQuestion, let asked = clause.parts.map(said).last(where: { !$0.isEmpty }) else { return false }
        let smallTalk = OpenMicFilter.starts(asked, withAnyOf: OpenMicTables.smallTalkOpeners) || OpenMicFilter.starts(asked, withAnyOf: OpenMicTables.smallTalkQuestions)
        let explains = asked.first == "perche" && asked.dropFirst().first(where: { $0 != "non" }).map(EverydayTables.explainingVerbs.contains) == true
        return !smallTalk && !explains
    }

    /// "Non dovrebbe partire da solo": what the speaker expects of something, not an order.
    private static func isExpectation(_ words: [String], at index: Int) -> Bool {
        OpenMicFilter.isInfinitive(words[index]) && index > 1 && ["dovrebbe", "dovrebbero"].contains(words[index - 1]) && words[index - 2] == "non"
    }

    /// "I have to go out", "I've got to go": the speaker leaves. "I have to go to YouTube" is a request.
    private static func isOwnMove(_ words: [String], at index: Int) -> Bool {
        guard words[index] == "go", index > 0, ["to", "gotta", "ll", "should", "must"].contains(words[index - 1]) else { return false }
        let after = words[(index + 1)...]
        return after.allSatisfy { !GrammarTables.softwareNames.contains($0) && $0 != "online" && $0 != "internet" && $0 != "web" }
    }

    /// `then`: "allora" or "so" follows, so a condition anywhere counts ("domani se piove, allora…").
    private static func isCondition(_ clause: Clause, then: Bool) -> Bool {
        if then, clause.words.contains(where: EverydayTables.conditions.contains) { return true }
        return clause.parts.contains { part in
            let said = Self.said(part).drop(while: OpenMicTables.timeWords.contains)
            return OpenMicFilter.starts(said, withAnyOf: EverydayTables.conditionOpeners)
                || EverydayTables.conditionEndings.contains { part.count >= $0.count && part.suffix($0.count).elementsEqual($0) }
        }
    }

    private static func reports(_ clause: Clause) -> Bool {
        let words = clause.words
        // "Marco mi fa, ma…": what he said follows.
        return clause.parts.contains { $0.last == "fa" } || words.contains(where: EverydayTables.reportingWords.contains)
            || words.indices.contains { OpenMicFilter.starts(words[$0...], withAnyOf: EverydayTables.reportingPhrases) }
    }

    /// The words after greetings and words that carry nothing ("eh no", "tipo, ciao").
    private static func said(_ words: ArraySlice<String>) -> ArraySlice<String> {
        let rest = OpenMicFilter.withoutLeadIns(OpenMicFilter.stripRequestPrefixes(words, OpenMicTables.easedPrefixes)).rest
        guard let first = rest.first, EverydayTables.hesitations.contains(first) else { return rest }
        return said(rest.dropFirst())
    }

    /// The whole utterance opens an app that Core knows.
    func opensKnownApp(_ utterance: String) -> Bool {
        guard case .open(let app)? = match(utterance)?.first else { return false }
        return Self.isKnownName(app)
    }

    /// An app Core knows, not a website.
    static func isKnownName(_ app: String) -> Bool {
        GrammarTables.appAliases.values.contains(app) || EverydayTables.spokenNames.values.contains(app) || EnglishTables.names.values.contains(app)
    }

    /// An app opened here is one Core knows, or is written as a name: "apri tu", "apri Marco" are for the planner to read.
    private static func isSurelyNamed(_ app: String, in text: String) -> Bool {
        isKnownName(app) || text.contains(app) && OpenMicTables.givenNames.isDisjoint(with: TextNormalizer.words(app))
    }
}
