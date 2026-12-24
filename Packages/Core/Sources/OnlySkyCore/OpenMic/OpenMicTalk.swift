// OnlySkyCore — talk and changes of mind in the open microphone filter.
//
// Talk is what asks for words and not for an action: a greeting, small talk, a remark, "raccontami una barzelletta", a
// question about OnlySky itself. It is answered by a request with no tools, which can never act, so it is admitted more
// generously than a request. Two limits stay: with no conversation open a remark is not heard (speech in the room never
// leaves the Mac), and a sentence that calls a person is never admitted more easily than before talk existed.
//
// A sentence that opens by dropping the running task ("lascia stare, apri Spotify") is heard while a turn runs, and
// `replacement(in:)` gives the request that takes the task's place. Dropping a task approves nothing: words that approve,
// resume or stop are never a replacement.
import Foundation

extension OpenMicFilter {
    enum Talk {
        /// "Ciao", "buongiorno OnlySky".
        case greeting
        /// "Ciao, come stai?", "come va?".
        case smallTalk
        /// "Sono stanco oggi", "mi sembra un po' lento".
        case statement
        /// "Raccontami una barzelletta", "parliamo un po'".
        case ask
        /// "Ma perché parli solo in italiano?", "chi sei?".
        case aboutOnlySky
        /// Phone talk, goodbyes, greetings to a person, monologues.
        case other
    }

    /// True if the sentence is talk: a greeting, small talk, a statement or a remark, an ask for words, a question about
    /// OnlySky itself, phone talk or a goodbye. For a session that already knows the sentence is addressed to OnlySky
    /// (typed, push-to-talk, admitted by the filter): it says what the sentence is, not whom it is for ("Ciao Marco" is talk).
    ///
    /// False for anything a Mac may be needed for: computer requests (also after talk: "sono stanco, metti un po' di
    /// musica"), asks and questions about the screen or a task ("raccontami cosa c'è in questa pagina", "hai finito?"),
    /// general questions ("che ore sono?": see `isQuestion`); and for noise, stop words, approvals and thanks alone.
    public func isTalk(_ transcript: String) -> Bool {
        let words = TextNormalizer.words(transcript)
        guard !words.isEmpty, !Self.isApprovalLike(words, turnRunning: true) else { return false }
        let sentence = analyse(transcript, words: words)
        switch sentence.talk {
        case nil: return false
        case .greeting, .smallTalk, .statement, .other: return true
        case .ask, .aboutOnlySky:
            // The words after the ask's own verb: a request among them, or the screen, needs the Mac.
            let said = sentence.said.dropFirst().filter { !OpenMicTables.aboutOnlySkyVerbs.contains($0) }
            return !words.contains { OpenMicTables.screenCues.contains($0) || OpenMicTables.nearDeictics.contains($0) }
                && !Self.hasRequestSign(said, clitic: false, within: said.count)
        }
    }

    /// The new request of a sentence that opens by dropping the current task ("Lascia stare, apri Spotify." → "apri
    /// Spotify."; "No aspetta, cerca invece i voli" → "cerca invece i voli"), as written, without the words that joined it.
    ///
    /// nil when no words drop the task ("no, l'altro", "anzi, più grande", "anche in inglese"); when nothing follows them, or
    /// something that does not open with a request verb ("cambia, voglio…": an instruction for the running task); when "no
    /// aspetta" and the like open a correction of the task ("no aspetta, chiudi quella", "… apri anche Spotify"); when
    /// what follows approves, resumes or stops ("anzi no, continua"); when it is said to a person. It says nothing about
    /// whom the sentence is for: the session admits it with `judge` first.
    public func replacement(in transcript: String) -> String? {
        guard let drop = Self.taskDrop(transcript), Self.dropsTask(drop, forRequest: true) else { return nil }
        let request = Self.stripRequestPrefixes(TextNormalizer.words(drop.remainder)[...])
        guard Self.startsWithRequest(request.rest, clitic: request.clitic) || Self.startsWithRoomVerbRequest(request.rest, raw: drop.remainder)
                || PreferencePhrases.command(drop.remainder) != nil,
              !grammar.isStop(drop.remainder, whileRunning: true) else { return nil }
        if drop.kind == .wavering, Self.leansOnTask(request.rest) { return nil }
        return drop.remainder
    }

    // MARK: - Talk

    /// What kind of talk the sentence is, if any. `rest` follows greetings, politeness, OnlySky's name and `talkLeadIns`;
    /// `requested`: there is a request sign somewhere.
    static func talk(rest: ArraySlice<String>, core: ArraySlice<String>, clitic: Bool, question: Bool, requested: Bool) -> Talk? {
        if isTalkAsk(rest, clitic: clitic) { return .ask }
        if question, isAboutOnlySky(rest) { return .aboutOnlySky }
        guard !requested else { return nil }
        if starts(rest, withAnyOf: OpenMicTables.phoneOpeners) { return .other }
        // "E tu come stai?", "bene, e tu?".
        let asked = rest.first == "tu" || rest.elementsEqual(["you"]) ? rest.dropFirst() : rest
        // "How do you do" is small talk, "how do you do that?" is not.
        let method = asked.count > 4 && asked.starts(with: ["how", "do", "you", "do"])
        if (starts(asked, withAnyOf: OpenMicTables.smallTalkOpeners) && !method) || (question && asked.isEmpty) { return .smallTalk }
        if question { return starts(rest, withAnyOf: OpenMicTables.smallTalkQuestions) ? .smallTalk : nil }
        // "Mi" was taken as the pronoun of a request ("mi cerchi…"): it belongs to the statement ("mi sembra lento").
        var said = clitic ? ["mi"] + rest : Array(rest)
        if said.count > 1, OpenMicTables.timeWords.contains(said[0]), !starts(said[...], withAnyOf: OpenMicTables.statementOpeners) {
            said.removeFirst()
        }
        return starts(said[...], withAnyOf: OpenMicTables.remarkOpeners) || starts(core, withAnyOf: OpenMicTables.statementOpeners) ? .statement : nil
    }

    private static func isTalkAsk(_ words: ArraySlice<String>, clitic: Bool) -> Bool {
        guard words.count > 1, let first = words.first, !OpenMicEnglish.isNoOrder(words) else { return false }
        if OpenMicTables.talkAskForms.contains(first) || (clitic && OpenMicTables.talkPresentForms.contains(first)) { return true }
        guard let ask = OpenMicTables.talkAsks.first(where: words.starts(with:)) else { return false }
        return words.dropFirst(ask.count).first.map(OpenMicTables.laterWords.contains) != true
    }

    private static func isAboutOnlySky(_ words: ArraySlice<String>) -> Bool {
        if starts(words, withAnyOf: OpenMicTables.aboutOnlySkyQuestions) { return true }
        return words.indices.contains { index in
            guard OpenMicTables.aboutOnlySkyVerbs.contains(words[index]) else { return false }
            let next = words[(index + 1)...].first
            return next.map { !OpenMicTables.recipientWords.contains($0) } ?? true
        }
    }

    /// After a greeting: a question, or an opinion ask, that does not start with an unknown word ("ciao bella, che fai?");
    /// a remark may come first ("ciao, sono Paolo, come stai?").
    static func opensQuestion(_ words: ArraySlice<String>, question: Bool) -> Bool {
        if starts(words, withAnyOf: OpenMicTables.opinionCues) { return true }
        guard question, let first = words.first else { return false }
        return OpenMicTables.personQuestionWords.contains(first) || starts(words, withAnyOf: OpenMicTables.questionOpeners)
            || starts(words, withAnyOf: OpenMicTables.deicticOpeners) || starts(words, withAnyOf: OpenMicTables.smallTalkQuestions)
            || starts(words, withAnyOf: OpenMicTables.remarkOpeners)
    }

    /// `stripped` without `talkLeadIns` in front ("ma perché…" → "perché…") and the prefixes they hid ("ma puoi…").
    static func withoutLeadIns(_ stripped: Stripped) -> Stripped {
        var result = stripped
        while let first = result.rest.first, OpenMicTables.talkLeadIns.contains(first) {
            let next = stripRequestPrefixes(result.rest.dropFirst())
            result.rest = next.rest
            result.modal = result.modal || next.modal
            result.clitic = result.clitic || next.clitic
        }
        return result
    }

    // MARK: - Calling a person

    /// True if the sentence calls a person: by name or as people are called ("amore", "signora") between commas or at the
    /// end, or with an unknown word before a question ("Marco hai visto…?"). It relies on the capitals the speech model
    /// writes. A person only mentioned is not called ("ieri sono andato al mare con Luca"). `rest` as for `talk`; `whole`:
    /// `raw` starts the sentence, so its first capital says nothing and any unknown word before a comma counts.
    static func callsPerson(_ raw: String, rest: ArraySlice<String>, talk: Talk?, whole: Bool = true) -> Bool {
        let clauses = raw.split(separator: ",").map(String.init)
        if clauses.indices.contains(where: { isCall(clauses[$0], opening: whole && $0 == 0 && clauses.count > 1) }) { return true }
        if talk == nil || talk == .aboutOnlySky, rest.count > 1, let first = rest.first, !OpenMicTables.notNames.contains(first) {
            let next = rest.dropFirst()
            if next.first.map(OpenMicTables.personQuestionWords.contains) == true || starts(next, withAnyOf: OpenMicTables.questionOpeners)
                || starts(next, withAnyOf: OpenMicTables.personQuestionPhrases)
                || starts(next, withAnyOf: OpenMicTables.smallTalkOpeners) { return true }
        }
        if talk == .smallTalk, let opener = OpenMicTables.smallTalkOpeners.first(where: rest.starts(with:)) {
            // "Come stai mamma?".
            let after = rest.dropFirst(opener.count)
            if after.count == 1, !OpenMicTables.notNames.contains(after[after.startIndex]) { return true }
        }
        return endsWithCall(raw, talk: talk)
    }

    /// A clause that is only a name: "Marco", "amore mio", "signora Maria". `opening`: any unknown word counts, capital or not.
    private static func isCall(_ clause: String, opening: Bool) -> Bool {
        let name = withoutLeadIns(stripRequestPrefixes(TextNormalizer.words(clause)[...])).rest
        guard let first = name.first, let last = name.last, name.count <= 2 else { return false }
        let known = OpenMicTables.notNames.contains(last) && !OpenMicTables.callingWords.contains(last)
        let capital = !known && isCapitalised(clause.split(whereSeparator: \.isWhitespace).last { !TextNormalizer.normalize(String($0)).isEmpty })
        if name.count == 1 {
            if OpenMicEnglish.callingWords.contains(last), !opening { return true }
            return !known && (opening || capital || OpenMicTables.callingWords.contains(last))
        }
        if OpenMicTables.callingWords.contains(first) { return true }
        return !OpenMicTables.notNames.contains(first) && (capital || OpenMicTables.callingWords.contains(last))
    }

    /// "Come stai Marco?", "raccontami una barzelletta amore": a call at the end with no comma.
    private static func endsWithCall(_ raw: String, talk: Talk?) -> Bool {
        let tokens = raw.split(whereSeparator: \.isWhitespace).filter { !TextNormalizer.normalize(String($0)).isEmpty }
        guard tokens.count > 1, let last = tokens.last else { return false }
        let before = tokens[tokens.count - 2]
        guard let previous = TextNormalizer.words(String(before)).last, !OpenMicTables.connectors.contains(previous) else { return false }
        let name = TextNormalizer.words(String(last))
        guard name.count == 1 else { return false }
        if OpenMicTables.callingWords.contains(name[0]) { return true }
        guard isCapitalised(last), !OpenMicTables.notNames.contains(name[0]) else { return false }
        if OpenMicTables.personQuestionWords.contains(previous) { return true }
        switch talk {
        case .smallTalk: return true
        case .ask: return !OpenMicTables.talkAskForms.contains(previous) && !isCapitalised(before)
        default: return false
        }
    }

    private static func isCapitalised(_ token: Substring?) -> Bool {
        token?.first(where: \.isLetter)?.isUppercase == true
    }

    // MARK: - Dropping the running task

    /// A sentence that opens with words that drop the task, and what follows them.
    struct TaskDrop {
        /// What follows, as written, without joining words ("e", "ora", "invece"). Empty when nothing does.
        var remainder: String
        var kind: OpenMicTables.DropKind
        /// A pause or a conjunction stands between the two.
        var separated: Bool
    }

    static func taskDrop(_ raw: String) -> TaskDrop? {
        let tokens = UtteranceTokens(raw)
        let words = tokens.words.map(\.text)
        var index = 0
        var kind: OpenMicTables.DropKind?
        var separated = false
        while index < words.count {
            let tail = words[index...]
            if let phrase = OpenMicTables.dropPhrases.first(where: { tail.starts(with: $0.words) }) {
                index += phrase.words.count
                // The firmest one decides ("no aspetta, lascia stare, chiudi quella").
                kind = kind == .firm || phrase.kind == .single ? kind ?? .single : phrase.kind
            } else if let skipped = (kind == nil ? OpenMicTables.dropLeadIns : OpenMicTables.dropFollowers).first(where: tail.starts(with:)) {
                index += skipped.count
                if kind != nil, OpenMicTables.conjunctions.contains(skipped[0]) { separated = true }
            } else {
                break
            }
            guard tokens.words[index - 1].endsToken else { return nil }
            if kind != nil, tokens.endsClause(afterWord: index - 1) { separated = true }
        }
        guard let kind else { return nil }
        let remainder = index < words.count ? tokens.originalText(fromWord: index).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return TaskDrop(remainder: remainder, kind: kind, separated: separated)
    }

    /// Whether those words really drop the task: not "lascia stare quella finestra", "basta cercare", "annulla copia"; nor when
    /// what follows calls a person, tells a story, or approves or resumes something ("anzi no, continua").
    ///
    /// `forRequest`: only when a request follows, right after them (or nothing does). Otherwise also when something else does
    /// ("anzi no, la seconda"), or when they drop one thing first ("lascia stare la mail, apri Spotify").
    static func dropsTask(_ drop: TaskDrop, forRequest: Bool) -> Bool {
        let words = TextNormalizer.words(drop.remainder)
        if words.isEmpty { return drop.kind == .firm }
        if drop.separated, PreferencePhrases.command(drop.remainder) != nil { return true }
        let next = withoutLeadIns(stripRequestPrefixes(words[...]))
        guard let first = next.rest.first, !isApprovalLike(words, turnRunning: true),
              !callsPerson(drop.remainder, rest: next.rest, talk: nil, whole: false) else { return false }
        if drop.separated || (drop.kind != .single && (next.modal || !OpenMicTables.infinitiveForms.contains(first))),
           opensRequest(next, raw: drop.remainder) { return true }
        if forRequest { return false }
        guard drop.separated else { return dropsOneThing(drop.remainder) }
        // "Non importa, Marco non viene": an unknown word with a capital is a name.
        let named = !OpenMicTables.notNames.contains(first) && isCapitalised(drop.remainder[...])
        return drop.kind != .single && !named && !starts(words[...], withAnyOf: OpenMicTables.approvalPhrases)
            && !starts(next.rest, withAnyOf: OpenMicTables.statementOpeners + OpenMicTables.conversationOpeners)
    }

    /// `raw` ends with the same words.
    private static func opensRequest(_ words: Stripped, raw: String) -> Bool {
        startsWithRequest(words.rest, clitic: words.clitic) || starts(words.rest, withAnyOf: OpenMicTables.requestCues)
            || isTalkAsk(words.rest, clitic: words.clitic) || startsWithRoomVerbRequest(words.rest, raw: raw)
    }

    /// "La mail, apri Spotify", "Amazon e cerca su eBay": what is dropped, then a pause or a conjunction, then a request. Not
    /// when what is dropped is a person ("lascia stare Marco e apri la porta").
    private static func dropsOneThing(_ remainder: String) -> Bool {
        let tokens = UtteranceTokens(remainder)
        for index in tokens.words.indices.dropLast().prefix(OpenMicTables.maxDroppedObjectWords) where tokens.words[index].endsToken {
            let joined = OpenMicTables.conjunctions.contains(tokens.words[index + 1].text)
            guard joined || tokens.endsClause(afterWord: index) else { continue }
            let thing = tokens.original[..<tokens.tokenRanges[tokens.words[index].token].upperBound]
            let next = stripRequestPrefixes(tokens.words[(index + 1)...].map(\.text)[...])
            return !isCall(String(thing), opening: false) && opensRequest(next, raw: remainder)
        }
        return false
    }

    private static func leansOnTask(_ words: ArraySlice<String>) -> Bool {
        words.first.map(OpenMicTables.leaningForms.contains) == true || words.contains(where: OpenMicTables.leaningWords.contains)
    }
}
