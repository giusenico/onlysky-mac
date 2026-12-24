// OnlySkyModels — "pensa bene" / "think hard": the user asks for the stronger model.
import Foundation

public enum EscalationPhrases {
    /// True when the utterance contains one of the phrases as whole words, ignoring case,
    /// diacritics and punctuation.
    public static func requestsDeepThinking(_ utterance: String) -> Bool {
        let text = " " + normalize(utterance) + " "
        return normalizedPhrases.contains { text.contains(" " + $0 + " ") }
    }

    static let phrases = [
        // Italian
        "pensa bene", "pensaci bene", "pensa attentamente", "pensaci attentamente", "pensa con attenzione",
        "pensaci con attenzione", "ragiona bene", "ragionaci bene", "rifletti bene", "rifletti attentamente",
        "pensa a fondo", "pensaci a fondo",
        // English
        "think hard", "think harder", "think carefully", "think it through", "think really hard",
        "think deeply", "think long and hard",
    ]

    private static let normalizedPhrases = phrases.map(normalize)

    /// Lowercased, diacritics folded, everything that is not a letter or digit turned into a space,
    /// spaces collapsed.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        let spaced = String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " })
        return spaced.split(separator: " ").joined(separator: " ")
    }
}
