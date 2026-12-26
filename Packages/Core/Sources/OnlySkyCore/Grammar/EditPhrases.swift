// OnlySkyCore — writing and correcting without the keyboard: «cancella l'ultima parola», «vai a capo», «grassetto», "delete the last three
// words", "go to the end of the line".
//
// Each is a shortcut of every Mac text. Outside a text the same keys do something else (⌘← goes back a page, ⌫ deletes a mail): `Router`
// takes these phrases only when the focus is in one.
import OnlySkyContract

enum EditPhrases {
    /// The line is broken and nothing is sent: in a chat ⇧↩ and ↩ are not the same. With a screen in front `Router` picks the key of that field.
    static let lineBreak = [press([.shift], "return")]
    /// The same in a few chats, where it is known to send nothing.
    static let chatLineBreak = [press([.alt], "return")]
    static let chatsWithLineBreak: Set<String> = ["com.apple.MobileSMS", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram"]

    private static let paragraph = lineBreak + lineBreak
    private static let bold = [press([.cmd], "b")], italic = [press([.cmd], "i")], underline = [press([.cmd], "u")]
    private static let lineStart = [press([.cmd], "left")], lineEnd = [press([.cmd], "right")]
    private static let previousWord = [press([.alt], "left")], nextWord = [press([.alt], "right")]
    private static let selectWord = [press([.alt, .shift], "left")]
    private static let selectToEnd = [press([.cmd, .shift], "right")], selectToStart = [press([.cmd, .shift], "left")]
    private static let selectLine = lineStart + selectToEnd
    /// The whole line first, so that ⌫ is judged on the text it is in; ⌘⌫ alone would move a file to the Trash elsewhere.
    private static let deleteLine = lineEnd + selectToStart + [press([], "delete")]

    /// Everything there is in the text: elsewhere ⌘A and ⌫ are for whoever reads the screen.
    static let deleteAll = [press([.cmd], "a"), press([], "delete")]

    private static func press(_ modifiers: Set<Modifier>, _ key: String) -> Action { .key(KeyChord(modifiers: modifiers, key: key)) }

    /// Whether `actions` come from here: they need a text around the cursor.
    static func needText(_ actions: [Action]) -> Bool {
        guard case .key(let chord)? = actions.first else { return false }
        return actions.allSatisfy { $0 == actions[0] } && chord.key == "delete" && chord.modifiers.isSubset(of: [.alt]) || fixedResults.contains(actions)
    }

    private static let fixedResults: [[Action]] = [
        lineBreak, paragraph, bold, italic, underline, lineStart, lineEnd, previousWord, nextWord, selectWord, selectToEnd, selectToStart, selectLine, deleteLine, deleteAll,
    ]

    // MARK: - Deleting words and letters

    /// «Cancella le ultime tre parole», "delete that word", "delete five characters".
    static func deletion(_ words: [String], asked: Bool = false) -> [Action]? {
        guard let verb = words.first, (asked ? askedDeleteVerbs : deleteVerbs).contains(verb) else { return nil }
        var rest = words.dropFirst()
        if let tail = written.first(where: { rest.count > $0.count && rest.suffix($0.count).elementsEqual($0) }) { rest = rest.dropLast(tail.count) }
        guard let unit = rest.last, let modifiers = units[unit] else { return nil }
        rest = rest.dropLast()
        while let first = rest.first, articles.contains(first) || lastWords.contains(first) { rest = rest.dropFirst() }
        guard let count = rest.isEmpty ? 1 : KeyPhrases.number(rest), count > 0 else { return nil }
        return Array(repeating: press(modifiers, "delete"), count: min(count, KeyPhrases.maxCount))
    }

    private static let deleteVerbs: Set<String> = ["cancella", "cancellami", "elimina", "togli", "delete", "erase", "remove"]
    private static let askedDeleteVerbs: Set<String> = ["cancellare", "cancellarmi", "eliminare", "togliere"]
    private static let articles: Set<String> = ["l", "la", "le", "gli", "i", "the", "that", "this", "my"]
    private static let lastWords: Set<String> = ["ultima", "ultimo", "ultime", "ultimi", "last", "previous"]
    private static let written = OpenMicTables.longestFirst(["che ho scritto", "che hai scritto", "i wrote", "i typed", "you wrote", "you typed"])
    private static let units: [String: Set<Modifier>] = [
        "parola": [.alt], "parole": [.alt], "word": [.alt], "words": [.alt], "lettera": [], "lettere": [], "carattere": [], "caratteri": [], "letter": [], "letters": [], "character": [], "characters": [],
    ]

    // MARK: - Fixed phrases

    private static func each(_ lists: [String]...) -> [String] { lists.dropFirst().reduce(lists.first ?? []) { EnglishSpeech.each($0, $1) } }
    private static func table(_ entries: [([String], [Action])]) -> [String: [Action]] {
        Dictionary(entries.flatMap { phrases, actions in phrases.map { ($0, actions) } }) { first, _ in first }
    }

    private static let line = ["la riga", "questa riga", "l ultima riga", "tutta la riga"]
    private static let theLine = ["the line", "this line", "the last line", "that line", "the whole line"]

    /// Said to people as well (a pupil, whoever shares the document): whom they are for is still to be checked.
    static let everyday: [String: [Action]] = table([
        (["a capo", "vai a capo", "nuova riga", "nuova linea", "new line", "start a new line", "go to a new line", "line break", "add a line break", "insert a line break"], lineBreak),
        (["nuovo paragrafo", "new paragraph", "start a new paragraph"], paragraph),
        (each(["", "in", "metti in", "mettilo in", "fallo in", "mettila in"], ["grassetto"]) + ["togli il grassetto", "bold", "in bold", "bold this", "bold it", "make it bold", "make this bold", "make that bold", "turn off bold"], bold),
        (each(["", "in", "metti in", "mettilo in", "fallo in", "mettila in"], ["corsivo"]) + ["togli il corsivo", "italic", "italics", "in italics", "make it italic", "make this italic", "make that italic", "turn off italics"], italic),
        (["sottolineato", "sottolinealo", "sottolinea il testo", "togli la sottolineatura", "underline", "underline it", "underline this", "underline that"], underline),
        (["inizio riga", "vai a inizio riga", "vai all inizio della riga", "torna a inizio riga"] + each(["go to", "go back to", "jump to", "move to"], ["the start of the line", "the beginning of the line", "the beginning of this line"]) + ["start of the line", "beginning of the line"], lineStart),
        (["fine riga", "vai a fine riga", "vai alla fine della riga"] + each(["go to", "jump to", "move to"], ["the end of the line", "the end of this line"]) + ["end of the line"], lineEnd),
        (["parola precedente", "vai alla parola precedente", "indietro di una parola", "torna indietro di una parola", "previous word", "go back a word", "go back one word", "back one word", "back a word"], previousWord),
        (["parola successiva", "vai alla parola successiva", "avanti di una parola", "vai avanti di una parola", "next word", "go forward a word", "go forward one word", "forward one word", "forward a word"], nextWord),
        (["seleziona l ultima parola", "seleziona la parola precedente", "select the last word", "select the previous word"], selectWord),
        (each(["seleziona"], line) + each(["select", "highlight"], theLine), selectLine),
        (["seleziona fino alla fine della riga", "seleziona fino a fine riga", "select to the end of the line"], selectToEnd),
        (["seleziona fino all inizio della riga", "seleziona fino a inizio riga", "select to the start of the line", "select to the beginning of the line"], selectToStart),
        (each(["cancella", "elimina"], line) + each(["delete", "erase", "remove"], theLine), deleteLine),
        (["cancella tutto", "cancella tutto il testo", "cancella tutto quello che ho scritto"] + each(["delete", "erase"], ["everything", "all the text", "all of it", "everything i wrote"]), deleteAll),
    ])
    /// Only after «puoi».
    static let asked: [String: [Action]] = table([
        (["andare a capo"], lineBreak), (["mettere in grassetto", "metterlo in grassetto"], bold), (["mettere in corsivo", "metterlo in corsivo"], italic), (["sottolineare", "sottolinearlo"], underline),
        (["andare a inizio riga"], lineStart), (["andare a fine riga"], lineEnd), (["selezionare l ultima parola"], selectWord), (each(["selezionare"], line), selectLine), (each(["cancellare", "eliminare"], line), deleteLine),
        (["cancellare tutto", "cancellare tutto il testo"], deleteAll),
    ])
    /// The one-word ones, kept by the open microphone.
    static let singleWords: Set<String> = ["grassetto", "corsivo", "sottolineato", "sottolinealo", "bold", "italic", "italics", "underline"]
}
