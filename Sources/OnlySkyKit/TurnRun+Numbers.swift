// OnlySkyKit — «dodici», «doppio clic sul dodici», «trascina il tre sul nove»: a turn of one action on the control a number was drawn on
// (`Session+Numbers`). From `act` on it is a click by name: the same checks, the same questions, the same denials.
import OnlySkyContract
import OnlySkyCore

extension TurnRun {
    /// This turn's `#N` may be of a control that the ordinary table leaves out.
    private var readsEveryControl: Bool {
        if case .numbered = admission { true } else { false }
    }

    /// The table of the window in front, as this turn needs it.
    func readTable() async throws -> UISnapshot {
        readsEveryControl ? try await session.everyControl() : try await deps.ui.snapshot(maxElements: timing.maxElements)
    }

    /// `action` is still what the number stands for on `table`, read after it was chosen: the same button of another row may be in its place.
    func isStillNumbered(_ action: Action, on table: UISnapshot) -> Bool {
        if case .numbered(let order) = admission { order.action(on: table) == action } else { true }
    }

    /// The control is looked for on the screen as it is now, twice at most: it may change once more before the click.
    func pressNumbered(_ order: NumberedOrder) async {
        defer { modelSnapshot = nil }
        for attempt in 1...2 {
            guard await refreshSnapshot(), !isCancelled, let action = order.action(on: snapshot) else { break }
            if attempt == 1 { record(.instant([action])) }
            modelSnapshot = snapshot
            switch await act(action) {
            case .stale: continue
            case .ownerSpoke:
                leftForInstruction = true
                return
            case .proceed, .endTurn, .stop: return
            }
        }
        guard !isCancelled, !ended, failure == nil else { return }
        if recorder.record.route.isEmpty { record(.instant([])) }
        session.numbersAreDue()
        speak(Messages.numberGone)
    }
}
