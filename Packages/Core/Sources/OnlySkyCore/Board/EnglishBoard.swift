// OnlySkyCore — the live board, asked for and commanded in English («open the whiteboard», «draw a diagram while I talk», «undo that»,
// «start over»): see `BoardPhrases`.
//
// Two things are English's own. The kind comes before the name («flow diagram», «mind map»), and many verbs of making are two words («put
// together», «sketch out»). And while the board draws, «then you start over» is a step of what is being told: a sentence that goes on from
// another, or tells what one can do, never commands.

enum EnglishBoard {
    /// Whether `words` begin with an English verb that opens or makes: what they ask is then for `opening` alone to say.
    static func opens(_ words: [String]) -> Bool {
        let reader = EnglishReader(EnglishSpeech.withoutCourtesy(words))
        return reader.after(openers + makers + drawing + [["map", "out"]]) != nil
    }

    static func opening(_ words: [String], isApp: (String) -> Bool) -> BoardOpening? {
        let order = EnglishSpeech.withoutCourtesy(words)
        var reader = EnglishReader(order)
        if let rest = reader.after(openers), let board = named(rest, boards) {
            return board.isAtEnd || isLive(board.rest) ? .listening : nil
        }
        if let rest = reader.after([["map", "out"]]) {
            // «Map out the hiring process as a diagram».
            if isLive(rest.rest) { return .listening }
            guard let place = shapes.first(where: { rest.rest.count > $0.count && rest.rest.suffix($0.count).elementsEqual($0) }) else { return nil }
            return isElsewhere(rest.rest.dropLast(place.count), isApp) ? nil : .subject
        }
        if let rest = reader.after(asVerbs), let first = rest.rest.first, !["of", "in", "is", "for", "on", "and", "it", "this", "that"].contains(first) {
            return isElsewhere(rest.rest, isApp) ? nil : isLive(rest.rest) ? .listening : .subject
        }
        // «Turn what I say into a diagram», not «turn this into a diagram».
        if let rest = reader.after([["turn"], ["visualize"], ["visualise"]]) { return isLive(rest.rest) && !isElsewhere(rest.rest, isApp) ? .listening : nil }
        let draws = reader.take(drawing)
        if !draws, !reader.take(makers) {
            // «I need a flowchart for…»; «I need the diagram» is one that there is.
            guard reader.take(wishes), ["a", "an", "another"].contains(reader.rest.first ?? "") else { return nil }
        }
        _ = reader.takeLast(onTheBoardItself)
        guard let made = named(reader, diagrams) else {
            // «Draw what I say» names no diagram at all.
            return draws && isLive(reader.rest) && !isElsewhere(reader.rest, isApp) ? .listening : nil
        }
        guard !isElsewhere(made.rest, isApp) else { return nil }
        guard let next = made.rest.first else { return .listening }
        if isLive(made.rest) { return .listening }
        // «Make a diagram bigger», «make a diagram and send it to Sam».
        return connectors.contains(next) && !goesOn(made.rest) ? .subject : nil
    }

    /// It names the board, or asks to draw what is being said.
    static func isUnmistakable(_ words: [String]) -> Bool {
        words.contains("whiteboard") || zip(words, words.dropFirst()).contains { $0 == "white" && $1 == "board" } || isLive(words[...])
    }

    static func command(_ words: [String], drawing isDrawing: Bool) -> BoardCommand? {
        guard !tellsOfAStep(words) else { return nil }
        let order = EnglishSpeech.withoutCourtesy(words)
        guard !order.isEmpty, order.count <= 9 else { return nil }
        let text = order.joined(separator: " ")
        for (verbs, tails, command) in onTheBoard {
            guard var rest = EnglishReader(order).after(verbs) else { continue }
            if !tails.isEmpty { _ = rest.takeLast(tails) }
            guard let after = named(rest, boardNames + (isDrawing ? drawingNames : [])), after.isAtEnd else { continue }
            switch command {
            case .stop: return isDrawing ? .stop : nil
            case .resume: return isDrawing ? nil : .resume
            default: return command
            }
        }
        guard isDrawing else { return resumes.contains(text) ? .resume : nil }
        return stops.contains(text) ? .stop : undoes.contains(text) ? .undo : clears.contains(text) ? .clear : nil
    }

    static func isChange(_ words: [String]) -> Bool {
        let order = EnglishSpeech.withoutCourtesy(words)
        guard opening(words, isApp: { _ in false }) == nil else { return false }
        var reader = EnglishReader(order)
        // «Turn this into a diagram» is about something else.
        if reader.after([["turn"]]) != nil, reader.before(shapes) != nil { return false }
        // «In the diagram, add…».
        if let inside = reader.after([["in"], ["on"], ["to"]]), let rest = named(inside, boardNames) { reader = rest }
        let whole = reader.rest
        if let called = reader.after([["call"]]) {
            // «Call the first box Orders», not «call Sam about the box».
            return determiners.contains(called.rest.first ?? "") && called.rest.dropLast().prefix(5).contains(where: parts.contains)
        }
        let isStep = ["add", "insert", "remove", "delete", "rename", "move", "merge"].contains(whole.first ?? "") && whole.contains { ["step", "steps"].contains($0) }
        guard reader.take(changing), isStep || reader.rest.contains(where: parts.contains) || order.contains(where: { ["diagram", "whiteboard", "flowchart"].contains($0) }) else { return false }
        return !isElsewhere(reader.rest, { _ in false }, with: ["to", "of", "from"])
    }

    // MARK: - Pieces

    /// What follows one of `names`, with the articles and adjectives before it.
    private static func named(_ reader: EnglishReader, _ names: [[String]]) -> EnglishReader? {
        var reader = reader
        var before = 0
        while true {
            if let after = reader.after(names) { return after }
            guard before < 4, let word = reader.rest.first, determiners.contains(word) || adjectives.contains(word) else { return nil }
            _ = reader.take([[word]])
            before += 1
        }
    }

    private static func isLive(_ words: ArraySlice<String>) -> Bool {
        let text = " \(words.joined(separator: " ")) "
        return live.contains { text.contains(" \($0) ") } || words.last == "live"
    }

    /// In an app or a file, or about something on the screen.
    private static func isElsewhere(_ words: ArraySlice<String>, _ isApp: (String) -> Bool, with more: Set<String> = []) -> Bool {
        let text = " \(words.joined(separator: " ")) "
        if words.contains(where: onScreen.contains) || seen.contains(where: { text.contains(" \($0) ") }) { return true }
        for index in words.indices {
            let after = words[words.index(after: index)...]
            if prepositions.contains(words[index]) || more.contains(words[index]) {
                let place = after.drop { determiners.contains($0) || adjectives.contains($0) }.first ?? ""
                if places.contains(place) || isApp(place) { return true }
            }
            // «Of it», not «while I talk you through it».
            let isPointing = words[index] == "it" ? index > words.startIndex && ["of", "for", "about", "from"].contains(words[index - 1]) : pointing.contains(words[index])
            if isPointing {
                guard let next = after.first else { return true }
                if documents.contains(next) { return true }
            }
        }
        return false
    }

    /// «… and send it to Sam».
    private static func goesOn(_ words: ArraySlice<String>) -> Bool {
        zip(words, words.dropFirst()).contains { ["and", "then"].contains($0) && ["send", "email", "share", "save", "export", "print", "open", "post", "paste", "put", "then"].contains($1) }
    }

    private static func tellsOfAStep(_ words: [String]) -> Bool {
        var reader = EnglishReader(words)
        while reader.take(GrammarTables.leadingFillers + EnglishSpeech.names) {}
        return reader.after(ofAStep) != nil && !words.contains("drawing") && Set(words).isDisjoint(with: ["whiteboard", "board"])
    }

    // MARK: - Words

    private static let openers = EnglishSpeech.phrases([
        "open", "open up", "reopen", "show", "show me", "bring up", "bring back", "pull up", "start", "start up", "launch", "put up", "give me", "get", "get me", "turn on", "switch on", "use", "set up", "create", "make",
    ])
    private static let boards = EnglishSpeech.phrases(["whiteboard", "white board", "board", "blackboard", "drawing board"])
    private static let drawing = EnglishSpeech.phrases(["draw", "draw up", "draw out", "draw me", "sketch", "sketch out", "sketch up", "sketch me"])
    private static let makers = EnglishSpeech.phrases([
        "make", "make me", "make us", "create", "create me", "build", "build me", "generate", "generate me", "prepare", "prepare me", "put together", "do", "do me", "produce", "design", "give me", "whip up", "come up with", "start", "set up",
    ])
    private static let wishes = EnglishSpeech.phrases(["I want", "I need", "I'd like", "I would like", "we need", "let me have", "let me get"])
    private static let onTheBoardItself = EnglishSpeech.phrases(["on the whiteboard", "on the board", "on a whiteboard", "on the white board"])
    private static let asVerbs = [["diagram"], ["diagram", "out"], ["flowchart"]].sorted { $0.count > $1.count }
    private static let diagrams = EnglishSpeech.phrases([
        "diagram", "diagrams", "flowchart", "flow chart", "flow diagram", "block diagram", "tree diagram", "mind map", "mindmap", "mental map", "concept map", "conceptual map", "idea map", "sequence diagram", "process diagram", "org chart",
    ])
    private static let shapes = EnglishSpeech.phrases(EnglishSpeech.each(["in a", "as a", "into a", "on a", "on the"], ["diagram", "flowchart", "flow chart", "mind map", "whiteboard", "board"]))
    private static let determiners: Set<String> = ["the", "a", "an", "this", "that", "my", "our", "your", "me", "us", "another", "some", "one", "these", "those", "two", "both"]
    private static let adjectives: Set<String> = [
        "new", "live", "blank", "empty", "fresh", "simple", "quick", "little", "small", "big", "large", "nice", "good", "basic", "detailed", "rough", "clear", "short", "clean", "complete", "whole", "entire", "drawing", "visual",
    ]
    private static let connectors: Set<String> = [
        "of", "for", "about", "on", "showing", "that", "which", "explaining", "describing", "illustrating", "representing", "comparing", "covering", "depicting", "mapping", "to", "with", "how", "where", "in", "from", "around", "based", "breaking",
    ]
    private static let live: [String] = EnglishSpeech.each(["while", "as", "whilst"], ["i", "we"], [
        "talk", "speak", "explain", "describe", "go", "think", "present", "say", "tell", "walk", "talk you through", "m talking", "am talking", "re talking", "are talking", "m speaking", "am speaking", "m explaining", "am explaining", "m describing", "re speaking", "m telling", "discuss", "re discussing",
    ]) + EnglishSpeech.each(["while", "as"], ["im", "you listen"]) + EnglishSpeech.each(["what", "everything", "whatever"], ["i", "we"], [
        "say", "m saying", "am saying", "re saying", "are saying", "tell you", "m telling you", "describe", "m describing", "explain", "m explaining", "discuss", "re discussing", "talk about", "m talking about", "re talking about",
    ]) + ["what im saying", "what im telling you", "in real time", "on the fly", "what were saying"]
    private static let prepositions: Set<String> = ["in", "on", "into", "onto", "using", "with", "inside", "within"]
    private static let places: Set<String> = [
        "word", "excel", "powerpoint", "keynote", "pages", "numbers", "notes", "note", "miro", "figma", "figjam", "canva", "freeform", "notion", "visio", "lucidchart", "excalidraw", "obsidian", "photoshop", "illustrator", "safari", "chrome", "google", "terminal",
        "document", "doc", "docs", "file", "sheet", "sheets", "spreadsheet", "slide", "slides", "presentation", "folder", "desktop", "email", "mail", "message", "paper", "python", "html", "code", "textedit", "browser", "powerpoints", "markdown", "mermaid", "drawio",
    ]
    private static let onScreen: Set<String> = ["screen", "selected", "selection", "highlighted", "pdf", "attachment", "attached", "screenshot"]
    private static let seen = ["you see", "you can see", "i see", "i m looking at", "im looking at", "in front of me", "in front of you"]
    private static let pointing: Set<String> = ["this", "that", "these", "those"]
    private static let documents: Set<String> = [
        "page", "article", "document", "doc", "file", "text", "site", "website", "tab", "table", "sheet", "email", "mail", "chat", "window", "video", "note", "thread", "message", "paragraph", "post", "folder", "code", "spreadsheet", "paper", "slide", "book", "pdf",
    ]

    private static let boardNames = EnglishSpeech.phrases(["board", "whiteboard", "white board", "diagram", "flowchart", "flow chart"])
    /// Once the board no longer listens these may be another app's.
    private static let drawingNames = EnglishSpeech.phrases(["drawing", "sketch", "map", "mind map", "mindmap", "concept map", "chart"])
    private static let onTheBoard: [([[String]], [[String]], BoardCommand)] = [
        (EnglishSpeech.phrases(["close", "close down", "close up", "hide", "dismiss", "remove", "get rid of", "put away", "take away", "shut", "shut down", "exit", "quit"]), [["down"], ["away"], ["up"]], .close),
        (EnglishSpeech.phrases(["copy", "copy me"]), [], .copy),
        (EnglishSpeech.phrases(["clear", "clear off", "erase", "wipe", "wipe off", "empty", "reset", "delete", "clean", "clean off", "clean up"]), [["clean"], ["off"], ["out"], ["completely"]], .clear),
        (EnglishSpeech.phrases(["stop", "pause", "freeze", "finish", "stop with", "end"]), [], .stop),
        (EnglishSpeech.phrases(["resume", "continue", "continue with", "unpause", "go on with", "carry on with", "keep going with", "go back to", "keep working on"]), [], .resume),
    ]

    private static func set(_ phrases: [String]) -> Set<String> { Set(EnglishSpeech.phrases(phrases).map { $0.joined(separator: " ") }) }
    private static let stops = set(
        EnglishSpeech.each(["I'm", "I am", "we're", "we are"], ["done", "finished", "all done"], ["", "talking", "speaking", "drawing", "explaining", "with the diagram", "with the board", "with the whiteboard", "with the drawing"])
            + EnglishSpeech.each(["that's", "that is"], ["enough", "all", "enough drawing"]) + ["that'll be all", "that will be all", "that'll do", "stop drawing", "don't draw anymore", "don't draw any more", "do not draw anymore", "no more drawing"]
            + EnglishSpeech.each(["the diagram", "the drawing", "the flowchart", "the board"], ["is"], ["done", "finished", "complete"]))
    private static let undoes = set(
        ["undo", "undo that", "undo it", "undo last", "take that back", "take it back", "scratch that", "go back", "go back one", "go back one step", "go back a step", "undo that last one"]
            + EnglishSpeech.each(["undo", "remove", "delete", "erase", "take back", "take out", "take away", "get rid of", "scratch"], ["the last"], ["one", "thing", "box", "bit", "part", "change", "addition", "arrow"]) + ["undo the last step", "undo the last edit"])
    private static let clears = set(
        EnglishSpeech.each(["clear", "erase", "delete", "wipe", "remove"], ["everything", "it all", "all of it"])
            + ["clear all", "start over", "start over from scratch", "start again from scratch", "start all over", "start all over again", "start from scratch", "start fresh", "begin again from scratch", "new diagram", "a new diagram", "new board", "wipe it clean"])
    private static let resumes = set(
        EnglishSpeech.each(["keep", "keep on", "continue", "resume", "carry on", "go on", "go back to", "start", "get back to"], ["drawing"], ["", "again"]) + ["draw again", "draw some more", "continue to draw", "start to draw again"]).subtracting(["start drawing"])
    /// «Then you start over», «you can start over»: a step of what is being told.
    private static let ofAStep = EnglishSpeech.phrases(["then", "and then", "after that", "next", "next up", "and", "you can", "you could", "we can", "we could", "can we", "can I", "finally", "at the end", "if you can", "if you could"])

    private static let changing = EnglishSpeech.phrases([
        "add", "put", "put in", "insert", "include", "remove", "delete", "erase", "take out", "take away", "get rid of", "move", "connect", "disconnect", "link", "unlink", "join", "merge", "split", "separate", "rename", "change", "fix", "correct", "replace", "edit", "make",
        "swap", "draw", "turn", "color", "colour", "attach", "shorten", "label", "reverse", "flip", "drop", "shift", "resize",
    ])
    private static let parts: Set<String> = ["box", "boxes", "arrow", "arrows", "node", "nodes", "branch", "branches", "title", "diagram", "whiteboard", "flowchart", "bubble", "bubbles", "connector", "connectors"]
}
