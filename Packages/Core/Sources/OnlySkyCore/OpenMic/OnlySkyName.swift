// OnlySkyCore — OnlySky's name as the speech model writes it.
import Foundation

public enum OnlySkyName {
    /// Normalised, with "open sky": how an Italian "only sky" may be written by the recogniser.
    static let spoken = ["onlysky", "only sky", "open sky"]
    /// «Open Sky Go» is an app.
    static let pattern = #"(?:only|open)\s*sky\b(?!\s+go\b)"#

    /// Asks whether it is there; with its name, said to nobody else.
    private static let presenceChecks: Set<String> = [
        "mi senti", "mi sentite", "ci sei", "sei li", "sei la", "mi ascolti", "stai ascoltando", "sei in ascolto", "sei attivo", "sei acceso", "sei pronto", "funzioni",
        "can you hear me", "do you hear me", "are you there", "you there", "are you listening", "are you on", "are you active", "are you awake", "are you ready",
        "are you working", "do you work",
    ]

    /// The name is somewhere in the sentence.
    public static func isSaid(in utterance: String) -> Bool {
        utterance.range(of: #"\b"# + pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The sentence without the name in front («OnlySky, ieri…» → «, ieri…»).
    public static func dropped(from utterance: String) -> String {
        utterance.replacingOccurrences(
            of: #"^(\W*(?:(?:ehi|hey|ciao|ok|allora|hi|hello|okay|so)\W+)?)"# + pattern, with: "$1", options: [.regularExpression, .caseInsensitive]
        )
    }

    /// Nothing but the name: «open sky» does not open an app called Sky.
    static func isWhole(_ words: [String]) -> Bool { spoken.contains(words.joined(separator: " ")) }

    /// «Mi senti, OnlySky?», «OnlySky, ci sei?».
    static func isPresenceCheck(_ words: [String]) -> Bool {
        for name in spoken.map(OpenMicTables.words) where words.count > name.count {
            if words.suffix(name.count).elementsEqual(name), presenceChecks.contains(words.dropLast(name.count).joined(separator: " ")) { return true }
            if words.starts(with: name), presenceChecks.contains(words.dropFirst(name.count).joined(separator: " ")) { return true }
        }
        return false
    }
}
