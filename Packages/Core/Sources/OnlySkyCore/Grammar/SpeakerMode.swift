// OnlySkyCore — "ascolta solo me" / "ascolta tutti": who may command.
//
// A wrong yes changes who may command, a missed one is said again or done by hand: the whole sentence must be made of listed phrases
// (`SpeakerModeTables`), all with the same answer, and of words that carry nothing. Any other word ("se", "Marco", "e apri Safari",
// "gli ho detto") leaves the sentence to the rest of OnlySky. Whose voice said it is for the session to check.

public enum SpeakerMode: Equatable, Sendable {
    case onlyOwner
    case everyone
}

extension InstantGrammar {
    /// Who the whole utterance asks OnlySky to listen to; nil when it is not only that. Never part of `match` nor of the Router.
    ///
    /// A question is nil, "puoi ascoltare solo me" included: with no "?" heard, it cannot be told from asking whether OnlySky can.
    /// A stop word may come first ("basta, ascolta solo me"), and is not reported: stopping is for the session, before it asks here.
    /// "Smettila di ascoltare gli altri" begins with one too: as a partial, that is still a stop.
    public func speakerMode(_ utterance: String) -> SpeakerMode? {
        guard !utterance.contains("?"), !utterance.contains(where: EverydayTables.quotes.contains) else { return nil }
        let words = Self.spokenWords(utterance)
        guard !words.isEmpty, words.reduce(-1, { $0 + $1.text.count + 1 }) <= Self.maxCommandLength else { return nil }

        // At each word, what the words before it can have asked for (nil: nothing yet). Every reading is followed: "dai" is a word
        // that carries nothing, and the start of "dai retta solo a me".
        var reached = [Set<SpeakerMode?>](repeating: [], count: words.count + 1)
        reached[0] = [nil]
        for start in words.indices where !reached[start].isEmpty {
            for (phrase, end, paused) in Self.phrases(words, from: start) where !paused {
                for asked in reached[start] where Self.addsNothing(phrase, to: asked) { reached[end].insert(asked) }
            }
            // "E" only between two phrases: "ascolta solo me e…" may have been cut before a name.
            let joined = SpeakerModeTables.joiners.contains(words[start].text)
            for (phrase, end, _) in Self.phrases(words, from: joined ? start + 1 : start) {
                guard let mode = Self.listed(phrase) else { continue }
                if reached[start].contains(mode) || (!joined && reached[start].contains(nil)) { reached[end].insert(mode) }
            }
        }
        let modes = reached[words.count].compactMap(\.self)
        return modes.count == 1 ? modes[0] : nil
    }

    private struct SpokenWord {
        let text: String
        /// Punctuation follows.
        var pause: Bool
    }

    /// The words without the times ("da ora in poi"). The pauses around one go with it ("ascolta, da ora, solo me"); a pause on one
    /// side only stays. Empty for a word in single quotes, which are apostrophes elsewhere.
    private static func spokenWords(_ utterance: String) -> [SpokenWord] {
        let tokens = UtteranceTokens(utterance)
        guard !tokens.tokenRanges.contains(where: { "'‘’`".contains(utterance[$0.lowerBound]) }) else { return [] }
        var words: [SpokenWord] = []
        var index = 0
        while index < tokens.words.count {
            guard let end = UtteranceCursor.end(of: SpeakerModeTables.times, in: tokens, at: index) else {
                let pause = tokens.words[index].endsToken && tokens.endsClause(afterWord: index)
                let isYes = tokens.words[index].text == "si" && (pause || !utterance[tokens.tokenRanges[tokens.words[index].token]].allSatisfy(\.isASCII))
                words.append(SpokenWord(text: isYes ? SpeakerModeTables.yes : tokens.words[index].text, pause: pause))
                index += 1
                continue
            }
            if let last = words.indices.last, tokens.endsClause(afterWord: end - 1) { words[last].pause.toggle() }
            index = end
        }
        return words
    }

    /// Everything that can be one phrase from word `start` on, and where it ends: no pause splits it. `paused`: there is one before
    /// "e" or "non" ("ascolta me, e nessun altro").
    private static func phrases(_ words: [SpokenWord], from start: Int) -> [(text: String, end: Int, paused: Bool)] {
        var found: [(text: String, end: Int, paused: Bool)] = []
        for index in start..<words.count {
            guard let last = found.last else {
                found.append((words[index].text, index + 1, false))
                continue
            }
            let pause = words[index - 1].pause
            if pause, !SpeakerModeTables.afterPause.contains(words[index].text) { break }
            found.append((last.text + " " + words[index].text, index + 1, last.paused || pause))
        }
        return found
    }

    /// Words that carry nothing, or say again what was `asked`.
    private static func addsNothing(_ phrase: String, to asked: SpeakerMode?) -> Bool {
        switch asked {
        case nil: return SpeakerModeTables.leads.contains(phrase)
        case .onlyOwner: return SpeakerModeTables.trails.contains(phrase) || SpeakerModeTables.ownerTails.contains(phrase)
        case .everyone: return SpeakerModeTables.trails.contains(phrase) || SpeakerModeTables.everyoneTails.contains(phrase)
        }
    }

    private static func listed(_ phrase: String) -> SpeakerMode? {
        if SpeakerModeTables.onlyOwner.contains(phrase) { return .onlyOwner }
        return SpeakerModeTables.everyone.contains(phrase) ? .everyone : nil
    }
}
