// OnlySkyKit — the session's side of `TurnMemory`.
//
// Cleared by a stop word (`TurnRun.route`, `forgetStoppedTask`), by `stop()`, and when a turn starts with an excluded app in
// front. A mode change rebuilds the session (the mode is fixed per `Session`; the app's coordinator makes a
// new one), so a new mode starts with no memory.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension Session {
    /// Keeps `note` as the latest turn; ignored once the session is stopped.
    func rememberTurn(_ note: TurnNote) {
        shared.withLock { state in
            guard !state.stopped else { return }
            state.memory.append(note)
        }
    }

    func forgetTurns() {
        shared.withLock { $0.memory.clear() }
    }

    /// The turn that a sentence's first words stopped is over: its task is forgotten (unless a newer turn already
    /// started), and set aside for that sentence's own new request.
    func forgetStoppedTask(ownerActs: Int) {
        shared.withLock { state in
            guard state.turn == nil else { return }
            if !state.stopped, state.instructions.ownerActs == ownerActs { state.memorySetAside = (ownerActs, state.memory) }
            state.memory.clear()
            tellPaused(in: &state)
        }
    }

    /// Says, when it changes, whether a task waits for «continua» (`SessionEvent.taskPaused`): what that word would take up now, unless the
    /// owner sent it away. Under the session's lock, wherever a turn starts or ends or the memory goes.
    func tellPaused(in state: inout Shared) {
        let left = state.turn == nil && !state.stopped && !state.pauseSentAway ? state.memory.pausedTaskLeft(now: timing.now()) : nil
        guard (left != nil) != state.saysPaused else { return }
        state.saysPaused = left != nil
        emit(.taskPaused(secondsLeft: left))
    }

    /// Esc at rest: the owner has seen that the task waits. The one that suspends the task finds its turn still ending.
    func sendPauseAway() {
        shared.withLock { state in
            guard state.turn == nil else { return }
            state.pauseSentAway = true
            tellPaused(in: &state)
        }
    }

    /// The note on the recent turns for the planner's `context:`, or nil.
    func memoryContext(now: Date) -> String? {
        shared.withLock { $0.memory.context(now: now) }
    }

    /// What `utterance` answers to «Vuoi che guardi lo schermo?», with nothing running (`TurnMemory.offerAnswer`).
    func offerAnswer(_ utterance: String, _ state: Shared, now: Date) -> OfferAnswer? {
        guard state.turn?.isFinished ?? true else { return nil }
        return state.memory.offerAnswer(utterance, window: Double(timing.openMicAnswerWindowMs) / 1_000, now: now)
    }

    /// OnlySky has asked for something and waits: a question, an offer, a guided step to be done, a panel.
    func awaitsAnswer(_ state: Shared, now: Date) -> Bool {
        if state.confirmationPending != nil || state.memoryPanel != nil { return true }
        guard state.turn?.isFinished ?? true else {
            return state.guidedRun.map { $0.turn === state.turn && $0.waiter.isWaiting } ?? false
        }
        let window = Double(timing.openMicAnswerWindowMs) / 1_000
        if state.memory.askedWithin(window, now: now) { return true }
        guard let last = state.memory.last(now: now), last.look != nil || last.closing != nil else { return false }
        return now.timeIntervalSince(last.endedAt) <= window
    }

    /// `utterance` carries on the latest recent turn: that turn asked a question (this is the answer), or a
    /// limit stopped it and this is «continua». Such an utterance goes straight to the planner.
    func continuesLastTurn(_ utterance: String, now: Date) -> Bool {
        let memory = shared.withLock { $0.memory }
        if memory.pendingQuestion(now: now) != nil { return true }
        return memory.lastStoppedByLimit(now: now) && TurnMemory.isContinuation(utterance)
    }

    /// The request that `utterance` goes on with, whole; nil when it asks for something of its own.
    func taskGoingOn(_ utterance: String) -> String? {
        guard TurnMemory.isContinuation(utterance) else { return nil }
        let now = timing.now()
        return shared.withLock { $0.memory }.taskGoingOn(now: now)
    }

    /// The turn of `utterance`, surely said to OnlySky, will be the planner's because of what the last one left open, whatever a label or the
    /// grammar would match (`TurnRun`).
    func plannerTakesUp(_ utterance: String, now: Date) -> Bool {
        continuesLastTurn(utterance, now: now) || takesUpReply(utterance, now: now) == .byTask
    }

    /// Where the turn of `utterance` goes, on `snapshot`: the same for the turn and for what is made ready before it.
    func route(
        for utterance: String, snapshot: UISnapshot?, whileRunning: Bool = false, preferences: [String], continues: Bool, takesUp: Bool, now: Date
    ) -> Route {
        if let app = previousApp(utterance, inFront: snapshot?.bundleID) { return .instant([.open(app: app.name)]) }
        if let snapshot, CallPhrases.isOrder(utterance), deps.seemsInCall?() == true, let route = CallPhrases.routeBehind(utterance, front: snapshot, saying: Messages.callIsBehind) { return route }
        let leavesApp = leavesAppToModel(utterance, preferences)
        var route = deps.router.route(utterance, snapshot: snapshot, whileRunning: whileRunning, opensByItself: !leavesApp)
        if leavesApp, case .element = route { route = .planner }
        return settled(route, for: utterance, continues: continues, takesUp: takesUp, now: now)
    }

    /// The app that «torna all'app di prima» is about, brought to the front as «apri …» does.
    func previousApp(_ utterance: String, inFront bundleID: String?) -> OpenApp? {
        guard let bundleID, let previous = deps.previousApp, FrontAppPhrases.asksForPreviousApp(utterance) else { return nil }
        return previous(bundleID)
    }

    /// The route of `utterance` once what only the planner knows is counted. `continues`: `continuesLastTurn`; `takesUp`: `takesUpReply` found
    /// something open.
    func settled(_ route: Route, for utterance: String, continues: Bool, takesUp: Bool, now: Date) -> Route {
        // An explicit background request («in background …») keeps its route.
        if continues, route != .stop, !TurnRun.isBackground(route) { return .planner }
        // «Quando finisce il download apri Safari»: whatever its words would do by themselves, none of it is for now (`Session+Alerts`).
        if canPlan, route != .stop, !TurnRun.isBackground(route), AlertPhrases.isForLater(utterance) || (TurnRun.isTableRoute(route) && AlertPhrases.asks(utterance)) {
            return .planner
        }
        if takesUp, TurnRun.isTableRoute(route) { return .planner }
        // «Rifai quello di ieri»: only the planner is told what that was.
        if TurnRun.isTableRoute(route), deps.earlierRequests != nil, canPlan, EarlierDay.interval(utterance, now: now) != nil { return .planner }
        guard route == .executor, canPlan else { return route }
        // A message for a person: which chat is open and what was said in it are on the screen, not in the table.
        if Dictation.writesToSomeone(utterance) { return .planner }
        // With something of OnlySky's drawn on the screen, the sentence may be about that («falla rossa», «aggiungi anche il pane»).
        if hasDrawings, !Conversation.isSurelyForAnApp(utterance) { return .planner }
        // «Aprilo» after a turn: only the planner is told what that turn did.
        return Conversation.leansOnEarlier(utterance) && memoryContext(now: now) != nil ? .planner : route
    }

    /// There is a planner to go to.
    var canPlan: Bool { deps.escalation?.canPlan ?? false }
}
