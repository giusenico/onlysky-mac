// OnlySkyCore — a scroll that goes on by itself («continua a scorrere», «scorri lentamente», "keep scrolling") and what is said to it while
// it does («più piano», «più veloce», «torna su»). The stop words end it as they end any task.
import OnlySkyContract

public struct SteadyScroll: Equatable, Sendable {
    public var direction: ScrollDirection
    /// An index in `speeds`.
    public private(set) var pace: Int

    /// Points in a second: from a page read line by line to one skimmed.
    static let speeds = [12, 25, 45, 80, 140, 250, 450]
    static let usual = 3, slow = 1, fast = 5

    init(_ direction: ScrollDirection, pace: Int = usual) { (self.direction, self.pace) = (direction, pace) }

    public var pointsPerSecond: Int { Self.speeds[pace] }

    public enum Change: Equatable, Sendable { case faster, slower, turn(ScrollDirection) }

    public func changed(_ change: Change) -> SteadyScroll {
        var scroll = self
        switch change {
        case .faster: scroll.pace = min(pace + 1, Self.speeds.count - 1)
        case .slower: scroll.pace = max(pace - 1, 0)
        case .turn(let direction): scroll.direction = direction
        }
        return scroll
    }

    /// The step the grammar gives for the same words: how it begins, and all there is of it where a scroll cannot go on.
    public var step: Action { .scroll(direction, amount: 1) }

    // MARK: - Words

    /// What `utterance` starts; nil when it asks for one step, or something else.
    public static func start(_ utterance: String) -> SteadyScroll? { start(TextNormalizer.words(utterance)) }

    /// The plain orders. «Continua a scorrere», "keep scrolling" are said to whoever holds the phone as well.
    static func order(_ words: [String]) -> SteadyScroll? {
        words.first.map { $0.hasPrefix("scorr") || $0.hasPrefix("scroll") || $0 == "autoscroll" } == true ? starts[words.joined(separator: " ")] : nil
    }

    static func start(_ words: [String]) -> SteadyScroll? {
        guard words.contains(where: { $0.hasPrefix("scorr") || $0.hasPrefix("scroll") || $0 == "autoscroll" }) else { return nil }
        return starts[phrase(words)]
    }

    /// What `utterance` changes, while one goes on.
    public static func change(_ utterance: String) -> Change? { changes[phrase(TextNormalizer.words(utterance))] }

    private static func phrase(_ words: [String]) -> String { BoardPhrases.withoutCourtesy(words).joined(separator: " ") }

    private static let down = ["", "giu", "in giu", "verso il basso", "in basso", "la pagina"], up = ["su", "in su", "verso l alto", "in alto"]
    private static let englishDown = ["", "down", "the page", "down the page"], englishUp = ["up", "up the page"]
    private static let going = ["continua a scorrere", "continua a scrollare", "continua a far scorrere", "continuare a scorrere", "vai avanti a scorrere", "scorri di continuo", "scorri in continuazione", "scorri continuamente", "scorri da solo", "scorri senza fermarti"]
    private static let englishGoing = ["keep scrolling", "continue scrolling", "start scrolling", "keep on scrolling", "scroll continuously", "scroll non stop", "auto scroll", "autoscroll"]
    private static let slowly = ["piano", "pian piano", "piano piano", "lentamente", "lento", "adagio"], englishSlowly = ["slowly", "gently"]
    private static let quickly = ["velocemente", "veloce", "in fretta"], englishQuickly = ["quickly", "fast"]
    private static let until = ["finche non ti fermo", "finche non ti dico basta", "finche non dico basta", "finche non ti dico di fermarti", "fino a quando non ti fermo", "fino a quando ti dico basta"]
    private static let englishUntil = ["until i say stop", "until i tell you to stop", "till i say stop", "until i stop you"]

    private static let alone = ["da solo", "da sola", "in automatico", "automaticamente"], englishAlone = ["by itself", "on its own", "automatically"]

    private static let starts: [String: SteadyScroll] = {
        var table: [String: SteadyScroll] = [:]
        for (direction, ways, englishWays) in [(ScrollDirection.down, down, englishDown), (.up, up, englishUp)] {
            let scrolls = EnglishSpeech.each(["scorri", "scrolla", "scorrere"], ways), englishScrolls = EnglishSpeech.each(["scroll"], englishWays)
            for phrase in EnglishSpeech.each(going, ways) + EnglishSpeech.each(scrolls, until + alone) + EnglishSpeech.each(englishGoing, englishWays) + EnglishSpeech.each(englishScrolls, englishUntil + englishAlone) { table[phrase] = SteadyScroll(direction) }
            for phrase in EnglishSpeech.each(scrolls, slowly) + EnglishSpeech.each(going, ways, slowly) + EnglishSpeech.each(["scorri", "scrolla"], slowly, ways) + EnglishSpeech.each(englishScrolls, englishSlowly) + EnglishSpeech.each(["slowly scroll"], englishWays) + EnglishSpeech.each(englishGoing, englishWays, englishSlowly) {
                table[phrase] = SteadyScroll(direction, pace: slow)
            }
            for phrase in EnglishSpeech.each(going, ways, quickly) + EnglishSpeech.each(englishGoing, englishWays, englishQuickly) { table[phrase] = SteadyScroll(direction, pace: fast) }
        }
        return table
    }()

    private static let changes: [String: Change] = {
        var table: [String: Change] = [:]
        let much = ["", "un po", "un pochino", "ancora", "molto", "ancora un po"], verbs = ["", "vai", "scorri", "fai"]
        // "A" is left out of what begins with it (`phrase`).
        let englishMuch = ["", "a bit", "a little", "a little bit", "much", "even"], englishVerbs = ["", "go", "scroll", "bit", "little", "little bit"]
        for phrase in EnglishSpeech.each(verbs, much, ["piu veloce", "piu velocemente", "piu in fretta", "piu svelto", "piu rapido", "meno piano"]) + ["accelera", "accelera un po", "velocizza", "troppo piano", "troppo lento", "vai troppo piano"]
            + EnglishSpeech.each(englishVerbs, englishMuch, ["faster", "quicker"]) + ["speed up", "speed it up", "speed up a bit", "too slow", "pick up the pace"] {
            table[phrase] = .faster
        }
        for phrase in EnglishSpeech.each(verbs, much, ["piu piano", "piu lento", "piu lentamente", "piu adagio", "meno veloce", "meno in fretta"]) + ["rallenta", "rallenta un po", "rallenta un pochino", "piano", "piano piano", "troppo veloce", "vai troppo veloce", "troppo in fretta"]
            + EnglishSpeech.each(englishVerbs, englishMuch, ["slower"]) + ["slow down", "slow it down", "slow down a bit", "slow down a little", "not so fast", "too fast"] {
            table[phrase] = .slower
        }
        for phrase in EnglishSpeech.each(["", "torna", "vai", "scorri", "torna indietro", "ora", "adesso"], up) + EnglishSpeech.each(["", "go", "scroll", "go back", "scroll back", "back"], englishUp) { table[phrase] = .turn(.up) }
        for phrase in EnglishSpeech.each(["", "torna", "vai", "scorri", "ora", "adesso"], down.filter { !["", "la pagina"].contains($0) }) + EnglishSpeech.each(["", "go", "scroll", "go back", "scroll back", "back"], ["down", "down the page"]) { table[phrase] = .turn(.down) }
        return table
    }()
    /// Of those, the one-word ones that the open microphone would drop as too short.
    static let singleWords: Set<String> = ["autoscroll"]
}
