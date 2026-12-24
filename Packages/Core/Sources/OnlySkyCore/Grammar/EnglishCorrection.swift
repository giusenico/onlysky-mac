// OnlySkyCore — corrections in English of what waits for a confirmation: "actually, make it Monday", "not to him, to Anna", "yes, but
// take out the last line" (see `Correction`).
//
// A confirmation withdrawn for nothing is only asked again; one left standing may send the wrong words. In doubt it is withdrawn, but
// never by a yes, a bare "no", a question, a remark or an order about something else.
import Foundation

enum EnglishCorrection {
    static func isMeant(_ utterance: String) -> Bool {
        var rest = TextNormalizer.words(utterance)[...]
        // "Yes, but remove…", "looks good, just change…": only what follows counts.
        if let agreed = agreements.first(where: { rest.starts(with: $0) }) {
            rest = rest.dropFirst(agreed.count)
            while let more = agreements.first(where: { rest.starts(with: $0) }) { rest = rest.dropFirst(more.count) }
            guard let but = rest.first, ["but", "just", "only", "except"].contains(but) else { return false }
            rest = rest.dropFirst()
        }
        var isRefused = false
        while true {
            if let refusal = refusals.first(where: { rest.starts(with: $0) }) {
                (isRefused, rest) = (true, rest.dropFirst(refusal.count))
            } else if let lead = leads.first(where: { rest.starts(with: $0) }) {
                rest = rest.dropFirst(lead.count)
            } else {
                break
            }
        }
        let words = EnglishSpeech.withoutCourtesy(Array(rest))[...]
        guard let first = words.first, elsewhere.isDisjoint(with: words), !others.contains(first) else { return false }
        if changes(words, isRefused: isRefused) { return true }
        guard !utterance.contains("?"), !questions.contains(first), remarks.isDisjoint(with: words), Correction.remarks.isDisjoint(with: words) else { return false }
        if words.count > 1, words.last == "instead" || instead(words) { return true }
        if shouldBe.contains(where: { words.starts(with: $0) }) || tooMuch(words) { return true }
        // "Not to him, to Anna", "not tomorrow but Monday", "it's Anna, not Hannah".
        if first == "not", words.count > 2, !notRemarks.contains(words[words.index(after: words.startIndex)]) { return words.contains("but") || utterance.contains(",") }
        if words.starts(with: ["it", "s"]) || words.starts(with: ["its"]) { return utterance.contains(",") && words.contains("not") }
        guard isRefused, !["i", "he", "she", "we", "they", "you", "it", "that"].contains(first) || changing.contains(where: { verb in words.dropFirst().contains(verb) }) else { return false }
        // "I meant the other Sam".
        return points(first) || first == "the" || words.dropFirst().contains(where: changing.contains)
    }

    private static func changes(_ words: ArraySlice<String>, isRefused: Bool) -> Bool {
        var words = words
        while let first = words.first, ["a", "bit", "little", "much", "slightly", "even"].contains(first) { words = words.dropFirst() }
        guard let verb = words.first else { return false }
        let after = words.dropFirst()
        if comparatives.contains(verb), after.count <= 3 { return true }
        if verb == "more" || verb == "less" { return (1...4).contains(after.count) }
        if banned.contains(where: { words.starts(with: $0) }) { return true }
        if particleVerbs.contains(where: { words.starts(with: $0) }) { return true }
        if verb == "make" || verb == "keep" {
            guard let object = after.first, ["it", "that", "this", "them", "the"].contains(object), after.count > 1 else { return false }
            return notForText.isDisjoint(with: after)
        }
        if changing.contains(verb) { return !after.isEmpty }
        if deleting.contains(verb) { return isRefused && !after.isEmpty || !textParts.isDisjoint(with: after) }
        if verb == "switch" || verb == "swap" { return after.count > 2 && after.first != "to" && after.contains { ["to", "with", "for", "and"].contains($0) } }
        if verb == "send" { return after.count > 1 && (isRefused || after.last == "instead") && after.contains { $0 == "to" || times.contains($0) || $0 == "at" } }
        guard writing.contains(verb), let object = after.first else { return false }
        // "Tell me a joke", "say something", "text Sam that…": another request.
        if verb == "tell" { return ["him", "her", "them"].contains(object) || (isRefused && object != "me") }
        return isRefused || !named.contains(verb) || !Dictation.writesToSomeone(words.joined(separator: " "))
    }

    private static func instead(_ words: ArraySlice<String>) -> Bool {
        words.indices.contains { words[$0...].starts(with: ["instead", "of"]) || words[$0...].starts(with: ["rather", "than"]) }
    }

    /// "It's too formal", "that sounds too cold".
    private static func tooMuch(_ words: ArraySlice<String>) -> Bool {
        guard let too = words.firstIndex(of: "too"), words.distance(from: words.startIndex, to: too) <= 4, words.index(after: too) < words.endIndex else { return false }
        return qualities.contains(words[words.index(after: too)])
    }

    private static func points(_ word: String) -> Bool {
        times.contains(word) || EnglishTables.numbers[word] != nil || word.allSatisfy(\.isNumber) || ["to", "at", "for", "on", "with", "from", "by", "in", "next", "around", "before", "after"].contains(word)
    }

    // MARK: - Words

    private static let agreements = EnglishSpeech.phrases([
        "yes", "yeah", "yep", "yup", "sure", "ok", "okay", "alright", "all right", "perfect", "great", "good", "fine", "looks good", "looks great", "looks fine", "it looks good", "sounds good", "that's fine", "that's good", "all good", "it's good", "it's fine",
        "almost", "nice", "cool", "right", "send it",
    ])
    private static let refusals = EnglishSpeech.phrases([
        "no", "nope", "nah", "actually", "not quite", "not like that", "I mean", "I meant", "I said", "I meant to say", "that's wrong", "that's not right", "wrong", "scratch that", "on second thought",
    ])
    private static let leads = EnglishSpeech.phrases([
        "wait", "wait a second", "wait a minute", "wait a sec", "hold on", "hold on a second", "hang on", "sorry", "but", "um", "uh", "hmm", "oh", "oops", "so", "well", "and", "one second", "one moment", "just a second", "hey", "also", "instead", "maybe",
    ])
    /// Exact words: "address" is not "add".
    private static let changing: Set<String> = [
        "change", "replace", "fix", "correct", "remove", "add", "rewrite", "reword", "rephrase", "shorten", "lengthen", "simplify", "translate", "edit", "modify", "adjust", "tweak", "include", "mention", "spell", "capitalize", "capitalise", "sign",
    ]
    private static let deleting: Set<String> = ["delete", "erase", "cut", "drop", "lose", "scratch", "omit", "skip"]
    private static let particleVerbs = EnglishSpeech.phrases(["take out", "take off", "leave out", "cross out", "put in", "get rid of", "take the last", "take that word out", "start over"])
    /// "Don't say tomorrow".
    private static let banned = EnglishSpeech.phrases(EnglishSpeech.each(["don't", "do not"], ["say", "write", "mention", "include", "use", "put", "add", "call him", "call her", "sign"]))
    private static let named: Set<String> = ["write", "reply", "text", "type"]
    private static let writing: Set<String> = ["write", "reply", "type", "say", "put", "use", "tell", "text"]
    private static let comparatives: Set<String> = [
        "shorter", "longer", "simpler", "friendlier", "nicer", "politer", "warmer", "briefer", "softer", "kinder", "clearer", "colder", "stronger", "gentler", "firmer", "funnier", "happier",
    ]
    private static let qualities: Set<String> = [
        "long", "short", "formal", "informal", "casual", "cold", "harsh", "rude", "friendly", "direct", "vague", "strong", "soft", "serious", "wordy", "stiff", "blunt", "polite", "many", "generic", "enthusiastic", "aggressive",
    ]
    private static let shouldBe = EnglishSpeech.phrases([
        "it should", "that should", "this should", "should be", "should say", "it's supposed to", "it needs to", "the name should", "the name is", "his name is", "her name is", "the date is", "the date should", "the time should", "it's spelled", "it's spelt",
        "it has to say", "it has to be", "it must say",
    ])
    private static let textParts: Set<String> = [
        "word", "words", "line", "lines", "sentence", "sentences", "paragraph", "paragraphs", "comma", "commas", "period", "dot", "name", "emoji", "emojis", "smiley", "greeting", "signature", "part", "text", "beginning", "ending", "subject", "mark", "marks",
    ]
    private static let times: Set<String> = [
        "today", "tomorrow", "tonight", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "noon", "midnight", "morning", "afternoon", "evening", "january", "february", "march", "april", "june", "july", "august",
        "september", "october", "november", "december",
    ]
    /// "Make it louder": not the text that waits.
    private static let notForText: Set<String> = ["louder", "quieter", "bigger", "smaller", "larger", "brighter", "darker", "faster", "slower", "full", "fullscreen", "stop", "work", "go", "default", "simple", "quick", "happen", "up"]
    private static let elsewhere: Set<String> = [
        "music", "song", "songs", "track", "playlist", "video", "movie", "volume", "brightness", "app", "window", "windows", "tab", "tabs", "page", "site", "website", "browser", "reminder", "event", "calendar", "timer", "alarm", "screen", "channel", "wallpaper",
        "spotify", "youtube", "safari", "chrome", "wifi", "bluetooth", "zoom", "radio", "tv", "lights", "light",
    ]
    /// Orders about something else, whatever "instead" follows.
    private static let others: Set<String> = [
        "open", "close", "play", "pause", "go", "search", "find", "show", "launch", "start", "scroll", "click", "press", "turn", "google", "look", "read", "stop", "let", "call", "do", "confirm", "approve", "proceed", "continue",
    ]
    private static let questions: Set<String> = ["what", "who", "when", "why", "how", "where", "which", "whose", "is", "are", "did", "does", "can", "could", "should", "will"]
    /// Said about it, or to somebody else.
    private static let remarks: Set<String> = [
        "ok", "okay", "fine", "good", "great", "right", "perfect", "nothing", "thanks", "thank", "think", "thought", "believe", "was", "were", "talking", "guess", "know", "already", "sure", "didn", "don", "did", "have", "haven", "problem", "worries", "honest",
    ]
    private static let notRemarks: Set<String> = ["now", "yet", "sure", "bad", "really", "at", "a", "you", "me", "necessarily", "today"]
}
