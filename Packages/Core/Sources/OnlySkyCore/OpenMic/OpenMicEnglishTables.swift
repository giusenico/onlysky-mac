// OnlySkyCore — English tables of the open microphone filter, for what English needs beside the shared tables.
//
// Italian marks an order in the verb ("apri", "aprimi"); English does not: "open", "read", "show" are at once an order, an infinitive,
// a noun and often a past tense. What tells an English order apart is what stands around the verb: an object right after it ("change the
// song"), a thing that only a computer has ("run a speed test"), no other finite verb before the next clause ("share prices fell"), and
// no subject in front of it ("I read the report"). These tables hold those shapes. Same form as `OpenMicTables`: normalised.
//
// Both languages are always heard together, so nothing here may be an everyday Italian word unless the rule that uses it asks for more.
enum OpenMicEnglish {
    // MARK: Which language

    /// English function words that Italian speech does not contain, not even as loanwords ("on line", "log out", "no" are left out, and
    /// so are "come", "do", "so", "me", "all": Italian words too).
    static let marks: Set<String> = [
        "the", "is", "are", "was", "were", "be", "been", "am", "have", "has", "had", "does", "did", "don", "doesn", "didn", "isn", "aren", "wasn",
        "can", "could", "would", "should", "will", "shall", "might", "must", "you", "your", "yours", "he", "she", "his", "her", "him", "we", "our",
        "they", "them", "their", "it", "its", "this", "that", "these", "those", "there", "here", "what", "which", "who", "where", "when", "why",
        "how", "and", "or", "but", "of", "to", "for", "from", "with", "at", "by", "into", "about", "after", "before", "then", "than", "because",
        "if", "not", "never", "always", "some", "any", "every", "my", "mine", "today", "tomorrow", "yesterday", "tonight", "now", "please", "again",
        "also", "too", "very", "really", "let", "got", "going", "want", "need", "think", "know", "said", "an", "new",
    ]

    /// Italian function words: with one of these a sentence that opens with an English verb is Italian ("set a Roma per il film").
    static let italianMarks: Set<String> = [
        "il", "lo", "la", "gli", "le", "di", "del", "dello", "della", "dei", "delle", "per", "con", "su", "sul", "sulla", "che", "non", "un", "uno", "una", "da", "dal", "al", "alla", "nel", "nella", "sono",
    ]

    // MARK: Words before a request

    /// Dropped from the start when a pause follows them ("yes, open it", "listen, save the document"). Without the pause some of them are
    /// the sentence itself ("listen to this", "right click", "look at the page"). None that Italian speech uses too ("ok", "oh").
    static let pausedLeads: [[String]] = OpenMicTables.longestFirst([
        "yes", "yeah", "yep", "yup", "sure", "right", "all right", "alright", "good", "very good", "fine", "great", "perfect", "cool", "nice", "excellent",
        "awesome", "lovely", "wonderful", "well", "so", "but", "listen", "look", "see", "sorry", "excuse me", "come on", "anyway", "hang on", "ok so", "okay so",
        "of course", "got it", "i see", "that s fine", "that s great", "sounds good", "now then",
    ])
    /// The same with no pause, when an English verb follows ("so open the file"). In Italian "so" is "I know", or a misheard "sì".
    static let looseLeads: Set<String> = ["so"]
    /// Words a sentence can open with before a comma that call nobody ("Honestly, …").
    static let openingWords: Set<String> = [
        "sorry", "fine", "honestly", "seriously", "basically", "finally", "first", "second", "meanwhile", "excellent", "wonderful", "hello", "today",
        "tomorrow", "tonight", "yesterday", "later", "obviously", "apparently", "frankly", "hopefully", "luckily", "unfortunately", "sometimes",
        "please", "guess", "remember", "since", "until", "about", "everything", "something", "is", "are", "am", "do", "does", "did", "can", "could",
        "will", "would", "should", "was", "were", "have", "has", "had", "let", "don", "say", "hold", "come", "there", "here", "we", "they", "he", "she",
    ]

    // MARK: Orders

    /// Verbs that give an order with an object right after them ("change the song", "set a timer"), and only then: alone, or before
    /// anything else, they are also Italian loanwords and English nouns ("un set", "order in the court"). `OpenMicTables.englishVerbs`
    /// are orders whatever follows.
    static let objectVerbs: Set<String> = [
        "change", "set", "lower", "raise", "increase", "decrease", "reduce", "shrink", "enlarge", "expand", "magnify", "resize", "update", "order",
        "repeat", "enable", "disable", "activate", "deactivate", "modify", "alter", "erase", "clear", "load", "display", "view", "locate",
    ]
    /// Orders of more than one word that `OpenMicTables.verbPhrases` does not list.
    static let verbPhrases: [[String]] = OpenMicTables.longestFirst([
        "keep going", "carry on", "set up a", "set up the", "zoom in", "zoom out", "fast forward the", "bring up the", "pull up the", "switch on the", "switch off the",
    ])
    /// "Turn the volume up", "turn notifications off", "switch the wifi on": the particle may stand after the object.
    static let splitVerbs: Set<String> = ["turn", "switch"]
    static let splitParticles: Set<String> = ["on", "off", "up", "down"]
    static let splitWindow = 5
    /// Verbs that are also nouns in Italian speech ("un download", "lo show", "il check"): "a", "in" or a name after them says nothing
    /// ("show a Milano") unless the rest is English too.
    static let loanVerbs: Set<String> = [
        "download", "upload", "check", "show", "play", "post", "share", "copy", "print", "list", "stop", "start", "tap", "zoom", "type", "open", "press",
        "hit", "cut", "search", "save", "forward", "mute", "unmute", "pause", "reload", "refresh", "switch", "draft", "sort", "enter", "paste", "undo", "redo", "scroll",
        "set", "update", "order", "display", "view", "clear", "load", "click", "create", "select", "continue", "go",
    ]
    /// Orders that are complete with no object. Not "continue", which stays a question for the judge.
    static let loneVerbs: Set<String> = ["retry"]
    /// What opens an object, beside `OpenMicTables.englishObjectOpeners`.
    static let objectOpeners: Set<String> = [
        "all", "both", "any", "each", "our", "if", "whether", "what", "who", "when", "where", "how", "which", "everything", "something", "anything", "today",
        "yesterday", "online", "next", "previous", "last", "first", "second", "third", "only", "more", "new", "from", "with", "two", "three",
    ]

    // MARK: No order at all

    /// Sentences that start with a listed verb and ask nothing of a Mac, whole: "go figure", "tell me about it".
    static let idioms: Set<String> = [
        "go", "go go", "go go go", "go figure", "go for it", "go on then", "go fish", "tell me about it", "check please", "check mate", "close enough", "close call", "close one",
        "move", "move over", "move along", "move it", "send help", "cut that out", "hit me", "hit me up", "search me", "play nice", "play fair", "play dead",
        "make way", "make love", "stop that now", "stop that right now", "make it stop", "read the room", "read my lips", "show off", "show time",
        "play time", "hit the road", "make it snappy", "make it quick", "repeat that", "repeat that please",
    ]
    /// The same by how they open: a noun ("press conference at ten"), a manner of speaking ("sort of tired"), something only a person can
    /// do for another.
    static let idiomOpeners: [[String]] = OpenMicTables.longestFirst([
        "sort of", "type of", "list of", "copy of", "close to", "close by", "close friend", "close friends", "close family", "close call", "close one", "open house", "open bar", "open air",
        "open minded", "open day", "open season", "play time is", "press conference", "check engine", "start date", "stop sign", "stop signs", "search party",
        "list price", "list prices", "type one diabetes", "type two diabetes", "type 1 diabetes", "type 2 diabetes", "make sure you", "make sure to", "make sure he",
        "make sure she", "make sure they", "make sure we", "make sure nobody", "make up your", "make your mind", "make yourself", "make peace", "make sense", "make do",
        "make friends", "make fun", "save me a seat", "save me a spot", "save me a place", "save me a slice", "save me some", "save some for", "save room", "pick me up", "pick on",
        "cut the crap", "play outside", "stop it", "stop being", "stop by", "switch places", "switch seats", "hit the brakes", "show some respect", "send him in", "send her in",
        "send them in", "put up with", "set the table", "raise the bar", "change the subject", "set foot", "set sail", "make dinner", "make lunch", "make breakfast", "make the bed", "make your bed",
    ])
    /// "Play with me", "play cards with your brother": who plays along.
    static let playmates: Set<String> = ["me", "us", "him", "her", "them", "your", "mom", "mum", "dad", "grandma", "grandpa"]
    /// "Stop crying": what a person does. "Stop recording" is for the Mac.
    static let machineActivities: Set<String> = [
        "recording", "playing", "sharing", "downloading", "uploading", "scrolling", "streaming", "loading", "printing", "syncing", "searching", "typing",
        "writing", "reading", "talking", "speaking", "dictating", "copying", "listening", "working", "everything", "moving", "clicking", "opening", "closing", "sending",
    ]
    /// Verbs that are also nouns: with another finite verb soon after and nothing between, they are the subject ("share prices fell").
    static let nounVerbs: Set<String> = [
        "share", "show", "start", "download", "upload", "print", "press", "cut", "list", "copy", "post", "click", "tap", "hit", "zoom", "draft", "order", "update",
        "display", "view", "search",
    ]
    /// What follows them is a text, which may start with any word.
    static let writingVerbs: Set<String> = ["type", "write", "reply", "respond", "answer", "say", "tell", "enter", "insert", "paste", "translate"]
    static let finiteVerbs: Set<String> = [
        "is", "are", "was", "were", "has", "had", "isn", "aren", "wasn", "weren", "doesn", "didn", "fell", "rose", "went", "goes", "looks", "looked",
        "seems", "seemed", "sounds", "started", "starts", "ended", "ends", "will", "won", "got", "gets", "came", "comes", "takes", "took",
    ]
    /// Another clause begins: the finite verbs after it are its own ("open the file that is…").
    static let clauseWords: Set<String> = [
        "if", "whether", "that", "what", "who", "which", "when", "where", "how", "why", "and", "then", "because", "but", "or", "so", "while", "until", "as",
        "i", "you", "he", "she", "we", "they", "it", "there",
    ]

    // MARK: Verbs of every day

    /// Things that are only on a computer, as `OpenMicTables.macThings`. Not "window", "photo", "video", "message".
    static let macThings: Set<String> = OpenMicTables.macThings.union([
        "folder", "folders", "document", "documents", "emails", "mail", "page", "pages", "site", "website", "websites", "tabs", "apps", "application", "applications",
        "screen", "screenshots", "table", "chart", "graph", "code", "cell", "cells", "column", "columns", "links", "text", "form", "presentation", "slide",
        "slides", "downloads", "history", "extension", "extensions", "button", "spreadsheet", "inbox", "notifications", "attachment", "attachments", "clipboard",
        "cursor", "desktop", "pdfs", "wi", "backup", "update", "updates", "settings", "script", "macro", "shortcut", "terminal",
    ])
    /// Verbs that people also say to each other all day, and the shapes in which they are a request (`OpenMicTables.roomVerbs`).
    static let roomVerbs: [OpenMicTables.RoomVerb] = {
        typealias Verb = OpenMicTables.RoomVerb
        let determiners = OpenMicTables.englishObjectOpeners.union(["a", "all", "both", "today", "two", "our"])
        let persons = ["me", "at me", "at him", "at her", "at them", "at us", "at you", "how", "what", "who", "out", "after", "here", "there", "like"]
        return [
            Verb(imperative: "run", needs: macThings.union(["it", "test", "command", "program", "scan", "query", "analysis", "diagnostics", "build"]), never: [
                "it by", "it past", "for", "to", "away", "along",
            ]),
            Verb(imperative: "install", next: determiners.union(GrammarTables.softwareNames).union(["new", "any"])),
            Verb(imperative: "reinstall", next: determiners.union(GrammarTables.softwareNames)),
            Verb(imperative: "restart", next: determiners.union(GrammarTables.softwareNames)),
            Verb(imperative: "reboot", next: determiners),
            Verb(imperative: "filter", next: determiners.union(["by", "out", "only", "yesterday", "unread"])),
            Verb(imperative: "fix", needs: macThings.union([
                "it", "error", "errors", "typo", "typos", "mistake", "mistakes", "bug", "bugs", "spelling", "grammar", "formatting", "layout", "sentence", "paragraph", "title",
            ]), never: ["it with", "me", "you"]),
            Verb(imperative: "correct", next: determiners),
            Verb(imperative: "complete", next: determiners),
            Verb(imperative: "finish", needs: macThings, never: ["what", "up", "with"]),
            Verb(imperative: "look", needs: macThings, next: ["at"], never: persons),
            Verb(imperative: "watch", needs: macThings, never: persons),
            Verb(imperative: "see", needs: macThings, next: determiners.union(["if", "whether", "what", "which", "how"])),
            Verb(imperative: "try", needs: macThings, next: ["with", "on", "in", "to", "opening", "using", "closing", "refreshing", "reloading", "the", "another", "again"]),
            Verb(imperative: "use", needs: macThings),
            // One of those on the screen; not "take the documents", "take a seat".
            Verb(imperative: "take", needs: ["video", "result", "link", "page", "site", "tab", "channel", "playlist", "screenshot"], next: determiners, never: ["me"]),
            Verb(imperative: "prepare", needs: macThings.union(["summary", "list", "reply", "answer", "outline"]), next: determiners.union(["for"])),
            Verb(imperative: "organize", needs: macThings.union(["photos", "pictures", "notes", "calendar", "windows", "icons"])),
            Verb(imperative: "organise", needs: macThings.union(["photos", "pictures", "notes", "calendar", "windows", "icons"])),
            Verb(imperative: "calculate", needs: macThings.union([
                "total", "sum", "percentage", "average", "difference", "amount", "vat", "tax", "discount", "interest", "square",
            ]), figures: true, never: ["that"]),
            Verb(imperative: "record", needs: macThings.union(["audio", "voice", "note", "memo"]), next: determiners),
            Verb(imperative: "merge", needs: macThings.union(["photos", "pictures", "images", "videos", "windows", "rows"])),
            Verb(imperative: "combine", needs: macThings.union(["photos", "pictures", "images", "videos", "windows", "rows"])),
            Verb(imperative: "split", needs: macThings.union(["rows"])),
            Verb(imperative: "divide", needs: macThings.union(["rows"]), figures: true),
            Verb(imperative: "tidy", needs: macThings.union(["photos", "windows", "rows", "icons"])),
        ]
    }()
    static let roomVerbForms: [String: OpenMicTables.RoomVerb] = Dictionary(uniqueKeysWithValues: roomVerbs.map { ($0.imperative, $0) })

    // MARK: Room speech

    /// Openings that are for a person whatever follows, as `OpenMicTables.roomPhrases`.
    static let roomPhrases: [[String]] = OpenMicTables.longestFirst([
        "go outside", "go inside", "go upstairs", "go downstairs", "go back to bed", "go back to sleep", "go back home", "go to work", "go to school", "go easy",
        "go first", "go ask", "go wash", "go get", "go tell", "go play", "go see", "go brush", "go clean", "go eat", "go change", "go and get", "go and wash", "go and ask", "go and see",
        "go straight", "go left", "go right", "put away", "put down", "put that down", "put it down", "put on some", "make some",
        "make me a", "make me some", "send my love", "play the guitar", "play the piano", "play the drums", "play the violin", "play the fool", "show him", "show her", "show them", "tell him", "tell her", "tell them",
        "answer the door", "answer the phone", "hit the", "cut the cake", "order some",
        "turn around", "turn left", "turn right", "start with the", "stop the car", "move the car", "check on", "check the oven", "check the mailbox", "check the post",
    ])
    /// Things of a house, a body, a day with other people. Left out: what a Mac also shows or what an app is called ("table", "box", "bin",
    /// "trash", "fan", "phone", "kitchen", "window").
    static let houseWords: Set<String> = [
        "doors", "gate", "gates", "lamp", "lamps", "stove", "fridge", "washing", "washer", "dishwasher", "dryer", "vacuum", "telly", "television", "heating", "heater",
        "radiator", "boiler", "doorbell", "kettle", "car", "bike", "motorbike", "engine", "keys", "jacket", "coat", "shirt", "sweater", "shoes", "socks", "pants", "trousers",
        "pajamas", "pyjamas", "gloves", "bag", "bags", "backpack", "suitcase", "umbrella", "curtains", "blinds", "shutters", "plate", "plates", "bowl", "cup", "cups", "glasses",
        "bottle", "bottles", "jar", "lid", "knife", "fork", "spoon", "water", "wine", "beer", "coffee", "tea", "milk", "bread", "butter", "cheese", "salt", "pepper", "sugar", "oil", "flour", "cake",
        "eggs", "chicken", "soup", "salad", "onions", "lunch", "breakfast", "supper", "groceries", "homework", "newspaper", "book", "books", "notebook", "bed", "beds", "couch", "sofa", "pillow", "blanket", "bathroom",
        "shower", "bedroom", "garden", "yard", "garbage", "rubbish", "dog", "cat", "kids", "children", "baby", "ball", "toys", "cigarette", "hand", "hands", "mouth", "eyes", "feet",
        "teeth", "hair", "nose", "chair", "chairs", "diaper", "drawer", "drawers", "cupboard", "candle", "candles", "fire",
    ]
    /// Where a person goes, after "go".
    static let placeWords: Set<String> = [
        "school", "gym", "beach", "cinema", "movies", "supermarket", "store", "shops", "pharmacy", "doctor", "dentist", "mom", "mum", "dad", "grandma", "grandpa",
        "room", "bathroom", "kitchen", "bed", "church", "hospital", "airport", "party", "restaurant", "pub", "aunt", "uncle",
    ]
    /// Verbs whose object may be a thing of the house and the request still for the Mac.
    static let houseFreeVerbs: Set<String> = ["add", "create", "describe", "list", "summarize", "summarise", "tell", "order", "look", "fill"]
    /// The other person's own things.
    static let othersWords: Set<String> = ["your", "yours", "yourself"]
    static let tastePhrases: [[String]] = ["your choice", "your choosing", "your taste", "your liking"].map(OpenMicTables.words)
    static let othersPhrases: [[String]] = [
        "i sent you", "i ve sent you", "i told you", "i gave you", "i showed you", "i lent you", "he sent you", "she sent you", "it s cold", "it s hot", "it s freezing", "for your",
    ].map(OpenMicTables.words)
    /// "Send Mark to get the bread".
    static let errandVerbs: Set<String> = ["get", "buy", "fetch", "bring", "pick", "take", "ask"]
    /// Orders that send, buy, delete or reach somebody, where they give the order: elsewhere the same words name things ("copy the text").
    static let weightyVerbs: Set<String> = ["erase", "clear", "empty", "email", "message", "text", "post", "publish", "pay", "book", "purchase", "respond", "answer", "transfer", "subscribe", "unsubscribe", "uninstall"]

    // MARK: Statements

    /// Openings that tell something, beside `OpenMicTables.statementOpeners`.
    static let statementOpeners: [[String]] = OpenMicTables.longestFirst([
        "i", "we", "he", "she", "they", "my", "our", "yesterday", "last night", "last week", "last month", "last year", "last time", "this morning", "this afternoon",
        "the other day", "the other night", "it was", "there was", "there were", "it seems", "it looks like", "in my opinion", "basically",
    ])
    /// After "I", what makes it English and not the Italian article ("i file non si aprono"). Words that Italian also uses as nouns count
    /// only with another English word in the sentence.
    static let subjectFollowers: Set<String> = [
        "m", "ve", "ll", "d", "am", "was", "have", "had", "will", "would", "can", "could", "should", "might", "must", "don", "didn", "just", "read", "put", "saw", "went", "got", "made",
        "sent", "told", "think", "thought", "know", "knew", "need", "want", "love", "hate", "hope", "guess", "said", "bought", "left", "forgot", "really", "never", "always", "used",
        "found", "feel", "felt", "miss", "mean", "agree", "gave", "took", "ate", "woke", "heard", "opened", "closed", "finished", "started", "called", "asked", "tried", "changed", "understand",
    ]
    /// Before an order inside a statement ("I'm cold, so close the window").
    static let orderJoiners: Set<String> = ["and", "then", "please", "now", "so", "but", "or", "ok", "okay"]
    /// What the speaker, alone or with others, has to do: a listed verb after one of these may be a request ("I should send an email").
    static let ownDuties: Set<String> = ["should", "must", "to", "gotta"]
    static let dutySubjects: Set<String> = ["i", "we"]
    static let dutyWords: Set<String> = ["have", "need", "want", "got", "ought", "d", "like", "ve", "really", "just", "also"]
    static let modals: Set<String> = ["can", "could", "would", "will"]
    /// The past is written like the order: after "and" it goes on with the story ("I went home and put the kids to bed").
    static let sameInPast: Set<String> = ["read", "put", "cut", "hit", "set", "shut", "let", "split"]

    // MARK: Questions

    static let questionOpeners: Set<String> = ["what", "how", "why", "which", "who", "whose", "where", "when", "is", "are", "do", "does", "did", "can", "could", "would", "will", "should", "have", "has"]
    /// "Come over tonight?": the English verb, not the Italian "come".
    static let comeFollowers: Set<String> = ["over", "here", "on", "out", "back", "to", "and", "with", "see", "up", "down", "home", "along", "get", "closer", "by", "join", "visit"]
    /// Aimed at a person, or telling the speaker's own story, in a question.
    static let personPhrases: [[String]] = [
        "will you", "would you like", "do you have", "do you live", "do you work", "do you get", "do you go", "do you leave", "do you finish", "do you start", "do you wake",
        "do you eat", "do you sleep", "do you feel", "did i", "have i", "you coming", "you going", "you doing", "you up to", "you been", "you done", "you two", "you ready",
        "for you", "with you",
    ].map(OpenMicTables.words)
    /// What OnlySky does itself: "why aren't you answering?".
    static let ownActivities: Set<String> = ["answering", "responding", "replying", "listening", "talking", "speaking", "working", "doing"]
    /// Around "I" where the speaker asks how to do something ("how do I…", "where I can find…"); any other "I" tells a story ("who I saw").
    static let askingBeforeI: Set<String> = ["do", "can", "should", "could", "would", "must", "may", "might", "am", "shall", "if"]
    static let askingAfterI: Set<String> = ["can", "could", "should", "need", "must", "would", "have", "m", "might"]
    /// "What do you see?": only so is "see" about the screen. Not "where did you see him?", "what movie should we see?".
    static let seeing: [[String]] = ["do you see", "can you see", "what you see", "that you see", "you re seeing", "are you seeing"].map(OpenMicTables.words)
    static let seeingSomebody: [[String]] = ["see in him", "see in her", "see in them", "see in me", "see him", "see her", "see them", "see me", "see us", "see each other"].map(OpenMicTables.words)
    /// "What does it say here?".
    static let sayingOpeners: [[String]] = ["what does it say", "what does this say", "what does that say", "what do these say", "what s it say", "what is it saying"].map(OpenMicTables.words)

    // MARK: Corrections

    /// At the end of a short sentence they add to the running task or correct it ("in Italian too", "the red one first").
    static let correctionEndings: [[String]] = ["too", "as well", "instead", "first", "again", "rather"].map(OpenMicTables.words)
    static let maxCorrectionWords = 7
    /// "Bigger", said alone, is "più grande".
    static let comparatives: Set<String> = [
        "bigger", "larger", "smaller", "louder", "quieter", "faster", "slower", "higher", "longer", "shorter", "cheaper", "brighter", "darker", "closer",
    ]

    // MARK: Calling a person

    /// How people are called, alone between commas: elsewhere in a sentence the same words are only mentioned.
    static let callingWords: Set<String> = [
        "kids", "boys", "girls", "baby", "babe", "love", "folks", "team", "everybody", "son", "doctor", "doc", "professor", "officer", "miss", "buddy", "pal", "mate", "ma",
    ]
}
