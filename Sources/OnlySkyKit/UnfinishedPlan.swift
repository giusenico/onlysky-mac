// OnlySkyKit — whether the executor's plan ended before the request did, told without a model: it did nothing and said nothing, only opened
// an app that the request wanted something in, or got no further than the search field. The planner then goes on; if all was done after all, it says so.
import OnlySkyContract
import OnlySkyCore

enum UnfinishedPlan {
    static func leavesWork(_ utterance: String, after steps: [(action: Action, target: UIElement?)]) -> Bool {
        let deeds = steps.filter { if case .wait = $0.action { false } else { true } }
        guard let last = deeds.last else { return true }
        let opened = deeds.compactMap { if case .open(let app) = $0.action { app } else { nil } }
        if opened.count == deeds.count { return PlanCheck.asksForMore(than: opened, in: utterance) }
        let writes = deeds.contains { if case .type = $0.action { true } else { false } }
        return !writes && isSearchField(last.target) && PlanCheck.asksToSearch(utterance)
    }

    /// Where a search is written, or the button that opens it.
    private static func isSearchField(_ target: UIElement?) -> Bool {
        guard let target else { return false }
        if ["AXTextField", "AXSearchField", "AXComboBox", "AXTextArea"].contains(target.role) { return true }
        let label = TextNormalizer.normalize(target.label).split(separator: " ").first.map(String.init)
        return label.map(["cerca", "ricerca", "search", "find", "trova"].contains) ?? false
    }
}
