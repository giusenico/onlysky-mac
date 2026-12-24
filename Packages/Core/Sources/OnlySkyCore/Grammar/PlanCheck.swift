// OnlySkyCore — whether a request asks for more than a short plan did («mi trovi su Firefox Zefiro» is not done with Firefox open, nor «cerca Paolo» with the cursor in the search field). It only decides that the planner has a look.
import Foundation

public enum PlanCheck {
    /// `utterance` names something besides opening `apps`: what to do there.
    public static func asksForMore(than apps: [String], in utterance: String) -> Bool {
        let said = OnlySkyName.dropped(from: utterance)
        let english = EnglishRequest(said).text
        var words = (english.isEmpty ? said : english).split(whereSeparator: \.isWhitespace).flatMap { TextNormalizer.words(String($0)) }
        for app in apps {
            let name = TextNormalizer.words(app)
            let spoken = GrammarTables.appAliases.filter { $0.value == app }.keys.map(OpenMicTables.words)
            for name in ([name] + spoken + name.map { [$0] }).sorted(by: { $0.count > $1.count }) where !name.isEmpty {
                while let start = words.indices.first(where: { words[$0...].starts(with: name) }) { words.removeSubrange(start..<(start + name.count)) }
            }
        }
        return words.contains { !says(nothing: $0) }
    }

    /// «Cerca Marta», «mi cerchi un volo»: a text to look for, which has to be written somewhere.
    public static func asksToSearch(_ utterance: String) -> Bool {
        let english = TextNormalizer.words(EnglishRequest(utterance).text)[...]
        if let form = englishSearchForms.first(where: { english.starts(with: $0) }) { return english.dropFirst(form.count).contains { !says(nothing: $0) } }
        let words = OpenMicFilter.stripRequestPrefixes(TextNormalizer.words(utterance)[...], OpenMicTables.easedPrefixes).rest
        guard let first = words.first, searchForms.contains(first) else { return false }
        return words.dropFirst().contains { !says(nothing: $0) }
    }

    private static let searchForms: Set<String> = ["cerca", "cercami", "cerchi", "cercare", "cercarmi", "ricerca", "ricercami"]
    private static let englishSearchForms = OpenMicTables.longestFirst(["search", "search for", "search up", "find", "find me", "look up", "look for", "google", "look me up"])

    private static func says(nothing word: String) -> Bool {
        EverydayTables.openForms[word] != nil || OpenMicTables.connectors.contains(word) || OpenMicTables.conjunctions.contains(word)
            || EverydayTables.fillerWords.contains(word) || EverydayTables.appNouns.contains(word) || empty.contains(word)
    }

    /// Around the name of an app they ask for nothing else.
    private static let empty: Set<String> = [
        "mi", "ci", "puoi", "potresti", "riesci", "vorrei", "voglio", "che", "tu", "per", "favore", "piacere", "grazie", "ok", "okay", "allora", "senti", "ascolta",
        "bene", "perfetto", "si", "no", "dai", "vai", "vada", "andare", "passa", "passare", "torna", "tornare", "usa", "usare", "metti", "mettere", "mostrami", "mostra",
        "fammi", "fai", "vedere", "partire", "aperto", "aperta", "davanti", "primo", "piano", "browser", "programma", "finestra", "computer", "mac", "qui", "qua", "questo",
        "questa", "mio", "mia", "an", "the", "my", "please", "can", "you", "could", "go", "to", "me", "show", "start", "run", "thanks",
        "up", "over", "back", "switch", "bring", "pull", "take", "get", "jump", "head", "load", "fire", "boot", "program", "programme", "application", "window", "front", "foreground", "it", "called", "named",
    ]
}
