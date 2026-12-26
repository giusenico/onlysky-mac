// OnlySkyCore — the numbers over the controls of the window in front, in the owner's words: «mostra i numeri», then «dodici», «doppio clic sul
// dodici», «trascina il tre sul nove».
//
// Every word of the sentence must have its place here: «dodici euro» or «alle dodici» are talk, and a number that presses by mistake is worse
// than one to be said again. `order` is for while the numbers are shown; at any other time «dodici» is nothing and «clicca 12» a label.

public enum NumbersCommand: Equatable, Sendable {
    case show
    /// They stay after a press, drawn again.
    case keep
    /// Only while they are shown: «togli i numeri» of a table is a request like any other.
    case hide
    /// When there are more controls than numbers, and only while they are shown.
    case more, previous
}

/// What to do with the control a number is on.
public enum NumberOrder: Equatable, Sendable {
    case press(Int)
    case doubleClick(Int)
    case rightClick(Int)
    case drag(Int, onto: Int)

    public var numbers: [Int] {
        switch self {
        case .press(let number), .doubleClick(let number), .rightClick(let number): [number]
        case .drag(let from, let to): [from, to]
        }
    }
}

public enum NumberPhrases {
    /// What `utterance` asks of the numbers themselves; nil when it is about anything else.
    public static func command(_ utterance: String) -> NumbersCommand? {
        let words = withoutAsking(withoutTalk(TextNormalizer.words(utterance)))
        let named = Array(after(turnVerbs, in: words) ?? words)
        if more.contains(named) { return .more }
        if previous.contains(named) { return .previous }
        for (command, forms) in [(NumbersCommand.show, showing), (.keep, keeping), (.hide, hiding)] {
            for (verbs, tails) in forms {
                guard let object = after(verbs, in: words), let tail = after(objects, in: object) else { continue }
                if tail.isEmpty || (tails + places).contains(where: { tail.elementsEqual($0) }) { return command }
            }
        }
        return nil
    }

    /// What to do with the numbered control, from the whole of `utterance`; nil when it says anything else besides.
    public static func order(_ utterance: String) -> NumberOrder? {
        let said = withoutTalk(TextNormalizer.words(utterance))
        if let number = number(in: said) { return utterance.contains("?") ? nil : .press(number) }
        let words = withoutAsking(said)
        if let rest = after(drags, in: words) { return drag(rest) }
        for (verbs, make) in [(doubles, NumberOrder.doubleClick), (rights, NumberOrder.rightClick)] {
            if let rest = after(verbs, in: words) { return number(in: rest).map(make) }
        }
        guard let rest = after(presses, in: words) else { return nil }
        for (trails, make) in [(doubleTrails, NumberOrder.doubleClick), (rightTrails, NumberOrder.rightClick)] {
            if let trail = trails.first(where: { rest.count > $0.count && rest.suffix($0.count).elementsEqual($0) }) {
                return number(in: rest.dropLast(trail.count)).map(make)
            }
        }
        return number(in: rest).map(NumberOrder.press)
    }

    /// An `order` heard so far that one more word would change: «venti» may be the beginning of «venti due».
    public static func mayGoOn(_ utterance: String) -> Bool {
        guard let last = order(utterance)?.numbers.last else { return false }
        return last >= 20 && last < 100 && last % 10 == 0
    }

    // MARK: - Pieces

    private static func drag(_ words: ArraySlice<String>) -> NumberOrder? {
        for index in words.indices.dropFirst() where onto.contains(words[index]) {
            if let from = number(in: words[..<index]), let to = number(in: words[(index + 1)...]) { return .drag(from, onto: to) }
        }
        return nil
    }

    /// The number `words` are, all of them, but for what leads to it («sul», «il numero»).
    private static func number(in words: ArraySlice<String>) -> Int? {
        let rest = words.drop { leading.contains($0) }
        guard words.count - rest.count <= 4, let first = rest.first else { return nil }
        if rest.count == 1 { return digits(first) ?? spoken[first] }
        // «Venti due», "twenty one".
        guard rest.count == 2, let ten = tens[first], let unit = units[rest[rest.startIndex + 1]] else { return nil }
        return ten + unit
    }

    private static func digits(_ word: String) -> Int? {
        guard (1...3).contains(word.count), word.first != "0", word.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(word)
    }

    /// What follows the longest of `phrases` that opens `words`.
    private static func after(_ phrases: [[String]], in words: ArraySlice<String>) -> ArraySlice<String>? {
        phrases.filter { words.starts(with: $0) }.max { $0.count < $1.count }.map { words.dropFirst($0.count) }
    }

    /// Without OnlySky's name and what only leads from one thing to the next.
    private static func withoutTalk(_ words: [String]) -> ArraySlice<String> {
        var rest = InstantGrammar.stripFillers(words)[...]
        while let lead = leads.first(where: { rest.count > $0.count && rest.starts(with: $0) }) {
            rest = InstantGrammar.stripFillers(Array(rest.dropFirst(lead.count)))[...]
        }
        return rest
    }

    /// «Puoi cliccare», "can you click": asking for it, before a verb only.
    private static func withoutAsking(_ words: ArraySlice<String>) -> ArraySlice<String> { after(asks, in: words) ?? words }

    private static func phrases(_ list: String...) -> [[String]] { list.map { $0.split(separator: " ").map(String.init) } }

    /// Each of `first` with each of `second`.
    private static func joined(_ first: [[String]], _ second: [[String]]) -> [[String]] { first.flatMap { one in second.map { one + $0 } } }

    // MARK: - Words

    private static let leads = OnlySkyName.spoken.map { $0.split(separator: " ").map(String.init) }
        + phrases("e", "poi", "ora", "adesso", "and", "then", "now")
    private static let asks = phrases("puoi", "potresti", "mi puoi", "mi potresti", "can you", "could you", "would you", "will you")

    private static let objects = phrases("i numeri", "i numerini", "numeri", "the numbers", "numbers")
    private static let places = phrases(
        "sullo schermo", "sui pulsanti", "sui comandi", "sui controlli", "sulla finestra", "on screen", "on the screen", "on the buttons", "on the controls"
    )
    private typealias Form = (verbs: [[String]], tails: [[String]])
    private static let showing: [Form] = [
        (phrases("mostra", "mostrami", "mostrare", "mostrarmi", "fammi vedere", "farmi vedere", "fai vedere", "metti", "mettimi", "mettere", "visualizza",
                 "mostra di nuovo", "mostrami di nuovo", "rimostra", "rimetti", "show", "show me", "display", "put up", "put"),
         phrases("di nuovo", "ancora", "again")),
    ]
    private static let keeping: [Form] = [
        (phrases("tieni", "tieni su", "tienimi", "tenere", "lascia", "lascia su", "lasciami", "lasciare", "mantieni", "mostra sempre", "keep", "keep showing", "keep on showing", "leave",
                 "always show"),
         phrases("su", "accesi", "on", "up", "there", "visible", "visibili")),
    ]
    private static let hiding: [Form] = [
        (phrases("nascondi", "nascondere", "togli", "togliere", "leva", "levare", "chiudi", "via", "togli via", "basta", "basta con", "non mostrare piu", "hide", "remove", "clear",
                 "take away", "take", "take off", "no more", "stop showing"),
         phrases("away", "off", "dallo schermo", "dai pulsanti", "dai comandi", "dalla finestra", "from the screen")),
    ]
    private static let turnVerbs = phrases("mostra", "mostrami", "mostrarmi", "fammi vedere", "dammi", "vai ai", "passa ai", "torna ai", "show", "show me", "give me", "go to", "go back to")
    private static let more = Set(joined(phrases("", "gli"), phrases("altri numeri")) + joined(phrases("", "i"), phrases("prossimi numeri", "numeri successivi", "numeri dopo"))
        + phrases("ancora numeri", "piu numeri") + joined(phrases("", "the"), phrases("other numbers", "next numbers")) + phrases("more numbers", "some more numbers"))
    private static let previous = Set(joined(phrases("", "i"), phrases("numeri di prima", "numeri precedenti"))
        + joined(phrases("", "the"), phrases("previous numbers", "numbers before", "numbers from before", "last numbers")))

    private static let presses = phrases(
        "clicca", "cliccami", "cliccare", "clic", "click", "fai clic", "fai click", "fare clic", "fare click", "premi", "premere", "tocca", "toccare", "seleziona", "selezionare",
        "scegli", "scegliere", "apri", "aprire", "aprimi", "vai", "vai al", "vai all", "press", "tap", "select", "hit", "choose", "pick", "open"
    )
    private static let doubles = joined(phrases("", "fai", "fai un", "fare", "fare un", "do a"), phrases("doppio clic", "doppio click", "doppioclic", "doppioclick", "double click", "doubleclick"))
        + joined(phrases("clicca", "cliccare", "click"), doubleTrails)
    private static let doubleTrails = phrases("due volte", "2 volte", "twice", "two times")
    private static let rights = joined(phrases("", "fai", "fai un", "fare", "fare un", "do a"), phrases("clic destro", "click destro", "right click", "rightclick"))
        + joined(phrases("clic", "click", "clicca", "cliccare", "fai clic", "fai click", "premi"), rightTrails) + phrases("tasto destro", "premi il tasto destro", "pulsante destro")
    private static let rightTrails = joined(phrases("col", "con il"), phrases("destro", "tasto destro", "pulsante destro"))
    private static let drags = phrases("trascina", "trascinami", "trascinare", "sposta", "spostare", "porta", "portare", "metti", "mettere", "drag", "move")

    /// Said before a number that is on something. Not «al», «alle», "to", "for": those are days, hours, prices.
    private static let leading: Set<String> = ["il", "l", "lo", "la", "su", "sul", "sull", "sulla", "numero", "on", "the", "number"]
    private static let onto: Set<String> = ["su", "sul", "sull", "sulla", "sopra", "nel", "nell", "al", "all", "in", "dentro", "to", "onto", "on", "into", "over"]

    private static let units: [String: Int] = [
        "uno": 1, "due": 2, "tre": 3, "quattro": 4, "cinque": 5, "sei": 6, "sette": 7, "otto": 8, "nove": 9,
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
    ]
    private static let italianTens = [
        "venti": 20, "trenta": 30, "quaranta": 40, "cinquanta": 50, "sessanta": 60, "settanta": 70, "ottanta": 80, "novanta": 90,
    ]
    private static let tens: [String: Int] = italianTens.merging([
        "twenty": 20, "thirty": 30, "forty": 40, "fourty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]) { first, _ in first }
    /// Every number that is one word.
    private static let spoken: [String: Int] = {
        var all = units.merging(tens) { first, _ in first }.merging([
            "dieci": 10, "undici": 11, "dodici": 12, "tredici": 13, "quattordici": 14, "quindici": 15, "sedici": 16, "diciassette": 17, "diciotto": 18, "diciannove": 19,
            "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
        ]) { first, _ in first }
        for (ten, value) in italianTens {
            for (unit, more) in units {
                // «Ventuno», «ventotto».
                all[(["uno", "otto"].contains(unit) ? String(ten.dropLast()) : ten) + unit] = value + more
            }
        }
        return all
    }()
}
