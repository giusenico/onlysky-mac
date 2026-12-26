// OnlySkyCore — «che compiti hai in corso?», "what tasks are running?": answered by the Mac alone.
//
// As `BarPhrases`: every word must be of this small vocabulary. School has «compiti» too, and a picture a "background".

public enum BackgroundQuestion {
    public static func isAsked(_ utterance: String) -> Bool {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        guard (2...12).contains(words.count), words.allSatisfy(vocabulary.contains), let first = words.first, openers.contains(first) else { return false }
        let said = Set(words)
        let isBehind = !said.isDisjoint(with: behind)
        if !said.isDisjoint(with: tasks) { return isBehind || !said.isDisjoint(with: underWay) }
        return isBehind && !said.isDisjoint(with: doing)
    }

    private static let tasks: Set<String> = ["compiti", "compito", "attivita", "task", "tasks", "jobs"]
    private static let behind: Set<String> = ["background", "sottofondo"]
    /// They run, or how far they are.
    private static let underWay: Set<String> = ["corso", "facendo", "eseguendo", "punto", "running", "doing", "going", "far", "status"]
    private static let doing: Set<String> = ["facendo", "eseguendo", "hai", "running", "doing", "working"]
    /// It asks, or has them listed: «fai i compiti» does not. («Che» and «a» before it went with the courtesy.)
    private static let openers: Set<String> = [
        "che", "cosa", "quali", "quale", "quanti", "quante", "hai", "ci", "stai", "a", "elenca", "elencami", "dimmi", "mostra", "mostrami", "compiti", "attivita", "punto",
        "what", "whats", "which", "how", "any", "are", "do", "is", "list", "show", "tell",
    ]
    private static let vocabulary: Set<String> = tasks.union(behind).union(underWay).union(doing).union(openers).union([
        "sono", "e", "in", "i", "il", "le", "gli", "tuoi", "tue", "adesso", "ora", "al", "momento", "ancora", "con", "sei",
        "s", "there", "you", "your", "the", "me", "have", "got", "on", "right", "now", "at", "moment", "currently", "still", "many", "of", "along",
    ])
}
