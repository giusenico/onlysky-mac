// OnlySkyCore — the first step of a sentence that is still being said, when it can do no harm: a new tab, scrolling, the search in the page.
import Foundation
import OnlySkyContract

extension InstantGrammar {
    /// What `utterance` starts by asking for, with more to do after it. Only what costs nothing should the sentence change its mind.
    public func leadingStep(_ utterance: String) -> Action? {
        guard !utterance.contains(":"), !utterance.contains(where: EverydayTables.quotes.contains) else { return nil }
        let tokens = utterance.split(whereSeparator: \.isWhitespace)
        for count in stride(from: min(tokens.count - 1, Self.maxStepWords), through: 2, by: -1) {
            let head = String(utterance[..<tokens[count - 1].endIndex])
            guard let actions = match(head), actions.count == 1, let action = actions.first else { continue }
            let next = TextNormalizer.words(String(tokens[count])).first ?? ""
            let joins = EverydayTables.sequels.contains(next)
            switch action {
            case .key(Self.findKey) where TextNormalizer.words(head).count > 2:
                // «Cerca nella pagina offerte»: what to look for follows at once.
                return joins ? nil : action
            case .key(Self.newTabKey), .scroll:
                let isOver = head.last.map { ",.;".contains($0) } == true || (joins && tokens.count > count + 1)
                return isOver ? action : nil
            default: return nil
            }
        }
        return nil
    }

    private static let maxStepWords = 8
    public static let newTabKey = KeyChord(modifiers: [.cmd], key: "t")
    public static let findKey = KeyChord(modifiers: [.cmd], key: "f")
}
