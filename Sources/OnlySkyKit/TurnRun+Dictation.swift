// OnlySkyKit — the owner's own words: what they dictate is typed as they said it (`Dictation`), and what they say while a confirmation
// is up corrects what was about to be done.
//
// - A model that types another text than the dictated one is told so, once per dictation, and nothing is typed: the planner writes it
//   again; the executor's plan is left to the planner. The same text a second time is typed: it may be something else (a search).
// - Nothing spoken approves a confirmation. A correction («no, scrivi …», `Correction`) withdraws it; when it is withdrawn, or turned down
//   with something said meanwhile still waiting, the turn goes on with the planner and those words instead of ending there; the planner's own turns go on by themselves.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// What the turn was asked, with everything said for it since, and the last words dictated in it.
struct OwnersWords: Sendable {
    private(set) var said: String
    /// What came after the request, sentence by sentence.
    private(set) var later: [String] = []
    private(set) var dictated: String?
    /// The model was told about these words.
    private var isTold = false

    init(_ utterance: String) {
        said = utterance
        dictated = Dictation.words(in: utterance)
    }

    mutating func add(_ words: [String]) {
        later += words
        for text in words {
            said += " " + text
            guard let new = Dictation.words(in: text) else { continue }
            dictated = new
            isTold = false
        }
    }

    /// The dictated words `text` changes, the first time.
    mutating func changed(by text: String) -> String? {
        guard !isTold, let dictated, Dictation.isReworded(text, from: dictated, said: said) else { return nil }
        isTold = true
        return dictated
    }
}

extension TurnRun {
    /// For the model: `action` would type another text than the one dictated. Nil otherwise.
    func changedDictation(_ action: Action) -> String? {
        guard case .type(_, let text) = action, let dictated = ownersWords.withLock({ $0.changed(by: text) }) else { return nil }
        recordSkipped(action, .notTheirWords, Messages.notTheirWords)
        return Messages.typeTheirWords(dictated)
    }

    /// The owner has just turned a confirmation down, with words for this task said while it was up: the refusal is then the task's
    /// correction, not its end.
    func takesCorrection() -> Bool {
        guard mode == .act, wasTurnedDown, !isCancelled, canGoOnWithPlanner, session.hasInstruction(for: control) else { return false }
        wasTurnedDown = false
        stopReason = nil
        failure = nil
        handOver = "corrected"
        handOverNote = Messages.correctedToPlanner
        return true
    }
}
