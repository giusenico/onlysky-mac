// OnlySkyCore — text normalisation shared by the grammar, the element matcher and the safety lexicon.
import Foundation

public enum TextNormalizer {
    /// Lowercase, without diacritics or punctuation, single spaces, trimmed.
    ///
    /// - Compatibility forms are mapped first (NFKC): "𝐃𝐞𝐥𝐞𝐭𝐞", "Ｄｅｌｅｔｅ", "ﬁ" become plain letters.
    /// - Invisible format characters (zero-width spaces and joiners, soft hyphen, word joiner, bidi controls,
    ///   variation selectors: every `Cf` or default-ignorable scalar) are dropped without breaking the word,
    ///   so "In\u{200B}via" → "invia".
    /// - Every other character that is not a letter or a digit (punctuation, symbols, emoji, apostrophes)
    ///   becomes a word break: "l'ultima" → "l ultima", "Salva con nome…" → "salva con nome".
    public static func normalize(_ s: String) -> String {
        let folded = s.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        var lastKept = false
        for scalar in folded.unicodeScalars {
            let properties = scalar.properties
            if properties.generalCategory == .format || properties.isDefaultIgnorableCodePoint { continue }
            switch properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber:
                if pendingSpace, !out.isEmpty { out.append(" ") }
                pendingSpace = false
                out.append(scalar)
                lastKept = true
            case .nonspacingMark, .spacingMark, .enclosingMark:
                // Marks survive only attached to a kept letter (non-Latin scripts).
                if lastKept, !pendingSpace { out.append(scalar) }
            default:
                pendingSpace = true
                lastKept = false
            }
        }
        return String(out)
    }

    /// `normalize(s)` split into words.
    static func words(_ s: String) -> [String] {
        normalize(s).split(separator: " ").map(String.init)
    }
}
