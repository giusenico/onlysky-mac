// OnlySkyCore — what English speakers put around an order: "could you … for me?", "go ahead and …", "I'd like you to …", "um, so …",
// "let's … real quick", "would you mind closing …".
//
// English asks with whole phrases where Italian changes the verb ("mi apri", "aprimi"), so they are taken off here, before any table
// of commands is read. Speech recognition often loses the apostrophe: every phrase counts with it and without ("let's", "lets").
import Foundation

/// An utterance without the English words around its order.
struct EnglishRequest {
    /// The order as written.
    let text: String
    /// Someone who serves the speaker is asked ("could you", "for me").
    let isAsked: Bool
    /// Words people use with each other too ("now", "let's", "real quick"): see `EnglishCommands`.
    let isLoose: Bool
    /// Nothing but the politeness that `InstantGrammar.isPlainCommand` allows.
    let isPlain: Bool

    enum Trailing {
        /// As it was said.
        case none
        /// The name of something on screen may be "OK".
        case label
        /// What is typed or searched may end with "now" or "again".
        case courtesy
        case all
    }

    private static let minds = PhraseIndex(EnglishSpeech.minds)
    private static let asks = PhraseIndex(EnglishSpeech.asks)
    private static let looseLeads = PhraseIndex(EnglishSpeech.looseLeads)
    private static let leadingFillers = PhraseIndex(GrammarTables.leadingFillers)
    private static let pausedLeads = PhraseIndex(EnglishSpeech.pausedLeads)
    private static let labelFillers = PhraseIndex(EnglishSpeech.labelFillers)
    private static let trailingFillers = PhraseIndex(GrammarTables.trailingFillers)
    private static let trailingAsks = PhraseIndex(EnglishSpeech.trailingAsks)
    private static let names = PhraseIndex(EnglishSpeech.names)
    private static let trailingRepeats = PhraseIndex(EnglishSpeech.trailingRepeats)
    private static let trailingLoose = PhraseIndex(EnglishSpeech.trailingLoose)

    init(_ utterance: String, trailing: Trailing = .all) {
        var cursor = UtteranceCursor(utterance)
        var (asked, loose, plain, gerund) = (false, false, true, false)
        leads: while !cursor.isAtEnd {
            let start = cursor.index
            let word = cursor.texts[start]
            if cursor.take(Self.minds.starting(with: word)) {
                (asked, plain, gerund) = (true, false, true)
                break
            } else if cursor.take(Self.asks.starting(with: word)) {
                (asked, plain, gerund) = (true, false, false)
            } else if cursor.take(Self.looseLeads.starting(with: word)) {
                (loose, plain) = (true, false)
            } else if cursor.take(Self.leadingFillers.starting(with: word)) {
                continue
            } else if let end = UtteranceCursor.end(of: Self.pausedLeads.starting(with: word), in: cursor.tokens, at: start), end < cursor.texts.count, cursor.tokens.endsClause(afterWord: end - 1) {
                (cursor.index, loose, plain) = (end, true, false)
            } else if let prefix = OpenMicTables.easedPrefixes.first(where: { $0.kind != .clitic && $0.words.first == word && UtteranceCursor.end(of: [$0.words], in: cursor.tokens, at: start) != nil }) {
                // "Open Sky Go" is an app.
                if prefix.words == ["open", "sky"], cursor.texts.dropFirst(start + 2).first == "go" { break }
                cursor.take([prefix.words])
                plain = false
                if prefix.kind == .modal { asked = true }
                if prefix.kind == .soft { loose = true }
            } else {
                break leads
            }
        }
        var end = cursor.tokens.words.count
        func trim(_ phrases: PhraseIndex) -> Bool {
            for phrase in phrases.ending(with: end > 0 ? cursor.texts[end - 1] : nil) where end - phrase.count > cursor.index && UtteranceCursor.end(of: [phrase], in: cursor.tokens, at: end - phrase.count) == end {
                end -= phrase.count
                return true
            }
            return false
        }
        while trailing != .none {
            if trim(trailing == .label ? Self.labelFillers : Self.trailingFillers) { continue }
            if trim(Self.trailingAsks) { (asked, plain) = (true, false); continue }
            if trim(Self.names) { plain = false; continue }
            if trailing == .all, trim(Self.trailingRepeats) { plain = false; continue }
            if trailing == .all, trim(Self.trailingLoose) { (loose, plain) = (true, false); continue }
            break
        }
        text = cursor.isAtEnd ? "" : Self.text(cursor, upTo: end, gerund: gerund)
        (isAsked, isLoose, isPlain) = (asked, loose, plain)
    }

    /// As written; after "would you mind" the verb in "-ing" as an order. Empty when there is none.
    private static func text(_ cursor: UtteranceCursor, upTo end: Int, gerund: Bool) -> String {
        let tokens = cursor.tokens
        let first = tokens.tokenRanges[tokens.words[cursor.index].token]
        let last = tokens.tokenRanges[tokens.words[end - 1].token]
        let whole = String(tokens.original[first.lowerBound..<last.upperBound])
        guard gerund else { return whole }
        guard let verb = EnglishSpeech.gerunds[cursor.texts[cursor.index]] else { return "" }
        return verb + tokens.original[first.upperBound..<max(first.upperBound, last.upperBound)]
    }
}

/// Phrases found by their first or last word. The lists of courtesy are long and are read at every sentence, some many times over.
struct PhraseIndex {
    private let byFirst: [String: [[String]]]
    private let byLast: [String: [[String]]]

    /// The order of `phrases` is kept among those that share the word.
    init(_ phrases: [[String]]) {
        let phrases = phrases.filter { !$0.isEmpty }
        byFirst = Dictionary(grouping: phrases) { $0[0] }
        byLast = Dictionary(grouping: phrases) { $0[$0.count - 1] }
    }

    func starting(with word: String?) -> [[String]] { word.flatMap { byFirst[$0] } ?? [] }
    func ending(with word: String?) -> [[String]] { word.flatMap { byLast[$0] } ?? [] }

    /// The first phrase that opens `words`.
    func opening(_ words: ArraySlice<String>) -> [String]? { starting(with: words.first).first { words.starts(with: $0) } }
}

enum EnglishSpeech {
    /// `list` as word lists, longest first, each with its apostrophes heard and lost: "i d like", "id like".
    static func phrases(_ list: [String]) -> [[String]] {
        Set(list.flatMap { [TextNormalizer.words($0), TextNormalizer.words($0.replacingOccurrences(of: "'", with: ""))] })
            .sorted { ($1.count, $0.joined(separator: " ")) < ($0.count, $1.joined(separator: " ")) }
    }

    /// Every choice of one piece from each list, in order; an empty piece is left out.
    static func each(_ lists: [String]...) -> [String] {
        lists.reduce([""]) { starts, pieces in
            starts.flatMap { start in pieces.map { start.isEmpty ? $0 : $0.isEmpty ? start : start + " " + $0 } }
        }
    }

    // MARK: Before the order

    /// Said to someone who serves the speaker: they ask for the order that follows.
    static let asks = phrases(
        each(["can", "could", "would", "will"], ["you"], ["", "just"]) + [
            "would you be able to", "are you able to", "would you kindly", "is it possible to", "would it be possible to", "do you think you could", "do you think you can",
            "I wonder if you could", "I was wondering if you could", "I was wondering if you can", "if you could", "if you can", "if you would", "go ahead and", "please go ahead and",
            "do me a favor and", "do me a favour and", "I need you to", "I want you to", "I'd like you to", "I would like you to", "I'd love you to", "I'll need you to", "make sure to",
        ])
    /// The same with a verb in "-ing" after them.
    static let minds = phrases(["would you mind", "do you mind", "you mind", "would you mind just"])
    /// Said among people as well.
    static let looseLeads = phrases([
        "let's", "let us", "let's just", "can we", "could we", "can I", "could I", "I want to", "I wanna", "I'd like to", "I would like to", "I need to", "I'm going to", "I'm gonna", "you can", "you could", "we can", "we could",
        "now", "right now", "just", "then", "and then", "after that", "next up", "actually", "maybe", "basically", "quickly", "real quick", "oh", "ah", "sorry", "why don't you",
        "why don't we", "how about we", "time to",
    ])
    /// A lead only with a pause after it: "right, close this tab", not "right click".
    static let pausedLeads = phrases(["right", "look", "listen", "great", "good", "perfect", "cool", "nice", "awesome", "fine", "anyway", "you know what", "next", "first", "first of all"])

    // MARK: After it

    static let trailingAsks = phrases([
        "for me", "will you", "would you", "can you", "could you", "if you can", "if you could", "if you would", "if you will", "if possible", "if you don't mind", "if you wouldn't mind", "if that's ok",
        "if that's okay", "that would be great", "that'd be great", "won't you",
    ])
    static let trailingLoose = phrases([
        "now", "right now", "right away", "straight away", "immediately", "quickly", "quick", "real quick", "really quick", "real quickly", "real fast", "super quick", "asap", "a second", "a sec", "a minute",
        "a moment", "for a second", "for a sec", "for a minute", "for a moment", "for a bit", "instead", "first", "too", "as well", "also", "then", "anyway", "already", "actually",
        "for now", "for us", "though", "yeah", "alright", "will ya",
    ])
    /// The same order, once more: it says nothing about whom it is for.
    static let trailingRepeats = phrases(["again", "once again", "once more", "one more time"])
    static let labelFillers = GrammarTables.trailingFillers.filter { $0 != ["ok"] && $0 != ["okay"] }
    static let names = OpenMicTables.longestFirst(OnlySkyName.spoken)

    /// Words that carry nothing inside a command ("open, uh, Safari", "can you scroll just a bit").
    static let inside = phrases(["uh", "um", "uhm", "erm", "er", "please", "just", "quickly", "real quick", "for me", "like"])

    // MARK: "Would you mind …"

    /// "Closing" → "close", for every verb that starts a command.
    static let gerunds: [String: String] = {
        var forms: [String: String] = [:]
        let verbs = [
            "open", "close", "shut", "reopen", "launch", "start", "load", "run", "fire", "boot", "pull", "bring", "switch", "go", "jump", "head", "move", "take", "scroll", "keep", "reload", "refresh", "copy", "paste",
            "cut", "undo", "redo", "save", "select", "highlight", "find", "search", "look", "do", "google", "zoom", "make", "create", "increase", "decrease", "reset", "exit", "leave", "enter", "press", "hit", "push",
            "tap", "click", "choose", "pick", "check", "type", "write", "restore", "return", "navigate", "show", "draw", "turn", "clear", "wipe", "erase", "remove", "delete", "hide", "get", "stop", "speak", "answer", "reply",
        ]
        for verb in verbs {
            forms[verb + "ing"] = verb
            if verb.hasSuffix("e") { forms[verb.dropLast() + "ing"] = verb }
            if let last = verb.last { forms[verb + String(last) + "ing"] = verb }
        }
        return forms
    }()

    /// `words` without the English words that ask or carry nothing around them, for the rules that read whole vocabularies (the bar, the
    /// pace, the drawings, the board).
    static func withoutCourtesy(_ words: [String]) -> [String] {
        var rest = words[...]
        var changed = true
        while changed, !rest.isEmpty {
            changed = false
            if let mind = mindsIndex.opening(rest), let verb = rest.dropFirst(mind.count).first.flatMap({ gerunds[$0] }) {
                return withoutCourtesy([verb] + rest.dropFirst(mind.count + 1))
            }
            if let lead = courtesyLeads.opening(rest) {
                rest = rest.dropFirst(lead.count)
                changed = true
            }
            // «Go more quickly», «don't go so quick» say how.
            if let trail = courtesyTrails.ending(with: rest.last).first(where: { rest.count > $0.count && rest.suffix($0.count).elementsEqual($0) }), !["more", "so", "too"].contains(rest.dropLast(trail.count).last ?? "") {
                rest = rest.dropLast(trail.count)
                changed = true
            }
        }
        return Array(rest)
    }

    private static let mindsIndex = PhraseIndex(minds)
    private static let courtesyLeads = PhraseIndex((asks + looseLeads + GrammarTables.leadingFillers + phrases(["right", "hello", "hi"]) + names).sorted { $0.count > $1.count })
    private static let courtesyTrails = PhraseIndex((trailingAsks + trailingLoose.filter { $0 != ["instead"] && $0 != ["first"] } + GrammarTables.trailingFillers + names).sorted { $0.count > $1.count })
}
