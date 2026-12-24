import Foundation
import NaturalLanguage
import OnlySkyContract

/// What the engines heard of one sentence, and what is kept of it.
///
/// Parakeet writes both languages, mixing them up on short commands; Apple's recognisers are one per language, and each writes
/// everything in its own. The rules come from 1,572 decodes of synthetic voices, clean and with noise: half of the
/// sentences to design them, the other half to check them.
struct Hearing: Sendable {
    /// `nil`: not there, late or failed. An empty text is an answer.
    var parakeet: CheckedTranscript?
    var apple: [AppLanguage: CheckedTranscript] = [:]

    // MARK: - One language

    /// The text if the sentence was in `language`; `nil` if no engine that writes it answered.
    func text(in language: AppLanguage, knownNames: [String]) -> CheckedTranscript? {
        guard let parakeet, let apple = apple[language] else { return parakeet ?? apple[language] }
        switch language {
        case .italian: return Self.italian(parakeet: parakeet, apple: apple, knownNames: knownNames)
        case .english: return Self.english(parakeet: parakeet, apple: apple, knownNames: knownNames)
        }
    }

    /// Apple's text, unless it is empty or only Parakeet's holds a known name; if each holds one the other
    /// lacks, Apple's.
    static func italian(
        parakeet: CheckedTranscript, apple: CheckedTranscript, knownNames: [String]
    ) -> CheckedTranscript {
        if apple.transcript.text.allSatisfy(\.isWhitespace) { return parakeet }
        if holderOfNames(parakeet: parakeet, apple: apple, knownNames: knownNames) == .parakeet { return parakeet }
        return asked(apple, as: parakeet)
    }

    /// The text of the engine that is surer of it, unless only the other's holds a known name. Neither engine is the
    /// better one in English, but each knows when it is guessing: this is right more often than either.
    static func english(
        parakeet: CheckedTranscript, apple: CheckedTranscript, knownNames: [String]
    ) -> CheckedTranscript {
        switch holderOfNames(parakeet: parakeet, apple: apple, knownNames: knownNames) {
        case .parakeet: return parakeet
        case .apple: return asked(apple, as: parakeet)
        case nil: return apple.sureness > parakeet.sureness ? asked(apple, as: parakeet) : asked(parakeet, as: apple)
        }
    }

    private enum Holder { case parakeet, apple }

    /// The only engine that wrote a known name, if just one did.
    private static func holderOfNames(
        parakeet: CheckedTranscript, apple: CheckedTranscript, knownNames: [String]
    ) -> Holder? {
        let parakeetWords = words(parakeet.transcript.text)
        let appleWords = words(apple.transcript.text)
        guard parakeetWords != appleWords else { return nil }
        var onlyParakeet = false
        var onlyApple = false
        for name in knownNames where name.count(where: \.isLetter) >= BlendedTranscriber.minimumNameLetters {
            let name = words(name)
            switch (contains(parakeetWords, name), contains(appleWords, name)) {
            case (true, false): onlyParakeet = true
            case (false, true): onlyApple = true
            default: break
            }
        }
        guard onlyParakeet != onlyApple else { return nil }
        return onlyParakeet ? .parakeet : .apple
    }

    /// `kept`, with the question mark `other` heard if `kept` has no ending of its own: Apple's Italian nearly always
    /// leaves it out, and it tells a question from a statement.
    private static func asked(_ kept: CheckedTranscript, as other: CheckedTranscript) -> CheckedTranscript {
        guard other.transcript.text.last(where: { !$0.isWhitespace }) == "?" else { return kept }
        var question = kept.transcript.text
        while let last = question.last, last.isWhitespace || ",;:".contains(last) { question.removeLast() }
        guard let last = question.last, !".!?…".contains(last) else { return kept }
        return CheckedTranscript(
            transcript: Transcript(
                text: question + "?", language: kept.transcript.language, isFinal: kept.transcript.isFinal),
            originalText: kept.originalText, scriptMismatch: kept.scriptMismatch, confidence: kept.confidence)
    }

    /// Lowercase words without accents; everything that is not a letter or a digit separates them.
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func contains(_ words: [String], _ name: [String]) -> Bool {
        guard !name.isEmpty, words.count >= name.count else { return false }
        return (0...(words.count - name.count)).contains { words[$0..<($0 + name.count)].elementsEqual(name) }
    }

    // MARK: - Two languages

    /// How much more English than Italian the sentence sounds: above zero, English.
    ///
    /// Apple's recogniser for the language spoken is surer of its text than the one that forces it into the other
    /// language: that decides, with what language the texts of the two engines that can write both are in (the Italian
    /// recogniser spells plain English well). Where a language's own recogniser did not answer, Parakeet's confidence
    /// stands for it.
    func leaning(first: AppLanguage) -> Double {
        func sureness(of language: AppLanguage) -> Double { (apple[language] ?? parakeet)?.sureness ?? 0 }
        return sureness(of: .english) - sureness(of: .italian)
            + LanguageChoice.parakeetTextWeight * Self.englishness(of: parakeet?.transcript.text ?? "")
            + LanguageChoice.italianTextWeight * Self.englishness(of: apple[.italian]?.transcript.text ?? "")
            + (first == .english ? LanguageChoice.firstWeight : -LanguageChoice.firstWeight)
    }

    /// - Parameters:
    ///   - languages: both, the likeliest first.
    ///   - shown: the language of the partial already on screen for this sentence.
    func choice(
        among languages: [AppLanguage], shown: AppLanguage? = nil, knownNames: (AppLanguage) -> [String]
    ) -> LanguageChoice {
        let leaning = leaning(first: languages.first ?? .italian)
        let alone: AppLanguage = leaning > 0 ? .english : .italian
        var language = alone
        if let shown, shown != alone, abs(leaning) < LanguageChoice.shownWeight { language = shown }
        var checked = text(in: language, knownNames: knownNames(language))
        if checked == nil {  // only the other language's recogniser answered
            language = language == .english ? .italian : .english
            checked = text(in: language, knownNames: knownNames(language))
        }
        if let kept = checked {
            checked = CheckedTranscript(
                transcript: Transcript(text: kept.transcript.text, language: language.rawValue, isFinal: kept.transcript.isFinal),
                originalText: kept.originalText, scriptMismatch: kept.scriptMismatch, confidence: kept.confidence)
        }
        return LanguageChoice(language: language, checked: checked, isHeldByPartial: language == shown && language != alone)
    }

    /// From -1 (Italian) to 1 (English); 0 if there is nothing to tell from.
    static func englishness(of text: String) -> Double {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.italian, .english]
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        return (hypotheses[.english] ?? 0) - (hypotheses[.italian] ?? 0)
    }
}

/// Which of two languages a sentence was in. The weights are on a scale where 1 is a recogniser sure of its text against
/// one that heard nothing. None is critical: doubling or halving one changed at most two or three sentences in a hundred.
struct LanguageChoice {
    /// For the language of Parakeet's text. Less than the other: it makes English of many a short Italian command.
    static let parakeetTextWeight = 0.2
    /// For the language of the Italian recogniser's text.
    static let italianTextWeight = 0.3
    /// For the likelier language: it decides what is the same in both («Safari», «Stop»).
    static let firstWeight = 0.1
    /// For the language a sentence's partials already showed: only clear evidence changes it.
    static let shownWeight = 0.2

    let language: AppLanguage
    let checked: CheckedTranscript?
    /// Kept only because it was on screen already: a final of the same audio would say the other one.
    let isHeldByPartial: Bool
}

extension CheckedTranscript {
    /// An empty text is worth nothing, however sure of it the engine was; one it says nothing about, even odds.
    fileprivate var sureness: Double {
        transcript.text.allSatisfy(\.isWhitespace) ? 0 : confidence ?? 0.5
    }
}
