// OnlySkyCore — how the open microphone filter reads an English sentence. The shapes are in `OpenMicEnglishTables.swift`.
//
// Every rule starts from an English word that Italian does not have in that place, so a sentence said in Italian is judged as if this
// file did not exist.
import Foundation

extension OpenMicEnglish {
    /// The words are English, not only one English word in an Italian sentence.
    static func sounds(_ words: ArraySlice<String>) -> Bool { words.contains(where: marks.contains) }

    private static func starts(_ words: ArraySlice<String>, _ phrases: [[String]]) -> Bool { OpenMicFilter.starts(words, withAnyOf: phrases) }

    private static func contains(_ words: ArraySlice<String>, _ phrases: [[String]]) -> Bool {
        words.indices.contains { starts(words[$0...], phrases) }
    }

    // MARK: - Before the request

    /// "Yes, open the email" → "open the email". `raw` ends with the same words.
    static func withoutPausedLeads(_ core: ArraySlice<String>, raw: String) -> ArraySlice<String> {
        if core.count > 2, looseLeads.contains(core[core.startIndex]), opensInEnglish(core[core.startIndex + 1]) || tells(core.dropFirst()) { return core.dropFirst() }
        guard starts(core, pausedLeads) else { return core }
        let tokens = UtteranceTokens(raw)
        var rest = core
        while let lead = pausedLeads.first(where: { lead in
            let last = tokens.words.count - rest.count + lead.count - 1
            return rest.count > lead.count && rest.starts(with: lead) && tokens.words.indices.contains(last) && tokens.endsClause(afterWord: last)
        }) { rest = rest.dropFirst(lead.count) }
        return rest
    }

    // MARK: - Orders

    /// A verb that is not in `OpenMicTables.englishVerbs`, in a shape that is an order: "change the song", "turn the volume up".
    static func startsWithOrder(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, !isNoOrder(words) else { return false }
        if objectVerbs.contains(first) {
            guard let next = words.dropFirst().first else { return false }
            return opensObject(next) || (next == "a" && !words.contains(where: italianMarks.contains))
        }
        return starts(words, verbPhrases) || splitsVerb(words)
    }

    private static func opensObject(_ word: String) -> Bool {
        OpenMicTables.englishObjectOpeners.contains(word) || objectOpeners.contains(word)
    }

    /// "Turn the volume up", "turn it off now"; not "turn left on Main Street", "switch the tab on the right".
    static func splitsVerb(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, splitVerbs.contains(first) else { return false }
        let near = words.dropFirst().prefix(splitWindow)
        guard let at = near.dropFirst().firstIndex(where: { splitParticles.contains($0) || clauseWords.subtracting(["it", "that"]).contains($0) }),
              splitParticles.contains(near[at]), let object = near.first, !["left", "right", "around", "into", "to", "back", "over"].contains(object) else { return false }
        guard let next = words[(at + 1)...].first else { return true }
        return ["please", "now", "again", "and", "then", "a", "for", "in", "at", "when", "until", "because", "it", "so"].contains(next)
    }

    /// Starts with a verb of an order and gives none: "share prices fell", "sort of", "stop crying", "tell me about it".
    static func isNoOrder(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, OpenMicTables.englishVerbs.contains(first) || objectVerbs.contains(first) else { return false }
        if starts(words, idiomOpeners) || idioms.contains(words.joined(separator: " ")) { return true }
        let after = words.dropFirst()
        guard let next = after.first else { return false }
        if first == "stop", next.hasSuffix("ing"), next.count > 4, !machineActivities.contains(next) { return true }
        if first == "play", let with = after.firstIndex(of: "with"), after[(with + 1)...].first.map(playmates.contains) == true { return true }
        // "The check is in the mail", heard without its article.
        if finiteVerbs.contains(next), !writingVerbs.contains(first) { return true }
        guard nounVerbs.contains(first), !opensObject(next), next != "a" else { return false }
        return after.prefix(6).first { clauseWords.contains($0) || finiteVerbs.contains($0) }.map(finiteVerbs.contains) == true
    }

    /// The words order something of a Mac, as `OpenMicFilter.isClearImperative` means it. A verb that is also a loanword in Italian needs
    /// an English object, or another English word after it.
    static func isImperative(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, !isNoOrder(words) else { return false }
        if objectVerbs.contains(first) || starts(words, verbPhrases) || splitsVerb(words) { return startsWithOrder(words) }
        guard OpenMicTables.englishVerbs.contains(first) else { return false }
        let after = words.dropFirst()
        guard let next = after.first else { return loneVerbs.contains(first) }
        if OpenMicTables.englishObjectOpeners.contains(next) { return true }
        // "Click Sign In"; not "click su Accedi", "click day".
        if first == "click" { return next != "day" && !OpenMicTables.connectors.contains(next) }
        guard loanVerbs.contains(first) else { return true }
        guard !after.contains(where: italianMarks.contains) else { return false }
        return sounds(after) || opensObject(next) || comparatives.contains(next) || (after.count == 1 && GrammarTables.softwareNames.contains(next))
    }

    /// `OpenMicFilter.isRoomSpeech` for a sentence that starts with an English verb.
    static func isRoomSpeech(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, opensInEnglish(first) else { return false }
        let after = words.dropFirst()
        let theirs = after.indices.contains { othersWords.contains(after[$0]) && !starts(after[$0...], tastePhrases) }
        if theirs || starts(words, roomPhrases) || contains(words, othersPhrases) { return true }
        let near = after.prefix(OpenMicTables.houseWindow + 1)
        if first == "go", near.contains(where: placeWords.contains) { return true }
        // "Send Mark to get the bread".
        if first == "send", near.indices.dropLast().contains(where: { near[$0] == "to" && errandVerbs.contains(near[$0 + 1]) }) { return true }
        return !houseFreeVerbs.contains(first) && near.contains(where: houseWords.contains)
    }

    private static func opensInEnglish(_ word: String) -> Bool {
        OpenMicTables.englishVerbs.contains(word) || objectVerbs.contains(word) || splitVerbs.contains(word) || roomVerbForms[word] != nil
    }

    /// Sends, buys, deletes or reaches somebody, with a word that is a verb only where it gives an order.
    static func isWeighty(_ words: ArraySlice<String>) -> Bool {
        words.indices.contains { index in
            weightyVerbs.contains(words[index]) && (index == words.startIndex || ["and", "then", "please"].contains(words[index - 1]))
        }
    }

    // MARK: - Statements

    /// "I read a good book yesterday", "they close at nine": somebody is the subject, so a listed verb after it orders nothing by itself.
    static func tells(_ core: ArraySlice<String>) -> Bool {
        guard let first = core.first, starts(core, statementOpeners) else { return false }
        guard ["i", "we", "my"].contains(first) else { return true }
        // "I file non si aprono": the Italian article.
        let after = core.dropFirst()
        return after.first.map(subjectFollowers.contains) == true || sounds(after)
    }

    /// A statement (`tells`) that asks for something too, within its first `limit` words: a listed verb where an order can stand ("I'm
    /// cold, close the window"), not where it tells ("we close at nine").
    static func asks(_ core: ArraySlice<String>, raw: String, within limit: Int) -> Bool {
        let tokens = UtteranceTokens(raw)
        let offset = tokens.words.count - core.count
        guard offset >= 0 else { return true }
        for (position, index) in core.indices.enumerated().prefix(limit) {
            let tail = core[index...]
            let word = core[index]
            if starts(tail, OpenMicTables.requestCues) { return true }
            if OpenMicTables.verbForms.contains(word), !OpenMicTables.englishVerbs.contains(word) { return true }
            guard position > 0, OpenMicFilter.startsWithRequest(tail, clitic: false) else { continue }
            let before = core[index - 1]
            if tokens.endsClause(afterWord: offset + position - 1) { return true }
            if orderJoiners.contains(before), !sameInPast.contains(word) || tail.dropFirst().first == "me" { return true }
            guard position > 1 else { continue }
            let earlier = core[index - 2]
            // "I said open Safari"; "she said open the window" is a story.
            if before == "said", position == 2, core.first == "i" { return true }
            if (before == "you" && modals.contains(earlier)) || (before == "to" && earlier == "you") { return true }
            if ownDuties.contains(before), let subject = core.first, dutySubjects.contains(subject),
               core[(core.startIndex + 1)..<(index - 1)].allSatisfy(dutyWords.contains) { return true }
        }
        return false
    }

    // MARK: - Questions

    /// An English question, by its first word: the Italian words that aim at a person ("state", "fate") are other words in it.
    static func opensQuestion(_ words: ArraySlice<String>) -> Bool { words.first.map(questionOpeners.contains) == true }

    /// "Come over for dinner?".
    static func isInvitation(_ words: ArraySlice<String>) -> Bool {
        words.first == "come" && words.dropFirst().first.map(comeFollowers.contains) == true
    }

    /// Aimed at a person ("when will you be home?").
    static func asksPerson(_ words: ArraySlice<String>) -> Bool {
        if words.contains(where: othersWords.contains) || contains(words, personPhrases) || tellsOwnStory(words) { return true }
        // "Why aren't you coming?", not "why aren't you answering?".
        return words.indices.contains { index in
            words[index...].starts(with: ["aren", "t", "you"]) && words.dropFirst(index - words.startIndex + 3).first.map(ownActivities.contains) != true
        }
    }

    /// "Do you know who I saw?"; not "do you know where I can find it?", "how do I do it?".
    static func tellsOwnStory(_ words: ArraySlice<String>) -> Bool {
        words.indices.contains { index in
            guard words[index] == "i", index > words.startIndex else { return false }
            return !askingBeforeI.contains(words[index - 1]) && words[(index + 1)...].first.map(askingAfterI.contains) != true
        }
    }

    /// "See" is about the screen: "what do you see?", not "where did you see him?".
    static func seesScreen(_ words: ArraySlice<String>) -> Bool { contains(words, seeing) && !contains(words, seeingSomebody) }

    // MARK: - Corrections, endings

    /// "The cheaper one", "in Italian too", "the red one first", "bigger": about what is being done.
    static func corrects(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, words.count <= maxCorrectionWords else { return false }
        if comparatives.contains(first) { return true }
        if first == "the", words.contains(where: { $0 == "one" || $0 == "ones" }) { return true }
        return correctionEndings.contains { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }
    }

    /// A sentence can end on a word that otherwise leans on a next one: a question on its preposition ("what is it like?"), an order on
    /// its particle ("turn the lights on").
    static func mayEnd(_ words: [String], question: Bool) -> Bool {
        guard words.count > 1, let last = words.last else { return false }
        if question { return ["like", "to", "at", "of", "from", "with", "on", "for", "in"].contains(last) && opensQuestion(OpenMicFilter.stripRequestPrefixes(words[...]).rest) }
        guard let verb = OpenMicFilter.stripRequestPrefixes(words[...], OpenMicTables.easedPrefixes).rest.first else { return false }
        return last == "on" ? ["turn", "switch", "put", "keep", "leave", "carry", "go"].contains(verb) : last == "in" && ["zoom", "sign"].contains(verb)
    }
}
