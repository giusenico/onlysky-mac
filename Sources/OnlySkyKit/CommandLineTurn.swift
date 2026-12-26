// OnlySkyKit — `onlysky run`'s turn: one text utterance, one line per event, and the exit code.
//
// A background task started by the turn (act mode) outlives it: the command keeps printing until the task
// reports its result, then returns. An interrupt (the CLI maps SIGINT, SIGTERM and SIGHUP to `interrupts`)
// stops the session — cancelling the turn and the background task, whose process group the runner
// terminates — and waits for the task to have ended before returning. The runner sends SIGTERM to the
// group and SIGKILL 5 s later from a timer of this process, which exiting earlier would lose: so the
// command also waits, up to `processGroupGraceSeconds`, until the child process groups listed before the
// stop are gone. The interrupt source and the process probe are injected: tests never send a real signal
// nor look at real processes.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// This process's child process groups, as `onlysky run` waits on them after an interrupt.
public struct ChildProcessGroups: Sendable {
    /// Nothing to wait for.
    public static let none = ChildProcessGroups(list: { [] }, isAlive: { _ in false })

    let list: @Sendable () -> [Int32]
    let isAlive: @Sendable (Int32) -> Bool

    /// - Parameters:
    ///   - list: the process group IDs of this process's children (never this process's own group).
    ///   - isAlive: whether any process of a group is still alive.
    public init(list: @escaping @Sendable () -> [Int32], isAlive: @escaping @Sendable (Int32) -> Bool) {
        self.list = list
        self.isAlive = isAlive
    }
}

public enum CommandLineTurn {
    /// Exit code after an interrupt (128 + SIGINT, as shells report it).
    public static let interruptedExitCode: Int32 = 130
    /// How long the command waits after an interrupt for the child process groups to end: the runner's
    /// SIGKILL fallback (5 s after SIGTERM) plus 1 s.
    public static let processGroupGraceSeconds: TimeInterval = 6
    static let processGroupPollMs = 100

    /// Runs `utterance` on `session`, prints each event with `print`, stops the session, and returns the
    /// exit code: 0 when the turn (and the background task it started, if any) succeeded, 1 when either
    /// failed, `interruptedExitCode` after an interrupt (returned once `children`, listed before the stop,
    /// have ended or `processGroupGraceSeconds` passed).
    public static func run(
        _ utterance: String,
        on session: Session,
        mode: ExecutionMode,
        interrupts: AsyncStream<Void>,
        children: ChildProcessGroups = .none,
        print: @escaping @Sendable (String) -> Void
    ) async -> Int32 {
        let interrupted = LockedState(false)
        let groupsAtInterrupt = LockedState<[Int32]>([])
        let printer = Task { () -> TurnRecord? in
            var record: TurnRecord?
            var inBackground = false
            // The target the next action lands on (`.actionTarget`), named in its lines.
            var pendingTarget: (label: String?, role: String?)?
            var currentTarget: (action: Action, label: String?, role: String?)?
            for await event in session.events {
                // The CLI never prepares the voice: its status lines would only mislead.
                if case .voice = event { continue }
                // The finished reply is printed as `.spoke`; the live line is for the app's caption.
                if case .replyPartial = event { continue }
                // A single Esc is for the app's written reply; the terminal has nothing to close.
                if case .escapePressed = event { continue }
                // Folded into the action's own lines.
                if case .actionTarget(let label, let role) = event {
                    pendingTarget = (label, role)
                    continue
                }
                var target: (label: String?, role: String?)?
                switch event {
                case .willPerform(let action, _):
                    target = pendingTarget
                    currentTarget = pendingTarget.map { (action, $0.label, $0.role) }
                    pendingTarget = nil
                case .performed(let action, _), .denied(let action, _):
                    if let current = currentTarget, current.action == action { target = (current.label, current.role) }
                    currentTarget = nil
                default:
                    break
                }
                print(SessionEventText.line(for: event, mode: mode, target: target))
                if case .state(let state) = event {
                    inBackground = state == .background
                    if record != nil, !inBackground { return record }
                }
                if case .finished(let finished) = event {
                    record = finished
                    if !inBackground { return record }
                }
            }
            return record
        }
        let watcher = Task {
            for await _ in interrupts {
                interrupted.withLock { $0 = true }
                // Listed before the stop: once the runner reaps a group's leader it is no longer a child,
                // while the rest of its group may still be alive.
                let groups = children.list()
                groupsAtInterrupt.withLock { $0 = groups }
                await stopWaitingForBackground(session)
                return
            }
        }
        await session.handle(utterance: utterance)
        let record = await printer.value
        watcher.cancel()
        await watcher.value
        await stopWaitingForBackground(session)

        if interrupted.withLock({ $0 }) {
            // Here, not in the watcher (which is cancelled above): this wait must not be cut short.
            await waitForProcessGroups(groupsAtInterrupt.withLock { $0 }, children, timing: session.timing)
            return interruptedExitCode
        }
        if record?.error != nil { return 1 }
        if let job = session.shared.withLock({ $0.lastBackground }), !job.succeeded { return 1 }
        return 0
    }

    /// Polls `groups` until none is alive or `processGroupGraceSeconds` passed on the session's clock.
    static func waitForProcessGroups(_ groups: [Int32], _ children: ChildProcessGroups, timing: SessionTiming) async {
        guard !groups.isEmpty else { return }
        let start = timing.now()
        while groups.contains(where: children.isAlive) {
            guard timing.now().timeIntervalSince(start) < processGroupGraceSeconds else { return }
            await timing.sleep(processGroupPollMs)
        }
    }

    /// `stop()`, then waits until the background tasks it cancelled have ended (their processes terminated).
    static func stopWaitingForBackground(_ session: Session) async {
        let jobs = session.shared.withLock { $0.background }
        session.stop()
        for job in jobs { await job.ended() }
    }
}
