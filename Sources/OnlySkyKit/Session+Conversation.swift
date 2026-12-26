// OnlySkyKit — the session's side of talking with OnlySky: the conversation window after a reply, what the open
// microphone knows when a sentence arrives, and the instructions given while a turn runs.
//
// Instructions (heard by the open microphone or typed; push-to-talk stops the running turn as before):
// - accepted ones wait in `Shared.instructions` (at most `InstructionQueue.maxPending`, each clipped to
//   `InstructionQueue.maxLength`), and `.instructionQueued` is emitted;
// - the running planner takes them, each once, at once or before its next request (`pendingInstructions()`),
//   never while an approval panel is up: they wait for the owner's physical answer (a correction withdraws the panel, never
//   approves it: `hasCorrection`), and are delivered only if the turn goes on; it is woken the moment they are accepted (`waitForInstruction`), so they end a `wait` and take the
//   place of a model request in flight; words it took that no model response answered come back (`returnInstructions`) and are pending
//   again; a turn that may only look (`Admission.look`) takes none: they are for the next one;
// - one that drops the running task for a new request (`OpenMicFilter.replacement`) is not queued: it takes the
//   task's place at once (`replaceTurn`);
// - on the executor route an accepted one ends the executor's plan and the same turn goes on with the planner, which
//   takes it (`TurnRun+Executor`);
// - when the running route has no planner to go on with, or the turn ends before taking them, the oldest becomes the next
//   turn as soon as that turn has ended normally (with the session's memory: routed to the planner unless the
//   grammar or a label takes it); the others wait for that turn the same way;
// - a turn that ends any other way runs none of them (`settleInstructions`): after the owner's own stop they are
//   dropped silently; after a limit, a denial, an error or the guide's own stop its reply names them («Non ho
//   fatto: …»);
// - the kill switch, `cancel()`, a stop word, a pause, the owner taking over and a new command drop them, and so
//   does age: one never delivered that waited over `InstructionQueue.maxAge` is dropped when a turn would take it;
// - a sentence still being judged when it is accepted carries a ticket (`InstructionTicket`): the turn it was
//   heard for and the queue's discard epoch. It is dropped unless both still hold (that turn still runs, or it
//   ended normally and nothing else runs), so a stop, a takeover or a new command meanwhile is never undone;
// - during a guided wait an accepted instruction ends the wait at once (`GuidanceWait.acted`): the planner gets
//   the words with its next request.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension Session {
    // MARK: - Conversation window

    /// OnlySky showed a reply less than `conversationWindowMs` ago (and nothing ended the window).
    func inConversation(now: Date) -> Bool {
        shared.withLock { state in state.conversationUntil.map { now < $0 } ?? false }
    }

    /// A turn ended with a reply shown to the owner: follow-ups are heard for `conversationWindowMs`.
    func openConversationWindow() {
        let until = timing.now().addingTimeInterval(Double(timing.conversationWindowMs) / 1_000)
        shared.withLock { state in
            guard !state.stopped else { return }
            state.conversationUntil = until
            // "More" is now about the reply.
            state.repeatable = nil
        }
    }

    /// A turn did what was asked without a word: what comes next is often the next step («prendi il secondo risultato»). For as long as
    /// after a reply, but it counts only for a clear order in the owner's own voice (`afterActing`): no conversation is open, and what
    /// people say to each other is heard as if nothing had been done.
    func noteActed() {
        let until = timing.now().addingTimeInterval(Double(timing.conversationWindowMs) / 1_000)
        shared.withLock { state in
            guard !state.stopped else { return }
            state.actedUntil = until
        }
    }

    /// Listening off, the kill switch, `stop()`.
    func endConversation() {
        shared.withLock { ($0.conversationUntil, $0.actedUntil, $0.repeatable) = (nil, nil, nil) }
    }

    /// `context` as it is for the owner right after something was done for them (`noteActed`); nil when that does not count now: a
    /// conversation is open anyway, a turn runs, people are talking to each other.
    func afterActing(_ context: OpenMicContext, now: Date) -> OpenMicContext? {
        guard !context.inConversation, !context.turnRunning, shared.withLock({ state in
            (state.actedUntil.map { now < $0 } ?? false) && !peopleTalking(state, now: now)
        }) else { return nil }
        var context = context
        context.inConversation = true
        return context
    }

    /// What the open microphone knows at `now`. `awaitingAnswer` keeps its meaning (OnlySky's own question,
    /// asked at most `openMicAnswerWindowMs` ago) and is never true while a turn runs, so never while an approval
    /// panel is up: nothing spoken answers a confirmation. While people are talking to each other, with nothing running, no
    /// conversation with OnlySky counts as open (`Session+PeopleTalking`). A task that was surely asked for keeps it open for as
    /// long as it runs, however long ago the last reply was.
    func openMicContext(now: Date) -> OpenMicContext {
        let answerWindow = Double(timing.openMicAnswerWindowMs) / 1_000
        return shared.withLock { state in
            let running = Self.turnRunning(state)
            let awaiting = !running && state.confirmationPending == nil && state.memory.askedWithin(answerWindow, now: now)
            let peopleTalk = peopleTalking(state, now: now)
            let isOpen = state.conversationUntil.map { now < $0 } ?? false
            let taskKeepsItOpen = running && !peopleTalk && state.turn.map { !$0.isFinished && $0.isOwners } == true
            return OpenMicContext(
                awaitingAnswer: awaiting,
                inConversation: (isOpen && (running || !peopleTalk)) || taskKeepsItOpen,
                turnRunning: running
            )
        }
    }

    // MARK: - Confirmations

    /// The approval panel of `control` is up (`pending`), or was answered.
    func setConfirmationPending(_ pending: Bool, for control: TurnControl) {
        shared.withLock { state in
            if pending {
                state.confirmationPending = control
                // What is to be read now is the panel.
                numbersGiveWay(&state)
            } else if state.confirmationPending === control {
                state.confirmationPending = nil
                // What was said while the panel was up can be taken now.
                wakeInstructionWaiters(state)
            }
        }
    }

    /// The panel of a turn that was stopped or replaced has just closed: OnlySky may still be in front of `app`.
    func noteClosedPanel(over app: String) {
        shared.withLock { $0.closedPanelApp = app }
    }

    func takeClosedPanel() -> String? {
        shared.withLock { state in
            defer { state.closedPanelApp = nil }
            return state.closedPanelApp
        }
    }

    var isConfirmationPending: Bool {
        shared.withLock { $0.confirmationPending != nil }
    }

    // MARK: - Instructions

    /// The turn a sentence heard now is for, and the queue's discard epoch: taken when the sentence starts being
    /// judged, checked when it is accepted.
    func instructionTicket() -> InstructionTicket {
        shared.withLock { state in
            InstructionTicket(
                turn: state.turn.flatMap { $0.isFinished ? nil : $0 }, epoch: state.instructions.epoch,
                ownerActs: state.instructions.ownerActs
            )
        }
    }

    /// Accepts `text` (clipped) as an instruction for the running task; false when the queue is full. When no
    /// turn runs any more (it ended while the sentence was judged) the instruction becomes the next turn now.
    func queueInstruction(_ text: String) -> Bool {
        queueInstruction(text, ticket: nil) == .accepted
    }

    /// As `queueInstruction(_:)`; with `ticket`, only if nothing happened meanwhile that drops it: the epoch moved
    /// (a stop, a takeover, the kill switch, a pause, a new command, the session stopping), or the ticket's turn
    /// was cancelled or ended any way but normally, or it ended normally and something else runs now.
    func queueInstruction(_ text: String, ticket: InstructionTicket?) -> InstructionAdmission {
        let clipped = InstructionQueue.clip(text)
        let now = timing.now()
        let (admission, next, waiter) = shared.withLock { state -> (InstructionAdmission, ClaimedInstruction?, GuidanceWaiter?) in
            guard !state.stopped else { return (.turnOver, nil, nil) }
            if let ticket, !Self.admits(ticket, state) { return (.turnOver, nil, nil) }
            let owner = state.turn.flatMap { $0.isFinished ? nil : ObjectIdentifier($0) }
            guard state.instructions.add(clipped, heardAt: now, owner: owner) else { return (.full, nil, nil) }
            if let turn = state.turn, !turn.isFinished { turn.noteHeardMore() }
            emit(.instructionQueued(clipped))
            wakeInstructionWaiters(state)
            // A guided run waiting for the owner's step: the words end the wait, the planner takes them next.
            let waiter = state.guidedRun.flatMap { run in run.turn === state.turn && !run.turn.isFinished ? run.waiter : nil }
            guard state.turn == nil, state.openMic.dispatched == 0 else { return (.accepted, nil, waiter) }
            return (.accepted, claimNextInstruction(&state), waiter)
        }
        waiter?.noteInstruction()
        if admission == .accepted { closeHelp() }
        if let next { runInstruction(next) }
        return admission
    }

    /// The ticket still holds: the same epoch, and its turn still runs (not cancelled, not ended any way but
    /// normally) or ended normally with nothing else running now. A ticket taken with no registered turn holds
    /// while the epoch does.
    static func admits(_ ticket: InstructionTicket, _ state: Shared) -> Bool {
        guard ticket.epoch == state.instructions.epoch else { return false }
        guard let turn = ticket.turn else { return true }
        if state.turn === turn, !turn.isFinished {
            return !turn.isCancelled && (turn.completion == nil || turn.completion == .normal)
        }
        return turn.completion == .normal && !turnRunning(state)
    }

    enum ReplacementStart {
        case started
        /// A turn is about to run but none is registered: there is nothing to replace yet.
        case notYet
        /// A stop, a takeover, a pause or a new command came meanwhile (`InstructionTicket`): dropped.
        case turnOver
    }

    /// The owner dropped the running task for `request` («lascia stare, apri Spotify»): that turn ends as changed by
    /// the owner (`Messages.changedByOwner`: no error, no reply; an approval panel that is up closes as not
    /// approved) and `request` runs as soon as it has ended, routed like an instruction passed on (the planner, with
    /// the session's memory, unless the grammar or a label takes it). The ticket is checked in the same step that
    /// makes `request` the session's turn: a stop before it drops the request, a stop after it stops the new turn.
    /// If the task ended normally meanwhile, `request` is simply the next turn.
    func replaceTurn(
        with request: String, recorder: TurnRecorder, ticket: InstructionTicket, speaker: SentenceSpeaker? = nil
    ) -> ReplacementStart {
        let (start, registration) = shared.withLock { state -> (ReplacementStart, TurnRegistration?) in
            guard !state.stopped, Self.admits(ticket, state) else { return (.turnOver, nil) }
            guard state.turn.map({ !$0.isFinished }) ?? !Self.turnRunning(state) else { return (.notYet, nil) }
            state.openMic.dispatched += 1
            state.openMic.dispatchCount += 1
            return (.started, register(request, dropsInstructions: true, in: &state))
        }
        guard let registration else { return start }
        runReplacement(registration, request: request, recorder: recorder, speaker: speaker)
        return start
    }

    /// The same when the sentence's own first words had already stopped the task («lascia stare» is a stop word, heard
    /// while the sentence was being spoken): `request` runs only if the owner did nothing else since (`ownerActs`).
    /// The stopped task's memory comes back for it.
    func startAfterItsStop(_ request: String, recorder: TurnRecorder, ownerActs: Int, speaker: SentenceSpeaker? = nil) -> Bool {
        let registration = shared.withLock { state -> TurnRegistration? in
            guard !state.stopped, state.instructions.ownerActs == ownerActs,
                  state.capture == nil, state.pending == nil, state.pushToTalkHold == nil else { return nil }
            if let kept = state.memorySetAside, kept.ownerActs == ownerActs { state.memory = kept.memory }
            state.openMic.dispatched += 1
            state.openMic.dispatchCount += 1
            return register(request, dropsInstructions: true, in: &state)
        }
        guard let registration else { return false }
        runReplacement(registration, request: request, recorder: recorder, speaker: speaker)
        return true
    }

    private func runReplacement(_ registration: TurnRegistration, request: String, recorder: TurnRecorder, speaker: SentenceSpeaker?) {
        var recorder = recorder
        recorder.record.utterance = request
        let ready = recorder
        Task { [weak self] in
            guard let self else { return }
            await self.runTurn(
                registration, utterance: request, recorder: ready, followsInstruction: true,
                listening: speaker.map { ListeningNote(speaker: $0) }, endingPrevious: Messages.changedByOwner
            )
            self.endDispatch()
        }
    }

    /// Words wait that `control`'s turn could take.
    func hasInstruction(for control: TurnControl) -> Bool {
        let now = timing.now()
        return shared.withLock { Self.takesInstructions(control, $0) && $0.instructions.hasDeliverable(now: now) }
    }

    /// Words wait for `control`'s turn that correct what its confirmation asks for, the panel up or not: they withdraw it, never approve it.
    func hasCorrection(for control: TurnControl) -> Bool {
        let now = timing.now()
        let waiting = shared.withLock { state in
            state.turn === control && !control.isCancelled && !control.onlyLooks ? state.instructions.deliverable(now: now) : []
        }
        return waiting.contains(where: Correction.isMeant)
    }

    /// Those words, oldest first, left where they are.
    func waitingInstructions(for control: TurnControl) -> [String] {
        let now = timing.now()
        return shared.withLock { Self.takesInstructions(control, $0) ? $0.instructions.deliverable(now: now) : [] }
    }

    /// The oldest waiting instruction, taken as the next turn, when nothing else holds the session (no voice
    /// capture, no utterance being transcribed, no push-to-talk hold). Counted as a dispatched utterance until
    /// its turn ends, so speech meanwhile counts as "while running".
    func claimNextInstruction(_ state: inout Shared) -> ClaimedInstruction? {
        guard !state.stopped, state.capture == nil, state.pending == nil, state.pushToTalkHold == nil else { return nil }
        if let next = state.instructions.takeNext(now: timing.now()) {
            state.openMic.dispatched += 1
            return ClaimedInstruction(text: next.text, ownerActs: state.instructions.ownerActs)
        }
        // Then what was asked during the task and needed the Mac.
        state.looksLater.removeAll { $0.epoch != state.instructions.epoch }
        guard !state.looksLater.isEmpty else { return nil }
        state.openMic.dispatched += 1
        return ClaimedInstruction(text: state.looksLater.removeFirst().text, ownerActs: state.instructions.ownerActs, admission: .look)
    }

    /// `text`, talk whose answer needs the Mac, is answered by looking as soon as the running task has ended normally (now, if it has):
    /// it only looks, so nothing said in the room becomes an action. Whatever drops the task's instructions drops it too.
    func lookLater(_ text: String, ticket: InstructionTicket) {
        let next = shared.withLock { state -> ClaimedInstruction? in
            guard !state.stopped, Self.admits(ticket, state) else { return nil }
            state.looksLater.append(LaterLook(text: text, epoch: state.instructions.epoch))
            if state.looksLater.count > InstructionQueue.maxPending { state.looksLater.removeFirst() }
            guard state.turn == nil, state.openMic.dispatched == 0 else { return nil }
            return claimNextInstruction(&state)
        }
        if let next { runInstruction(next) }
    }

    /// `control` is ending (its record is about to be written) as `completion`: a normal ending leaves its
    /// instructions pending, to become the next turn; any other ending drops them. Returns the dropped texts
    /// the reply must name (a limit, a denial, an error, the guide's own stop); none after the owner's own stop.
    /// A turn that was replaced drops nothing: what waits now, and what is being judged, is for the new one.
    func settleInstructions(for control: TurnControl, completion: TurnCompletion) -> [String] {
        control.markCompletion(completion)
        guard completion != .normal else { return [] }
        let dropped = shared.withLock { $0.turn === control ? $0.instructions.discardAll(byTurnEnd: true) : [] }
        return completion == .cutShort ? dropped : []
    }

    /// `control`'s planner took `texts` but no model response answered them (`PlannerReport.undeliveredInstructions`):
    /// pending again, so the turn's ending decides what becomes of them, as for words it never took. Those of a turn
    /// that was replaced stay dropped with it.
    func returnInstructions(_ texts: [String], for control: TurnControl) {
        guard !texts.isEmpty else { return }
        shared.withLock { state in
            guard state.turn === control else { return }
            state.instructions.returnUndelivered(texts)
            wakeInstructionWaiters(state)
        }
    }

    /// A sentence counted as dispatched is over (its turn ended, or never began). An instruction accepted when that turn
    /// was already gone, and so claimed by nobody, is claimed now.
    func endDispatch() {
        let next = shared.withLock { state -> ClaimedInstruction? in
            state.openMic.dispatched -= 1
            guard state.openMic.dispatched == 0, state.turn == nil else { return nil }
            return claimNextInstruction(&state)
        }
        if let next { runInstruction(next) }
        writeDictated()
    }

    /// Runs `item` as a turn (`claimNextInstruction` counted it as dispatched), unless the owner stopped everything or
    /// did something else since it was claimed.
    func runInstruction(_ item: ClaimedInstruction) {
        Task { [weak self] in
            guard let self else { return }
            var recorder = TurnRecorder(utterance: item.text, startedAt: self.timing.now())
            recorder.mark(.speechEnd)
            await self.submit(
                utterance: item.text, recorder: recorder, prefetched: nil, startedWhileRunning: false, token: nil,
                followsInstruction: true, admission: item.admission, ownerActs: item.ownerActs
            )
            self.endDispatch()
        }
    }

    /// The instructions waiting for `control`'s planner, each delivered once; none while an approval panel is up,
    /// or once the turn is cancelled or no longer the current one.
    func takeInstructions(for control: TurnControl) -> [String] {
        let now = timing.now()
        return shared.withLock { state in
            guard Self.takesInstructions(control, state) else { return [] }
            // One left over from the turn before, too.
            if state.instructions.hasPending { control.noteHeardMore() }
            return state.instructions.deliverAll(now: now)
        }
    }

    /// The owner said something else for `control`'s task after its request: an instruction was accepted while it ran, or one
    /// waits for it, a confirmation shown or not. The gate is told (`GateContext.hasLaterWords`).
    func hasLaterWords(for control: TurnControl) -> Bool {
        control.heardMore || shared.withLock { $0.turn === control && $0.instructions.hasPending }
    }

    /// The ticket's turn is one that takes what the owner adds.
    func takesWords(_ ticket: InstructionTicket) -> Bool {
        shared.withLock { state in ticket.turn.map { Self.admits(ticket, state) && state.turn === $0 && !$0.isTalk && !$0.onlyLooks } ?? false }
    }

    private static func takesInstructions(_ control: TurnControl, _ state: Shared) -> Bool {
        state.turn === control && state.confirmationPending == nil && !control.isCancelled && !control.onlyLooks
    }

    /// Returns when `takeInstructions(for: control)` would give something (at once if it already would), or as soon
    /// as the calling task is cancelled. No polling; the registration is gone when it returns.
    func waitForInstruction(for control: TurnControl) async {
        let (stream, wake) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = shared.withLock { state -> Int in
            state.nextInstructionWaiter += 1
            state.instructionWaiters[state.nextInstructionWaiter] = InstructionWaiter(turn: control, wake: wake)
            wakeInstructionWaiters(state)
            return state.nextInstructionWaiter
        }
        // Ends at the first wake, or with nil when the task is cancelled.
        for await _ in stream { break }
        shared.withLock { $0.instructionWaiters[id] = nil }
    }

    /// Wakes whoever waits for words its turn could take now. Under the session's lock.
    private func wakeInstructionWaiters(_ state: Shared) {
        guard !state.instructionWaiters.isEmpty, state.instructions.hasDeliverable(now: timing.now()) else { return }
        for waiter in state.instructionWaiters.values where Self.takesInstructions(waiter.turn, state) {
            waiter.wake.yield()
        }
    }

    // MARK: - Beside the running task

    /// The planner's `tell_user`: one complete line beside the task (`.aside`), scrubbed like a reply. Returns what was
    /// written, nil when nothing was left to write.
    func tellBeside(_ text: String) -> String? {
        let shown = Messages.scrub(text, maxLength: Messages.maxReplyLength)
        guard !shown.isEmpty else { return nil }
        emit(.aside(shown, done: true))
        say(shown)
        return shown
    }

    /// What `control`'s record lists: the instructions heard while it ran.
    func journalInstructions(for control: TurnControl) -> [JournalInstruction] {
        shared.withLock { $0.instructions.journal(for: ObjectIdentifier(control)) }
    }

    /// «aspetta» while a turn runs: it stops like an owner stop (`Messages.pausedByVoice`, written only) and
    /// «continua» picks it up again; what was said for it waits no more. False when no turn is registered yet.
    func pauseRunningTurn() -> Bool {
        let turn = shared.withLock { state -> TurnControl? in
            guard let turn = state.turn, !turn.isFinished else { return nil }
            state.instructions.discardAll()
            return turn
        }
        guard let turn else { return false }
        turn.cancel(reason: Messages.pausedByVoice)
        cancelTalkBeside(reason: Messages.pausedByVoice)
        stopSpeech()
        return true
    }

    /// The addressee judge's note for a sentence heard while a turn runs: the recent turns and the running task.
    func instructionContext(now: Date) -> String? {
        let (note, goal) = shared.withLock { ($0.memory.context(now: now), $0.runningGoal) }
        let running = goal.map { goal in
            let goal = TurnMemory.clip(goal, TurnMemory.maxTextLength)
            return tr("Turno in corso (OnlySky ci sta lavorando ora): «\(goal)»", "Turn in progress (OnlySky is working on it now): “\(goal)”")
        }
        let lines = [note, running].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: - Observations

    /// Planner turns may start with the current screen: allowed by the composition and not rejected by the API
    /// in this session.
    var plannerObservationsAllowed: Bool {
        deps.plannerObservations && !shared.withLock { $0.observationsOff }
    }

    /// The API rejected the screen sent with a planner turn: none is sent again in this session.
    func stopPlannerObservations() {
        shared.withLock { $0.observationsOff = true }
    }
}

/// The turn a sentence was heard for (nil: none registered yet), and the queue's discard epoch and `ownerActs` then.
struct InstructionTicket: Sendable {
    let turn: TurnControl?
    let epoch: Int
    let ownerActs: Int
}

/// An instruction taken as the next turn, and `InstructionQueue.ownerActs` then: whatever the owner does before that turn
/// is the session's drops it (`Session.submit`).
struct ClaimedInstruction: Sendable {
    let text: String
    let ownerActs: Int
    var admission = Admission.request
}

/// A question to answer by looking at the screen after the running task (`Session.lookLater`), and the queue's discard epoch then.
struct LaterLook: Sendable {
    let text: String
    let epoch: Int
}

/// Someone waiting for words that `turn` could take (`Session.waitForInstruction`).
struct InstructionWaiter: Sendable {
    let turn: TurnControl
    let wake: AsyncStream<Void>.Continuation
}

/// What became of an instruction offered to the queue.
enum InstructionAdmission: Equatable, Sendable {
    case accepted
    /// `InstructionQueue.maxPending` already wait.
    case full
    /// The session stopped, or the turn it was for is over (stopped, taken over, replaced, cut short).
    case turnOver
}
