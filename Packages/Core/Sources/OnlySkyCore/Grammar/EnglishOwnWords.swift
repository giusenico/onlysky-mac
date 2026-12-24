// OnlySkyCore — what is said in English about OnlySky itself: where it writes and how big («move to the top right», «your answers are too
// small», «you're in the way»), and how fast it moves («slow down», «you're going too fast»). See `BarPhrases` and `PacePhrases`.
//
// Italian says it with the verb alone («spostati», «fatti più grande»); in English the same verb moves a window, a cursor or a file, and
// only what follows tells. So these are whole sentences, built from their pieces, and never a set of words in any order.
import Foundation

/// The words of a sentence, read from the left.
struct EnglishReader {
    private(set) var rest: ArraySlice<String>
    init(_ words: [String]) { rest = words[...] }

    mutating func take(_ phrases: [[String]]) -> Bool {
        guard let first = rest.first, let phrase = phrases.first(where: { $0.first == first && rest.starts(with: $0) }) else { return false }
        rest = rest.dropFirst(phrase.count)
        return true
    }

    mutating func takeLast(_ phrases: [[String]]) -> Bool {
        guard let last = rest.last, let phrase = phrases.first(where: { $0.last == last && rest.count >= $0.count && rest.suffix($0.count).elementsEqual($0) }) else { return false }
        rest = rest.dropLast(phrase.count)
        return true
    }

    /// The same, leaving `self` as it was when it fails.
    func after(_ phrases: [[String]]) -> EnglishReader? {
        var reader = self
        return reader.take(phrases) ? reader : nil
    }

    func before(_ phrases: [[String]]) -> EnglishReader? {
        var reader = self
        return reader.takeLast(phrases) ? reader : nil
    }

    var isAtEnd: Bool { rest.isEmpty }
}

enum EnglishOwnWords {
    /// `words` without what asks, how much («a bit») and for how long («from now on»). Nil when the speaker tells of themselves («I need to
    /// slow down»): the courtesy of the other rules would take it for an order.
    static func order(_ words: [String]) -> [String]? {
        guard !isOfTheSpeaker(words) else { return nil }
        var reader = EnglishReader(EnglishSpeech.withoutCourtesy(words))
        while true {
            if reader.take(lasting) || (reader.rest.count > 1 && reader.takeLast(lasting + slight)) { continue }
            let plain = EnglishSpeech.withoutCourtesy(Array(reader.rest))
            guard plain.count < reader.rest.count else { return plain }
            reader = EnglishReader(plain)
        }
    }

    static func isOfTheSpeaker(_ words: [String]) -> Bool {
        var reader = EnglishReader(words)
        while reader.take(GrammarTables.leadingFillers + EnglishSpeech.names) {}
        return reader.after(ofTheSpeaker) != nil
    }

    static let slight = EnglishSpeech.phrases(["a bit", "a little", "a little bit", "a tiny bit", "a touch", "a tad", "slightly", "somewhat", "bit", "little"])
    static let lasting = EnglishSpeech.phrases(["from now on", "from here on", "going forward", "always", "in the future", "for the rest of the day", "today"])
    private static let ofTheSpeaker = EnglishSpeech.phrases([
        "I need to", "I want to", "I wanna", "I'm going to", "I'm gonna", "I have to", "I'd like to", "I would like to", "can I", "could I", "we need to", "we have to", "we can", "we could", "can we", "could we", "let us",
    ])
}

// MARK: - The bar

enum EnglishBar {
    /// Nil: no whole English sentence about where OnlySky writes, or how big.
    static func commands(_ words: [String]) -> [BarCommand]? {
        guard words.count <= 18, let order = EnglishOwnWords.order(words), !order.isEmpty else { return nil }
        if isCovering(order) { return [.aside] }
        var commands: [BarCommand] = []
        // «Move to the top right and make your replies bigger».
        for part in order.split(separator: "and") {
            guard let command = command(Array(part)), !commands.contains(where: { isSameKind($0, command) }) else { return nil }
            commands.append(command)
        }
        return commands.isEmpty ? nil : commands
    }

    private static func isSameKind(_ first: BarCommand, _ second: BarCommand) -> Bool { isSize(first) == isSize(second) }
    private static func isSize(_ command: BarCommand) -> Bool { [.bigger, .smaller, .standardSize].contains(command) }

    private static func command(_ words: [String]) -> BarCommand? {
        guard let words = EnglishOwnWords.order(words) else { return nil }
        let text = words.joined(separator: " ")
        if aside.contains(text) { return .aside }
        if stay.contains(text) { return .stay }
        if back.contains(text) { return .back }
        return size(words) ?? place(words)
    }

    /// «You're in the way», «sorry, you're covering the text», «I can't see the page, you're in the way».
    private static func isCovering(_ words: [String]) -> Bool {
        guard let start = words.indices.first(where: { index in youAre.contains { words[index...].starts(with: $0) } }) else { return false }
        guard words[..<start].allSatisfy(seen.union(["sorry", "but", "hey", "can", "t", "cant", "cannot", "because", "since", "move", "please", "over"]).contains) else { return false }
        var reader = EnglishReader(Array(words[start...]))
        guard reader.take(youAre) else { return false }
        _ = reader.take(EnglishSpeech.phrases(["still", "always", "right", "kind of", "sort of"]))
        if let rest = reader.after(inTheWay) { return rest.rest.allSatisfy { ["of", "again"].contains($0) || seen.contains($0) } }
        guard reader.take([["covering"], ["blocking"], ["hiding"], ["obscuring"], ["covering", "up"], ["on", "top", "of"]].sorted { $0.count > $1.count }) else { return false }
        return reader.rest.allSatisfy(seen.contains) && !shown.isDisjoint(with: reader.rest)
    }

    // MARK: Where

    private static func place(_ words: [String]) -> BarCommand? {
        var reader = EnglishReader(words)
        if let rest = reader.after(youChoose) {
            var rest = rest
            _ = rest.take(putting)
            return rest.isAtEnd || (rest.take(replies) || rest.take(theReplies) || rest.take([["yourself"]])) && rest.isAtEnd ? .automatic : nil
        }
        enum Verb { case moves, goes, puts }
        let verb: Verb
        if reader.take(movingItself) { verb = .moves } else if reader.take([["go"], ["get"]]) { verb = .goes } else if reader.take(putting) { verb = .puts } else { verb = .puts }
        var (isYour, isPlural, isNamed) = (false, false, verb != .puts)
        if verb == .puts {
            isYour = reader.take(replies)
            guard isYour || reader.take(theReplies) else { return nil }
            isNamed = true
            isPlural = !isYour && ["replies", "answers", "responses"].contains(words[words.count - reader.rest.count - 1])
            _ = reader.take(shouldBe)
        }
        _ = reader.take(EnglishOwnWords.slight)
        guard isNamed, !reader.isAtEnd else { return nil }
        if verb != .goes, wherever.contains(where: { reader.rest.elementsEqual($0) }) { return .automatic }
        guard let last = reader.rest.last, !unfinished.contains(last) else { return nil }
        let said = Set(reader.rest)
        guard said.allSatisfy(placeWords.contains), !said.isDisjoint(with: ["to", "in", "into", "at", "on", "near", "toward", "towards"]) else { return nil }
        let rows = Set(said.compactMap { Self.rows[$0] }), sides = Set(said.compactMap { Self.sides[$0] })
        guard rows.count < 2, sides.count < 2, !(rows.isEmpty && sides.isEmpty) else { return nil }
        let isCorner = !rows.isEmpty && !sides.isEmpty
        let onScreen = !said.isDisjoint(with: ["screen", "display", "monitor", "corner"])
        switch verb {
        // «Go to the top» is the page's.
        case .goes: guard isCorner else { return nil }
        case .moves:
            let isItself = words.contains("yourself") || words.first == "stay" || words.first == "sit"
            guard isCorner || onScreen || isItself || rows.isEmpty else { return nil }
        // «Put the answer at the bottom» may be a letter's, «put the answers at the top» is not.
        case .puts: guard isYour || isCorner || onScreen || isPlural else { return nil }
        }
        return .move(row: rows.first, side: sides.first)
    }

    // MARK: How big

    private static func size(_ words: [String]) -> BarCommand? {
        var reader = EnglishReader(words)
        let text = words.joined(separator: " ")
        if let rest = reader.after(cannotRead) {
            var rest = rest
            return (rest.take([["you"]]) || rest.take(replies) || rest.take(theReplies)) && (rest.isAtEnd || seriously.contains(rest.rest.joined(separator: " "))) ? .bigger : nil
        }
        if resets.contains(text) { return .standardSize }
        // «Bigger replies».
        if let change = change(&reader) {
            _ = reader.take(replies) || reader.take(theReplies) || reader.take([["replies"], ["answers"], ["responses"]])
            return reader.isAtEnd && words.count > 1 && words.last != "text" ? change : nil
        }
        // «Your answers are too small».
        if let rest = reader.after(replies) ?? reader.after(theReplies) {
            var rest = rest
            guard rest.take([["is"], ["are"]]), rest.take([["way", "too"], ["far", "too"], ["much", "too"], ["a", "bit", "too"], ["a", "little", "too"], ["too"], ["so"], ["very"], ["really"]]), rest.rest.count == 1 else {
                return isWish(rest.rest)
            }
            return tooSmall.contains(rest.rest.first ?? "") ? .bigger : tooBig.contains(rest.rest.first ?? "") ? .smaller : nil
        }
        // «Enlarge your replies», «increase the size of your replies».
        for (verbs, command) in [(growing, BarCommand.bigger), (shrinking, .smaller)] {
            guard var rest = reader.after(verbs) else { continue }
            if rest.take(EnglishSpeech.phrases(["the size of", "the text size of", "the font size of"])) {
                return (rest.take(replies) || rest.take(theReplies)) && rest.isAtEnd ? command : nil
            }
            if rest.take(EnglishSpeech.phrases(["your size", "your text size", "your font size", "your font", "yourself"])) { return rest.isAtEnd ? command : nil }
            return (rest.take(replies) || rest.take(theReplies)) && rest.isAtEnd ? command : nil
        }
        // «Make yourself bigger», «write your replies larger».
        guard reader.take([["make"], ["write"], ["show"], ["show", "me"], ["get"], ["put"], ["set"], ["turn"], ["bring"], ["i", "want"], ["i", "d", "like"], ["id", "like"], ["i", "prefer"], ["i", "need"], ["give", "me"]].sorted { $0.count > $1.count }) else { return nil }
        if let change = change(&reader) { return (reader.take(replies) || reader.take([["replies"], ["answers"], ["responses"]])) && reader.isAtEnd ? change : nil }
        guard reader.take([["yourself"]]) || reader.take(replies) || reader.take(theReplies) else { return nil }
        return isWish(reader.rest)
    }

    /// «A little bigger», «back to normal size».
    private static func isWish(_ words: ArraySlice<String>) -> BarCommand? {
        var reader = EnglishReader(Array(words))
        _ = reader.take(shouldBe)
        if let change = change(&reader) { return reader.isAtEnd ? change : nil }
        return normalSize.contains(words.joined(separator: " ")) ? .standardSize : nil
    }

    private static func change(_ reader: inout EnglishReader) -> BarCommand? {
        var rest = reader
        _ = rest.take(EnglishOwnWords.slight + [["much"], ["even"], ["way"], ["a", "lot"], ["to", "be"], ["be"], ["in"]])
        _ = rest.take(EnglishOwnWords.slight)
        let command: BarCommand? = rest.take([["bigger"], ["larger"]]) ? .bigger : rest.take([["smaller"]]) ? .smaller : nil
        if command != nil {
            _ = rest.take([["text"], ["letters"], ["type"], ["font"]])
            reader = rest
        }
        return command
    }

    // MARK: Words

    private static let aside = Set(EnglishSpeech.phrases(
        EnglishSpeech.each(["move", "step", "scoot", "scooch", "shift", "slide"], ["over", "aside", "away", "out of the way", "out of my way", "to one side", "to the side", "somewhere else"])
            + ["get out of the way", "get out of my way", "go somewhere else", "move yourself", "move yourself out of the way", "get yourself out of the way", "stay out of the way", "stay out of my way", "keep out of the way", "put yourself somewhere else"])
        .map { $0.joined(separator: " ") }).subtracting(["slide over", "slide away", "shift away", "step over", "step away"])
    private static let stay = Set(EnglishSpeech.phrases([
        "stay there", "stay right there", "stay here", "stay right here", "stay put", "stay where you are", "stay right where you are", "stay in that spot", "stay in this spot", "remain there", "remain where you are", "keep yourself there",
    ]).map { $0.joined(separator: " ") })
    private static let back = Set(
        EnglishSpeech.each(["go", "move", "get", ""], ["back to"], ["your place", "your spot", "your position", "your corner", "your usual place", "your usual spot", "your old place", "your old spot", "your original position", "where you were", "where you were before"])
            + ["return to your place", "return to your spot", "return to where you were"])
    private static let youAre = EnglishSpeech.phrases(["you're", "you are", "your"] + EnglishSpeech.each(["your"], ["bar", "text", "window", "box", "panel", "bubble", "reply", "answer", "response"], ["is"]) + EnglishSpeech.each(["your"], ["replies", "answers", "responses"], ["are"]))
    private static let inTheWay = EnglishSpeech.phrases(["in the way", "in my way"])
    /// What it can cover, not «my shift».
    private static let shown: Set<String> = [
        "text", "page", "button", "buttons", "menu", "field", "picture", "image", "photo", "video", "title", "view", "screen", "window", "reading", "writing", "typing", "doing", "looking", "watching", "everything", "tabs", "tab", "link", "form", "table", "map", "code",
        "email", "message", "document", "part", "bottom", "top", "corner", "words", "icons", "icon", "toolbar", "sidebar", "content",
    ]
    private static let seen: Set<String> = shown.union(["the", "my", "a", "of", "what", "i", "m", "am", "im", "at", "it", "this", "that", "to", "see", "read", "is", "need", "trying", "important", "whole"])

    private static let replies = EnglishSpeech.phrases(EnglishSpeech.each(["your"], [
        "replies", "answers", "responses", "reply", "answer", "response", "bar", "text", "writing", "words", "window", "box", "panel", "bubble", "messages", "message", "captions", "subtitles",
    ]) + ["what you write", "what you say", "what you're saying"])
    private static let theReplies = EnglishSpeech.phrases(EnglishSpeech.each(["the", "all the"], ["replies", "answers", "responses", "reply", "answer", "response"]))
    private static let movingItself = EnglishSpeech.phrases([
        "move over", "move", "stay", "sit", "shift over", "scoot over", "slide over", "move yourself", "move yourself over", "put yourself", "place yourself", "position yourself", "keep yourself", "get yourself", "move back",
    ])
    private static let putting = EnglishSpeech.phrases([
        "put", "move", "show", "show me", "keep", "place", "write", "display", "position", "leave", "stick", "I want", "I'd like", "I would like", "I'd prefer", "I would prefer", "I prefer", "I'd rather have", "give me", "go", "sit", "stay", "be", "to put", "to go", "to show", "to write",
    ])
    private static let youChoose = EnglishSpeech.phrases(["you decide where", "you choose where", "you pick where", "decide where", "choose where", "it's up to you where"])
    private static let wherever = EnglishSpeech.phrases(
        EnglishSpeech.each(["wherever", "where", "anywhere"], ["you like", "you want", "you prefer", "you think is best", "it's best", "you think best", "is best", "you see fit"]) + ["automatically", "wherever", "anywhere"])
    private static let rows: [String: BarCommand.Row] = ["top": .top, "upper": .top, "bottom": .bottom, "lower": .bottom]
    private static let sides: [String: BarCommand.Side] = ["left": .left, "right": .right, "center": .centre, "centre": .centre, "middle": .centre]
    private static let placeWords = Set(rows.keys).union(sides.keys).union([
        "to", "in", "into", "at", "on", "near", "toward", "towards", "over", "back", "up", "down", "the", "my", "of", "very", "far", "hand", "side", "corner", "edge", "half", "part", "screen", "display", "monitor",
    ])
    private static let unfinished: Set<String> = ["to", "in", "into", "at", "on", "near", "toward", "towards", "the", "my", "of", "very", "far", "hand"]

    private static let cannotRead = EnglishSpeech.phrases(EnglishSpeech.each(
        ["I can't", "I cannot", "I can barely", "I can hardly", "I'm struggling to", "I'm having trouble", "I'm having a hard time", "it's hard to", "I can't really", "I have trouble", "I still can't"], ["read", "reading"]))
    private static let seriously: Set<String> = ["very well", "well", "properly", "clearly", "from here", "make it bigger", "make them bigger", "make it larger", "make them larger"]
    private static let shouldBe = EnglishSpeech.phrases(["should be", "should go", "should stay", "must be", "need to be", "needs to be", "have to be", "has to be", "could be"])
    private static let growing = [["enlarge"], ["increase"], ["grow"], ["magnify"], ["blow", "up"]]
    private static let shrinking = [["shrink"], ["reduce"], ["decrease"]]
    private static let tooSmall: Set<String> = ["small", "tiny", "little"]
    private static let tooBig: Set<String> = ["big", "large", "huge", "giant"]
    private static let normalSize = Set(EnglishSpeech.each(["", "back"], ["to", "at", "in", ""], ["", "the", "their", "your", "its"], ["normal", "original", "usual", "default", "standard", "regular"], ["size"]) + ["normal again", "back to normal", "the size they were", "the size it was"])
    private static let resets = Set(EnglishSpeech.each(["go", "go back", "return", "get back", "back"], ["to"], ["your"], ["normal", "original", "usual", "default", "standard", "regular"], ["size", "text size"]) + ["reset your size", "reset your text size", "reset the size of your replies"])
}

// MARK: - The pace

enum EnglishPace {
    static func command(_ words: [String]) -> PaceCommand? {
        guard !telling.isDisjoint(with: words) else { return nil }
        if let whole = single(words) { return whole }
        // «Slow down, you're going too fast».
        guard (4...14).contains(words.count) else { return nil }
        return (1..<words.count).lazy.compactMap { index in single(Array(words[..<index])).flatMap { $0 == single(Array(words[index...])) ? $0 : nil } }.first
    }

    private static func single(_ words: [String]) -> PaceCommand? {
        guard words.count <= 14, let order = EnglishOwnWords.order(words) else { return nil }
        let text = order.filter { !filling.contains($0) }.joined(separator: " ").replacingOccurrences(of: "a bit ", with: "").replacingOccurrences(of: "a little ", with: "")
        return faster.contains(text) ? .faster : slower.contains(text) ? .slower : standard.contains(text) ? .standard : nil
    }

    /// «Your», «yourself», «you're too slow», «work faster»: not of what is playing.
    static func namesItself(_ words: [String]) -> Bool { command(words) != nil && !itself.isDisjoint(with: words) }

    private static let itself: Set<String> = ["your", "yourself", "you", "youre", "work", "pointer", "cursor"]
    /// One of these is in every sentence below.
    private static let telling: Set<String> = ["speed", "pace", "faster", "quicker", "quickly", "rapidly", "fast", "quick", "slow", "slower", "slowly"]
    private static let filling: Set<String> = ["much", "even", "slightly", "way", "far", "just", "please", "bit"]

    private static let does = ["go", "move", "work", "be", "act", "proceed"]
    private static let going = EnglishSpeech.each(["you re", "youre", "you are", "your"], ["", "going", "moving", "working", "being"])
    private static let pointers = EnglishSpeech.each(["your", "the"], ["pointer", "cursor"])
    private static let dont = ["don t", "dont", "do not"]

    private static let faster = Set(
        ["speed up", "speed things up", "pick up the pace", "pick up your pace", "not so slow", "not so slowly"]
            + EnglishSpeech.each(does, quick) + EnglishSpeech.each(going, ["too"], ["slow", "slowly"]) + EnglishSpeech.each(dont, does, ["so", "too"], ["slow", "slowly"])
            + EnglishSpeech.each(["increase", "raise", "boost", "turn up"], speeds) + EnglishSpeech.each(["speed up"], pointers) + EnglishSpeech.each(["speed"], pointers, ["up"]) + EnglishSpeech.each(["move", "make"], pointers, quick))
    private static let slower = Set(
        ["slow down", "slow things down", "take it slower", "not so fast", "not so quick", "not so quickly", "slower down"]
            + EnglishSpeech.each(does, unhurried) + EnglishSpeech.each(going, ["too"], ["fast", "quick", "quickly"]) + EnglishSpeech.each(dont, does, ["so", "too"], ["fast", "quick", "quickly"])
            + EnglishSpeech.each(["reduce", "lower", "decrease", "turn down"], speeds) + EnglishSpeech.each(["slow down"], pointers) + EnglishSpeech.each(["slow"], pointers, ["down"]) + EnglishSpeech.each(["move", "make"], pointers, unhurried))
    private static let standard = Set(
        EnglishSpeech.each(["go", "go back", "move", "return", "get back", "work", "switch back", "go back to moving"], ["to", "at"], ["", "your", "the"], ordinary, ["speed", "pace"])
            + EnglishSpeech.each(["back to", "at"], ["your"], ordinary, ["speed", "pace"]) + ["reset your speed", "reset your pace"])

    private static let quick = ["faster", "quicker", "more quickly", "more rapidly"]
    private static let unhurried = ["slower", "more slowly"]
    private static let speeds = ["your speed", "your pace", "the speed of your pointer", "the speed of your cursor", "the speed of the pointer", "the speed of the cursor", "the pointer speed", "the cursor speed", "your pointer speed", "your cursor speed"]
    private static let ordinary = ["normal", "usual", "regular", "standard", "default", "original"]
}
