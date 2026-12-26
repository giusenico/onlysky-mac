// OnlySkyKit — «cerca pasta in questa pagina» without a model: ⌘F, then the words, and never Return.
//
// As with a web search (`TurnRun+WebSearch`), the words are typed only where the cursor is seen in the field to search in: a page may take ⌘F for
// itself, and what the owner was writing would get them. If it cannot be told, nothing is typed and the planner goes on.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension TurnRun {
    /// False: nothing has been typed, and the planner is to go on.
    func runFind(_ words: String) async -> Bool {
        let before = snapshot.elements.first(where: \.focused)
        guard await runSteps([.key(InstantGrammar.findKey)]) else { return !leavesRest }
        let start = timing.now()
        while true {
            guard !isCancelled, await refreshSnapshot(), !isCancelled else { return true }
            if SearchFocus.isInFindField(snapshot.elements.first(where: \.focused), before: before) { break }
            let left = timing.searchFocusTimeoutMs - elapsedMs(since: start)
            guard left > 0 else { return leaveFind(words) }
            await timing.sleep(min(max(1, timing.refocusPollMs), left))
        }
        // For that field alone: a table read later must still show the cursor there.
        screenshotReference = snapshot
        typesAsSaid = true
        defer { typesAsSaid = false }
        switch await act(.type(element: nil, text: words), next: .nothing) {
        case .proceed, .endTurn, .stop: break
        case .stale: return leaveFind(words)
        case .ownerSpoke: leftForInstruction = true
        }
        return true
    }

    private func leaveFind(_ words: String) -> Bool {
        guard canGoOnWithPlanner else {
            fail(Messages.findFieldUnknown)
            return true
        }
        screenshotReference = nil
        handOverNote = Messages.findLeftToPlanner(words)
        return false
    }
}

extension SearchFocus {
    private static let names: Set<String> = ["trova", "cerca", "find", "search", "ricerca"]
    /// Browsers name their own field in many ways: «Indirizzo e ricerca» is one that also says «ricerca».
    private static let addresses: Set<String> = ["indirizzo", "indirizzi", "address", "url"]

    /// `now` is where one writes what to find: another field than the one with the cursor before ⌘F, by its kind or its name when none had it.
    /// Never the browser's address field.
    static func isInFindField(_ now: UIElement?, before: UIElement?) -> Bool {
        guard let now, !now.secure, !isAddressField(now), ["AXSearchField", "AXTextField", "AXComboBox"].contains(now.role) else { return false }
        let words = Set(TextNormalizer.normalize(now.label).split(separator: " ").map(String.init))
        guard words.isDisjoint(with: addresses) else { return false }
        if let before, before.role == now.role, before.label == now.label || TargetResolver.closeFrames(before.frame, now.frame) { return false }
        if now.role == "AXSearchField" || !words.isDisjoint(with: names) { return true }
        return before != nil && isInNewTab(now, before: before)
    }
}
