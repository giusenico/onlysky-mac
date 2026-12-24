// OnlySkyAppCore — the status menu's typed-command field: `CommandFieldGuard` (no Return that is not the
// user's, no text that OnlySky typed) plus a one-line hint under the field when a Return was refused, so
// the command is not lost silently.
import Combine
import Foundation

@MainActor
public final class CommandFieldModel: ObservableObject {
    public static let taintedTextHint = "Comando non inviato: il testo non risulta digitato da te"
    public static let refusedKeyHint = "Comando non inviato: tasto non riconosciuto come tuo"
    public static let hintDuration: TimeInterval = 4

    /// Shown under the field for `hintDuration` after a refused Return.
    @Published public private(set) var hint: String?

    private let scheduler: Scheduling
    private let ownPID: Int64
    private var guardState = CommandFieldGuard()
    private var hideWork: ScheduledWork?

    public init(scheduler: Scheduling, ownPID: Int64) {
        self.scheduler = scheduler
        self.ownPID = ownPID
    }

    /// The text changed; `origin` is the event behind the edit.
    public func textChanged(_ origin: InputOrigin?) {
        guardState.textChanged(origin, ownPID: ownPID)
    }

    /// Return was pressed on `text` (already trimmed). True when it may be sent. A refusal of non-empty
    /// text shows the matching hint; the host empties the field either way.
    public func submit(text: String, origin: InputOrigin?) -> Bool {
        let verdict = guardState.submit(origin, ownPID: ownPID)
        guard !text.isEmpty else { return false }
        if verdict.isAccepted {
            show(nil)
            return true
        }
        // The Return itself was genuine: then it was the text that OnlySky had typed.
        let keyWasGenuine = SelfInputGuard.verdict(origin, sensitivity: StatusMenuAction.submit.sensitivity, ownPID: ownPID).isAccepted
        show(keyWasGenuine ? Self.taintedTextHint : Self.refusedKeyHint)
        return false
    }

    /// The field was emptied because the menu opened or closed: no hint, no taint.
    public func reset() {
        guardState.reset()
        show(nil)
    }

    private func show(_ text: String?) {
        hideWork?.cancel()
        hideWork = nil
        hint = text
        guard text != nil else { return }
        hideWork = scheduler.schedule(after: Self.hintDuration) { [weak self] in
            self?.hint = nil
            self?.hideWork = nil
        }
    }
}
