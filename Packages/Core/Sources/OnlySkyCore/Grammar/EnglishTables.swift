// OnlySkyCore — the instant commands in English: every way of saying each of them, normalised.
//
// Built from pieces, because English speakers change the small words freely ("close this tab", "shut the current tab"). A phrase is
// `certain` when only a computer can be meant, `everyday` when people say it to each other too ("copy that", "take me back").
//
// Left out on purpose: "next page" (often a button), "close this window" (⌘W may close only a tab), "last tab" and "the third tab" (the
// shortcut is not the same in every app), "make it bigger" and "redo this" (of what?), bare "forward" (in Mail it forwards).
import OnlySkyContract

enum EnglishTables {
    private static func table(_ entries: [([String], ScreenCommand)]) -> [String: [Action]] {
        var table: [String: [Action]] = [:]
        for (phrases, command) in entries {
            for phrase in phrases {
                precondition(table[phrase] == nil || table[phrase] == command.actions, "two meanings for: \(phrase)")
                table[phrase] = command.actions
            }
        }
        return table
    }

    private enum ScreenCommand {
        case newTab, closeTab, reopenTab, nextTab, previousTab, newWindow, back, forward, reload, top, bottom, pageDown, pageUp
        case copy, paste, cut, undo, redo, save, saveAs, selectAll, find, zoomIn, zoomOut, zoomReset, fullScreen, enter, tab, escape, space

        var actions: [Action] {
            let (modifiers, key): (Set<Modifier>, String) = switch self {
            case .newTab: ([.cmd], "t")
            case .closeTab: ([.cmd], "w")
            case .reopenTab: ([.cmd, .shift], "t")
            case .nextTab: ([.ctrl], "tab")
            case .previousTab: ([.ctrl, .shift], "tab")
            case .newWindow: ([.cmd], "n")
            case .back: ([.cmd], "[")
            case .forward: ([.cmd], "]")
            case .reload: ([.cmd], "r")
            case .top: ([.cmd], "up")
            case .bottom: ([.cmd], "down")
            case .pageDown: ([], "pagedown")
            case .pageUp: ([], "pageup")
            case .copy: ([.cmd], "c")
            case .paste: ([.cmd], "v")
            case .cut: ([.cmd], "x")
            case .undo: ([.cmd], "z")
            case .redo: ([.cmd, .shift], "z")
            case .save: ([.cmd], "s")
            case .saveAs: ([.cmd, .shift], "s")
            case .selectAll: ([.cmd], "a")
            case .find: ([.cmd], "f")
            case .zoomIn: ([.cmd], "=")
            case .zoomOut: ([.cmd], "-")
            case .zoomReset: ([.cmd], "0")
            case .fullScreen: ([.ctrl, .cmd], "f")
            case .enter: ([], "return")
            case .tab: ([], "tab")
            case .escape: ([], "escape")
            case .space: ([], "space")
            }
            return [.key(KeyChord(modifiers: modifiers, key: key))]
        }
    }

    // MARK: Pieces

    private static let make = ["open", "open up", "create", "make", "start", "add"]
    private static let give = ["give me", "get me"]
    private static let goTo = ["go to", "move to", "switch to", "jump to", "skip to", "go over to", "move over to", "switch over to"]
    private static let goBackTo = ["go back to", "switch back to", "move back to", "jump back to", "return to"]
    private static let press = ["press", "hit", "push", "tap"]
    private static let thisOne = ["", "the", "this", "that", "my", "the current", "this current", "current"]
    private static let page = ["page", "tab", "site", "website", "browser", "web page", "webpage"]
    private static let documents = ["page", "document", "doc", "file", "website", "site", "article", "list"]
    private static let aBit = ["", "a bit", "a little", "a little bit", "a tad", "slightly", "more", "a bit more", "a little more", "a little bit more", "some more", "further", "a bit further", "a little further"]

    private static let topOf = EnglishSpeech.each(["the top", "the very top", "the beginning", "the start"], ["of"], ["the", "this", "my"], documents)
    private static let endOf = EnglishSpeech.each(["the bottom", "the very bottom", "the end"], ["of"], ["the", "this", "my"], documents)
    private static let scrollAll = ["scroll", "scroll back", "scroll all the way", "scroll right"]
    private static let goAll = ["go", "go back", "go all the way", "go right"]

    // MARK: Phrases

    /// Whole-utterance commands that only a computer can be meant by.
    static let certain: [String: [Action]] = table([
        // Tabs and windows.
        (["new tab", "new blank tab"] + EnglishSpeech.each(make, ["a new", "new", "another", "a blank", "a fresh", "an empty", "a new blank", "a new empty"], ["tab"]), .newTab),
        (EnglishSpeech.each(["close", "shut"], thisOne, ["tab"]), .closeTab),
        (EnglishSpeech.each(["reopen", "re open", "restore", "bring back", "get back", "undo close", "undo closing"],
              ["", "the", "that", "my", "last", "the last", "my last", "closed", "the closed", "last closed", "the last closed", "my last closed", "the recently closed", "the most recently closed"], ["tab"])
            + EnglishSpeech.each(["reopen", "re open", "restore", "bring back", "get back"], ["the tab", "that tab", "the last tab"], ["i closed", "i just closed", "i ve just closed"]), .reopenTab),
        (EnglishSpeech.each([""] + goTo + ["show", "show me"], ["the next", "next"], ["tab"]) + EnglishSpeech.each([""] + goTo, ["the tab"], ["on the right", "to the right"])
            + ["go forward a tab", "go forward one tab", "move one tab right", "move one tab to the right", "go one tab right", "go one tab to the right", "move to the right tab"], .nextTab),
        (EnglishSpeech.each([""] + goTo + goBackTo + ["show", "show me"], ["the previous", "previous", "my previous"], ["tab"]) + EnglishSpeech.each([""] + goTo + goBackTo, ["the tab"], ["on the left", "to the left"])
            + ["go back a tab", "go back one tab", "back one tab", "move one tab left", "move one tab to the left", "go one tab left", "go one tab to the left", "move to the left tab"], .previousTab),
        (["new window"] + EnglishSpeech.each(["open", "open up", "create", "make", "start"], ["a new", "new"], ["window"]), .newWindow),
        // The web.
        (["back", "go back", "navigate back", "previous page", "the previous page", "go back a page", "go back one page", "back a page", "back one page"]
            + EnglishSpeech.each(["go to", "go back to", "return to", "take me back to"], ["the previous", "previous"], ["page"]), .back),
        (["go forward", "navigate forward", "go forward a page", "go forward one page", "forward one page", "forward a page"], .forward),
        (["reload", "refresh"] + EnglishSpeech.each(["reload", "refresh"], thisOne + ["the whole"], page) + ["reload this", "refresh this"], .reload),
        // A page or a document.
        (["go to top", "go to the top", "scroll to top", "back to top", "back to the top", "go back to top", "top of page", "top of the page"]
            + EnglishSpeech.each(scrollAll, ["to", "up to"], ["the top", "the very top", "the beginning", "the start"] + topOf) + EnglishSpeech.each(goAll, ["to", "up to"], ["the top", "the very top"] + topOf)
            + EnglishSpeech.each(["jump to", "jump back to", "take me to", "take me back to", "return to", "back to"], topOf) + ["scroll all the way up", "scroll back all the way up", "scroll all the way back up"], .top),
        (["go to bottom", "scroll to bottom", "bottom of page", "bottom of the page", "end of the page"]
            + EnglishSpeech.each(scrollAll, ["to", "down to"], ["the bottom", "the very bottom", "the end"] + endOf) + EnglishSpeech.each(goAll, ["to", "down to"], ["the bottom", "the very bottom"] + endOf)
            + EnglishSpeech.each(["jump to", "jump down to", "take me to", "take me down to"], endOf) + ["scroll all the way down", "scroll back all the way down"], .bottom),
        (["page down", "one page down", "a page down", "down a page", "down one page"] + EnglishSpeech.each(["scroll", "go", "move"], ["a page down", "one page down", "down a page", "down one page", "down by a page", "down by one page"]), .pageDown),
        (["page up", "one page up", "a page up", "up a page", "up one page"] + EnglishSpeech.each(["scroll", "go", "move"], ["a page up", "one page up", "up a page", "up one page", "back up a page", "up by a page", "up by one page"]), .pageUp),
        // Editing.
        (["copy", "copy this"] + EnglishSpeech.each(["copy"], ["", "the", "this"], ["selected text", "selection", "highlighted text"]) + ["copy this text", "copy what s selected", "copy what i selected", "copy what i ve selected"], .copy),
        (["paste", "paste here", "paste from clipboard", "paste from the clipboard", "paste the clipboard", "paste the text", "paste the copied text", "paste the text here"], .paste),
        (["cut"] + EnglishSpeech.each(["cut"], ["", "the", "this"], ["selected text", "selection", "highlighted text"]), .cut),
        (["undo", "undo that", "undo it", "undo this", "undo what i just did", "undo that last change"] + EnglishSpeech.each(["undo"], ["the last", "my last", "last", "that", "the"], ["change", "action", "edit", "step"]), .undo),
        (["redo", "redo that"] + EnglishSpeech.each(["redo"], ["the last", "my last", "last", "that", "the"], ["change", "action", "edit", "step"]), .redo),
        (["save", "save changes", "save the changes", "save my changes", "save my work"] + EnglishSpeech.each(["save"], ["", "the", "this", "my", "the current"], ["file", "document", "doc"]), .save),
        (["save as"], .saveAs),
        (["select all", "select everything", "select it all", "select all of it", "highlight all", "highlight everything", "select all text", "select all the text", "select all of the text"]
            + EnglishSpeech.each(["select everything on", "select everything in", "select the whole", "select the entire"], ["the page", "this page", "page", "the document", "this document", "document"]), .selectAll),
        (["find", "search", "find in page", "open find", "open the find bar", "show the find bar"]
            + EnglishSpeech.each(["search", "search in", "search on", "search within", "find in", "find on", "find something on", "find something in", "search for something on", "look for something on", "search for something in"],
                   ["the", "this"], ["page", "document"]), .find),
        // View.
        (EnglishSpeech.each(["zoom in", "zoom back in"], aBit) + EnglishSpeech.each(["increase", "raise"], ["zoom", "the zoom", "the zoom level"])
            + EnglishSpeech.each(["make"], ["the page", "this page", "the whole page"], ["bigger", "larger", "a bit bigger", "a little bigger", "a bit larger", "a little larger"]) + ["enlarge the page", "enlarge this page"], .zoomIn),
        (EnglishSpeech.each(["zoom out", "zoom back out"], aBit) + EnglishSpeech.each(["decrease", "reduce", "lower"], ["zoom", "the zoom", "the zoom level"])
            + EnglishSpeech.each(["make"], ["the page", "this page", "the whole page"], ["smaller", "a bit smaller", "a little smaller"]), .zoomOut),
        (EnglishSpeech.each(["reset"], ["zoom", "the zoom", "the zoom level"]) + ["actual size", "normal zoom", "default zoom", "zoom to normal", "zoom back to normal", "back to normal zoom", "go back to normal zoom"]
            + EnglishSpeech.each(["zoom", "zoom to", "zoom back to", "set zoom to", "set the zoom to", "reset the zoom to"], ["100", "100 percent", "one hundred percent", "a hundred percent"]), .zoomReset),
        (EnglishSpeech.each(["", "go", "go to", "go into", "make it", "make this", "make the window", "make this window", "enter", "enter into", "switch to", "turn on", "toggle", "put it in", "put this in", "view in", "view it in", "view this in"],
              ["full screen", "fullscreen"], ["", "mode"])
            + EnglishSpeech.each(["exit", "leave", "get out of", "come out of", "go out of", "turn off", "quit", "end"], ["", "the"], ["full screen", "fullscreen"], ["", "mode"]), .fullScreen),
        // Single keys.
        (["enter"] + EnglishSpeech.each(press, ["", "the"], ["enter", "return"], ["", "key", "button"]), .enter),
        (EnglishSpeech.each(press, ["tab", "the tab key", "tab key"]), .tab),
        (["escape"] + EnglishSpeech.each(press, ["", "the"], ["escape", "esc"], ["", "key", "button"]), .escape),
        (EnglishSpeech.each(press, ["", "the"], ["space", "space bar", "spacebar", "space key"]), .space),
    ])

    /// The ones said to people as often, or that lean on what was just talked about: the addressee is still to be checked.
    static let everyday: [String: [Action]] = table([
        (["open a tab", "open up a tab", "i need a new tab"] + EnglishSpeech.each(give, ["a new", "another", "a fresh"], ["tab"]), .newTab),
        (EnglishSpeech.each(give, ["a new"], ["window"]), .newWindow),
        (["take me back"], .back),
        (["reload it", "refresh it"], .reload),
        (["go to the beginning", "go to the start", "go back to the beginning", "go back to the start", "all the way up", "to the top"]
            + EnglishSpeech.each(["take me to", "take me back to", "jump to", "jump back to", "head to", "return to"], ["the top", "the beginning", "the start"]), .top),
        (["go to the end", "all the way down", "to the bottom"] + EnglishSpeech.each(["take me to", "jump to", "head to", "take me down to", "jump down to"], ["the bottom", "the end"]), .bottom),
        (["copy that", "copy it", "copy that text"], .copy),
        (["paste it", "paste this", "paste that", "paste it here", "paste this here", "paste that here", "paste it in", "paste that in", "paste what i copied", "paste what i just copied", "paste what i ve copied"], .paste),
        (["cut this", "cut it", "cut that", "cut this text"], .cut),
        (["save it", "save this", "save that"], .save),
        (["normal size", "original size"], .zoomReset),
        (["make everything bigger", "make everything larger"], .zoomIn),
        (["make everything smaller"], .zoomOut),
    ])

    /// Phrases that name one of these are about the Mac with loose words around too ("now close this tab"). The rest are not: "let's
    /// go back", "just copy", "now press enter" are said to people.
    static let screenWords: Set<String> = [
        "tab", "window", "page", "screen", "fullscreen", "zoom", "reload", "refresh", "undo", "redo", "website", "webpage", "site", "browser", "scroll", "clipboard",
        "windows", "desktop", "brightness", "screenshot", "downloads", "apps",
    ]
    /// Alone they are commands after "can you" as well.
    static let clearSingleWords: Set<String> = ["undo", "redo", "reload", "refresh", "fullscreen", "zoom", "minimize", "minimise", "maximize", "maximise", "screenshot"]
    static let keyVerbs = Set(press)

    // MARK: Scrolling

    static let scrollVerbs = OpenMicTables.longestFirst(["scroll"])
    /// Only with a direction: they move people too.
    static let goVerbs = OpenMicTables.longestFirst(["go", "move"])
    static let keepScrolling = OpenMicTables.longestFirst(["keep scrolling", "keep on scrolling", "continue scrolling", "carry on scrolling", "scroll on"])
    static let directions: [(words: [String], direction: ScrollDirection)] = [
        (["to", "the", "left"], .left), (["to", "the", "right"], .right), (["towards", "the", "bottom"], .down), (["towards", "the", "top"], .up), (["down"], .down), (["downwards"], .down), (["downward"], .down),
        (["up"], .up), (["upwards"], .up), (["upward"], .up), (["left"], .left), (["leftwards"], .left), (["right"], .right), (["rightwards"], .right),
    ]
    static let scrolledThings = OpenMicTables.longestFirst(["the page", "this page", "page", "the screen", "this", "it"])
    static let smallAmounts: Set<String> = [
        "a bit", "a little", "a little bit", "a tad", "a touch", "a smidge", "slightly", "some", "a bit more", "a little more", "a little bit more", "some more", "a tad more", "slightly more", "a bit further",
        "a little further", "a little bit further", "slightly further", "a notch", "a wee bit", "on",
    ]
    static let largeAmounts: Set<String> = [
        "a lot", "a lot more", "lots", "much more", "more", "further", "farther", "a lot further", "much further", "quite a bit", "quite a bit more", "quite a lot", "a good bit", "loads", "a ton", "a whole lot", "a bunch", "way",
        "even more", "even further", "way more",
    ]
    static let countPhrases: [String: Int] = [
        "once": 1, "twice": 2, "a couple": 2, "a couple of": 2, "a few": 3, "a few more": 3, "a couple more": 2, "several": 5, "one more": 1,
    ]
    static let countNouns: Set<String> = ["times", "time", "lines", "line", "steps", "step", "clicks", "click", "notches", "notch", "ticks", "tick"]
    /// Numbers as recognition writes them; only right before one of `countNouns` ("scroll down to times").
    static let soundAlikeNumbers: [String: Int] = ["to": 2, "too": 2, "for": 4, "ate": 8, "won": 1]
    static let numbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
        "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "a hundred": 100, "one hundred": 100,
    ]

    // MARK: Opening

    enum OpenVerb {
        /// "Open", "launch": any app.
        case open
        /// "Switch to": not a language, a mode, an account.
        case change
        /// "Pull up", "bring up": also a subject, the volume.
        case show
        /// "Start", "run", "fire up": also a car, a timer, a script.
        case start
        /// "Go to", "take me to": also a place.
        case go
    }
    static let openVerbs: [(words: [String], verb: OpenVerb)] = {
        let table: [(OpenVerb, [String])] = [
            (.open, ["open", "open up", "launch", "open me", "open me up"]),
            (.change, ["switch to", "switch over to", "switch back to", "switch me to", "swap to", "swap over to", "change to", "change over to"]),
            (.show, ["pull up", "bring up", "bring back up", "bring", "pull"]),
            (.start, ["start", "start up", "run", "load", "load up", "fire up", "boot up"]),
            (.go, ["go to", "go back to", "go over to", "go into", "jump to", "jump over to", "jump back to", "head to", "head over to", "head back to", "hop over to", "hop to", "take me to", "take me back to", "take me over to",
                   "move to", "move over to", "go on", "get me to", "bring me to", "bring me back to"]),
        ]
        return table.flatMap { verb, phrases in phrases.map { (OpenMicTables.words($0), verb) } }.sorted { $0.0.count > $1.0.count }.map { (words: $0.0, verb: $0.1) }
    }()
    /// "Pull my calendar up", "bring Safari to the front": what ends the order for the verbs that need it.
    static let splitEndings = OpenMicTables.longestFirst(["up", "to the front", "to front", "forward", "to the foreground", "into view"])
    static let nameArticles: Set<String> = ["the", "my", "a", "an", "our"]
    static let appNouns: Set<String> = ["app", "application", "program", "programme"]
    static let calledWords: Set<String> = ["called", "named"]

    /// Spoken names that `GrammarTables.appAliases` does not have; several are words of every day, so they count only after a verb that
    /// opens.
    static let names: [String: String] = [
        "clock": "Clock", "books": "Books", "apple books": "Books", "ibooks": "Books", "stocks": "Stocks", "voice memos": "Voice Memos", "voice memo": "Voice Memos", "find my": "Find My", "freeform": "Freeform",
        "passwords": "Passwords", "stickies": "Stickies", "sticky notes": "Stickies", "chess": "Chess", "dictionary": "Dictionary", "quicktime": "QuickTime Player", "quick time": "QuickTime Player",
        "quicktime player": "QuickTime Player", "imovie": "iMovie", "garageband": "GarageBand", "garage band": "GarageBand", "system preferences": "System Settings", "mac settings": "System Settings",
        "imessage": "Messages", "imessages": "Messages", "face time": "FaceTime", "disk utility": "Disk Utility", "keychain access": "Keychain Access", "photo booth": "Photo Booth", "font book": "Font Book",
        "image capture": "Image Capture", "apple calendar": "Calendar", "apple photos": "Photos", "apple messages": "Messages", "apple reminders": "Reminders", "apple weather": "Weather", "apple tv": "TV",
        "microsoft word": "Microsoft Word", "microsoft excel": "Microsoft Excel", "microsoft outlook": "Microsoft Outlook", "microsoft teams": "Microsoft Teams", "microsoft powerpoint": "Microsoft PowerPoint",
        "power point": "Microsoft PowerPoint", "what s app": "WhatsApp", "whats app": "WhatsApp", "chat gpt": "ChatGPT",
    ]
    /// "My email" is the app that has it; "the email" is one of them.
    static let mailWords: Set<String> = ["email", "emails", "e mail", "e mails"]
    /// Names that are things on a table with an article or loose words around: "now open the books".
    static let tableThings: Set<String> = ["books", "chess", "dictionary"]
    /// Names that "bring up" and "pull up" do not open: a subject, a volume.
    static let shownThings: Set<String> = ["music", "word", "numbers", "books", "stocks", "messages", "reminders", "pages", "podcasts", "contacts", "chess", "passwords"]
    /// Everyday names that "start" still opens.
    static let startable: Set<String> = ["word", "teams", "arc", "calculator", "preview", "facetime", "activity monitor"]

    /// Words that show what is opened is not an app, whatever its capitals ("Open Source", "Open Your Eyes"). Only for names Core does not
    /// know, and only in English: `GrammarTables.openRefusedWords` count too.
    static let refusedNameWords: Set<String> = [
        // Whose, which, how many, where, when.
        "your", "his", "her", "their", "our", "its", "my", "the", "a", "an", "some", "any", "every", "each", "all", "both", "one", "ones", "two", "three", "other", "others", "another", "something", "anything", "everything",
        "nothing", "someone", "everyone", "everybody", "me", "us", "him", "them", "you", "these", "those", "what", "which", "who", "how", "here", "there", "now", "again", "later", "soon", "today", "tonight", "tomorrow",
        "yesterday", "first", "second", "third", "next", "last", "previous", "same", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "morning", "evening", "till", "until", "when", "while", "if",
        "before", "after", "about", "as", "at", "by", "to", "not", "no", "yes", "up", "down", "wide", "out", "off", "over", "late", "early", "but", "so", "is", "are", "was", "please", "than", "instead",
        // Things on a Mac that are not apps.
        "downloads", "download", "documents", "docs", "desktop", "trash", "bin", "files", "folders", "bookmarks", "bookmark", "history", "inbox", "menu", "menus", "sidebar", "toolbar", "dock", "links", "image", "images",
        "picture", "pictures", "photo", "video", "videos", "attachment", "attachments", "emails", "message", "tabs", "windows", "browser", "preferences", "options", "board", "whiteboard", "drawing", "clipboard", "camera", "webcam",
        "microphone", "bluetooth", "wifi", "wi", "fi", "search", "results", "article", "post", "chat", "conversation", "thread", "profile", "account", "playlist", "song", "album", "presentation", "spreadsheet", "slide", "slides",
        // Things in a room, and "open" as an adjective.
        "door", "doors", "gate", "box", "bottle", "jar", "can", "drawer", "fridge", "oven", "garage", "car", "trunk", "boot", "bag", "envelope", "letter", "present", "curtains", "blinds", "mouth", "eyes", "book", "heart", "hand",
        "hands", "arms", "mind", "source", "sourced", "house", "bar", "air", "question", "questions", "day", "night", "enrollment", "enrolment", "world", "mic", "relationship", "sesame", "space", "sea", "water", "fire", "season", "office",
        "hours", "business", "public", "wound", "marriage", "ended", "access", "standard", "standards", "issue", "issues", "ticket", "tickets", "order", "orders", "position", "positions", "case", "invitation", "minded", "plan", "road",
        // After "launch" and "switch to".
        "party", "time", "date", "event", "week", "code", "codes", "campaign", "rocket", "missile", "missiles", "product", "attack", "dark", "light", "mode", "modes", "view", "layout", "theme", "keyboard", "language", "english",
        "italian", "french", "german", "spanish", "portuguese", "voice", "audio", "speaker", "speakers", "headphones", "airplane", "landscape", "portrait", "user", "users", "channel", "gears", "topic", "subject", "side", "sides", "screen",
        "full", "decaf", "tea", "coffee", "gas", "manual", "automatic", "caps", "lock", "slow", "fast", "silent",
    ]
    /// "Make a new Safari window": what may stand around the name.
    static let windowMakers: Set<String> = ["open", "create", "make", "start", "launch", "add", "give", "get"]
    static let windowDeterminers: Set<String> = ["a", "an", "new", "another", "fresh", "blank", "empty"]
    static let windowPrepositions: Set<String> = ["in", "on", "with", "of", "inside"]

    // MARK: Stops

    /// Whole utterances that stop, besides `GrammarTables.stopPhrases`. They are not there because those drop a task whatever follows:
    /// "enough money for the trip?" does not.
    static let stopPhrases: Set<String> = Set(EnglishSpeech.phrases([
        "stop that", "stop this", "stop it now", "stop right now", "stop right there", "stop immediately", "stop at once", "stop there", "stop here", "stop doing that", "stop doing this", "stop what you're doing", "stop everything now",
        "stop all of it", "stop all that", "enough", "enough already", "that's enough", "that is enough", "that's enough now", "cut it out", "knock it off", "quit it", "forget it", "forget about it", "forget that", "nevermind", "never mind that",
        "don't bother", "drop it", "halt everything",
    ]).map { $0.joined(separator: " ") })
    /// Stops only while a task runs: idle, "cancel that" may be about an order or a meeting.
    static let runningStopPhrases: Set<String> = ["cancel that", "cancel it", "cancel this", "cancel everything", "cancel the task", "cancel this task", "stop the task", "stop this task", "abort the task", "abort that", "cancel all of it"]
    /// What people put before "stop"; not "oh" ("oh, stop" is a manner of speaking).
    static let stopLeads = EnglishSpeech.phrases([
        "can you", "could you", "would you", "will you", "can you just", "could you just", "would you just", "you can", "you should", "you need to", "just", "no", "no no", "wait", "hey", "please", "ok", "okay", "alright", "all right", "now", "I want you to",
        "I'd like you to", "I need you to", "hold on", "yeah", "well", "right",
    ])
}
