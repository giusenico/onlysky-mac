// OnlySkyKit — the screen made ready before the turn, and the planner asked about it.
//
// The element table is the latest look (`ScreenWatch`) or the one just read to look for the sentence's label (`localPath`); the planner's
// first screenshot is that look's, or captured now, beside the addressee judge's request or while a silence is waited for.
//
// For an order that is certain or likely the planner's first request goes out at once with them (`asksPlanner`): exactly what the turn
// would send, so the turn takes its answer instead of asking (`PlannerAhead`). Until there is a turn nothing of that answer is shown, runs
// or is journaled. An order for the executor needs no screenshot: its request, the sentence and the element table, goes out then in the
// same way, and its lines are kept unread (`ExecutorAhead`). Without `asksPlanner` nothing leaves the Mac before the verdict. Either way everything goes, a capture or a request
// still running included, with the sentence that goes on, is dropped or turns out to be talk.
//
// Nothing is made ready for a sentence that is `.unsure`, while secure keyboard input is on, for an excluded app, for a window off the
// screen or without elements (`CaptureGuard`), or when it cannot be told later whether the same app is in front. No model is
// asked ahead at the monthly cap, or more than `aheadRequestsPerMinute` times a minute.
// The turn uses it only while it is at most `preparedScreenMaxAgeMs` old (`askedScreenMaxAgeMs` once the planner was asked), the same app
// is in front, on the display it shows, and secure input is off; otherwise it looks again, as always. Actions are never judged on it: each has its own fresh table,
// compared with what the model saw (`TurnRun+Act`).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

final class PreparedScreen: Sendable {
    let look: ScreenLook
    /// The executor's answer about `look`'s table, when the turn will be its.
    let executor: ExecutorAhead?
    private let screen: Task<PreparedObservation?, Never>?
    private let asked: LockedState<Bool>

    /// `screen`: nil when the turn will need no screenshot.
    init(look: ScreenLook, executor: ExecutorAhead? = nil, screen: (@Sendable () async -> PreparedObservation?)?) {
        self.look = look
        self.executor = executor
        asked = LockedState(executor != nil)
        self.screen = screen.map { [asked] screen in
            Task {
                let ready = await screen()
                if ready?.askedAt != nil { asked.withLock { $0 = true } }
                return ready
            }
        }
    }

    /// A model's first request about it is on its way.
    var isAsked: Bool { asked.withLock { $0 } }

    deinit { screen?.cancel() }

    /// What the planner starts with, once it is there; nil when there is none.
    func observation() async -> PreparedObservation? {
        guard let screen else { return nil }
        return await withTaskCancellationHandler { await screen.value } onCancel: { screen.cancel() }
    }
}

/// The executor's request sent before the turn: read as it arrives and kept in memory, no line of it parsed or run unless the turn's own
/// first request would be the same. Let go untaken, its stream cancels the request.
final class ExecutorAhead: Sendable {
    private let turn: ExecutorTurn
    private let askedAt: Date
    private let lines: LockedState<AsyncThrowingStream<String, Error>?>

    init(turn: ExecutorTurn, askedAt: Date, lines: AsyncThrowingStream<String, Error>) {
        self.turn = turn
        self.askedAt = askedAt
        self.lines = LockedState(lines)
    }

    /// Once; nil when `turn` is not what was asked. Either way nothing is kept here.
    func take(for turn: ExecutorTurn) -> (lines: AsyncThrowingStream<String, Error>, askedAt: Date)? {
        let taken = lines.withLock { lines in
            defer { lines = nil }
            return lines
        }
        guard let taken, turn.utterance == self.turn.utterance, turn.recentActions == self.turn.recentActions, turn.snapshot == self.turn.snapshot,
              turn.preferences == self.turn.preferences
        else { return nil }
        return (taken, askedAt)
    }
}

/// A prepared screen as the planner's host takes it.
struct PreparedObservation: Sendable {
    let table: UISnapshot
    /// With the planner's first request, when it was sent ahead.
    var observation: PlannerObservation
    /// When it was sent.
    var askedAt: Date?
}

extension Session {
    /// `look` is what the screen shows as `text`, a certain or likely order, is over or nearly so. `opened`: the step already taken for it.
    func prepareScreen(for text: String, look: ScreenLook, asksPlanner: Bool = false, opened: Action? = nil) -> PreparedScreen? {
        let table = look.table
        let takesUp = plannerTakesUp(text, now: timing.now())
        guard let locator = deps.frontWindow, !deps.secureInput.isEnabled, !table.elements.isEmpty,
              !CaptureGuard.isExcluded(table.bundleID, by: neverLookedAt),
              takesUp || !takesTalkRoute(text, whileRunning: false), DictationPhrases.opening(text) == nil,
              continuesLastTurn(text, now: timing.now()) || deps.router.grammar.trailingCommand(text) == nil
        else { return nil }
        let (now, limit) = (timing.now(), timing.aheadRequestsPerMinute)
        func mayAsk() -> Bool {
            asksPlanner && monthlyRefusal() == nil && shared.withLock { $0.openMic.takeAheadCall(now: now, limit: limit) }
        }
        let route = firstRoute(for: text, table: table)
        guard let edge = firstCaptureEdge(for: text, route: route, table: table) else {
            // What was opened ahead is told to the executor by the turn, in its own words.
            guard route == .executor, opened == nil, let executor = deps.executor, mayAsk() else { return PreparedScreen(look: look, screen: nil) }
            let turn = ExecutorTurn(utterance: text, snapshot: table, recentActions: [], preferences: preferences)
            return PreparedScreen(look: look, executor: ExecutorAhead(turn: turn, askedAt: now, lines: executor.lines(for: turn)), screen: nil)
        }
        let asks = mayAsk()
        let (capturer, secureInput) = (deps.capturer, deps.secureInput)
        return PreparedScreen(look: look) { [weak self] in
            guard await Self.isInFront(table, look.frame, locator), !secureInput.isEnabled, !Task.isCancelled else { return nil }
            var frame = look.frame
            if frame == nil {
                frame = try? await capturer.captureFrame(maxLongEdge: edge)
                // Another app, or a password field, may have come in front while it was captured.
                guard await Self.isInFront(table, frame, locator), !secureInput.isEnabled else { return nil }
            }
            guard let frame, !Task.isCancelled else { return nil }
            return self?.observe(table, frame, for: text, asksPlanner: asks, opened: opened)
        }
    }

    /// The planner's first look, and with `asksPlanner` its first request, sent now: what the turn of `text` will say (`runPlanner`).
    private func observe(_ table: UISnapshot, _ frame: CapturedFrame, for text: String, asksPlanner: Bool, opened: Action?) -> PreparedObservation {
        let screenText = ObservationText.render(table, openApps: openAppNames())
        var ready = PreparedObservation(table: table, observation: PlannerObservation(frame: frame, screenText: screenText))
        guard asksPlanner, let handler = deps.escalation else { return ready }
        let now = timing.now()
        let done = opened.flatMap { ActionSummary.entry(for: $0, target: nil) }.map { TurnMemory.actionsLine([$0.line]) }
        ready.observation.ahead = handler.askAhead(AheadQuestion(
            goal: text, mode: mode, memoryNote: plannerContext(for: text, now: now), alreadyDone: done, observation: ready.observation,
            preferences: preferences
        ))
        if ready.observation.ahead != nil { ready.askedAt = now }
        return ready
    }

    private func firstRoute(for text: String, table: UISnapshot) -> Route {
        let now = timing.now()
        return route(
            for: text, snapshot: table, preferences: preferences, continues: continuesLastTurn(text, now: now),
            takesUp: takesUpReply(text, now: now) != nil, now: now
        )
    }

    /// The long edge of the screenshot the planner would start with, or nil when `text` is not for it or it may not look.
    private func firstCaptureEdge(for text: String, route: Route, table: UISnapshot) -> Int? {
        guard route == .planner || (route == .executor && Conversation.asksForAnswer(text)) else { return nil }
        return captureEdge(for: table)
    }

    /// The apps open now, never an excluded one: not even its name goes to a model.
    func openAppNames() -> [String] {
        (deps.openApps?() ?? []).filter { !$0.bundleID.isEmpty && !CaptureGuard.isExcluded($0.bundleID, by: neverLookedAt) }.map(\.name)
    }

    /// Still what the screen shows, as far as can be told without reading it. `frame`: the picture of it, once there is one.
    func isStillGood(_ prepared: PreparedScreen, frame: CapturedFrame? = nil) async -> Bool {
        guard let locator = deps.frontWindow, await Self.isInFront(prepared.look.table, frame ?? prepared.look.frame, locator) else { return false }
        let maxAgeMs = prepared.isAsked ? timing.askedScreenMaxAgeMs : timing.preparedScreenMaxAgeMs
        return !deps.secureInput.isEnabled && timing.now().timeIntervalSince(prepared.look.readAt) * 1_000 <= Double(maxAgeMs)
    }

    /// The app of `table` is in front, and on the display `frame` shows.
    private static func isInFront(_ table: UISnapshot, _ frame: CapturedFrame?, _ locator: any FrontWindowLocating) async -> Bool {
        guard let front = await locator.frontWindow(), !front.bundleID.isEmpty, frame?.showsDisplay(of: front.frame) ?? true else { return false }
        return front.bundleID.caseInsensitiveCompare(table.bundleID) == .orderedSame
    }
}

extension TurnRun {
    /// The prepared table for routing, if it is still good; otherwise what was prepared is let go.
    func preparedTable() async -> UISnapshot? {
        guard let prepared else { return nil }
        // Of the app that the one opened ahead takes the place of (`takeHeadStart`).
        let isOld = openedAhead.map { !OpenedApp.isRequestedApp($0.app, in: prepared.look.table, leaving: $0.before) } ?? false
        guard !isOld, await session.isStillGood(prepared) else {
            self.prepared = nil
            return nil
        }
        return prepared.look.table
    }

    /// The prepared screen for the planner's first request, once: as if `prepareCapture` had read the table and the frame had
    /// been captured now. nil: not there, no longer good, or a limit is reached (`prepareCapture` then says which).
    func takePreparedScreen() async -> PreparedObservation? {
        guard let prepared else { return nil }
        self.prepared = nil
        guard !ended, !isCancelled, progress.withLock({ $0.performed == (doneAhead == nil ? 0 : 1) }), spendCapReached() == nil,
              budget.breach(now: watchdog.now()) == nil,
              let ready = await prepared.observation(), !isCancelled, await session.isStillGood(prepared, frame: ready.observation.frame) else { return nil }
        let look = prepared.look
        snapshot = look.table
        snapshotReadAt = look.readAt
        snapshotIsLive = true
        needsFreshSnapshot = false
        screenshotReference = look.table
        ownerTouchedScreen = .no
        session.noteLook(for: control)
        if let request = ready.observation.ahead, let askedAt = ready.askedAt { askedAhead = (request, elapsedMs(since: askedAt)) }
        return ready
    }
}
