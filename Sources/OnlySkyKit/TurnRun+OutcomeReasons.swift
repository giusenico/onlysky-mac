// OnlySkyKit — the journal's `outcomeReasons`: for each outcome that is not a plain
// success, a fixed code (`OutcomeReason`) plus the message the user already saw for it.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension TurnRun {
    /// Gives the outcome just appended to the record its reason.
    func noteReason(_ reason: OutcomeReason, _ message: String?) {
        let index = recorder.record.outcomes.count - 1
        guard index >= 0 else { return }
        outcomeReasons[index] = reason.entry(message)
    }

    /// An action stopped before the platform saw it, where the record had no entry for it: a "skipped"
    /// outcome with its reason. The text of a `type` is never journaled here (it was meant for a context it
    /// did not reach: an excluded app, a secure field, an unreadable screen).
    func recordSkipped(_ action: Action, _ reason: OutcomeReason, _ message: String) {
        let line: String
        if case .type(let element, _) = action {
            line = element.map { "type #\($0) <redacted>" } ?? "type <redacted>"
        } else {
            line = ActionParser.render(action)
        }
        recorder.record.actions.append(line)
        recorder.record.outcomes.append(Self.skippedOutcome)
        noteReason(reason, message)
    }

    static let skippedOutcome = "skipped"

    /// One entry per outcome, "" where there is no reason.
    var journalOutcomeReasons: [String] {
        recorder.record.outcomes.indices.map { outcomeReasons[$0] ?? "" }
    }
}
