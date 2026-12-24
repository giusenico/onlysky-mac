import Foundation
import NaturalLanguage
import OnlySkyContract

/// The two languages OnlySky speaks. Chosen per utterance from the text itself.
public enum SpeechLanguage: String, Sendable, CaseIterable {
    case italian = "it"
    case english = "en"

    /// BCP 47 identifier of the system voice used for this language.
    public var voiceLocale: String {
        switch self {
        case .italian: return "it-IT"
        case .english: return "en-US"
        }
    }

    /// Below either threshold the text is too short to classify reliably: it is taken to be in the language in force.
    static let minimumWords = 2
    static let minimumLetters = 8

    /// Italian or English, using `NLLanguageRecognizer` constrained to those two languages.
    /// Very short strings (fewer than two words or eight letters) are in the language OnlySky is in: what it says is its own.
    public static func detect(_ text: String) -> SpeechLanguage {
        let words = text.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }
        let letters = text.reduce(0) { $1.isLetter ? $0 + 1 : $0 }
        guard words.count >= minimumWords, letters >= minimumLetters else {
            return AppLanguage.current == .english ? .english : .italian
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.italian, .english]
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        let english = hypotheses[.english] ?? 0
        let italian = hypotheses[.italian] ?? 0
        return english > italian ? .english : .italian
    }
}
