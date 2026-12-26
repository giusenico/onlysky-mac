// OnlySkyCore — local filter for the always-on microphone. There is no wake word: every sentence the
// microphone hears is a candidate command. This filter decides, with no model, which transcripts are
// clearly commands, which are clearly noise or someone else's conversation, and which are doubtful (the
// session asks a small model about those).
//
// The asymmetry it respects: a wrong `.command` makes OnlySky act on something nobody asked, a wrong
// `.ignore` only makes the owner repeat. So `.command` needs a sign that the sentence is meant for OnlySky
// (the instant grammar, a polite ask, a first-person pronoun, a question in the second person about the
// screen); a request verb at the start without such a sign is `.likelyCommand` (the session checks the
// addressee first), unless a conversation is open and it is a clear order that only a Mac can take
// (`OpenMicCertainty.swift`); `.ignore` is kept for clear noise and clear conversation; everything else is `.unsure`.
// A transcript that starts with a listed request verb is never ignored.
//
// OnlySky also converses (`OpenMicTalk.swift`). Talk gets a written answer and can never act, so it is admitted more
// generously than a request, but it is never `.command` without OnlySky's name: an ask for words ("raccontami una
// barzelletta") is likely, a greeting or small talk ("ciao, come stai?") is unsure, a remark ("sono stanco oggi") is
// ignored unless a conversation is open, because speech in the room must not leave the Mac.
//
// Context (`OpenMicContext`): right after OnlySky replied (`inConversation`) natural follow-ups are heard
// without a command verb, remarks included; while a turn runs (`turnRunning`) only stop words act at once, and
// corrections, additions, questions and sentences that drop the task ("lascia stare, apri Spotify") are instructions
// for the running task. A sentence that calls a person ("Marco, …", "come stai, Marco?") gets none of the easier
// verdicts of talk. A pure approval or refusal alone ("sì", "conferma", "ok")
// is never an instruction, in any context; while a turn runs neither are "continua", "annulla" and the like
// (with no turn running they stay the resume word and Undo). Nothing spoken approves a confirmation.
import Foundation

public enum OpenMicIgnoreReason: String, Sendable {
    /// Nothing but whitespace or punctuation.
    case empty
    /// One word that is not a command by itself ("Amazon", "domani").
    case tooShort
    /// Interjections, noise hallucinations of the speech model ("Grazie a tutti", "Sottotitoli a cura di…"), or a
    /// lone answer ("sì", "ok") when OnlySky asked nothing.
    case filler
    /// Clearly not for OnlySky: phone talk, goodbyes, greetings to a person, long monologues; and statements when no
    /// conversation is open.
    case notARequest
    /// While OnlySky is in conversation: an acknowledgement alone ("grazie", "ah", "capito", "got it"). It never
    /// starts a turn.
    case acknowledgement
    /// An approval or refusal alone. Pure ones ("sì", "conferma", "vai", "ok procedi", "no", "go ahead") in every
    /// context but `awaitingAnswer`; words that are also commands ("continua", "vai avanti", "annulla", "cancel")
    /// only while a turn runs. Nothing spoken approves a confirmation: never route it near one. While a task runs,
    /// "annulla"/"cancel" still stop it through `InstantGrammar.isStop(_:whileRunning:)`, checked first.
    case approvalLike
}

/// What the session knows when a sentence arrives. All false: nobody is waiting, nothing is running.
public struct OpenMicContext: Equatable, Sendable {
    /// OnlySky has just asked the owner something (its own question, never a confirmation): every sentence that
    /// is not empty or noise is the answer. This flag wins over the other two.
    public var awaitingAnswer: Bool
    /// OnlySky has just replied: follow-ups without a command verb are heard ("e quello sotto?", "perché?"), and so are
    /// remarks ("sono stanco oggi").
    public var inConversation: Bool
    /// A turn is running: only stop words act at once; corrections, additions, questions and changes of mind are for the
    /// running task.
    public var turnRunning: Bool
    /// The sentence was surely said in the owner's voice (never for a doubt). Counts only in a conversation.
    public var ownerSpeaking: Bool

    public init(awaitingAnswer: Bool = false, inConversation: Bool = false, turnRunning: Bool = false, ownerSpeaking: Bool = false) {
        self.awaitingAnswer = awaitingAnswer
        self.inConversation = inConversation
        self.turnRunning = turnRunning
        self.ownerSpeaking = ownerSpeaking
    }
}

public enum OpenMicVerdict: Equatable, Sendable {
    /// Act on it at once (plan and run it, through the safety gate as always).
    case command
    /// Probably for OnlySky, but it could be aimed at someone else: check the addressee first.
    case likelyCommand
    /// Drop it.
    case ignore(OpenMicIgnoreReason)
    /// Ask the small model.
    case unsure
}

public struct OpenMicFilter: Sendable {
    let grammar = InstantGrammar()

    public init() {}

    /// Judges one transcript as written by the speech model (punctuation and capitals included), with nobody in
    /// conversation and nothing running: `judge(transcript, context: OpenMicContext(awaitingAnswer: awaitingAnswer))`.
    ///
    /// - `.command` (certain): the instant grammar accepts it (a stop word included); or it is a stop-listening
    ///   phrase (the session should check `isStopListening` first); or it starts with OnlySky's name ("OnlySky,
    ///   che ore sono?"); or a computer-task verb follows a polite ask ("puoi", "potresti", "riesci a", "can you",
    ///   "per favore", "please") or "mi" ("mi cerchi…?"); or the verb carries a first-person pronoun ("mostrami",
    ///   "dimmi", "fammi vedere", "show me"); or it is a short second-person or screen-directed question ("cosa
    ///   vedi?", "cosa c'è scritto?", "what's on screen?"). With `awaitingAnswer` (OnlySky has just asked the owner
    ///   something) every transcript that is not empty or noise is a command: "sì", "grazie", "Amazon", "il secondo".
    /// - `.likelyCommand`: it starts with a computer-task verb with none of those signs ("Cerca un regalo su
    ///   Amazon", "Apri la porta, Marco", "Vai a casa"), with a verb that is a request only in some shapes ("esegui…", "vedi se
    ///   ci sono nuove mail": `OpenMicTables.roomVerbs`) or with a request after "ma", "benissimo" and the like; or it is a short question that only names something on
    ///   screen ("cosa ne pensi della foto?"); or it is a question or an opinion ask for an assistant ("che ore
    ///   sono?", "ma perché parli solo in italiano?", "secondo te quale conviene?", "what time is it?"); or it asks for
    ///   talk ("raccontami una barzelletta", "parliamo un po'").
    /// - `.ignore`: see `OpenMicIgnoreReason`. An approval or refusal alone is `.approvalLike`.
    /// - `.unsure`: everything else. A verb-first sentence with no sign that is a question ("Vai al cinema
    ///   stasera?") or longer than 40 words is unsure; so are "aiuto", "avanti", "aspetta", "giù" alone, a greeting alone
    ///   ("ciao", "buongiorno OnlySky"), small talk ("ciao, come stai?") and questions aimed at a person ("Marco, hai
    ///   visto…?", "dove sei?").
    public func judge(_ transcript: String, awaitingAnswer: Bool) -> OpenMicVerdict {
        judge(transcript, context: OpenMicContext(awaitingAnswer: awaitingAnswer))
    }

    /// Judges one transcript in context. With all flags false it is exactly `judge(_:awaitingAnswer: false)`.
    ///
    /// - `awaitingAnswer` wins: every transcript that is not empty or noise is `.command` ("sì" included: OnlySky
    ///   asked its own question; confirmations never set this flag).
    /// - Otherwise a pure approval or refusal alone ("sì", "conferma", "ok procedi") is `.ignore(.approvalLike)`,
    ///   whatever the other flags. While a turn runs, so are the words that are also commands ("continua", "vai
    ///   avanti", "annulla", "cancel"); with no turn running they keep their command verdicts.
    /// - `inConversation`, no turn running: a clear order about OnlySky's own work ("continua", "scorri giù"), or on a known app or
    ///   a thing only a Mac has ("chiudi la scheda", "però apri Xcode…"), is `.command`. Not a question, a long
    ///   sentence or one that calls a person. Any other order ("chiudi la finestra", "ordina una pizza", "avvialo pure") is
    ///   `.likelyCommand`: someone else may be meant.
    ///   In the owner's own voice (`ownerSpeaking`) it is `.command` too, unless it sends, buys or deletes (`weightyVerbs`).
    /// - Politeness does not make certain what deletes or closes an app («puoi cancellare tutto?», «puoi chiudere Safari?») with nobody named; in a
    ///   conversation only the text around the cursor is still asked about, for it goes at once.
    /// - `inConversation`: an acknowledgement alone ("grazie", "ah", "capito") is `.ignore(.acknowledgement)`;
    ///   a sentence that would be `.unsure` is `.likelyCommand`, and so are a one-word question ("perché?",
    ///   "Amazon?"), soft words with a question mark ("e poi?", "quindi?") and statements ("sono stanco oggi", "ieri ho
    ///   visto un bel film"). Noise, phone talk, monologues and a single word without "?" stay ignored; a sentence that
    ///   calls someone ("Marco, e quello?", "sono stanco, Marco") stays as it was.
    /// - A request for the live board (`BoardPhrases.opening`) is at least `.likelyCommand`, `.command` when it names the board or asks to
    ///   draw what is being said.
    /// - `turnRunning`: stop words and stop-listening phrases stay `.command`, and so does a sentence that starts
    ///   with OnlySky's name ("OnlySky, l'altro"). Everything else that would be `.command` or `.likelyCommand` is
    ///   `.likelyCommand` (an instruction for the running task, queued by the session), and so is an `.unsure`
    ///   sentence that opens like a correction or an addition ("no, l'altro", "anche in inglese", "invece cerca…",
    ///   "aspetta, prima chiudi…", "the other one"), an `.unsure` question ("hai finito?", "come va?") that calls nobody,
    ///   and a sentence that opens by dropping the task ("lascia stare, apri Spotify", "cambia, voglio…": see
    ///   `replacement(in:)`). The rest is judged as with no flag: a statement is heard only with `inConversation` too.
    public func judge(_ transcript: String, context: OpenMicContext) -> OpenMicVerdict {
        let words = TextNormalizer.words(transcript)
        guard !words.isEmpty else { return .ignore(.empty) }
        if context.awaitingAnswer {
            // "Grazie" answers a question OnlySky asked; otherwise it is a typical hallucination on silence.
            if words.allSatisfy(OpenMicTables.thanks.contains) { return .command }
            return Self.isNoise(words) ? .ignore(.filler) : .command
        }
        if Self.isApprovalLike(words, turnRunning: context.turnRunning) { return .ignore(.approvalLike) }
        if context.inConversation, Self.isAcknowledgement(words), !Self.greetsOnlySky(words) { return .ignore(.acknowledgement) }

        let base = analyse(transcript, words: words)
        var verdict = base.verdict
        // A statement that opens so ("ho cambiato idea, Marco non viene") drops the task only for a request.
        let dropsTask = (context.inConversation || context.turnRunning)
            && Self.taskDrop(transcript).map { Self.dropsTask($0, forRequest: base.verdict != .unsure) } == true
        // «Fammi uno schema mentre parlo» can only be for the live board; «fammi uno schema delle spese» may be said to someone else.
        if verdict != .command, BoardPhrases.opening(transcript) != nil {
            verdict = BoardPhrases.isUnmistakable(transcript) ? .command : .likelyCommand
        }
        // Nobody says «inizia a dettare» to somebody else, and the words to write after it go to no judge.
        if DictationPhrases.opening(transcript) != nil { verdict = .command }
        // «Tutto maiuscolo», «leggimelo»: they may be said to somebody else, but none of them is to be dropped unheard.
        if verdict != .command, SelectedTextPhrases.order(in: transcript) != nil { verdict = .likelyCommand }
        // «Quando batto le mani metti in pausa» opens as a remark does.
        if verdict != .command, !base.vocative, AlertPhrases.isForLater(transcript) || AlertPhrases.command(transcript) != nil { verdict = .likelyCommand }
        // «Volume al 30», «prossima canzone», «continua a scorrere»: without an order's verb, or said to people too.
        if verdict != .command, !base.vocative, grammar.isAboutSoundOrScroll(transcript) {
            verdict = context.inConversation && context.ownerSpeaking && !context.turnRunning ? .command : .likelyCommand
        }
        if context.inConversation {
            if base.certainInConversation || (context.ownerSpeaking && base.imperative && !base.weighty), !context.turnRunning { return .command }
            switch verdict {
            case .unsure where !base.vocative || dropsTask: verdict = .likelyCommand
            case .ignore(.tooShort) where base.question && !base.vocative: verdict = .likelyCommand
            case .ignore(.filler) where base.question && base.softOnly && !base.vocative: verdict = .likelyCommand
            case .ignore(.notARequest) where base.talk == .statement && !base.callsPerson && !base.long: verdict = .likelyCommand
            default: break
            }
        }
        if context.turnRunning {
            if base.stop || base.named { return .command }
            switch verdict {
            case .command: return .likelyCommand
            case .unsure where base.correction && !base.vocative: return .likelyCommand
            case .unsure where (base.question || base.talk == .smallTalk) && !base.callsPerson && !base.long: return .likelyCommand
            case .unsure where dropsTask, .ignore(.notARequest) where dropsTask: return .likelyCommand
            default: break
            }
        }
        // «Puoi cancellare tutto?», «puoi chiudere Safari?» may be asked of whoever is at the Mac: no more certain than «cancella tutto» and «chiudi Safari».
        if verdict == .command, !base.named, !base.stop, !OnlySkyName.isSaid(in: transcript), base.askedOfPeople
            || (context.inConversation ? base.deletes && grammar.match(transcript) != nil : base.deletes || Self.wouldBeMissed(base.order) || QuitRequest.isOrder(transcript)) { return .likelyCommand }
        return verdict
    }

    /// A clear order that nobody else in the room can be meant to carry out, on a known app or a thing only a Mac has, and that sends, buys
    /// and deletes nothing: what is `.command` in a conversation with OnlySky, for a session that must tell it from people talking.
    public func isOrderForAMac(_ transcript: String) -> Bool {
        let words = TextNormalizer.words(transcript)
        guard !words.isEmpty, !Self.isApprovalLike(words, turnRunning: true) else { return false }
        let sentence = analyse(transcript, words: words)
        return sentence.certainInConversation && !sentence.weighty && !sentence.vocative && !sentence.callsPerson
    }

    /// True if the whole utterance asks OnlySky to wait a moment ("aspetta", "un attimo", "wait", "hold on"), with
    /// optional politeness and OnlySky's name. Not a stop: the session may pause and keep listening, or ignore it.
    /// "Aspetta, prima chiudi la mail" is not a pause but a correction (`judge` with `turnRunning`).
    public func isPauseRequest(_ transcript: String) -> Bool {
        var core = InstantGrammar.stripFillers(TextNormalizer.words(transcript))[...]
        for lead in OpenMicTables.stopListeningLeading where core.starts(with: lead) {
            core = InstantGrammar.stripFillers(Array(core.dropFirst(lead.count)))[...]
        }
        let phrase = core.joined(separator: " ")
        return OpenMicTables.pausePhrases.contains(phrase) || OpenMicTables.pauseCommands.contains(phrase)
    }

    /// True if the sentence asks something to be answered rather than done, for a session that already knows it
    /// is addressed (typed, push-to-talk, or admitted by the filter). After greetings, politeness and OnlySky's
    /// name, it is a question that does not open with a request verb: it ends with "?" ("il file è stato
    /// salvato?", "dove sei?"), or it is a screen question or an opinion ask with or without "?" ("cosa c'è
    /// scritto qui", "secondo te è caro"). Requests phrased as questions stay requests ("puoi aprire la mail?",
    /// "mi cerchi il numero?"), and so do grammar commands, noise and lone answers.
    public func isQuestion(_ transcript: String) -> Bool {
        let words = TextNormalizer.words(transcript)
        guard !words.isEmpty, !Self.isNoise(words), !Self.isAnswerOnly(words), grammar.match(transcript) == nil else { return false }
        let raw = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = Self.stripRequestPrefixes(words[...])
        let rest = stripped.rest
        guard !rest.isEmpty, !Self.startsWithRequest(rest, clitic: stripped.clitic) else { return false }
        if raw.hasSuffix("?") || Self.screenQuestion(rest) != nil { return true }
        return Self.starts(rest, withAnyOf: OpenMicTables.opinionCues)
    }

    /// The verdict with no flag set, and what the flags need to know about the sentence.
    struct Analysis {
        var verdict: OpenMicVerdict
        /// The kind of talk, nil for a request, a general question, noise or a lone word.
        var talk: Talk?
        /// The words after greetings, politeness, OnlySky's name and lead-ins ("ma").
        var said: ArraySlice<String> = []
        /// Calls a person anywhere ("come stai, Marco?"); `vocative` only sees a name before the first comma.
        var callsPerson = false
        /// Longer than `longSentenceWords`.
        var long = false
        /// A stop word or a stop-listening phrase.
        var stop = false
        /// Starts with OnlySky's name and says something after it.
        var named = false
        /// Starts by calling someone else ("Marco, …").
        var vocative = false
        var question = false
        /// Nothing but soft words ("e poi", "quindi").
        var softOnly = false
        /// Opens like a correction or an addition ("no, l'altro", "anche…").
        var correction = false
        /// A clear order to a Mac, neither a question nor long (`isClearImperative`).
        var imperative = false
        /// `imperative`, with a verb that sends, buys, deletes or reaches somebody.
        var weighty = false
        /// It orders to delete something, politely or not.
        var deletes = false
        /// The words after good manners and lead-ins of every kind, from the order's verb.
        var order: ArraySlice<String> = []
        /// `isAskedOfPeople`, or about a call's microphone and camera.
        var askedOfPeople = false
        /// `imperative`, and surely for OnlySky (`isSurelyForOnlySky`): no judge while a conversation is open.
        var certainInConversation = false
        /// An English statement (`OpenMicEnglish.tells`): a listed verb in it is a request only where an order can stand.
        var told = false
        /// "Apri Spotify e metti un album" (`opensKnownAppFirst`).
        var opensAppFirst = false
    }

    func analyse(_ transcript: String, words: [String]) -> Analysis {
        if Self.isNoise(words) || Self.isAnswerOnly(words) { return Analysis(verdict: .ignore(.filler)) }
        if isStopListening(transcript) || grammar.isStop(transcript) { return Analysis(verdict: .command, stop: true) }
        // Only the plain commands: words around one ("ora apri un attimo Safari") say nothing about whom it is for.
        if grammar.isPlainCommand(transcript) { return Analysis(verdict: .command) }
        if OnlySkyName.isPresenceCheck(words) { return Analysis(verdict: .command, talk: .ask, named: true) }

        let raw = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let question = raw.hasSuffix("?")
        var core = words[...]
        // "Sì, apri la mail": an answer word before the request. Only the accented or punctuated "sì", since the
        // unaccented "si" is a pronoun ("si salva da solo").
        if core.first == "si", raw.lowercased().hasPrefix("sì") || raw.range(of: #"^(?i)si\s*[,.!;:]"#, options: .regularExpression) != nil {
            core = core.dropFirst()
        }
        core = OpenMicEnglish.withoutPausedLeads(core, raw: raw)
        let stripped = Self.stripRequestPrefixes(core)
        let rest = stripped.rest
        var result = Analysis(verdict: .unsure, question: question)
        result.vocative = Self.startsWithVocative(raw)
        result.correction = Self.starts(rest, withAnyOf: OpenMicTables.correctionOpeners) || OpenMicEnglish.corrects(rest)
        result.long = words.count > OpenMicTables.longSentenceWords
        let inner = Self.withoutLeadIns(stripped)
        result.said = inner.rest
        result.imperative = !question && !result.long && Self.isClearImperative(raw, core: core)
        let order = Self.stripRequestPrefixes(core, OpenMicTables.easedPrefixes).rest
        let isPolite = question || order.startIndex > words.startIndex, shares = Self.sharesScreen(order) || isPolite && Self.speaksOfSharing(order)
        result.weighty = result.imperative && (shares || order.contains(where: OpenMicTables.weightyVerbs.contains) || OpenMicEnglish.isWeighty(order))
        result.deletes = order.first.map { verb in OpenMicTables.deletionStems.contains(where: verb.hasPrefix) } ?? false
        result.order = order
        result.askedOfPeople = shares || Self.isAskedOfPeople(order) || (isPolite && Self.asksForSilence(order)) || CallPhrases.isOrder(transcript)
        result.certainInConversation = result.imperative && !result.askedOfPeople && (Self.isSurelyForOnlySky(raw, core: core) || grammar.opensKnownApp(transcript))
        result.opensAppFirst = result.imperative && opensKnownAppFirst(raw, core: core)
        result.told = !stripped.modal && OpenMicEnglish.tells(rest)
        let requested = result.imperative
            || (result.told ? OpenMicEnglish.asks(rest, raw: raw, within: words.count) : Self.hasRequestSign(stripped, core: core, within: words.count))
        let talk = Self.talk(rest: inner.rest, core: core, clitic: inner.clitic, question: question, requested: requested)
        result.callsPerson = Self.callsPerson(raw, rest: inner.rest, talk: talk)
        (result.verdict, result.talk) = Self.classify(
            raw: raw, words: words, core: core, stripped: stripped, said: inner.rest, talk: talk, requested: requested, sentence: result
        )
        result.named = stripped.named && !rest.isEmpty
        result.softOnly = rest.isEmpty && !stripped.greeted
        return result
    }

    /// The verdict, with no flag set, of a sentence that is not noise, a stop or a grammar command, and the talk it is
    /// (`talk`, or nil / `.other` where the verdict's rule says better).
    private static func classify(
        raw: String, words: [String], core: ArraySlice<String>, stripped: Stripped, said: ArraySlice<String>, talk: Talk?, requested: Bool,
        sentence: Analysis
    ) -> (OpenMicVerdict, Talk?) {
        let rest = stripped.rest
        let question = sentence.question
        let callsPerson = sentence.callsPerson
        if rest.isEmpty {
            guard stripped.greeted else { return (.ignore(.filler), nil) }
            // "Ciao ciao" ends a call, "Hello?" opens one.
            let phone = OpenMicTables.partingPhrases.contains(words.joined(separator: " ")) || (question && !stripped.named)
            return phone ? (.ignore(.notARequest), .other) : (.unsure, .greeting)
        }
        // "OnlySky, …": addressed by name, whatever follows (a question, a remark).
        if stripped.named { return (.command, talk) }
        if sentence.opensAppFirst { return (.command, talk) }
        if startsWithRequest(rest, clitic: stripped.clitic) {
            // Certain when it is clearly addressed to OnlySky: a polite ask, "mi", or a verb with an attached
            // first-person pronoun. Otherwise it could be meant for someone else in the room.
            if stripped.modal || stripped.polite || stripped.clitic || startsWithFirstPerson(rest) {
                return (isErrandAtHome(rest) ? .unsure : .command, talk)
            }
            return (question || sentence.long ? .unsure : .likelyCommand, talk)
        }
        // A verb or a soft word that people use with each other too: never certain here.
        if sentence.imperative { return (.likelyCommand, talk) }
        if let direct = screenQuestion(rest) { return (direct ? .command : .likelyCommand, nil) }
        if words.count == 1 {
            if OpenMicTables.oneWordRequests.contains(words[0]) { return (.unsure, nil) }
            return starts(rest, withAnyOf: OpenMicTables.conversationOpeners) ? (.ignore(.notARequest), .other) : (.ignore(.tooShort), nil)
        }
        if talk == .ask, !callsPerson, !sentence.long { return (.likelyCommand, talk) }

        // Conversation, conservatively: statements, phone talk and greetings to a person only with no request sign
        // anywhere; long sentences only with none in the first `requestWindow` tokens.
        if !requested {
            if talk == .smallTalk, !callsPerson, !sentence.long { return (.unsure, talk) }
            if starts(rest, withAnyOf: OpenMicTables.conversationOpeners) || starts(core, withAnyOf: OpenMicTables.conversationOpeners) {
                return (.ignore(.notARequest), talk == .statement ? talk : .other)
            }
            // "Ciao Marco": to a person. "Ciao, che ore sono?" is judged as the question it is.
            if stripped.greeted, callsPerson || !opensQuestion(said, question: question) {
                return (.ignore(.notARequest), talk ?? .other)
            }
            if !question, starts(rest, withAnyOf: OpenMicTables.statementOpeners) || starts(core, withAnyOf: OpenMicTables.statementOpeners) {
                return (.ignore(.notARequest), .statement)
            }
        }
        if sentence.long {
            let window = OpenMicTables.requestWindow
            let asked = sentence.told ? OpenMicEnglish.asks(rest, raw: raw, within: window) : hasRequestSign(stripped, core: core, within: window)
            if !asked { return (.ignore(.notARequest), requested ? nil : .other) }
        }
        if !sentence.vocative, isAssistantQuestion(rest, question: question) { return (.likelyCommand, talk) }
        // "Ma perché parli solo in italiano?"; "ma perché?" alone stays doubtful.
        if !callsPerson, said.count > 1, isAssistantQuestion(said, question: question) { return (.likelyCommand, talk) }
        return (.unsure, talk)
    }

    /// True if the whole utterance asks OnlySky to stop listening ("smetti di ascoltare", "spegni il
    /// microfono", "stop listening"), with optional politeness ("per favore", "ok", "please") and a trailing
    /// "per ora"/"adesso". A sentence that only contains such a phrase ("smetti di ascoltare quella musica")
    /// does not match.
    public func isStopListening(_ transcript: String) -> Bool {
        var core = InstantGrammar.stripFillers(TextNormalizer.words(transcript))[...]
        var changed = true
        while changed {
            changed = false
            for lead in OpenMicTables.stopListeningLeading where core.starts(with: lead) {
                core = core.dropFirst(lead.count)
                changed = true
            }
            for trail in OpenMicTables.stopListeningTrailing where core.count > trail.count && core.suffix(trail.count).elementsEqual(trail) {
                core = core.dropLast(trail.count)
                changed = true
            }
            let refilled = InstantGrammar.stripFillers(Array(core))
            if refilled.count != core.count {
                core = refilled[...]
                changed = true
            }
        }
        return OpenMicTables.stopListeningPhrases.contains(core.joined(separator: " "))
    }

    // MARK: - Helpers

    static func isNoise(_ words: [String]) -> Bool {
        if OpenMicTables.noisePhrases.contains(words.joined(separator: " ")) { return true }
        if starts(words[...], withAnyOf: OpenMicTables.noisePrefixes) { return true }
        return words.allSatisfy { OpenMicTables.interjections.contains($0) || OpenMicTables.thanks.contains($0) }
    }

    /// "sì", "conferma", "ok procedi", "no grazie", "OnlySky, sì", "go ahead": approvals and refusals, with
    /// interjections, thanks, politeness or OnlySky's name around them. "continua", "vai avanti", "annulla",
    /// "cancel" and the like count only while a turn runs; otherwise they are commands.
    /// Said while an approval panel is up, `transcript` only tells OnlySky to go on with what the panel shows («invia pure», «sì,
    /// mandalo», «procedi»): no approval, which is a click, and no other instruction either.
    public func onlyApproves(_ transcript: String) -> Bool {
        Self.consists(TextNormalizer.words(transcript), of: OpenMicTables.goAheadPhrases, anchors: { _ in false }, fillers: Self.isBackchannel)
    }

    static func isApprovalLike(_ words: [String], turnRunning: Bool) -> Bool {
        let phrases = turnRunning ? OpenMicTables.runningApprovalPhrases : OpenMicTables.approvalPhrases
        return consists(words, of: phrases, anchors: { _ in false }, fillers: isBackchannel)
    }

    /// "grazie", "ah", "capito", "ho capito, grazie", "got it": acknowledgements, interjections or thanks, with answer
    /// words or OnlySky's name around them.
    private static func isAcknowledgement(_ words: [String]) -> Bool {
        consists(words, of: OpenMicTables.acknowledgementPhrases, anchors: isBackchannel) { OpenMicTables.answerWords.contains($0) }
    }

    /// "Ehi OnlySky": a greeting with its name, not an interjection ("ehi") to let go.
    private static func greetsOnlySky(_ words: [String]) -> Bool {
        let stripped = stripRequestPrefixes(words[...])
        return stripped.greeted && stripped.named && stripped.rest.isEmpty
    }

    private static func isBackchannel(_ word: String) -> Bool {
        OpenMicTables.interjections.contains(word) || OpenMicTables.thanks.contains(word)
    }

    /// True if `words` are made only of `phrases` and `anchors` (at least one of them), `approvalExtras` and single
    /// words that pass `fillers`.
    private static func consists(_ words: [String], of phrases: [[String]], anchors: (String) -> Bool, fillers: (String) -> Bool) -> Bool {
        var rest = words[...]
        var found = false
        next: while let first = rest.first {
            for phrase in phrases where rest.starts(with: phrase) {
                rest = rest.dropFirst(phrase.count)
                found = true
                continue next
            }
            for phrase in OpenMicTables.approvalExtras where rest.starts(with: phrase) {
                rest = rest.dropFirst(phrase.count)
                continue next
            }
            if anchors(first) {
                found = true
            } else if !fillers(first) {
                return false
            }
            rest = rest.dropFirst()
        }
        return found
    }

    /// "sì", "no", "ok", "va bene", "ah ok", "no grazie": answer words, with interjections or thanks around them.
    private static func isAnswerOnly(_ words: [String]) -> Bool {
        words.contains(where: OpenMicTables.answerWords.contains) && words.allSatisfy {
            OpenMicTables.answerWords.contains($0) || OpenMicTables.interjections.contains($0) || OpenMicTables.thanks.contains($0)
        }
    }

    struct Stripped {
        var rest: ArraySlice<String>
        var modal = false
        var polite = false
        var named = false
        var greeted = false
        var clitic = false
    }

    /// The words are all there, as far as the transcript tells: it ends with a full stop, a question or an exclamation mark, and
    /// not on a word that leans on a next one ("apri Safari e", "cercami un volo per", "apri Safari e cerca"). It decides only how
    /// long a silence is waited for, never what is done.
    public func looksFinished(_ transcript: String) -> Bool {
        let raw = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.last.map(".!?".contains) == true && mayBeOver(raw)
    }

    /// At a pause, the words may be all there, with a mark at the end or without: only not after a word that leans on a next one, nor after
    /// a comma. For what costs nothing if they go on; how long a silence is waited for is `looksFinished`'s. `answers`: one word may be all of
    /// it («Sì», «Continua»).
    public func mayBeOver(_ transcript: String, answers: Bool = false) -> Bool {
        let raw = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let end = raw.last, !",;:…".contains(end), !raw.hasSuffix("..") else { return false }
        let words = TextNormalizer.words(raw)
        // "Apri pure quella pagina, allora": it closes a sentence as often as it opens one.
        guard words.count >= (answers ? 1 : 2), let last = words.last, last == "allora" || !OpenMicTables.leadsOn.contains(last) || Self.endsAccented(raw)
                || OpenMicEnglish.mayEnd(words, question: end == "?") else { return false }
        return words.count == 1 || !(OpenMicTables.imperativeForms.contains(last) && OpenMicTables.conjunctions.contains(words[words.count - 2]))
    }

    /// An order the speech model wrote with no mark at the end, as it often does with short ones, that already says on what to act:
    /// «prendi il secondo risultato», «cerca aurora boreale su YouTube». Not one still without its object («cerca su YouTube»), not one that
    /// writes, sends or makes something: what to write follows, with pauses in it. Only the shape counts: whom it is for is `judge`'s.
    public func soundsWhole(_ transcript: String) -> Bool {
        let raw = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let end = raw.last, end.isLetter || end.isNumber, !raw.contains(where: ",;:.?!…".contains) else { return false }
        let words = TextNormalizer.words(raw)
        guard OpenMicTables.wholeOrderWords.contains(words.count), let last = words.last,
              !OpenMicTables.leadsOn.contains(last) || OpenMicEnglish.mayEnd(words, question: false),
              !(OpenMicTables.imperativeForms.contains(last) && OpenMicTables.conjunctions.contains(words[words.count - 2])) else { return false }
        let stripped = Self.stripRequestPrefixes(words[...], OpenMicTables.easedPrefixes).rest
        guard let verb = stripped.first,
              Self.startsWithRequest(stripped, clitic: true) || OpenMicTables.imperativeForms.contains(verb) || OpenMicTables.roomVerbForms[verb] != nil
                || Self.startsWithRoomVerbRequest(stripped, raw: raw),
              !OpenMicTables.openEndedVerbs.contains(where: verb.hasPrefix) else { return false }
        let object = stripped.dropFirst().drop { OpenMicTables.hereWords.contains($0) }
        guard let first = object.first else { return false }
        if first == "a", OpenMicTables.englishVerbs.contains(verb) || OpenMicEnglish.objectVerbs.contains(verb) { return object.count > 1 }
        return !(OpenMicTables.connectors.contains(first) && !OpenMicTables.objectOpeners.contains(first) && object.count <= 2)
    }

    static func stripRequestPrefixes(
        _ words: ArraySlice<String>, _ prefixes: [(words: [String], kind: OpenMicTables.PrefixKind)] = OpenMicTables.requestPrefixes
    ) -> Stripped {
        var result = Stripped(rest: words)
        var changed = true
        while changed, !result.rest.isEmpty {
            changed = false
            // "Mi senti?" is not a request for "mi".
            if result.rest.starts(with: ["mi", "senti"]) { break }
            for prefix in prefixes where prefix.words.first == result.rest.first && result.rest.starts(with: prefix.words) {
                result.rest = result.rest.dropFirst(prefix.words.count)
                switch prefix.kind {
                case .soft: break
                case .modal: result.modal = true
                case .polite: result.polite = true
                case .named: result.named = true
                case .greeting: result.greeted = true
                case .clitic: result.clitic = true
                }
                changed = true
                break
            }
        }
        return result
    }

    static func startsWithRequest(_ words: ArraySlice<String>, clitic: Bool) -> Bool {
        guard let first = words.first else { return false }
        if OpenMicTables.verbForms.contains(first) { return !OpenMicEnglish.isNoOrder(words) }
        if clitic, OpenMicTables.secondPersonForms.contains(first) { return true }
        return starts(words, withAnyOf: OpenMicTables.verbPhrases) || OpenMicEnglish.startsWithOrder(words)
    }

    /// A polite ask, or a request sign within the first `limit` tokens, before or after the prefixes are dropped.
    private static func hasRequestSign(_ stripped: Stripped, core: ArraySlice<String>, within limit: Int) -> Bool {
        stripped.modal || hasRequestSign(Array(stripped.rest), clitic: stripped.clitic, within: limit)
            || hasRequestSign(Array(core), clitic: false, within: limit)
    }

    /// A request verb, verb phrase or request cue starting within the first `limit` tokens.
    static func hasRequestSign(_ words: [String], clitic: Bool, within limit: Int) -> Bool {
        for index in words.indices.prefix(limit) {
            let tail = words[index...]
            if startsWithRequest(tail, clitic: clitic) || starts(tail, withAnyOf: OpenMicTables.requestCues) { return true }
        }
        return false
    }

    private static func startsWithFirstPerson(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return false }
        if OpenMicTables.firstPersonForms.contains(first) || starts(words, withAnyOf: OpenMicTables.firstPersonPhrases) { return true }
        guard OpenMicTables.englishVerbs.contains(first), words.dropFirst().first == OpenMicTables.englishFirstPerson else { return false }
        // "Make me a coffee", as "fammi un caffè", is said to anyone.
        return first != "make"
    }

    /// For a short question about the screen: true if it is second-person or screen-directed ("cosa vedi?",
    /// "what's on screen?"), false if it only names something on screen ("dove sono i miei file?"); nil if it
    /// is not a screen question.
    static func screenQuestion(_ words: ArraySlice<String>) -> Bool? {
        guard words.count <= OpenMicTables.maxScreenQuestionWords else { return nil }
        if starts(words, withAnyOf: OpenMicEnglish.sayingOpeners) { return true }
        let said = OpenMicEnglish.seesScreen(words) ? Array(words) : words.filter { $0 != "see" }
        guard starts(words, withAnyOf: OpenMicTables.screenQuestionOpeners), said.contains(where: OpenMicTables.screenCues.contains) else { return nil }
        return said.contains(where: OpenMicTables.directScreenCues.contains)
    }

    /// A short question or an opinion ask for an assistant: it starts with an opinion cue ("secondo te", "sai
    /// chi", "do you know"), or it is a question of at most `maxAssistantQuestionWords` words that starts with an
    /// interrogative or a deictic ("che ore sono?", "questo è quello giusto?") and has nothing aimed at a person
    /// ("dove sei?") or telling the speaker's own story ("sai chi ho visto?").
    private static func isAssistantQuestion(_ words: ArraySlice<String>, question: Bool) -> Bool {
        if OpenMicEnglish.isInvitation(words) { return false }
        let english = OpenMicEnglish.opensQuestion(words)
        if starts(words, withAnyOf: OpenMicTables.opinionCues) {
            if english { return !words.contains(where: OpenMicEnglish.othersWords.contains) && !OpenMicEnglish.tellsOwnStory(words) }
            return !words.contains(where: OpenMicTables.personQuestionWords.contains)
        }
        guard question, words.count <= OpenMicTables.maxAssistantQuestionWords,
              starts(words, withAnyOf: OpenMicTables.questionOpeners) || starts(words, withAnyOf: OpenMicTables.deicticOpeners),
              !OpenMicTables.personQuestions.contains(words.joined(separator: " ")),
              !(english ? OpenMicEnglish.asksPerson(words) : words.contains(where: OpenMicTables.personQuestionWords.contains)) else { return false }
        return !words.indices.contains { index in starts(words[index...], withAnyOf: OpenMicTables.personQuestionPhrases) }
    }

    /// "Marco, hai visto…?", "Ciao Google, …": one word that is not a known lead word, before a comma at the start
    /// (after greetings and soft words).
    private static func startsWithVocative(_ raw: String) -> Bool {
        guard let comma = raw.firstIndex(of: ",") else { return false }
        let head = stripRequestPrefixes(TextNormalizer.words(String(raw[..<comma]))[...])
        guard !head.named, head.rest.count == 1, let word = head.rest.first else { return false }
        return !OpenMicTables.nonVocativeWords.contains(word)
    }

    static func starts(_ words: ArraySlice<String>, withAnyOf phrases: [[String]]) -> Bool {
        guard let word = words.first else { return false }
        return phrases.contains { $0.first == word && words.starts(with: $0) }
    }
}
