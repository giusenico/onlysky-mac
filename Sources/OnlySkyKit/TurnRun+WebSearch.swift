// OnlySkyKit — «cerca su Google …» without a model: the default browser, a new tab, the words, Return. Every action is judged
// as always.
//
// The words are typed only where the new tab's cursor is seen. ⌘T may do nothing (a page can take it, the tab may be slow),
// and then the cursor is still in what the owner was writing: a message, whose Return sends it. So the element table must show
// the focus on another text field than before ⌘T, or on the browser's own address field (`SearchFocus`). It is looked at for
// up to `SessionTiming.searchFocusTimeoutMs`. If it cannot be told, or the focus has moved again when the words are about to be
// typed, nothing is typed: the turn goes on with the planner, which sees the screen and is told what is done and what is left.
import Foundation
import OnlySkyContract

extension TurnRun {
    func runWebSearch(_ query: String) async {
        let browser = deps.defaultBrowser?() ?? "Safari"
        let newTab: [Action] = [.open(app: browser), .key(KeyChord(modifiers: [.cmd], key: "t"))]
        let words = Action.type(element: nil, text: query)
        let send = Action.key(KeyChord(modifiers: [], key: "return"))
        // A dry run shows the steps: there is no new tab to look at.
        guard mode == .act else {
            await runInstant(newTab + [words, send])
            return
        }
        defer { opensForMoreIn = nil }
        let opened = await runSteps(newTab) { [self] in
            shownReply = Messages.searching(query, in: browser)
            speak(Messages.searching(query, in: browser))
        }
        guard opened else { return }
        // Still the table ⌘T was judged on.
        switch await lookForCursor(before: snapshot.elements.first(where: \.focused)) {
        case .over:
            return
        case .unknown:
            await leaveSearchToPlanner(query, in: browser)
        case .ready:
            // The words are for that field: a table read later must still show the focus there.
            screenshotReference = snapshot
            switch await act(words, next: .action(send)) {
            case .proceed:
                await runSteps([send])
            case .stale:
                // Always before the first character.
                await leaveSearchToPlanner(query, in: browser)
            case .ownerSpoke:
                leftForInstruction = true
            case .endTurn, .stop:
                return
            }
        }
    }

    private enum NewTabCursor {
        /// Where a search can be typed; or another app is in front, and the next action ends the turn for that
        /// (`opensForMoreIn`).
        case ready
        case unknown
        /// The turn has ended.
        case over
    }

    /// Reads the table until it shows the focus in the new tab.
    private func lookForCursor(before: UIElement?) async -> NewTabCursor {
        let start = timing.now()
        while true {
            guard !isCancelled, await refreshSnapshot(), !isCancelled else { return .over }
            if snapshot.bundleID != opensForMoreIn?.bundleID || SearchFocus.isInNewTab(snapshot.elements.first(where: \.focused), before: before) {
                return .ready
            }
            let left = timing.searchFocusTimeoutMs - elapsedMs(since: start)
            guard left > 0 else { return .unknown }
            await timing.sleep(min(max(1, timing.refocusPollMs), left))
        }
    }

    /// Nothing has been typed. Only with the browser still in front.
    private func leaveSearchToPlanner(_ query: String, in browser: String) async {
        guard !isCancelled, await readAgain(), !isCancelled else { return }
        guard snapshot.bundleID == opensForMoreIn?.bundleID else {
            fail(Messages.leftOpenedApp(browser))
            return
        }
        guard let handler = deps.escalation, handler.canPlan else {
            fail(Messages.searchFieldUnknown(in: browser))
            return
        }
        // The planner may use other apps, and judges its actions on its own screenshots.
        opensForMoreIn = nil
        screenshotReference = nil
        handOverNote = Messages.searchLeftToPlanner(query, in: browser)
        await runEscalation(route: .webSearch(query))
    }
}

/// Where the focus is after ⌘T, from the element table alone.
enum SearchFocus {
    /// `now` takes text and is not what had the focus before ⌘T, or it is the browser's address field. With nothing known to
    /// have had the focus before, only the address field will do: the table may simply not have shown it.
    static func isInNewTab(_ now: UIElement?, before: UIElement?) -> Bool {
        guard let now, takesText(now), !now.secure else { return false }
        if isAddressField(now) { return true }
        // A chat's field grows and moves with what is in it, and may change its name in place: either alone is no other field.
        guard let before, now.role != before.role || now.label != before.label else { return false }
        return !TargetResolver.closeFrames(before.frame, now.frame)
    }

    private static func takesText(_ element: UIElement) -> Bool {
        ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(element.role)
    }

    /// What Safari, the Chrome family and Firefox call their address field, in Italian and English. Not just «indirizzo»: a
    /// page's form has that too.
    static let addressFieldNames = [
        "barra degli indirizzi", "barra di ricerca e degli indirizzi", "inserisci un indirizzo", "inserisci l'indirizzo",
        "campo di ricerca smart", "campo di ricerca intelligente",
        "address and search bar", "address bar", "enter address", "smart search field",
    ]

    static func isAddressField(_ element: UIElement) -> Bool {
        let label = element.label.lowercased().replacingOccurrences(of: "’", with: "'")
        return addressFieldNames.contains { label.contains($0) }
    }
}
