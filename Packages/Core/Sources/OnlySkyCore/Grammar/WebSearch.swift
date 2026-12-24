// OnlySkyCore — web searches with no model: "cerca voli per Roma su Google", "vai sul web e cerca il meteo".
//
// The place must be said: "cerca voli" alone may mean the app in front. One task only: whatever asks for something about the
// results ("… e dimmi quando è nato", "… e apri il primo") is the planner's.
import Foundation

extension InstantGrammar {
    /// What to search the web for, as spoken and on one line, if the whole utterance asks only for that; otherwise nil. Core
    /// does not know which browser to use: the session opens it, a new tab, and types the text.
    public func webSearch(_ utterance: String) -> String? {
        englishWebSearch(utterance) ?? sharedWebSearch(utterance)
    }

    /// Italian, and the English that is built the same way.
    private func sharedWebSearch(_ utterance: String) -> String? {
        var cursor = UtteranceCursor(utterance)
        var opening = cursor.takeOpening()
        var placed = false
        if cursor.take(opening.modal ? EverydayTables.goAfterModal : EverydayTables.goVerbs) {
            guard !opening.clitic else { return nil }
            cursor.skip(EverydayTables.fillers)
            guard cursor.take(EverydayTables.goPlaces) else { return nil }
            cursor.skip(EverydayTables.fillers)
            let paused = !cursor.isAtEnd && cursor.tokens.endsClause(afterWord: cursor.index - 1)
            guard cursor.take(EverydayTables.goJoiners) || paused else { return nil }
            let second = cursor.takeOpening()
            opening.modal = opening.modal || second.modal
            opening.clitic = second.clitic
            placed = true
        }
        guard cursor.take(opening.clitic && !opening.modal ? EverydayTables.searchAfterClitic : opening.modal ? EverydayTables.searchAfterModal : EverydayTables.searchVerbs)
        else { return nil }
        cursor.skip(EverydayTables.queryFillers)
        if cursor.take(EverydayTables.englishEngines) {
            placed = true
        } else if !placed, cursor.take(EverydayTables.webPlaces) {
            guard !cursor.isAtEnd, !EverydayTables.googleProducts.contains(cursor.texts[cursor.index]) else { return nil }
            cursor.skip(EverydayTables.queryFillers)
            // "Search on Google for…".
            cursor.take([["for"]])
            placed = true
        }
        return Self.query(cursor, placed: placed)
    }

    /// What the words from the cursor on search for, if that is all they do.
    static func query(_ cursor: UtteranceCursor, placed: Bool) -> String? {
        guard let end = queryEnd(cursor, placed: placed), isOneQuery(cursor, end: end) else { return nil }
        let tokens = cursor.tokens
        let range = tokens.tokenRanges[tokens.words[cursor.index].token].lowerBound..<tokens.tokenRanges[tokens.words[end - 1].token].upperBound
        let query = tokens.original[range].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:!?…«»\"“”"))
        return query.isEmpty || query.count > EverydayTables.maxQueryLength ? nil : query
    }

    /// The end of the query: before the place, when it was not said yet, and before words that carry nothing.
    private static func queryEnd(_ cursor: UtteranceCursor, placed: Bool) -> Int? {
        var end = cursor.texts.count
        func trim(_ phrases: [[String]]) -> Bool {
            for phrase in phrases where end - phrase.count >= cursor.index {
                let start = end - phrase.count
                guard UtteranceCursor.end(of: [phrase], in: cursor.tokens, at: start) == end else { continue }
                end = start
                return true
            }
            return false
        }
        if !placed {
            while trim(EverydayTables.fillers) {}
            guard trim(EverydayTables.webPlaces) else { return nil }
        }
        while trim(EverydayTables.queryFillers) {}
        return end > cursor.index ? end : nil
    }

    /// Nothing but something to search for: no second request, no other website, nothing on screen, nobody called.
    private static func isOneQuery(_ cursor: UtteranceCursor, end: Int) -> Bool {
        let tokens = cursor.tokens
        let words = cursor.texts[cursor.index..<end]
        guard let first = words.first, !EverydayTables.queryRefusedFirstWords.contains(first) else { return false }
        // "Search for it on Google".
        if EnglishWebTables.pronouns.contains(first), words.count == 1 || UtteranceCursor.isLowercase(tokens, cursor.index..<cursor.index + 1) { return false }
        // "Cerca su internet, Marco".
        if OpenMicTables.givenNames.contains(first), cursor.index > 0, tokens.endsClause(afterWord: cursor.index - 1) { return false }
        for index in words.indices {
            let word = words[index]
            if EverydayTables.pointingWords.contains(word) || EverydayTables.sequenceWords.contains(word) || OpenMicTables.firstPersonForms.contains(word) { return false }
            guard index + 1 < end else { break }
            let next = words[index + 1]
            // "I Beatles su YouTube": the search is to be made there.
            if word == "su" || word == "on", GrammarTables.websiteNames.contains(next) { return false }
            let named = !UtteranceCursor.isLowercase(tokens, index + 1..<index + 2)
            if EverydayTables.joiners.contains(word), index > words.startIndex {
                if opensTask(next) { return false }
                let tail = words[(index + 1)...].prefix { !EverydayTables.joiners.contains($0) }
                if !named, tail.count > EverydayTables.maxJoinedWords { return false }
            } else if tokens.words[index].endsToken, tokens.endsClause(afterWord: index) {
                // "Dr. House" is one name.
                if opensTask(next) || (named && OpenMicTables.givenNames.contains(next)) { return false }
                let abbreviation = word.count <= 3 && named
                if tokens.original[tokens.tokenRanges[tokens.words[index].token]].contains(where: { ".;!?".contains($0) }), !abbreviation { return false }
            }
        }
        return true
    }

    /// `word` starts a request of its own: "apri il primo", "prenotalo", "quanto costano".
    private static func opensTask(_ word: String) -> Bool {
        isTaskVerb(word, EverydayTables.nextTaskWords)
    }

    /// A verb that asks for something, with or without a pronoun attached: the open microphone's, or one of `others`.
    static func isTaskVerb(_ word: String, _ others: Set<String> = EverydayTables.taskVerbs) -> Bool {
        if OpenMicTables.verbForms.contains(word) || OpenMicTables.roomVerbForms[word] != nil || others.contains(word) { return true }
        return others.contains { word.count > $0.count && word.hasPrefix($0) && OpenMicTables.clitics.contains(String(word.dropFirst($0.count))) }
    }
}
