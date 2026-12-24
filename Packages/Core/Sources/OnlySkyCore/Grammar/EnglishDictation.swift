// OnlySkyCore — messages and dictated words in English (see `Dictation`). The person comes right after the verb ("text Sam", "send my
// brother a message", "let Anna know"), with no word like "a" before the name; "text" and "email" are things as well.
import Foundation

enum EnglishDictation {
    static func writesToSomeone(_ clause: String) -> Bool {
        let words = TextNormalizer.words(EnglishRequest(clause, trailing: .none).text)[...]
        guard let verb = words.first else { return false }
        let after = words.dropFirst()
        if answering.contains(verb) { return true }
        guard let first = after.first else { return false }
        let someone = ["him", "her", "them"].contains(first)
        switch verb {
        case "text", "message", "email", "mail", "ping", "dm": return !afterTheNoun.contains(first)
        case "tell", "ask", "remind": return someone || !(notPeople.contains(first) || assistants.contains(first))
        case "let": return after.contains("know") && (someone || !notPeople.contains(first))
        case "write", "send", "shoot", "drop", "leave", "give": break
        default: return false
        }
        if someone || (verb == "write" && first == "back") { return true }
        // "Send a message to Anna", "write to Sam"; "send it to the printer", "write to disk" are not for a person.
        let head = after.prefix(6).prefix { !["that", "saying", "with", "about"].contains($0) }
        if let to = head.firstIndex(of: "to"), to + 1 < words.endIndex {
            let recipient = words[(to + 1)...].first { !["the", "my", "our", "a"].contains($0) }
            return recipient.map { !places.contains($0) } == true && (to == after.startIndex || head[..<to].contains(where: messages.contains))
        }
        // "Send my brother a text": somebody stands before the article.
        guard let noun = head.indices.first(where: { messages.contains(head[$0]) || head[$0] == "line" }), noun >= after.startIndex + 2 else { return false }
        return ["a", "an", "the", "another", "this", "quick"].contains(words[noun - 1]) && !["a", "an", "the", "this", "that", "it", "something"].contains(first)
            && head[..<noun].allSatisfy { !["in", "on", "into", "at", "from", "of", "for"].contains($0) }
    }

    private static let answering: Set<String> = ["reply", "answer", "respond"]
    private static let messages: Set<String> = ["message", "messages", "email", "emails", "mail", "e", "reply", "text", "note", "dm", "invite", "invitation"]
    /// "Text is too small", "message boxes", "email from Sam": the thing, not the order.
    private static let afterTheNoun: Set<String> = [
        "is", "isn", "was", "are", "s", "to", "from", "of", "in", "on", "and", "or", "box", "boxes", "field", "fields", "size", "color", "colour", "file", "files", "editor", "messages", "app", "me", "it", "this", "that", "too", "looks", "not", "address",
        "addresses", "list", "client", "area", "for", "only", "by", "has", "won", "doesn",
    ]
    private static let notPeople: Set<String> = [
        "me", "us", "it", "this", "that", "the", "a", "an", "you", "yourself", "if", "about", "what", "how", "who", "when", "where", "why", "for", "s", "go", "all", "again", "whether", "them", "whoever", "which", "time", "myself",
    ]
    private static let assistants: Set<String> = ["claude", "chatgpt", "gemini", "siri", "alexa", "google", "copilot", "cursor", "onlysky", "perplexity"]
    /// "Send to trash", "write to disk".
    private static let places: Set<String> = [
        "trash", "bin", "printer", "disk", "file", "files", "folder", "desktop", "back", "front", "clipboard", "do", "screen", "tv", "archive", "spam", "junk", "drive", "dropbox", "icloud", "phone", "ipad", "iphone", "end", "beginning", "top", "bottom", "left",
        "right", "print", "sleep", "notes", "whiteboard", "board", "pdf",
    ]

    /// Forms that leave no doubt about the words, each with them as its first group.
    static let forms: [NSRegularExpression] = {
        let write = "write|type|say|reply|respond|answer|text|message|email|tell"
        let things = "note|message|text|e-?mail|reply|comment|post|reminder|title|card|tweet|caption|sign|sticky"
        return [
            // "Write exactly…", "reply to Sam word for word: …".
            #"(?i)\b(?:\#(write)|send)\b[^.,;:!?]{0,40}?\s(?:exactly(?:\s+this)?|word\s+for\s+word|verbatim|literally)\b(?!\s+(?:what|as|the\s+same)\b)[\s,:]*(.+)$"#,
            // "Reply with: …", "type the following: …".
            #"(?i)\b(?:\#(write)|send)\b[^.,;:!?]{0,40}?\s(?:with|this|the\s+following)\s*:\s*(.+)$"#,
            // "Write … and that's it".
            #"(?i)\b(?:write|type|say|reply|put)\s+(?!an?\b|some|to\b|the\b|with\b|me\b|my\b|back\b|it\b)(.+?),?\s+and\s+(?:that[’']?s\s+(?:it|all)|nothing\s+(?:else|more))\b"#,
            // "Text Sam saying …"; "what is he saying about…" has no verb that writes before it.
            #"(?i)\b(?:\#(write)|send|leave|post|add|put|make|create|drop|shoot|comment|note|mail)\b.*?\bsaying\b[\s,:]*(.+)$"#,
            // "Create a note that says …", never "open the email that says…".
            #"(?i)\b(?:write|send|leave|post|add|put|make|create|drop|shoot)\b(?:\s+[\w’']+){0,3}?\s+(?:a|an|another|new)\s+(?:[\w’']+\s+){0,2}?(?:\#(things))\s+(?:that\s+says|that\s+reads|which\s+says|with\s+the\s+(?:words|text))\b[\s,:]*(.+)$"#,
        ].map { try! NSRegularExpression(pattern: $0, options: [.dotMatchesLineSeparators]) }
    }()
}
