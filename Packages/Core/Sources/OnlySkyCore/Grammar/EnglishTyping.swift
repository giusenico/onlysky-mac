// OnlySkyCore — "type hello", "write see you soon": what to write is said there, as it is.
//
// "Type" is also a noun ("type 2 diabetes") and "write" mostly asks to compose ("write unit tests"). So "type" takes any text but what
// only describes one ("my password", "what I say"), and "write" only a text that starts the way people talk or greet, or that has a verb of its own
// ("the meeting is at nine").
import Foundation

enum EnglishTyping {
    static let verbs: Set<String> = ["type", "write"]

    /// The text `tokens` asks to write, as spoken; nil if it is no text, or more than typing is asked. The first word is the verb.
    static func text(_ tokens: UtteranceTokens, from verb: Int = 0) -> String? {
        let isWrite = tokens.words[verb].text == "write"
        var text = tokens.originalText(afterWord: verb).trimmingCharacters(in: .whitespacesAndNewlines)
        var isQuoted = trimMarks(&text)
        for lead in leads where !isQuoted {
            guard let rest = text.range(of: lead.pattern, options: [.regularExpression, .caseInsensitive, .anchored]) else { continue }
            let after = String(text[rest.upperBound...])
            if lead.needsMark, after.first(where: { !$0.isWhitespace }).map({ ":,".contains($0) }) != true { continue }
            // "Type in Italian", "type in the box": where or how, not what.
            if lead.isParticle, TextNormalizer.words(after).first.map(placeStarts.contains) ?? true { return nil }
            text = after.trimmingCharacters(in: .whitespacesAndNewlines)
            isQuoted = trimMarks(&text) && lead.needsMark
            break
        }
        let words = TextNormalizer.words(text)
        guard let first = words.first, text.count <= InstantGrammar.maxTypedLength else { return nil }
        if isQuoted { return chains(text, words) ? nil : text }
        guard !chains(text, words), !endsWithPlace(words), !endsWithLook(words), !namesText(words) else { return nil }
        // "Write back soon" asks for a reply.
        if sayings.contains(words.joined(separator: " ")) || OpenMicFilter.starts(words[...], withAnyOf: sayingStarts), !isWrite || !["about", "back", "up", "to"].contains(first) && !isForSomeone(text) { return text }
        if isWrite {
            guard OpenMicFilter.starts(words[...], withAnyOf: talkStarts) || isSentence(words), composed.isDisjoint(with: words.prefix(6)), !isForSomeone(text) else { return nil }
            return text
        }
        let joined = words.joined(separator: " ")
        if refusedWhole.contains(joined) || refusedFirst.contains(first) && !isSentence(words) { return nil }
        // "The text I wrote"; "the text is too long" is one.
        if let start = refusedStarts.first(where: { words.starts(with: $0) }), ["what", "whatever", "everything", "exactly", "all", "as", "while", "it"].contains(first) || !words.dropFirst(start.count).prefix(1).contains(where: verbsOfIts.contains) { return nil }
        // "Type 2 diabetes", "type A personality"; "type we are late" is a text.
        if words.count > 1, first.count <= 2 && !["we", "he", "it"].contains(first) || EnglishTables.numbers[first] != nil, kinds.contains(words[1]) { return nil }
        // "Type my email address": it names a text. "Type the quick brown fox" is one.
        if ["my", "your", "his", "her", "our", "their", "the"].contains(first), words.count <= 3, !isSentence(words) { return nil }
        return text
    }

    /// It has a verb of its own near the start: "something came up", "my phone died", "are you there". "Something I like", "that I'm late" only tell of one.
    private static func isSentence(_ words: [String]) -> Bool {
        guard words.count > 1 else { return false }
        switch words[0] {
        case "is", "are", "was", "were", "can", "could", "do", "did", "will", "have": return words.count > 2 && subjects.contains(words[1])
        case "what", "where", "when", "why", "who":
            let verb = words[0] == "what" && words[1] == "time" ? 2 : 1
            guard words.count > verb + 1, asking.contains(words[verb]), subjects.contains(words[verb + 1]) else { return false }
            // "What is the capital of France" may well want the answer.
            return !(verb == 1 && ["what", "who"].contains(words[0]) && ["the", "my", "your"].contains(words[2]))
        case "this", "that", "there", "something", "anything", "everything", "nothing", "everyone", "nobody": return verbsOfIts.contains(words[1])
        case "he", "she", "they", "it": return words[1...].prefix(2).contains(where: verbsOfIts.contains)
        case "my", "your", "our", "his", "her", "their", "the":
            guard let verb = words.indices.dropFirst(2).first(where: { verbsOfIts.contains(words[$0]) }), verb <= 3 else { return false }
            // "My last will and testament".
            if words[verb] == "will", ["and", "of", "for", nil].contains(words.dropFirst(verb + 1).first) { return false }
            return words[1..<verb].allSatisfy { !["that", "which", "who", "of", "for", "about", "to", "i", "you", "we", "he", "she", "they"].contains($0) }
        default: return false
        }
    }
    /// "The message to Marta dinner starts at eight": what to write comes after the name of it. "The email is late" is a text.
    private static func namesText(_ words: [String]) -> Bool {
        guard words.count > 2, ["my", "your", "our", "his", "her", "their", "the", "this", "that", "a", "an"].contains(words[0]) else { return false }
        return ["message", "email", "mail", "note", "letter", "reply", "reminder", "sms"].contains(words[1]) && !verbsOfIts.contains(words[2])
    }
    private static let subjects: Set<String> = ["you", "it", "he", "she", "they", "we", "i", "this", "that", "there", "the", "my", "your", "everyone", "everything", "anyone", "anybody"]
    private static let asking: Set<String> = ["is", "are", "was", "were", "do", "does", "did", "can", "could", "will", "should", "have", "has", "s"]
    private static let verbsOfIts: Set<String> = [
        "is", "are", "was", "were", "has", "had", "will", "would", "can", "could", "should", "might", "must", "isn", "aren", "wasn", "didn", "doesn", "don", "won", "s", "re", "ll", "goes", "comes", "came", "went", "happened", "happens", "works", "worked",
        "looks", "seems", "sounds", "feels", "wants", "starts", "started", "ended", "died", "broke", "landed", "arrived", "failed", "crashed", "left",
    ]
    private static let sayings: Set<String> = ["to be continued", "back soon", "up to you", "about time", "about to leave", "me too", "me neither", "my bad", "my pleasure", "the same to you", "the same here"]
    private static let sayingStarts = EnglishSpeech.phrases(["of course", "to be honest", "to be fair", "back in a", "back in five", "back in ten", "better late than never", "better luck next time", "better safe than sorry"])

    /// "Hello in French", "the title in red"; "we are in red" is a text.
    private static func endsWithLook(_ words: [String]) -> Bool {
        guard words.count > 2, words[words.count - 2] == "in", languages.contains(words[words.count - 1]) else { return false }
        return !["is", "are", "am", "was", "were", "m", "re", "s", "written", "speak", "talk"].contains(words[words.count - 3])
    }

    /// "Write thank you to Anna": a message to send, not only words.
    private static func isForSomeone(_ text: String) -> Bool {
        let tokens = InstantGrammar.trimTrailingPunctuation(text.split(whereSeparator: \.isWhitespace).map(String.init))
        guard tokens.count > 2, tokens[tokens.count - 2] == "to", let last = tokens.last else { return false }
        return last.first?.isUppercase == true || OpenMicTables.givenNames.contains(TextNormalizer.normalize(last)) || ["him", "her", "them", "everyone"].contains(last)
    }

    /// "Type good morning in French": to be translated first.
    private static let languages: Set<String> = [
        "italian", "english", "french", "german", "spanish", "portuguese", "japanese", "chinese", "russian", "arabic", "dutch", "polish", "greek", "turkish", "korean", "hindi", "latin", "python", "swift", "javascript", "java", "rust",
        "bold", "italics", "italic", "caps", "capitals", "uppercase", "lowercase", "red", "blue", "green",
    ]

    /// A colon right after the verb: what follows is the text, whatever it is.
    private static func trimMarks(_ text: inout String) -> Bool {
        var colon = false
        while let first = text.unicodeScalars.first, ":;,.-–—".unicodeScalars.contains(first) {
            colon = colon || first == ":"
            text.unicodeScalars.removeFirst()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return colon
    }

    private struct Lead {
        let pattern: String
        var needsMark = false
        var isParticle = false
    }
    private static let leads = [
        Lead(pattern: #"(in |out )?(the following|this|the words?|exactly this)( text| words?| message| sentence)?\b"#, needsMark: true),
        Lead(pattern: #"in\b"#, isParticle: true),
        Lead(pattern: #"out\b"#, isParticle: true),
    ]
    private static let placeStarts: Set<String> = [
        "the", "this", "that", "my", "your", "here", "there", "a", "an", "it", "all", "italian", "english", "french", "german", "spanish", "bold", "italics", "italic", "caps", "capital", "capitals", "uppercase", "lowercase",
        "loud", "full", "of", "to", "each", "every", "which", "what", "one", "terminal", "notes", "word", "safari", "chrome", "slack", "mail",
    ]

    private static let refusedFirst: Set<String> = [
        "to", "of", "is", "was", "are", "me", "him", "them", "us", "up", "about", "down", "back", "into", "faster", "slower", "quickly", "slowly", "correctly", "carefully", "properly", "better", "again", "something", "anything", "some",
        "whatever", "error", "errors", "system", "systems", "safety", "checker", "checking", "casting", "foundry", "inference", "theory", "setting", "design",
    ]
    private static let refusedWhole: Set<String> = [
        "it", "this", "that", "these", "those", "them", "it here", "this here", "that here", "it in", "it out", "it up", "it again", "it for me", "it there", "it now", "this for me", "that for me", "this again", "that again", "it down",
        "today s date", "todays date", "tomorrow s date", "the date and time", "the time and date", "everything", "all of it", "it all",
        "a comma", "a period", "a full stop", "a colon", "a semicolon", "a question mark", "an exclamation mark", "an exclamation point", "a dash", "a hyphen", "a space", "an at sign", "comma", "period", "full stop", "question mark", "exclamation mark",
    ]
    private static let refusedStarts = EnglishSpeech.phrases([
        "it in", "it into", "it on", "it as", "it out", "it exactly", "this in", "this into", "this on", "this out", "that in", "that into", "that on", "that out", "this word", "this sentence", "this text", "what I", "what I'm", "what I've",
        "what you", "what we", "what he", "what she", "what they", "what's on", "whatever I", "everything I", "exactly what", "all I", "as I", "while I", "the same", "the text", "the word", "the words", "the following",
        "the name of", "the address of", "the title of", "your name", "your email", "your password", "your address", "my password in", "my name in", "my email in", "my email address in",
        "an email", "an e-mail", "a message", "a reply", "a letter", "a note", "a post", "a comment", "a tweet", "a text", "a response", "a summary", "a paragraph", "a sentence", "a poem", "a story", "a report", "a list", "a word",
        "an answer", "an essay", "an article", "a new", "a short", "a quick", "a long", "a nice", "a funny",
    ])
    /// After a number or a letter: a kind of something, not a text.
    private static let kinds: Set<String> = ["diabetes", "diabetic", "error", "errors", "personality", "personalities", "blood", "fun", "hypervisor", "civilization", "civilisation", "is", "was", "are", "hypersensitivity", "collagen"]

    /// How a text to write as it is starts after "write".
    private static let talkStarts = EnglishSpeech.phrases([
        "hello", "hi", "hey", "dear", "good morning", "good afternoon", "good evening", "good night", "thanks", "thank you", "many thanks", "see you", "yes", "ok", "okay", "sorry", "I", "I'm", "I'll", "I've", "I'd", "we", "we're", "we'll", "we've",
        "you're", "it's", "that's", "there's", "happy", "merry christmas", "congratulations", "congrats", "sounds good", "let me know", "let's", "how are you", "welcome", "best regards", "kind regards", "regards", "to whom it may concern",
        "where are you", "on my way", "talk soon", "talk to you", "good luck", "no problem", "of course", "looking forward",
    ])
    /// With one of these it is a kind of text to compose ("write thank you notes").
    private static let composed: Set<String> = [
        "note", "notes", "letter", "letters", "email", "emails", "message", "messages", "card", "cards", "speech", "poem", "post", "reply", "response", "essay", "template", "text",
    ]

    /// "Type hello and hit send", "type hello, then press return": a second order.
    private static func chains(_ text: String, _ words: [String]) -> Bool {
        for index in words.indices.dropLast() where ["and", "then"].contains(words[index]) {
            if GrammarTables.typeChainFollowers.contains(words[index + 1]) || followers.contains(words[index + 1]) { return true }
        }
        return text.split(whereSeparator: { ",;:.!?".contains($0) }).dropFirst().contains { clause in
            TextNormalizer.words(String(clause)).first.map(GrammarTables.typeChainFollowers.contains) ?? false
        }
    }
    private static let followers: Set<String> = ["put", "run", "email", "post", "attach", "undo", "switch", "translate", "highlight", "make"]

    /// "Type shoes in the search bar": the text is only a part of it, and a model has to find the place.
    private static func endsWithPlace(_ words: [String]) -> Bool {
        // "Type best regards at the bottom"
        if (4...8).contains(words.count), words[words.count - 3] == "at", words[words.count - 2] == "the", ["bottom", "top", "end", "beginning", "start"].contains(words[words.count - 1]) { return true }
        guard let noun = words.last, placeNouns.contains(noun), let start = words.lastIndex(where: { ["in", "into", "on"].contains($0) }), start > 0 else { return false }
        guard words.count - start <= 6, words[(start + 1)...].first.map({ ["the", "this", "that", "my", "a"].contains($0) }) == true else { return false }
        // "It's all in the document", "I put it in the chat", "see you in the chat": where something is, not where to write.
        let before = words[..<start].reversed().first { !["all", "it", "them", "you", "already", "everything", "also", "still"].contains($0) }
        return !(before.map { ["is", "are", "s", "re", "m", "was", "were", "put", "left", "posted", "wrote", "shared", "found", "see", "look"].contains($0) } ?? false)
    }
    private static let placeNouns: Set<String> = [
        "bar", "box", "field", "form", "cell", "document", "doc", "chat", "window", "tab", "page", "note", "app", "body", "subject", "line", "title", "browser", "terminal", "editor", "comment", "comments", "search", "textbox", "column", "row",
    ]
}
