// OnlySkyKit — the English side of `Conversation`: what English says with several words (a verb and its pronoun, «I'd like you to…», «take a
// look») where Italian has one. The single words stand beside the Italian ones in `Conversation`'s tables. Both languages are always
// understood, whichever the interface is in; a word that means something else in Italian counts only inside an English phrase.
import Foundation
import OnlySkyCore

enum EnglishPhrases {
    /// Words before what is asked, that Italian says with one («vorrei», «voglio»), normalized.
    private static let preambles: [[String]] = [
        ["i", "d", "like", "you", "to"], ["i", "would", "like", "you", "to"], ["i", "want", "you", "to"], ["i", "need", "you", "to"],
        ["i", "d", "like", "to"], ["i", "would", "like", "to"], ["i", "want", "to"], ["i", "need", "to"], ["go", "ahead", "and"], ["let", "s"],
        ["would", "you"], ["will", "you"],
    ]

    /// `words` without what only leads to the request.
    static func withoutPreamble(_ words: ArraySlice<String>) -> ArraySlice<String> {
        preambles.first { words.starts(with: $0) }.map { words.dropFirst($0.count) } ?? words
    }

    /// «Have a look at…», «take a quick look at…»: from «look».
    static func look(_ words: ArraySlice<String>) -> ArraySlice<String> {
        guard let verb = words.first, ["have", "take"].contains(verb), let at = words.prefix(4).firstIndex(of: "look") else { return words }
        return words[at...]
    }

    /// «Find out who…», «figure out if…».
    static func findsOut(_ words: [String], at index: Int) -> Bool {
        words[index] == "out" && index > 0 && ["find", "figure", "work"].contains(words[index - 1])
    }

    // MARK: - Shown

    /// Pointing, marking and keeping on the screen, `after` its `verb`.
    static func asksToBeShown(_ verb: String, _ after: ArraySlice<String>) -> Bool {
        guard let next = after.first else { return false }
        switch verb {
        case "guide", "walk": return next == "me"
        case "point": return ["out", "to", "at", "me"].contains(next)
        case "circle", "underline", "highlight": return true
        case "teach": return next == "me" && after.dropFirst().first.map(["to", "how", "where"].contains) ?? false
        // «Let me see how…», as «fammi vedere come…».
        case "let": return after.starts(with: ["me", "see"]) && after.dropFirst(2).first.map(["how", "where"].contains) ?? false
        case "put", "draw":
            let named = after.prefix(4)
            return named.contains { ["arrow", "arrows", "circle", "circles"].contains($0) } || verb == "draw" && named.contains("box")
        case "keep": return after.prefix(5).contains("score")
        default: return false
        }
    }

    // MARK: - Said before

    private static let handling: Set<String> = [
        "open", "reopen", "close", "send", "forward", "save", "delete", "erase", "copy", "move", "rename", "download", "share", "print", "take", "remove",
        "put", "edit", "change", "add", "fix", "correct", "repeat", "redo", "undo", "show", "attach", "write", "type", "search", "select", "use", "paste", "cut",
    ]

    /// An order about something named before: «open it», «send them to Marta», «save that», «open that one».
    static func handlesEarlier(_ words: ArraySlice<String>) -> Bool {
        guard let verb = words.first else { return false }
        if words.starts(with: ["do", "it", "again"]) || words.starts(with: ["do", "that", "again"]) { return true }
        let after = words.dropFirst()
        guard handling.contains(verb), let object = after.first else { return false }
        if ["it", "them"].contains(object) { return true }
        // «Type that»: words to write, perhaps. «That file» is on the screen.
        guard ["that", "those"].contains(object), !["type", "write", "search"].contains(verb) else { return false }
        return after.dropFirst().first.map { ["one", "ones", "to", "on", "in", "with", "as", "again"].contains($0) } ?? true
    }

    // MARK: - Only words

    /// They ask as «sai» does.
    static func withoutDoYouKnow(_ words: [String]) -> [String] {
        [["do", "you", "know"], ["do", "you", "happen", "to", "know"], ["would", "you", "know"]].first { words.starts(with: $0) }
            .map { Array(words.dropFirst($0.count)) } ?? words
    }

    static let clockQuestions: Set<String> = {
        let asked = [
            "what time is it", "what s the time", "what is the time", "what day is it", "what day of the week is it", "what s the date", "what is the date", "what date is it",
            "what s today s date", "what is today s date", "what year is it", "what month is it",
        ]
        return Set(asked.flatMap { [$0, $0 + " now", $0 + " right now", $0 + " today"] })
    }()

    /// What only the Mac, a task or live information can tell, beside `Conversation.macWords`: words that an Italian sentence uses otherwise.
    private static let macWords: Set<String> = [
        "tabs", "pages", "site", "sites", "websites", "apps", "application", "applications", "program", "programs", "files", "folders", "documents", "sheet", "sheets",
        "spreadsheet", "emails", "mails", "inbox", "unread", "notification", "notifications", "appointment", "appointments", "schedule", "meetings", "event", "events",
        "reminder", "reminders", "notes", "photos", "pictures", "image", "images", "videos", "songs", "track", "brightness", "network", "connection", "buttons", "key", "keys",
        "forms", "links", "printer", "disk", "drive", "downloads", "downloaded", "update", "updates", "settings", "terminal", "errors", "tests", "tasks", "text", "row", "column",
        "table", "cell", "paragraph", "comment", "comments", "work", "works", "worked", "happens", "happen", "finished", "done", "saved", "stuck", "frozen", "open", "opened", "opens",
        "closed", "closes", "forecast", "temperature", "match", "game", "result", "results", "prices", "costs", "stock", "stocks", "schedules", "trains", "flights", "tickets",
    ]
    private static let leaningWords: Set<String> = [
        "they", "them", "their", "he", "him", "his", "she", "her", "its", "we", "us", "our", "mine", "yours", "above", "below", "one", "ones", "others", "else", "last", "latest",
    ]
    /// Where «it», «there» and «you» stand for nothing said before.
    private static let empty = ["what time is it", "does it take", "did it take", "how far is it", "are there", "were there", "how do you", "do you call", "do you say", "do you spell"]

    /// `words`, a question that opens with an English word: without the pronouns that stand for nothing.
    static func withoutEmptyPronouns(_ words: [String]) -> [String] {
        var said = " " + words.joined(separator: " ") + " "
        for phrase in empty { said = said.replacingOccurrences(of: " \(phrase) ", with: " ") }
        return said.split(separator: " ").map(String.init)
    }

    /// `words` name something of the Mac or of what was said before.
    static func leans(_ words: [String]) -> Bool {
        words.contains { macWords.contains($0) || leaningWords.contains($0) }
    }

    // MARK: - Yes and no

    /// A sentence without its courtesies: they change nothing of a yes or a no.
    static let courtesies = ["please", "thanks", "thank you"]

    static let affirmations: Set<String> = {
        let yes = ["yes", "yes yes", "yeah", "yep", "yup", "sure", "sure thing", "ok", "okay", "alright", "all right", "of course"]
        let lookings = ["look", "look at it", "look at the screen", "take a look", "take a look at it", "have a look", "go ahead", "go for it", "do it", "do so", "you can", "you may", "i do"]
        let alone = [
            "absolutely", "definitely", "certainly", "sounds good", "why not", "good idea", "that would be great", "that d be great", "by all means",
        ]
        return Set(yes + lookings + alone + yes.flatMap { yes in (lookings + alone).map { "\(yes) \($0)" } })
    }()

    static let refusals: Set<String> = {
        let bare = [
            "don t", "do not", "don t look", "don t do it", "don t do that", "no need", "there s no need", "never mind", "nevermind", "leave it", "don t bother", "not now", "not right now",
            "forget it", "forget about it", "it s fine", "it s ok", "it s okay", "i m good", "i m fine", "rather not", "i d rather not", "i d rather you didn t", "it doesn t matter",
            "doesn t matter", "not necessary", "it s not necessary", "skip it", "you don t have to", "you don t need to",
        ]
        let no = ["no", "nah", "nope", "no no"]
        return Set(bare + no + no.flatMap { no in bare.map { "\(no) \($0)" } })
    }()

    /// Said of an offer, more than an «ok», which only says that it was read.
    static let goAheads: Set<String> = [
        "do it", "do that", "do so", "go ahead", "go ahead and do it", "go for it", "proceed", "i d love that", "i d like that", "that would be great", "that d be great",
        "that would be nice", "by all means", "you can", "you may",
    ]
    static let warmth: Set<String> = [
        "of course", "sure", "absolutely", "definitely", "certainly", "perfect", "great", "ok", "okay", "alright", "all right", "why not", "i do", "i would", "good idea", "sounds good",
    ]

    /// «Please do» is a yes; «do» alone is nothing.
    static func isPleaseDo(_ said: String, in utterance: String) -> Bool {
        (said == "do" || said.hasSuffix(" do")) && (" " + TextNormalizer.normalize(utterance) + " ").contains(" please do ")
    }

    // MARK: - A task

    static let continuations: Set<String> = {
        let words = [
            "continue", "go on", "keep going", "carry on", "resume", "continue with it", "continue with that", "pick up where you left off", "pick it up where you left off",
            "continue where you left off", "carry on where you left off",
        ]
        return Set(words.flatMap { [$0, "please " + $0, $0 + " please", $0 + " then", "ok " + $0] })
    }()

    static let stepDone: Set<String> = {
        let words = [
            "done", "all done", "done it", "did it", "i did it", "i did", "i ve done it", "i have done it", "i ve done that", "i did that", "i m done", "it s done", "that s done", "finished",
            "i m finished", "next", "next step", "next one", "what s next", "what next", "go on", "now what",
        ]
        return Set(words.flatMap { [$0, "ok " + $0, "okay " + $0, "yes " + $0] })
    }()

    static let handOver: Set<String> = [
        "do it", "do it yourself", "do it for me", "you do it", "you do it for me", "you do that", "do that for me", "you go on", "you carry on", "you continue", "you go ahead",
        "you finish", "you finish it", "finish it", "finish it yourself", "finish it for me", "take over", "you take over", "take care of it", "you take care of it", "handle it",
        "you handle it", "do the rest", "you do the rest", "do the rest for me",
    ]
    /// Left out before `handOver` is looked up.
    static let softening: Set<String> = ["please", "just", "can", "could", "then", "now", "well", "actually", "thanks", "yes"]
}
