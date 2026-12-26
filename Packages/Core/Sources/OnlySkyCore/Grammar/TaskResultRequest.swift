// OnlySkyCore — «aprilo», «mostramelo», «apri la cartella del compito», "open it": what a background task wrote, wanted in front of the owner.

public struct TaskResultRequest: Equatable, Sendable {
    /// Which task: its own words, none for the last one. Nil: no task is named («aprilo», «apri la cartella»), so it is about one only right
    /// after it ended.
    public var task: [String]?
    /// Its folder, or anything shown in the Finder.
    public var wantsFolder: Bool

    public init(task: [String]? = nil, wantsFolder: Bool = false) {
        self.task = task
        self.wantsFolder = wantsFolder
    }

    public init?(_ utterance: String) {
        var rest = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance).drop { Self.praise.contains($0) }.map { $0 })[...]
        var inFinder = false
        if let finder = Self.finder.first(where: { rest.suffix($0.count).elementsEqual($0) }) {
            rest = rest.dropLast(finder.count)
            inFinder = true
        }
        if Self.pronouns.contains(rest.joined(separator: " ")) {
            self.init(wantsFolder: inFinder)
            return
        }
        guard let verb = Self.verbs.first(where: { rest.starts(with: $0) }) else { return nil }
        rest = rest.dropFirst(verb.count)
        while let first = rest.first, Self.articles.contains(first) { rest = rest.dropFirst() }
        // «La cartella del compito delle ricette», "the recipe task's folder".
        guard let noun = rest.firstIndex(where: { Self.files.contains($0) || Self.folders.contains($0) }) else { return nil }
        let wantsFolder = inFinder || Self.folders.contains(rest[noun])
        let (before, after) = (rest[..<noun], rest[(noun + 1)...])
        if before.isEmpty, after.isEmpty {
            self.init(wantsFolder: wantsFolder)
        } else if after.isEmpty, let task = before.lastIndex(where: Self.tasks.contains), before[(task + 1)...].allSatisfy({ $0 == "s" }) {
            self.init(task: Array(before[..<task]).filter { !Self.empty.contains($0) }, wantsFolder: wantsFolder)
        } else if before.isEmpty, let task = after.firstIndex(where: Self.tasks.contains), let link = after.first, Self.of.contains(link) {
            let own = after[after.index(after: after.startIndex)..<task]
            let about = after[(task + 1)...].filter { !Self.empty.contains($0) }
            guard about.first.map({ Self.of.contains($0) || Self.about.contains($0) }) ?? true, !about.contains("e"), !about.contains("and") else { return nil }
            self.init(task: (Array(own) + about).filter { !Self.empty.contains($0) && !Self.of.contains($0) && !Self.about.contains($0) }, wantsFolder: wantsFolder)
        } else {
            return nil
        }
    }

    /// What one says to good news: «ottimo, aprilo».
    private static let praise: Set<String> = ["ottimo", "benissimo", "bravo", "brava", "grande", "fantastico", "perfetto", "bene", "si", "great", "perfect", "nice", "good", "awesome", "yes", "yeah", "sure"]
    /// Whole orders about what was last spoken of.
    private static let pronouns: Set<String> = [
        "aprilo", "aprila", "aprili", "aprimelo", "aprimela", "aprimeli", "mostralo", "mostrala", "mostrali", "mostramelo", "mostramela", "mostrameli", "fammelo vedere", "fammela vedere", "fammeli vedere", "fammi vedere",
        "vediamolo", "vediamola", "vediamoli", "aprirlo", "aprirli", "mostrarmelo", "mostrarmeli", "farmelo vedere", "farmeli vedere",
        "open it", "open it up", "open them", "show it", "show it to me", "show me", "show them", "show them to me", "let me see it", "let me see", "let me see them", "let s see it", "lets see it",
    ]
    private static let verbs: [[String]] = [
        ["apri"], ["aprimi"], ["aprire"], ["mostra"], ["mostrami"], ["mostrarmi"], ["fammi", "vedere"], ["farmi", "vedere"], ["vediamo"], ["open", "up"], ["open"], ["show", "me"], ["show"], ["let", "me", "see"], ["let", "s", "see"], ["lets", "see"],
    ]
    private static let finder: [[String]] = [["nel", "finder"], ["in", "the", "finder"], ["in", "finder"]]
    private static let articles: Set<String> = ["il", "i", "la", "le", "lo", "gli", "l", "the", "that", "quel", "quella", "quei"]
    private static let files: Set<String> = ["file", "files", "risultato", "risultati", "result", "results"]
    private static let folders: Set<String> = ["cartella", "folder"]
    private static let tasks: Set<String> = ["compito", "compiti", "task", "tasks"]
    private static let of: Set<String> = ["di", "del", "dello", "della", "dell", "delle", "dei", "degli", "of", "from"]
    private static let about: Set<String> = ["su", "sul", "sulla", "sulle", "sui", "sugli", "about", "on", "for", "per", "con", "with"]
    private static let empty: Set<String> = ["the", "that", "l", "il", "la", "le", "i", "gli", "quel", "ultimo", "last", "tuo", "your", "background", "in", "sottofondo", "s", "a", "un", "finito"]
}
