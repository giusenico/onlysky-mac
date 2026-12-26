// OnlySkyCore — keys by their names: «premi giù tre volte», «premi comando C», «comando shift T», "hit backspace twice".
//
// Without a verb only ⌘ and ⌃ are taken: «opzione uno» is one of two choices. The letters of a shortcut are heard as their names («comando
// ci»). A letter or a figure alone must be called a key («premi il tasto A»), and so must the words that buttons have too («premi il tasto fine»).
import OnlySkyContract

enum KeyPhrases {
    struct Pressed {
        let actions: [Action]
        /// Only a keyboard can be meant; «premi giù» may be a lever.
        let isCertain: Bool
        let hasModifiers: Bool
    }

    static let maxCount = 20

    /// The keys that `words`, all of them, ask for. `asked`: after «puoi», where the verb is an infinitive.
    static func pressed(_ words: [String], asked: Bool = false) -> Pressed? {
        var rest = words[...]
        guard let first = rest.first else { return nil }
        let hasVerb = (asked ? askedVerbs : verbs).contains(first)
        guard hasVerb || (!asked && bareModifiers.contains(first)) else { return nil }
        if hasVerb { rest = rest.dropFirst() }
        guard let count = takeCount(&rest), count > 0 else { return nil }
        var isCalledKey = false
        while rest.count > 1, let word = rest.first, articles.contains(word) || keyNouns.contains(word) {
            isCalledKey = isCalledKey || keyNouns.contains(word)
            rest = rest.dropFirst()
        }
        while rest.count > 1, let word = rest.last, keyNouns.contains(word) {
            isCalledKey = true
            rest = rest.dropLast()
        }
        var modifiers: Set<Modifier> = []
        while rest.count > 1, let word = rest.first, let modifier = Self.modifiers[word] {
            modifiers.insert(modifier)
            rest = rest.dropFirst()
            while rest.count > 1, let word = rest.first, joiners.contains(word) || articles.contains(word) || keyNouns.contains(word) { rest = rest.dropFirst() }
        }
        let name = rest.joined(separator: " ")
        let isBare = modifiers.isEmpty && !isCalledKey
        let key: String
        if let named = keys[name] {
            key = named
        } else if let direction = directions[name], !isBare || count > 1 || !prepositions.contains(name) {
            key = direction
        } else if !isBare, let character = buttonWords[name] ?? characters[name] ?? (name.count == 1 ? name : nil) {
            key = character
        } else if let number = functionKey(rest) {
            key = "f\(number)"
        } else {
            return nil
        }
        let chord = KeyChord(modifiers: modifiers, key: key)
        return Pressed(actions: Array(repeating: .key(chord), count: min(count, maxCount)), isCertain: !(isBare && directions[name] != nil), hasModifiers: !modifiers.isEmpty)
    }

    /// Whether `words` name keys rather than what they do.
    static func namesKeys(_ words: [String]) -> Bool {
        words.contains { verbs.contains($0) || askedVerbs.contains($0) || modifiers[$0] != nil }
    }

    /// Whether `utterance` speaks of keys or letters, not of a thing: «premi canc», «cancella tre lettere», «ancora».
    static func isAboutKeys(_ utterance: String) -> Bool {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        return namesKeys(words) || EditPhrases.deletion(words) != nil || RepeatPhrases.times(utterance) != nil
    }

    // MARK: - Pieces

    /// "Tre volte", "3 times", "twice", at the end or right after the verb; 1 when there is none, nil when it is no number.
    static func takeCount(_ words: inout ArraySlice<String>) -> Int? {
        if let tail = repeats.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) { words = words.dropLast(tail.count) }
        if let last = words.last, words.count > 1, let count = wholeCounts[last] {
            words = words.dropLast()
            return count
        }
        if let last = words.last, countNouns.contains(last) {
            for length in stride(from: min(4, words.count - 2), through: 1, by: -1) {
                guard let count = number(words.dropLast().suffix(length)) else { continue }
                words = words.dropLast(length + 1)
                if words.count > 1, words.last == "per" || words.last == "for" { words = words.dropLast() }
                return count
            }
            return nil
        }
        // "Premi tre volte giù".
        for length in 1...4 where words.count > length + 1 {
            guard countNouns.contains(words[words.startIndex + length]), let count = number(words.prefix(length)) else { continue }
            words = words.dropFirst(length + 1)
            return count
        }
        return 1
    }

    static func number(_ words: ArraySlice<String>) -> Int? {
        let phrase = words.joined(separator: " ")
        if let number = numbers[phrase] { return number }
        guard words.count == 1, !phrase.isEmpty, phrase.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(phrase) ?? Int.max
    }

    private static func functionKey(_ words: ArraySlice<String>) -> Int? {
        guard let first = words.first else { return nil }
        let number: Int?
        if words.count == 1, first.hasPrefix("f") {
            number = Int(first.dropFirst())
        } else if words.count == 2, first == "f" || first == "effe" {
            number = Self.number(words.dropFirst())
        } else {
            return nil
        }
        return number.flatMap { (1...12).contains($0) ? $0 : nil }
    }

    // MARK: - Words

    private static let verbs: Set<String> = ["premi", "schiaccia", "press", "hit", "push", "tap"]
    private static let askedVerbs: Set<String> = ["premere", "schiacciare"]
    private static let articles: Set<String> = ["il", "la", "lo", "l", "i", "the", "sul"]
    private static let keyNouns: Set<String> = ["tasto", "tasti", "key", "keys", "lettera", "letter", "freccia", "freccetta", "arrow"]
    private static let joiners: Set<String> = ["piu", "e", "ed", "plus", "and"]
    private static let modifiers: [String: Modifier] = [
        "comando": .cmd, "command": .cmd, "cmd": .cmd, "control": .ctrl, "controllo": .ctrl, "ctrl": .ctrl, "ctl": .ctrl, "opzione": .alt, "option": .alt, "opt": .alt, "alt": .alt,
        "shift": .shift, "maiusc": .shift, "maiuscolo": .shift, "maiuscola": .shift, "maiuscole": .shift, "fn": .fn, "globe": .fn,
    ]
    private static let bareModifiers: Set<String> = ["comando", "command", "cmd", "control", "ctrl", "ctl"]

    private static let keys: [String: String] = [
        "invio": "return", "enter": "return", "return": "return", "tab": "tab", "tabulatore": "tab", "tabulazione": "tab", "esc": "escape", "escape": "escape",
        "spazio": "space", "barra spaziatrice": "space", "barra dello spazio": "space", "space": "space", "space bar": "space", "spacebar": "space",
        // On a Mac's keyboard "canc" is the key that deletes backwards.
        "backspace": "delete", "back space": "delete", "canc": "delete", "delete": "delete", "forward delete": "forwarddelete", "canc in avanti": "forwarddelete", "canc avanti": "forwarddelete",
        "pagina giu": "pagedown", "page down": "pagedown", "pagedown": "pagedown", "pagina su": "pageup", "page up": "pageup", "pageup": "pageup",
    ]
    private static let directions: [String: String] = [
        "giu": "down", "in giu": "down", "in basso": "down", "verso il basso": "down", "down": "down", "su": "up", "in su": "up", "in alto": "up", "verso l alto": "up", "up": "up",
        "sinistra": "left", "a sinistra": "left", "verso sinistra": "left", "left": "left", "destra": "right", "a destra": "right", "verso destra": "right", "right": "right",
    ]
    /// «Premi su…» may go on with the name of a button.
    private static let prepositions: Set<String> = ["su", "in su", "in alto", "in basso", "a sinistra", "a destra"]
    /// Names of buttons more often than of keys.
    private static let buttonWords: [String: String] = ["cancella": "delete", "elimina": "delete", "inizio": "home", "home": "home", "fine": "end", "end": "end"]

    /// Letters as they are called, and as they are misheard.
    private static let characters: [String: String] = {
        var names: [String: String] = [
            "bi": "b", "ci": "c", "di": "d", "effe": "f", "gi": "g", "acca": "h", "i lunga": "j", "cappa": "k", "kappa": "k", "elle": "l", "emme": "m", "enne": "n", "pi": "p", "cu": "q", "qu": "q", "erre": "r", "esse": "s",
            "ti": "t", "vu": "v", "vi": "v", "doppia vu": "w", "doppia v": "w", "vu doppia": "w", "v doppia": "w", "ics": "x", "ipsilon": "y", "zeta": "z",
            "be": "b", "bee": "b", "see": "c", "sea": "c", "eff": "f", "jay": "j", "kay": "k", "oh": "o", "pea": "p", "queue": "q", "are": "r", "ess": "s", "tea": "t", "tee": "t", "you": "u", "double u": "w", "ex": "x",
            "why": "y", "zed": "z", "zee": "z",
            "piu": "+", "plus": "+", "meno": "-", "minus": "-", "uguale": "=", "equals": "=", "virgola": ",", "comma": ",", "punto": ".", "period": ".", "dot": ".", "barra": "/", "slash": "/", "zero": "0",
        ]
        for (word, number) in numbers where (1...9).contains(number) && !word.contains(" ") { names[word] = String(number) }
        return names
    }()

    private static let countNouns: Set<String> = ["volte", "volta", "times", "time"]
    private static let wholeCounts: [String: Int] = ["once": 1, "twice": 2]
    private static let repeats = OpenMicTables.longestFirst(["di fila", "di seguito", "in a row"])
    static let numbers: [String: Int] = GrammarTables.numberWords.merging(EnglishTables.numbers) { $1 }.merging([
        "undici": 11, "dodici": 12, "tredici": 13, "quattordici": 14, "quindici": 15, "sedici": 16, "diciassette": 17, "diciotto": 18, "diciannove": 19, "trenta": 30, "quaranta": 40, "cinquanta": 50,
        "un paio di": 2, "a couple": 2, "a couple of": 2, "a few": 3,
    ]) { $1 }
}
