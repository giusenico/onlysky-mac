// OnlySkyKit — waiting for the screen to stop changing after an action, or not yet.
//
// A run of plain keys needs no look at the screen between one and the next, so it does not wait for one (`SettlePace`), and
// neither does the Return that ends a line of a longer text; nor, in a multi-line field of an app where a Return only breaks the
// line, the line after it. The next action is only announced (`PlannerHost.perform(_:next:)`),
// so a settle that was skipped, or cut short before the screen was still, is owed: it is made up for before anything but that
// announced action, i.e. before every capture, before a confirmation's control is looked up, and before any other action that
// uses the screen. Every action is judged on a table of its own all the same, run or no run.
//
// The strokes of a drawing follow each other the same way: they are aimed at the picture the model saw.
//
// Return and Space act on whatever has the focus, and may open or close what comes next. Before them the last key gets a
// short settle, so that the gate judges the control they will land on; after them the whole one. A Tab moves the focus, so
// every key after it gets that short settle too: its letter must be judged in the field it will be written in. When the
// short one ends with the screen still changing, nobody knows where the key would land: the whole one is done at once.
//
// The planner acts while the model still writes, so what comes next may not be known yet: the settle then goes on beside the
// writing, and is waited for, or dropped, once the next action is there (`OwedSettle.running`).
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

enum SettlePace: Equatable {
    case whole
    /// At most `SessionTiming.briefSettleMs`; the whole one as well if the screen was not still by then.
    case brief
    case none

    init(after action: Action, next: UpcomingAction) {
        switch (action, next) {
        case (.type(_, let text), .sameText(.key)) where !text.contains(where: \.isNewline):
            self = .none
        case (.type(_, let text), .action(.key)) where !text.contains(where: \.isNewline):
            self = .brief
        case (.key(let chord), .action(.key(let following))) where Self.isPlain(chord) && Self.isPlain(following) && !Self.activates(chord):
            self = Self.activates(following) || Self.movesFocus(chord) ? .brief : .none
        case (.stroke(let points, _, _, _), .action(.stroke(let following, _, _, _))) where points.count > 1 && following.count > 1:
            self = .none
        default:
            self = .whole
        }
    }

    private static func isPlain(_ chord: KeyChord) -> Bool {
        chord.modifiers.isDisjoint(with: [.cmd, .ctrl, .alt])
    }

    private static func movesFocus(_ chord: KeyChord) -> Bool {
        ["tab", "tabulator", "⇥"].contains(chord.key.lowercased())
    }

    /// Whatever the spelling: a `KeyChord` built in code may say "enter".
    private static func activates(_ chord: KeyChord) -> Bool {
        ["return", "enter", "ret", "invio", "↩", "⏎", "space", "spacebar", "spazio", " "].contains(chord.key.lowercased())
    }
}

/// A settle not done yet.
enum OwedSettle {
    /// Skipped because this action was announced: owed to anything else. nil: owed to whatever comes.
    case skipped(unless: Action?)
    /// Going on since `after` was performed, while the model still writes what comes next (`UpcomingAction.unknown`). What it
    /// turns out to be decides whether it is waited for, exactly as if it had been announced.
    case running(Task<Bool, Never>, after: Action)
}

extension TurnRun {
    /// After `action` was performed; `next` comes next. False: the settle goes on while the next action is being written.
    @discardableResult
    func settle(after action: Action, next: UpcomingAction) async -> Bool {
        if next == .unknown, !Self.isOpen(action) {
            let (settler, limit) = (deps.settler, timing.settleTimeoutMs)
            // Dropped before it began (a run of keys): no frame at all.
            owedSettle = .running(Task { Task.isCancelled ? false : await settler.waitForSettle(timeoutMs: limit) }, after: action)
            return false
        }
        switch breaksLineOnly(action, before: next) ? .none : SettlePace(after: action, next: next) {
        case .whole:
            _ = await deps.settler.waitForSettle(timeoutMs: timing.settleTimeoutMs)
            owedSettle = nil
        case .brief:
            owedSettle = nil
            if await deps.settler.waitForSettle(timeoutMs: timing.briefSettleMs) { return true }
            // As in `makeUpSettle`: no frame is compared with secure input on, and what comes next is refused then.
            guard !isCancelled, !deps.secureInput.isEnabled else { return true }
            _ = await deps.settler.waitForSettle(timeoutMs: timing.settleTimeoutMs)
        case .none:
            owedSettle = .skipped(unless: next.announced)
        }
        return true
    }

    /// The Return between two lines of one text, in a multi-line field: nothing opens, and the focus stays. Not where a Return sends or
    /// runs what is written (chats, terminals), nor in a sensitive app. The next line is judged on a table of its own all the same.
    private func breaksLineOnly(_ action: Action, before next: UpcomingAction) -> Bool {
        guard case .key(let chord) = action, chord.modifiers.isEmpty, chord.key == "return", case .sameText(.type(nil, _)) = next,
              let focused = TargetResolver.focusedElement(in: snapshot), focused.role == "AXTextArea", !focused.secure else { return false }
        let policy = deps.gate.policy
        return !policy.isMessaging(bundleID: snapshot.bundleID) && !SafetyPolicy.matches(snapshot.bundleID, anyOf: policy.sensitiveBundleIDs)
            && !Self.isTerminalApp(bundleID: snapshot.bundleID, appName: snapshot.appName)
    }

    /// Before `action`, or before the screen is captured or looked at (nil): the settle an earlier action still owes. The
    /// settle compares frames, so none is taken while secure keyboard input is on; whatever comes next is refused then.
    func makeUpSettle(before action: Action? = nil) async {
        guard let owed = owedSettle, !isCancelled else { return }
        switch owed {
        case .skipped(let announced):
            if let announced, action == announced { return }
            guard !deps.secureInput.isEnabled else { return }
            owedSettle = nil
            _ = await deps.settler.waitForSettle(timeoutMs: timing.settleTimeoutMs)
        case .running(let settling, let earlier):
            guard !deps.secureInput.isEnabled else {
                settling.cancel()
                owedSettle = .skipped(unless: nil)
                return
            }
            if let action, SettlePace(after: earlier, next: .action(action)) == .none {
                settling.cancel()
                owedSettle = .skipped(unless: action)
                return
            }
            await finishSettling()
        }
    }

    /// The settle going on, if any, is waited for (not past the caller's cancellation).
    func finishSettling() async {
        guard case .running(let settling, _) = owedSettle else { return }
        owedSettle = nil
        _ = await withTaskCancellationHandler { await settling.value } onCancel: { settling.cancel() }
        markOnce(.settled)
    }

    /// The turn is over.
    func dropSettling() {
        if case .running(let settling, _) = owedSettle { settling.cancel() }
        owedSettle = nil
    }
}

private extension UpcomingAction {
    var announced: Action? {
        switch self {
        case .action(let action), .sameText(let action): action
        case .nothing, .unknown: nil
        }
    }
}
