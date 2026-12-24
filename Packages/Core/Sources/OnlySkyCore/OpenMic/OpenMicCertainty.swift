// OnlySkyCore — requests that are clear from their words alone.
//
// `isClearImperative` hears the requests that start with a verb or a soft word the filter did not know ("benissimo, dai,
// eseguimi…"). Alone it never gives more than `.likelyCommand`: the same words are said to people.
//
// The addressee judge takes most of a second. In an open conversation it is not asked about a clear order that is also surely
// for OnlySky (`isSurelyForOnlySky`): about its own work, or on a known app or a thing that only a Mac has. `judge` makes that
// `.command`. "Chiudi la finestra", "ordina una pizza" are for the judge even then: someone else may be in the room.
//
// It errs towards asking. A sentence about a house, a body or somebody's own things, one that calls a person, and a verb used
// as a noun ("mostra di Caravaggio") are not clear: they keep the verdict they had.
import Foundation

extension OpenMicFilter {
    /// The sentence, after greetings and soft words, orders something of a Mac: it starts with a tu-imperative of a listed verb
    /// (clitics included, not the infinitive), a listed verb phrase, an English verb and its object, or one of
    /// `OpenMicTables.roomVerbs` in a shape that is a request. The caller excludes questions and long sentences.
    static func isClearImperative(_ raw: String, core: ArraySlice<String>) -> Bool {
        let stripped = stripRequestPrefixes(core, OpenMicTables.easedPrefixes)
        let words = stripped.rest
        // "Mi chiudi sempre la porta in faccia": after "mi" the same form also tells a story.
        guard !stripped.clitic, isImperative(words, raw: raw), !isRoomSpeech(words) else { return false }
        // "Ma vai!", "ma ferma!"; "continua" is a request, but "anzi no, continua" stays the doubt it was.
        let eased = words.count < stripRequestPrefixes(core).rest.count
        guard !isApprovalLike(Array(words), turnRunning: eased), !words.allSatisfy(GrammarTables.stopWords.contains) else { return false }
        return !callsPerson(raw, rest: words, talk: nil) && !endsWithGivenName(raw)
    }

    /// A clear order that nobody else in the room can be meant to carry out. A short list of what counts, not a long one of what
    /// does not: whatever is not on it costs one question to the judge.
    static func isSurelyForOnlySky(_ raw: String, core: ArraySlice<String>) -> Bool {
        let words = stripRequestPrefixes(core, OpenMicTables.easedPrefixes).rest
        if starts(words, withAnyOf: OpenMicTables.onlyMacVerbs) { return true }
        if let own = OpenMicTables.ownWorkVerbs.first(where: { words.starts(with: $0) }) {
            var tail = words.dropFirst(own.count)
            while let filler = EverydayTables.fillers.first(where: { tail.starts(with: $0) }) { tail = tail.dropFirst(filler.count) }
            // "Continua a mangiare", "ferma la palla" are not about its work, unless they name a thing of the Mac.
            if tail.isEmpty || starts(tail, withAnyOf: OpenMicTables.ownWorkTails) { return true }
        }
        // The whole sentence: "cerca pane e vino su internet", "cerca Dr. House su Google".
        if let verb = words.first, OpenMicTables.searchVerbs.contains(verb),
           words.indices.contains(where: { starts(words[$0...], withAnyOf: EverydayTables.webPlaces) }) { return true }
        let clause = firstClause(words, raw: raw)
        if namesMac(clause) { return true }
        // "Vai su repubblica.it", in the same clause.
        guard let address = raw.firstMatch(of: #/[\p{L}\d-]\.[a-z]{2,6}(?![\p{L}\d])/#) else { return false }
        let after = TextNormalizer.words(raw).count - words.count + clause.count
        return TextNormalizer.words(String(raw[..<address.range.lowerBound])).count <= after
    }

    /// Up to a comma, or a word that starts another clause: "chiudi la finestra e guarda questa pagina" acts on a window. Right
    /// after the verb such a word is part of the order ("vedi se è arrivata la mail").
    private static func firstClause(_ words: ArraySlice<String>, raw: String) -> ArraySlice<String> {
        let tokens = UtteranceTokens(raw)
        let offset = tokens.words.count - words.count
        guard offset >= 0 else { return words.prefix(1) }
        for (position, index) in words.indices.enumerated() {
            // "È", "c'è" and "e-mail" are normalised to an "e" too.
            let joins = words[index] != "e" || tokens.original[tokens.tokenRanges[tokens.words[offset + position].token]].lowercased() == "e"
            if position > 1, joins, OpenMicTables.clauseOpeners.contains(words[index]) { return words[..<index] }
            if tokens.endsClause(afterWord: offset + position) { return words[...index] }
        }
        return words
    }

    /// "Apri Safari" needs no judge, and neither does "Apri Safari e cerca un volo": the first clause is that plain command, on an
    /// app Core knows, and what is joined to it is an order too, not a story.
    func opensKnownAppFirst(_ raw: String, core: ArraySlice<String>) -> Bool {
        var words = core
        while let filler = GrammarTables.leadingFillers.first(where: { words.starts(with: $0) }) { words = words.dropFirst(filler.count) }
        let clause = Self.firstClause(words, raw: raw)
        let first = clause.joined(separator: " ")
        guard clause.endIndex < words.endIndex, grammar.isPlainCommand(first), grammar.opensKnownApp(first) else { return false }
        let rest = words[clause.endIndex...].drop { ["e", "ed", "poi", "and", "then", "pure", "anche"].contains($0) }
        return Self.isImperative(rest, raw: raw) && !Self.isRoomSpeech(rest)
    }

    private static func namesMac(_ clause: ArraySlice<String>) -> Bool {
        if clause.contains(where: { OpenMicTables.onlyMacThings.contains($0) || GrammarTables.softwareNames.contains($0) }) { return true }
        if clause.indices.contains(where: { starts(clause[$0...], withAnyOf: OpenMicTables.onlyMacPhrases) }) { return true }
        // "Il volume del Mac", "riavvia il computer"; not "chiudi il computer", which has a lid.
        if clause.contains(where: OpenMicTables.computers.contains),
           clause.contains(where: { OpenMicTables.computerParts.contains($0) || $0.hasPrefix("riavvia") || $0 == "restart" || $0 == "reboot" }) { return true }
        // "Chiudi Musica"; "chiudi la musica", "metti musica" may be a radio.
        guard let first = clause.first, first == "chiudi" || first == "chiudimi" || first == "close" else { return false }
        let object = InstantGrammar.stripFillers(Array(clause.dropFirst())).joined(separator: " ")
        return GrammarTables.appAliases[object] != nil && !EverydayTables.tableThings.contains(object)
    }

    /// `words` start with one of `roomVerbs`, in a shape that is a request. `raw` ends with the same words.
    static func startsWithRoomVerbRequest(_ words: ArraySlice<String>, raw: String) -> Bool {
        guard let first = words.first, let verb = OpenMicTables.roomVerbForms[first] ?? OpenMicEnglish.roomVerbForms[first] else { return false }
        return allows(verb, words, raw: raw) && !isRoomSpeech(words)
    }

    private static func isImperative(_ words: ArraySlice<String>, raw: String) -> Bool {
        guard let first = words.first else { return false }
        let next = words.dropFirst().first
        if let verb = OpenMicTables.roomVerbForms[first] { return allows(verb, words, raw: raw) }
        if OpenMicTables.imperativeForms.contains(first) {
            return !OpenMicTables.nounVerbs.contains(first) || next.map(OpenMicTables.objectOpeners.contains) ?? true
        }
        if OpenMicEnglish.isImperative(words) || starts(words, withAnyOf: OpenMicTables.verbPhrases) { return true }
        return OpenMicEnglish.roomVerbForms[first].map { allows($0, words, raw: raw) } == true
    }

    private static func allows(_ verb: OpenMicTables.RoomVerb, _ words: ArraySlice<String>, raw: String) -> Bool {
        let after = words.dropFirst()
        // "Gioca!" alone is for a child; "eseguilo" is not.
        guard let next = after.first else { return words.first != verb.imperative }
        // "Guarda, la pagina è questa": a way to start speaking.
        let tokens = UtteranceTokens(raw)
        let index = tokens.words.count - words.count
        guard index >= 0, !tokens.endsClause(afterWord: index) else { return false }
        guard verb.next.isEmpty || verb.next.contains(next), !starts(after, withAnyOf: verb.never.map(OpenMicTables.words)) else { return false }
        if verb.needs.isEmpty { return true }
        let near = after.prefix(OpenMicTables.thingWindow)
        if near.contains(where: { verb.needs.contains($0) || GrammarTables.softwareNames.contains($0) }) { return true }
        return verb.figures && near.contains(where: isFigure) && !near.contains(where: OpenMicTables.reckonedUnits.contains)
    }

    private static func isFigure(_ word: String) -> Bool {
        if word.allSatisfy(\.isNumber) { return true }
        return GrammarTables.numberWords[word] != nil && !GrammarTables.articles.contains(word)
    }

    /// Said to a person whatever the verb: a manner of speaking, an errand or a place to go, a thing of the house, somebody's
    /// own things.
    private static func isRoomSpeech(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return false }
        if OpenMicEnglish.isRoomSpeech(words) { return true }
        let after = words.dropFirst()
        let theirs = after.indices.contains { index in
            OpenMicTables.othersWords.contains(after[index])
                && !(index > after.startIndex && starts(after[(index - 1)...], withAnyOf: OpenMicTables.tastePhrases))
        }
        if starts(words, withAnyOf: OpenMicTables.roomPhrases) || theirs
            || words.indices.contains(where: { starts(words[$0...], withAnyOf: OpenMicTables.othersPhrases) }) { return true }
        // "Cerca di capire", "manda sempre messaggi".
        if let next = after.first, OpenMicTables.roomVerbForms[first] == nil, next == "di" || next == "sempre" { return true }
        let near = after.prefix(OpenMicTables.houseWindow)
        if OpenMicTables.goingVerbs.contains(first) || first == "passa" {
            // "Vai a vedere chi è", "passa a prendere i documenti".
            if near.count > 1, let to = near.first, to == "a" || to == "ad", isInfinitive(near[near.startIndex + 1]) { return true }
            if near.contains(where: OpenMicTables.placeWords.contains) { return true }
        }
        // "Manda Luca a prendere il pane".
        if first == "manda", near.indices.dropLast().contains(where: { near[$0] == "a" && isInfinitive(near[$0 + 1]) }) { return true }
        guard !OpenMicTables.houseFreeVerbs.contains(where: first.hasPrefix) else { return false }
        return near.contains(where: OpenMicTables.italianHouseWords.contains)
    }

    /// «Puoi aprire la porta?», "Can you pick up the kids?": asked as nicely as OnlySky is, of somebody with hands.
    static func isErrandAtHome(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return false }
        if words.starts(with: ["pick", "up"]) { return true }
        let isFree = OpenMicEnglish.houseFreeVerbs.contains(first) || ["scriv", "write", "type", "digit"].contains(where: first.hasPrefix)
            || OpenMicTables.houseFreeVerbs.contains { first.hasPrefix($0.dropLast()) }
        return !isFree && words.dropFirst().prefix(OpenMicTables.houseWindow + 1).contains(where: OpenMicTables.houseWords.contains)
    }

    /// "prendere", "prenderti".
    static func isInfinitive(_ word: String) -> Bool {
        if ["are", "ere", "ire", "rre"].contains(where: word.hasSuffix) { return true }
        guard OpenMicTables.clitics.contains(where: { $0.count == 2 && word.hasSuffix($0) }) else { return false }
        return ["ar", "er", "ir", "rr"].contains(where: word.dropLast(2).hasSuffix)
    }

    /// "Apri la mail Marco": a common name at the end with no comma. Not one that is mentioned ("scrivi a Marco") or looked for
    /// ("cerca Marco").
    private static func endsWithGivenName(_ raw: String) -> Bool {
        let tokens = raw.split(whereSeparator: \.isWhitespace).filter { !TextNormalizer.normalize(String($0)).isEmpty }
        guard tokens.count > 1, let last = tokens.last, last.first(where: \.isLetter)?.isUppercase == true,
              OpenMicTables.givenNames.contains(TextNormalizer.normalize(String(last))),
              let previous = TextNormalizer.words(String(tokens[tokens.count - 2])).last, !OpenMicTables.connectors.contains(previous) else { return false }
        return !(tokens.count == 2 && OpenMicTables.houseFreeVerbs.contains(where: previous.hasPrefix))
    }
}
