// OnlySkyCore — "clicca Invia" resolved against the element table with no model (level 3).
import Foundation
import OnlySkyContract

public struct ElementMatch: Equatable, Sendable {
    public let element: UIElement
    /// 0...1: 1 for an exact (normalised) label match.
    public let score: Double
    /// `.press(id)` for buttons, links, menu items; `.clickElement(id)` for text fields.
    public let action: Action

    public init(element: UIElement, score: Double, action: Action) {
        self.element = element
        self.score = score
        self.action = action
    }
}

/// Matches "click/press/tap/select <label>" (Italian or English) to exactly one enabled element.
/// Returns nil unless the best score is ≥ `minScore` and beats the runner-up by ≥ `minMargin`, so two
/// "Invia" buttons never produce an arbitrary choice.
public struct ElementMatcher: Sendable {
    public let minScore: Double
    public let minMargin: Double

    public init(minScore: Double = 0.85, minMargin: Double = 0.15) {
        self.minScore = minScore
        self.minMargin = minMargin
    }

    public func match(_ utterance: String, in snapshot: UISnapshot) -> ElementMatch? {
        if let queries = EnglishLabel.queries(utterance) {
            return queries.lazy.compactMap { match(query: $0, in: snapshot, score: EnglishLabel.score) }.first
        }
        return Self.labelQuery(utterance).flatMap { match(query: $0, in: snapshot, score: Self.score) }
    }

    private func match(query: String, in snapshot: UISnapshot, score: (_ query: String, _ label: String) -> Double) -> ElementMatch? {
        var best: (element: UIElement, action: Action, score: Double)?
        var runnerUp = 0.0
        for element in snapshot.elements where element.enabled {
            guard let action = ElementRoles.action(for: element) else { continue }
            let label = TextNormalizer.normalize(element.label)
            guard !label.isEmpty else { continue }
            let score = score(query, label)
            guard score > 0 else { continue }
            if let current = best {
                if score > current.score {
                    runnerUp = current.score
                    best = (element, action, score)
                } else {
                    runnerUp = max(runnerUp, score)
                }
            } else {
                best = (element, action, score)
            }
        }
        guard let best, best.score >= minScore, best.score - runnerUp >= minMargin else { return nil }
        return ElementMatch(element: best.element, score: best.score, action: best.action)
    }

    // MARK: - Query

    /// The English ones are in `EnglishLabel`.
    static let clickVerbs: Set<String> = ["clicca", "premi", "tocca", "seleziona"]
    /// Articles, prepositions and role nouns dropped around the label ("clicca sul pulsante Invia").
    static let leadingNoise: Set<String> = [
        "su", "sul", "sulla", "sullo", "sull", "sui", "sugli", "sulle", "il", "lo", "la", "l", "i", "gli", "le",
        "on", "the", "pulsante", "bottone", "tasto", "voce", "icona", "campo", "casella", "link", "button", "icon",
        "field", "menu",
    ]
    static let trailingNoise: Set<String> = ["pulsante", "bottone", "tasto", "icona", "campo", "button", "link", "icon", "field"]
    /// Labels are short: a longer query is not a label.
    static let maxQueryLength = 200

    /// The normalised label the user named, or nil if the utterance is not a click request.
    static func labelQuery(_ utterance: String) -> String? {
        var words = InstantGrammar.stripFillers(TextNormalizer.words(utterance))[...]
        guard let verb = words.first, clickVerbs.contains(verb) else { return nil }
        words = words.dropFirst()
        while let first = words.first, leadingNoise.contains(first) { words = words.dropFirst() }
        while let last = words.last, trailingNoise.contains(last) { words = words.dropLast() }
        let query = words.joined(separator: " ")
        guard !query.isEmpty, query.count <= maxQueryLength else { return nil }
        return query
    }

    // MARK: - Score

    /// Both arguments normalised. 1.0 exact; (0.7, 0.9) the query is the label's first whole words;
    /// (0.4, 0.7) the query appears as whole words inside the label; 0 otherwise (no partial words:
    /// "invia" does not match "inviati"). Within a band, a query covering more of the label scores higher.
    static func score(query: String, label: String) -> Double {
        if query == label { return 1.0 }
        let queryWords = query.split(separator: " ")
        let labelWords = label.split(separator: " ")
        guard !queryWords.isEmpty, queryWords.count < labelWords.count else { return 0 }
        let coverage = Double(query.count) / Double(label.count)
        if labelWords.starts(with: queryWords) { return 0.7 + 0.2 * coverage }
        for start in 1...(labelWords.count - queryWords.count)
        where labelWords[start..<(start + queryWords.count)].elementsEqual(queryWords) {
            return 0.4 + 0.3 * coverage
        }
        return 0
    }
}
