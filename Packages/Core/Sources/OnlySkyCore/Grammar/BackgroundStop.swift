// OnlySkyCore — «ferma i compiti», «ferma il compito delle ricette», "stop the recipe task": the background tasks to stop, understood by the Mac alone.
//
// Only a verb of stopping, the word for a task and, for one of them, what it is about. A second order in the same breath is left to who can read it.

public enum BackgroundStop: Equatable, Sendable {
    case all
    /// What was said of it: «ricette». Empty: «ferma il compito».
    case one([String])

    public init?(_ utterance: String) {
        var rest = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))[...]
        guard let verb = rest.popFirst(), Self.verbs.contains(verb) else { return nil }
        if rest.starts(with: ["tutti", "e"]) { rest = rest.dropFirst(2) }
        guard !rest.contains(where: Self.goingOn.contains) else { return nil }
        guard let index = rest.firstIndex(where: { Self.one.contains($0) || Self.many.contains($0) }) else { return nil }
        let (before, after) = (rest[..<index], rest[(index + 1)...])
        let isMany = Self.many.contains(rest[index])
        // «Ferma la musica e il compito»: what comes before the word is of its own, "the recipe".
        guard before.count <= 5, isMany || !before.isEmpty else { return nil }
        // «… delle ricette», "… about recipes", "… in the background": not «ferma i compiti di Marta alle otto».
        guard after.first.map({ Self.linking.contains($0) || Self.empty.contains($0) }) ?? true else { return nil }
        let about = (before + after).filter { !Self.empty.contains($0) && !Self.linking.contains($0) }
        if isMany {
            guard about.isEmpty else { return nil }
            self = .all
        } else {
            self = .one(about)
        }
    }

    /// Whether `task`, as it was asked, is the one these words are about: «ricetta» of «cerca tre ricette vegane».
    public static func isAbout(_ words: [String], task: String) -> Bool {
        let said = TextNormalizer.words(task)
        return words.allSatisfy { word in said.contains { isSame(word, $0) } }
    }

    /// The same word, singular or plural, or the beginning of it («foto», «fotografie»).
    private static func isSame(_ one: String, _ other: String) -> Bool {
        let shorter = min(one.count, other.count)
        guard one != other else { return true }
        guard shorter > 3 else { return false }
        let common = zip(one, other).prefix { $0 == $1 }.count
        return common == shorter || common == shorter - 1 && abs(one.count - other.count) < 3
    }

    private static let verbs: Set<String> = [
        "ferma", "fermami", "fermare", "stoppa", "interrompi", "interrompere", "blocca", "termina", "annulla", "smetti", "stop", "cancel", "abort", "kill", "halt", "end",
    ]
    private static let one: Set<String> = ["compito", "task", "job"]
    private static let many: Set<String> = ["compiti", "tasks", "jobs"]
    /// Says nothing of which one it is.
    private static let empty: Set<String> = [
        "il", "i", "gli", "lo", "la", "le", "l", "un", "tutti", "tutto", "quel", "quello", "quei", "quelli", "questo", "questi", "tuo", "tuoi", "miei", "mio", "due", "tre", "entrambi", "in", "background", "sottofondo", "corso",
        "adesso", "ora", "subito", "stai", "facendo", "hai", "che",
        "the", "all", "of", "my", "your", "that", "this", "these", "those", "both", "two", "three", "running", "current", "right", "now", "you", "are", "re", "have", "is", "s", "doing", "a",
    ]
    private static let linking: Set<String> = [
        "di", "del", "dello", "della", "dell", "delle", "dei", "degli", "su", "sul", "sullo", "sulla", "sull", "sulle", "sui", "sugli", "con", "per", "nel", "nei", "nella", "nelle", "about", "on", "for", "with", "to",
    ]
    private static let goingOn: Set<String> = ["e", "ed", "and", "poi", "then", "ma", "but", "quando", "when", "se", "if", "dopo", "after", "tra", "fra"]
}
