// OnlySkyCore — lasting preferences in English («remember I use Outlook for mail», «from now on answer in English», «forget what I told you
// about mail»): see `PreferencePhrases`.
//
// English says "remember" of the past as well («remember that time in Rome», «remember when…») and leaves "that" out («remember I use…»), so
// what follows must be about the speaker or how things are. What is to be done once, or at a time, is a request like any other.
import Foundation

enum EnglishPreferences {
    static func command(_ utterance: String) -> PreferenceCommand? {
        let all = TextNormalizer.words(utterance)
        let words = BoardPhrases.withoutCourtesy(all)
        guard !words.isEmpty, let start = all.indices.first(where: { all[$0...].starts(with: words) }) else { return nil }
        if recalls.contains(words) { return .recall }
        if forgetsAll.contains(words) { return .forgetAll }
        func written(_ front: Int, back: Int = 0) -> String? { PreferencePhrases.written(utterance, words: start + front..<start + words.count - back) }

        if let lead = lead(words, forgets) {
            let rest = words.dropFirst(lead)
            // «Forget that song», «forget that one, open Safari».
            let isOneThing = words[lead - 1] == "that" && (rest.count < 2 || afterThatOne.contains(rest.first ?? ""))
            return rest.isEmpty || isOneThing || !reported.isDisjoint(with: rest) ? nil : written(lead).map(PreferenceCommand.forget)
        }
        guard InstantGrammar().speakerMode(utterance) == nil else { return nil }
        let line: String?
        let rest: ArraySlice<String>
        var isForGood = true
        if let lead = lead(words, fromNowOn) {
            (line, rest) = (written(lead), words.dropFirst(lead))
            // «From now on we will meet on Mondays» tells; «you will answer in English» asks.
            guard rest.first == "you" || Set(["will", "ll", "won"]).isDisjoint(with: rest) else { return nil }
        } else if let lead = lead(words, inFuture) {
            (line, rest) = (written(lead), words.dropFirst(lead))
            // «In the future cars will fly».
            guard soundsLikeARule(rest) else { return nil }
        } else if let tail = tail(words, fromNowOn) {
            (line, rest) = (written(0, back: tail), words.dropLast(tail))
            guard let line, soundsLikeARule(rest) || rest.first == "i", !isDoneOnce(line, rest) else { return nil }
        } else {
            isForGood = false
            if let lead = lead(words, remembersThat) {
                (line, rest) = (written(lead), words.dropFirst(lead))
                guard let first = rest.first, !afterThatOne.contains(first) else { return nil }
            } else if let lead = lead(words, remembers), let first = words.dropFirst(lead).first, tells(first, words.dropFirst(lead)), passing.isDisjoint(with: words) {
                (line, rest) = (written(lead), words.dropFirst(lead))
            } else if let lead = lead(words, remembersTo) {
                (line, rest) = (written(lead), words.dropFirst(lead))
                guard isHabit(Array(rest)) else { return nil }
            } else if let lead = lead(words, remembersNotTo) {
                (line, rest) = (written(lead - 2), words.dropFirst(lead))
                guard ["use", "answer", "reply", "speak", "call"].contains(rest.first ?? ""), isHabit(Array(rest)) else { return nil }
            } else if let tail = tail(words, rememberIt) {
                (line, rest) = (written(0, back: tail), words.dropLast(tail))
                guard let first = rest.first, tells(first, rest) || ["for", "always", "never"].contains(first), !unfinished.contains(rest.last ?? "") else { return nil }
            } else {
                return nil
            }
        }
        guard let line, rest.count > 1, commanding.isDisjoint(with: rest), !isAtATime(Array(rest)) else { return nil }
        guard isForGood || (moments.isDisjoint(with: rest) && !isToDo(rest) && reported.isDisjoint(with: rest) && !asking.contains(rest.first ?? "")), !utterance.contains("?") || isAsked(all) else { return nil }
        return .remember(PreferencePhrases.capitalised(line))
    }

    static func isForWhatIsDone(_ utterance: String) -> Bool {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        return words.first != "remember" && words.first?.hasPrefix("memori") != true && (lead(words, remembersThat) ?? lead(words, remembers)) != nil
    }

    /// «Don't ask me before…», «without my approval», «approve everything yourself». A wrong yes only answers that the confirmations stay.
    static func dropsConfirmations(_ line: String) -> Bool {
        let words = TextNormalizer.words(line)
        guard !asksForThem(line) else { return false }
        if namesThem(words[...]), !denials.isDisjoint(with: words) { return true }
        let isGiven = words.contains { word in confirmations.contains(where: word.hasPrefix) || ["accept", "allow", "yes"].contains(word) }
        let text = " \(words.joined(separator: " ")) "
        return isGiven && !words.contains("ask") && !text.contains(" with me ") && byItself.contains { text.contains(" \($0) ") }
    }

    /// «Never send anything without asking me»: one sentence, with nothing denied but what comes before «without».
    static func asksForThem(_ line: String) -> Bool {
        let words = TextNormalizer.words(line)
        guard let without = words.firstIndex(of: "without"), let lead = lead(words, nevers), lead < without, !line.dropLast().contains(where: ",;.:!?".contains) else { return false }
        let between = words[lead..<without], after = words[(without + 1)...]
        return !namesThem(between) && namesThem(after) && denials.union(["and", "or", "but", "then", "just", "unless", "except"]).isDisjoint(with: between + after)
    }

    private static func namesThem(_ words: ArraySlice<String>) -> Bool {
        words.indices.contains { index in
            let word = words[index], next = index + 1 < words.endIndex ? words[index + 1] : nil
            switch word {
            case "ask", "asking", "check", "checking", "bother", "bothering": return next.map(afterAsk.contains) ?? true
            case "wait", "waiting": return next.map { ["for", "until", "on"].contains($0) } ?? true
            case "ok", "okay", "consent", "questions": return true
            default: return confirmations.contains(where: word.hasPrefix)
            }
        }
    }

    // MARK: - Pieces

    private static func lead(_ words: [String], _ leads: [[String]]) -> Int? { leads.first { words.starts(with: $0) }?.count }
    private static func tail(_ words: [String], _ tails: [[String]]) -> Int? { tails.first { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }?.count }

    /// «I use…», «my browser is…», «for mail I use…»; not «my password», «the meeting we had».
    private static func tells(_ first: String, _ words: ArraySlice<String>) -> Bool {
        if ["i", "we", "im", "ive"].contains(first) { return words.count > 2 }
        return ["my", "our"].contains(first) && words.count > 3 && words.dropFirst(2).contains { ["is", "are", "s", "goes", "go", "has", "uses", "runs", "lives", "stays"].contains($0) }
    }

    /// «Open links in Firefox», «always…», «whenever you…»: how something is to be done.
    private static func soundsLikeARule(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return false }
        return OpenMicTables.englishVerbs.contains(first) || ruleOpeners.contains(first)
    }

    private static func isHabit(_ words: [String]) -> Bool {
        guard let verb = words.first, words.count > 1, onceOnly.isDisjoint(with: words) else { return false }
        if words.contains("always") || words.contains("never") { return true }
        let next = words[1]
        switch verb {
        case "use": return !articles.contains(next) || words.contains("for")
        case "answer", "reply", "respond", "speak", "talk", "write": return ["in", "briefly", "shortly", "with"].contains(next) || (next == "to" && words.dropFirst(2).first == "me" && words.contains("in")) || (next == "me" && words.contains("in"))
        case "call": return next == "me" && (3...4).contains(words.count) && !notNames.contains(words[2])
        case "keep": return words.contains { ["short", "brief", "answers", "replies"].contains($0) }
        default: return false
        }
    }

    /// Something to write to somebody or in a place, not a way of doing things.
    private static func isDoneOnce(_ line: String, _ words: ArraySlice<String>) -> Bool {
        // «Answer in English», «reply briefly» say how; «reply that it's fine» says what.
        if Dictation.writesToSomeone(line) { return !["in", "with", "briefly", "shortly"].contains(words.dropFirst().first ?? "") }
        return ["add", "put", "write", "note", "jot"].contains(words.first ?? "") && words.dropFirst().contains { ["to", "into"].contains($0) }
    }

    private static func isToDo(_ words: ArraySlice<String>) -> Bool {
        if !toDo.isDisjoint(with: words) { return true }
        return zip(words, words.dropFirst()).contains { ["have", "need", "got", "ought", "supposed", "going", "want"].contains($0) && $1 == "to" }
    }

    /// «Could you remember that…?» asks for it.
    private static func isAsked(_ all: [String]) -> Bool { EnglishSpeech.asks.contains { all.starts(with: $0) } }

    /// «At eight», «in ten minutes», «every morning»; not «in two columns».
    private static func isAtATime(_ words: [String]) -> Bool {
        for (index, word) in words.enumerated() where index + 1 < words.count {
            let next = words[index + 1]
            let isNumber = EnglishTables.numbers[next] != nil || next.first?.isNumber == true
            if ["at", "by", "around", "until", "till"].contains(word), isNumber || ["noon", "midnight", "night", "lunch", "lunchtime", "half"].contains(next) { return true }
            if ["in", "within", "after"].contains(word), isNumber || ["a", "an", "half"].contains(next), words[(index + 1)...].contains(where: units.contains) { return true }
            if ["every", "each", "once"].contains(word), days.contains(next) || moments.contains(next) || isNumber || ["other", "a"].contains(next) { return true }
        }
        return !Set(words).isDisjoint(with: ["daily", "weekly", "hourly", "nightly", "monthly"])
    }

    // MARK: - Words

    private static let remembersThat = EnglishSpeech.phrases([
        "remember that", "keep in mind that", "bear in mind that", "don't forget that", "do not forget that", "never forget that", "memorize that", "memorise that", "remember this", "remember the following", "remember the fact that", "make sure you remember that",
    ])
    private static let remembers = EnglishSpeech.phrases(["remember", "keep in mind", "bear in mind", "don't forget", "do not forget", "never forget"])
    private static let remembersTo = EnglishSpeech.phrases(["remember to", "don't forget to", "do not forget to"])
    private static let remembersNotTo = EnglishSpeech.phrases(["remember not to"])
    private static let rememberIt = EnglishSpeech.phrases([
        "remember it", "remember that", "remember this", "don't forget it", "don't forget that", "keep that in mind", "keep it in mind", "keep this in mind", "bear that in mind", "bear it in mind", "remember that for next time", "make sure you remember that",
    ])
    private static let fromNowOn = EnglishSpeech.phrases([
        "from now on", "from now onwards", "from now onward", "from here on", "from here on out", "from here on in", "from this point on", "from this point onwards", "from this point forward", "from this moment on", "from today on", "from now on out", "henceforth",
    ])
    private static let inFuture = EnglishSpeech.phrases(["in the future", "in future", "going forward", "moving forward", "starting now", "starting today", "as of now", "as of today"])
    private static let ruleOpeners: Set<String> = [
        "always", "never", "don", "dont", "do", "when", "whenever", "every", "for", "use", "keep", "speak", "talk", "call", "prefer", "avoid", "default", "treat", "assume", "be", "stay", "let", "ask", "give", "turn", "leave", "only",
    ]
    /// After «remember that»: one thing of the past, not how things are.
    private static let afterThatOne: Set<String> = [
        "time", "day", "night", "one", "guy", "girl", "man", "woman", "song", "movie", "film", "place", "thing", "summer", "winter", "trip", "restaurant", "was", "and", "party", "game", "show", "video", "word", "name", "number", "too", "please",
        "moment", "feeling", "story", "joke", "conversation", "email", "file",
    ]
    private static let forgets = EnglishSpeech.phrases([
        "forget that", "forget the fact that", "stop remembering that", "don't remember that", "forget what I told you about", "forget what I said about", "forget what I've told you about", "forget what you know about", "forget everything I told you about",
        "forget everything about", "forget my preference for", "forget my preference about", "forget my preferences for", "forget my preferences about", "no longer remember that",
    ])
    private static let recalls = Set(EnglishSpeech.phrases(
        ["what do you remember about me", "what do you know about me", "what have you remembered about me", "what have you saved about me", "what did you save about me", "what you remember about me", "what you know about me", "tell me what you remember about me",
         "tell me what you know about me", "show me what you remember about me", "show me what you know about me", "what did I ask you to remember", "what did I tell you to remember", "what have I asked you to remember", "what have I told you to remember",
         "what are my preferences", "what's in my preferences", "which preferences do you remember", "what preferences do you remember", "what are the preferences you remember"]
            + EnglishSpeech.each(["read", "read me", "list", "tell me", "show me", "show", "read out", "read back"], ["my preferences", "all my preferences"])))
    private static let forgetsAll = Set(EnglishSpeech.phrases(
        ["forget everything", "forget everything about me", "forget all about me", "forget everything you know about me", "forget everything you remember about me", "forget what you know about me", "forget all you know about me", "forget everything I told you to remember",
         "forget everything I asked you to remember", "forget everything I've told you to remember", "forget everything I've told you", "forget everything I told you"]
            + EnglishSpeech.each(["forget", "delete", "clear", "erase", "wipe", "reset", "remove"], ["my preferences", "all my preferences", "all of my preferences"])))

    private static let commanding: Set<String> = ["listen", "listening", "obey", "obeying", "commands"]
    private static let reported: Set<String> = ["said", "told", "asked", "mentioned", "say", "tell", "talked", "spoke", "saying"]
    private static let asking: Set<String> = ["what", "who", "where", "how", "why", "which", "whose"]
    private static let toDo: Set<String> = ["must", "gotta", "appointment", "birthday", "meeting", "deadline", "dentist", "due", "should", "ll", "will"]
    /// Said without «that», of now: «remember we need milk», «remember I'm at the office».
    private static let passing: Set<String> = ["need", "coming", "going", "leaving", "arriving", "love", "out", "at", "here", "there", "late", "away", "back", "busy", "still"]
    private static let onceOnly: Set<String> = ["when", "if", "after", "before", "once", "later", "back", "now", "today", "tomorrow", "tonight", "soon", "asap", "until"]
    private static let articles: Set<String> = ["the", "a", "an", "this", "that", "these", "those", "it", "my", "your"]
    private static let notNames: Set<String> = ["back", "later", "again", "at", "on", "in", "about", "from", "with", "please", "first", "to", "for"]
    /// Before a last «remember that»: it goes on from them («I don't remember that»).
    private static let unfinished: Set<String> = [
        "t", "dont", "cant", "wont", "didnt", "not", "never", "to", "and", "do", "did", "does", "will", "ll", "can", "could", "would", "should", "still", "even", "always", "only", "just", "also", "hardly", "barely", "vaguely", "clearly", "you", "i", "we",
    ]
    private static let units: Set<String> = ["second", "seconds", "minute", "minutes", "hour", "hours", "day", "days", "week", "weeks", "month", "months", "while", "bit"]
    private static let days: Set<String> = ["day", "morning", "afternoon", "evening", "night", "hour", "week", "month", "year", "weekday", "weekend", "minute"]
    private static let moments: Set<String> = [
        "today", "tomorrow", "tonight", "yesterday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mondays", "tuesdays", "wednesdays", "thursdays", "fridays", "saturdays", "sundays",
    ]
    private static let confirmations = ["confirm", "permission", "approv", "authoriz", "authoris"]
    private static let afterAsk: Set<String> = ["me", "for", "first", "before", "again", "anymore", "anything", "every", "if", "permission", "with", "to", "any", "whether", "questions", "each"]
    private static let denials: Set<String> = ["no", "not", "never", "don", "dont", "doesn", "without", "skip", "stop", "avoid", "remove", "disable", "drop", "quit", "needn", "zero", "off", "bypass", "wont", "doesnt", "neednt", "cancel", "ignore"]
    private static let nevers = EnglishSpeech.phrases(["never", "don't", "do not", "don't ever", "you must never", "you should never"])
    /// With a word of approval: it would give it itself, or have it once and for all.
    private static let byItself = [
        "yourself", "by yourself", "on your own", "on my behalf", "for me", "in advance", "automatically", "auto", "everything", "by default", "my permission to", "my permission for", "my approval to", "my approval for", "my authorization to", "assume", "say yes", "always yes", "all of them", "all the",
        "rid of", "enough with", "leave out", "my voice", "by voice",
    ]
}
