// OnlySkyKit — the session: composes reader, router, gate, executor, actor, voice and journal into turns.
//
// One turn runs at a time. An utterance counts as "while running" (so "annulla"/"cancel" stop instead of
// undoing) if a turn was running when it STARTED (talk key down, or text submitted), or it is the first
// utterance submitted within `recentRunWindowMs` after a turn was INTERRUPTED (suspended by the user's own
// input, barge-in, `cancel()`, double Escape, replaced). A turn that completed normally, or a `.stop` turn,
// opens no window, so «annulla» after a finished command is Undo. What is typed or heard while a turn runs is
// for that turn (`Session+Typed`, `Session+ContinuousListening`); an utterance that takes its place cancels it
// and waits for it before starting. The talk key while a
// turn runs is a barge-in: the turn is cancelled, the speaker stopped, and listening starts. Between the
// talk key's release and the turn's registration the utterance is "pending": double Escape, `cancel()` and
// a new talk key drop it. Turn execution lives in `TurnRun`; voice capture in `VoiceCapture` and
// `Session+Voice`.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

public final class Session: Sendable {
    let deps: SessionDependencies
    let mode: ExecutionMode
    let limits: RunLimits
    let timing: SessionTiming
    private let channel = EventChannel()
    let shared = LockedState(Shared())
    /// Calls to the continuous listener (mute, microphone hand-off), run one at a time in the order they
    /// were made (`Session+ContinuousListening`).
    let listenerCalls = SerialCalls()
    let recogniserRestart = RecogniserRestart()

    struct Shared {
        var state: SessionState = .idle
        var turn: TurnControl?
        var voice: VoiceStatus = .preparing
        var capture: VoiceCapture?
        /// A released utterance being transcribed, not yet registered as a turn.
        var pending: PendingUtterance?
        var inputTask: Task<Void, Never>?
        /// Hears that the screen has changed, come back or gone (`Session+Screen`).
        var screenTask: Task<Void, Never>?
        /// While set, real input during that turn's approved action is the approval itself.
        var activityGrace: (turn: TurnControl, until: Date)?
        /// After any answer to a confirmation (approved, denied, Esc, timed out): the answering gesture's own
        /// key-up and modifier release are not the owner taking over. Not ended early by the action.
        var answerGrace: (turn: TurnControl, until: Date)?
        /// The running turn has only waited since its last action: real input is noted here, it does not end the turn.
        var ownerHands: OwnerHands?
        /// The task that the owner's hands suspended, while it may go on by itself.
        var handsPause: HandsPause?
        /// When the last interrupted turn ended; cleared by the next turn that registers.
        var lastInterruptedAt: Date?
        var stopped = false
        /// The background tasks running, oldest first (`Session+Background`); the session rests in `.background` meanwhile.
        var background: [BackgroundJob] = []
        /// The owner's folders a background task may work in: a click each, until the session ends (`TurnRun+FolderWork`).
        var approvedFolders: Set<NamedFolder> = []
        /// What background tasks did in the owner's folders, for «annulla»; emptied as soon as anything else is done (`Session+FolderWork`).
        var folderUndo: [FolderRecord] = []
        /// What the last background tasks left to look at, for «aprilo» (`Session+TaskResults`).
        var taskResults = TaskResults()
        /// The last background task launched, running or not (`CommandLineTurn` reads how it ended).
        var lastBackground: BackgroundJob?
        /// The cost meter's total already written to the monthly ledger (`Session+MonthlySpend`).
        var recordedSpend = 0.0
        /// How many requests of the log are in the journal already (`takeRequests`).
        var journaledRequests = 0
        /// The owner knows that the journal is not being written.
        var toldOfJournal = false
        /// When the API connection was last pre-opened (`Session+Voice`).
        var lastPrewarmAt: Date?
        /// The last turns, for the planner's note and follow-ups (`TurnMemory`, `Session+Memory`).
        var memory = TurnMemory()
        /// The memory of a task that a sentence's first words stopped («lascia stare…»), and `ownerActs` then: only
        /// for that same sentence's new request («…apri Spotify»), forgotten by whatever comes next.
        var memorySetAside: (ownerActs: Int, memory: TurnMemory)?
        /// The bar was told that a task waits for «continua» (`tellPaused`); the owner sent that away, until the next turn.
        var saysPaused = false
        var pauseSentAway = false
        /// Continuous listening (`Session+ContinuousListening`).
        var openMic = OpenMicState()
        /// A push-to-talk hold that took the microphone from the continuous listener (`Session+Voice`).
        var pushToTalkHold: PushToTalkHold?
        /// Instructions spoken while a turn runs (`Session+Conversation`).
        var instructions = InstructionQueue()
        /// Questions asked during the running task whose answer needs the Mac: looked at once it is over (`Session.lookLater`).
        var looksLater: [LaterLook] = []
        /// Who waits for words that the running turn could take (`Session.waitForInstruction`), by registration.
        var instructionWaiters: [Int: InstructionWaiter] = [:]
        var nextInstructionWaiter = 0
        /// The reply being written beside the running task (`Session+Talk`).
        var besideReply: TurnControl?
        /// The sentence being spoken that holds the running turn before its next action (`SpeechHold`), and the turn
        /// waiting for it.
        var speechHold: SpeechHold?
        var speechHoldWaiter: AsyncStream<Void>.Continuation?
        /// Until when the open microphone hears follow-ups to OnlySky's last reply (`OpenMicContext.inConversation`).
        var conversationUntil: Date?
        /// The same after a turn that acted without a word: for the owner's voice only (`noteActed`).
        var actedUntil: Date?
        /// The turn that scrolls by itself, and how (`TurnRun+SteadyScroll`).
        var steadyScroll: (turn: TurnControl, scroll: SteadyScroll)?
        /// What the last turn did, while «ancora» may do it again (`Session+Repeat`).
        var repeatable: RepeatableSteps?
        /// The turn whose approval panel is up: nothing spoken or queued touches it.
        var confirmationPending: TurnControl?
        /// The app behind an approval panel that a stop or a new request closed: until the next turn that reads the
        /// screen, which waits for it to come back (`TurnRun.loadSnapshot`).
        var closedPanelApp: String?
        /// The API rejected the screen sent with a planner turn: no observation for the rest of the session.
        var observationsOff = false
        /// The running turn's utterance (the addressee judge's context for speech while it runs).
        var runningGoal: String?
        /// Only the owner's voice may command (`Session+Speaker`). Turned on only with a voice learned; without it any more, nobody is heard.
        var onlyOwner = false
        /// Moved by every change of `onlyOwner` or attempt at it: a switch said by voice that was still being judged gives way.
        var onlyOwnerChanges = 0
        /// The last `voiceState` the app was told of.
        var toldVoiceState: OwnerVoiceState?
        /// The model that tells voices apart is being loaded.
        var preparingSpeaker = false
        /// Sentences in a row whose voice could not be worked out because the recogniser failed.
        var speakerFailures = 0
        /// The last question about what to remember for good (`Session+Preferences`), after which come those before it, and the panel that is up.
        var memoryQuestion: Task<Void, Never>?
        var memoryPanel: Task<Bool, Never>?
        /// The questions not answered yet.
        var memoryAsked: [ConfirmationRequest] = []
        /// The owner's voice is being learned (`Session+VoiceEnrolment`): the sentences heard are for that alone.
        var enrolment: VoiceEnrolment?
        /// The live board (`Session+Board`); nil: closed.
        var board: BoardState?
        /// A guided run in progress (`TurnRun+Guidance`): the owner's clicks and keys are its steps.
        var guidedRun: GuidedRun?
        /// What is drawn over the apps (`Session+Drawings`).
        var drawings = DrawingsState()
        /// What the owner asked to be told of, or to have done, when it happens (`Session+Alerts`).
        var alerts = AlertsState()
        /// Where the last typed text ended (`TypedEnd`).
        var typedEnd: TypedEnd?
        /// The last text that took the place of the owner's, for «annulla», until anything else is done to the Mac (`TurnRun+SelectedText`).
        var replaced: ReplacedText?
        /// A text being read aloud (`Session+ReadAloud`).
        var reading: (id: Int, task: Task<Void, Never>)?
        var readings = 0
        /// A dictation that goes on (`Session+DictationMode`); nil: none.
        var dictation: DictationState?
        /// When one ended that nobody had asked to end (`Session+KeptDictation`).
        var dictationCutAt: Date?
        var dictations = 0
        /// The texts dictated and not known to be sent.
        var dictated: [DictatedDraft] = []
        var dictatedDrafts = 0
        /// What was dictated, sent or not, as an alert that looks at the screen by itself must know it (`Session+DictatedInSight`).
        var dictatedTraces: [DictatedTrace] = []
        /// The last alert the owner was told is waiting for that.
        var alertHeldByDictation = 0
        /// The numbers over the controls (`Session+Numbers`).
        var numbers = NumbersState()
        /// Moved by whatever asks for the list of what can be said, or takes it away (`Session+Help`).
        var helpAsked = 0
    }

    /// `mode` defaults to dry-run; `limits` to 300 s per run (`RunLimits()`).
    public convenience init(deps: SessionDependencies, mode: ExecutionMode = .dryRun, limits: RunLimits = .init()) {
        self.init(deps: deps, mode: mode, limits: limits, timing: .live)
    }

    init(deps: SessionDependencies, mode: ExecutionMode, limits: RunLimits, timing: SessionTiming) {
        self.deps = deps
        self.mode = mode
        self.limits = limits
        self.timing = timing
        // Spend the meter holds from before this session is not this session's to record.
        shared.withLock { $0.recordedSpend = deps.costMeter.totalUSD }
    }

    /// A session released without `stop()` (the app rebuilding it) still ends its background tasks: the
    /// runner then terminates each child's process group.
    deinit {
        shared.withLock { $0.background }.forEach { $0.cancel() }
        shared.withLock { $0.screenTask }?.cancel()
        // Nothing keeps the microphone once the session is gone.
        if let listener = deps.continuousListener, shared.withLock({ $0.openMic.isActive }) {
            Task { await listener.stop() }
        }
    }

    /// Every event of every turn, in order. Single consumer. Finished by `stop()`.
    public var events: AsyncStream<SessionEvent> { channel.stream }

    public var state: SessionState { shared.withLock { $0.state } }

    public var voiceStatus: VoiceStatus { shared.withLock { $0.voice } }

    /// Starts listening to `InputMonitoring` (talk key, Escape, user activity) and prepares the voice
    /// in the background. Push-to-talk stays disabled until the transcriber is prepared. Throws if the
    /// input monitor cannot start (missing permission); text input keeps working either way.
    /// `preparingVoice: false` (the CLI) monitors double Escape and user activity only: the speech model is
    /// not loaded (or downloaded) and the talk key reports `.voice(.preparing)`.
    public func start(preparingVoice: Bool = true) throws {
        guard !shared.withLock({ $0.stopped }) else { return }
        let stream = try deps.input.start()
        let task = Task { [weak self] in
            for await event in stream {
                self?.receive(event)
            }
        }
        let screenTask = followScreen()
        let previous = shared.withLock { state -> [Task<Void, Never>?] in
            defer { (state.inputTask, state.screenTask) = (task, screenTask) }
            return [state.inputTask, state.screenTask]
        }
        previous.forEach { $0?.cancel() }
        if preparingVoice {
            prepareVoice()
            Task { [weak self] in self?.prepareSpeaker() }
        }
    }

    /// Text input: skips microphone and transcription. Returns when the turn has finished. While a task runs it is for that
    /// task, as speech is (`typedMeanwhile`): returns once it is taken, or once the reply written beside the task is over.
    public func handle(utterance: String) async {
        if let mode = speakerMode(utterance) {
            // «Ascolta solo me» typed: the owner's, and no turn. A stop word in front stops what runs first.
            await stopsFirst(utterance)
            switchByOwner(to: mode)
            return
        }
        if takesOwnWords(utterance) || stopsMemoryQuestion(utterance) { return }
        if let own = ownWordsAfterDrop(utterance) {
            await stopsFirst(utterance)
            leavePaused()
            takesOwnWords(own)
            return
        }
        var recorder = TurnRecorder(utterance: utterance, startedAt: timing.now())
        recorder.mark(.speechEnd)
        switch pickNumbered(utterance) {
        case .none: break
        case .refused: return
        case .order(let order):
            await submit(utterance: utterance, recorder: recorder, prefetched: nil, startedWhileRunning: false, token: nil, admission: .numbered(order))
            return
        }
        guard case .turn(let request) = await typedMeanwhile(utterance, recorder: recorder) else { return }
        recorder.record.utterance = request
        await submit(utterance: request, recorder: recorder, prefetched: nil, startedWhileRunning: false, token: nil)
    }

    /// The stop word that `utterance`, typed, begins with ends what runs.
    private func stopsFirst(_ utterance: String) async {
        guard let stop = stopWord(inFrontOf: utterance), shared.withLock({ $0.turn != nil || !$0.background.isEmpty }) else { return }
        let recorder = TurnRecorder(utterance: stop, startedAt: timing.now(), speechEnd: .now)
        await submit(utterance: stop, recorder: recorder, prefetched: nil, startedWhileRunning: true, token: nil)
    }

    /// The menu's «Ferma tutto»: all that goes on (`cancelEverything`). It goes on listening, and what has yet to happen is still waited for.
    public func cancel() {
        cancelEverything(reason: Messages.cancelled)
    }

    /// The line a turn cut short by a settings change ends with (`stopForSettingsChange`).
    public static var settingsChangedLine: String { tr("Impostazioni cambiate: mi fermo.", "Settings changed: I’m stopping.") }

    /// `stop()` for a settings change that rebuilds the session: a running turn ends with
    /// `settingsChangedLine` as its written reply (and journal error) instead of the generic cancellation, so
    /// the owner sees why it stopped. `events` finishes after that turn's `finished`: keep reading them until
    /// then, or the line never reaches the bar.
    public func stopForSettingsChange() {
        let turn = shared.withLock { $0.stopped ? nil : $0.turn }
        turn?.cancel(reason: Self.settingsChangedLine)
        // One that did not go over to the next session (`handOver`).
        endDictation(.settings)
        let alerts = dropAlerts()
        if alerts > 0 { emit(.aside(Messages.alertsGoneWithSettings(alerts), done: true)) }
        stop()
    }

    /// Ends the session: stops the input monitor, cancels any turn, capture or pending utterance, and
    /// finishes `events` after the cancelled turn's `finished` event. Later input is ignored.
    public func stop() {
        let (alreadyStopped, inputTask, turn) = shared.withLock { state -> (Bool, Task<Void, Never>?, TurnControl?) in
            defer {
                state.stopped = true
                state.inputTask = nil
                // Nothing of this session's turns outlives it; later ones are not remembered (`rememberTurn`).
                state.memory.clear()
                state.memorySetAside = nil
                tellPaused(in: &state)
                state.instructions.clear()
                state.conversationUntil = nil
                state.actedUntil = nil
                state.repeatable = nil
                state.handsPause = nil
            }
            return (state.stopped, state.inputTask, state.turn)
        }
        guard !alreadyStopped else { return }
        shared.withLock { state in
            defer { state.screenTask = nil }
            return state.screenTask
        }?.cancel()
        cancelEverything(reason: Messages.cancelled)
        clearDrawings()
        dropAlerts()
        turnOffContinuousListening(reason: nil)
        if let inputTask {
            inputTask.cancel()
            deps.input.stop()
        }
        let channel = self.channel
        if let turn {
            Task {
                await turn.completion()
                self.flushMonthlySpend()
                channel.finish()
            }
        } else {
            flushMonthlySpend()
            channel.finish()
        }
    }

    // MARK: - Turns

    /// Registers and runs one turn. `token` (voice): the turn runs only if that utterance is still
    /// pending, i.e. nothing dropped it since the talk key was released. `priorSpendUSD`: what was spent to
    /// admit the utterance (continuous listening's addressee judge), counted as the turn's own spend.
    /// `followsInstruction`: the utterance is an instruction spoken during the previous turn, passed on to this
    /// one (`Session+Conversation`). A turn that replaces a running one drops the instructions still waiting.
    /// `admission`: what the utterance may lead to (`Session+Talk`); a request that answers OnlySky's offer to look at
    /// the screen becomes that answer here. `listening`: how continuous listening heard it (`Session+QuickReaction`),
    /// for the journal; `standing`: how sure it is that the whole of it is for OnlySky; `prepared`: the screen made ready
    /// meanwhile. `ownerActs`: `InstructionQueue.ownerActs` when the sentence was taken; if the owner stopped everything or
    /// did something else since, it is no turn. False: it was not run.
    @discardableResult
    func submit(
        utterance: String, recorder: TurnRecorder, prefetched: Result<UISnapshot, Error>?,
        startedWhileRunning: Bool, token: PendingUtterance?, priorSpendUSD: Double = 0, followsInstruction: Bool = false,
        admission: Admission = .request, standing: Standing = .direct, listening: ListeningNote? = nil, ownerActs: Int? = nil,
        prepared: PreparedScreen? = nil
    ) async -> Bool {
        // «fatto» typed or by push-to-talk while a guided run waits for the owner's step: that step done, exactly
        // like the open microphone's «fatto»; no turn, and the guide goes on. «Fallo tu» goes to the same task too.
        if !followsInstruction, answersGuidedWait(utterance) {
            if let token { shared.withLock { state in if state.pending === token { state.pending = nil } } }
            settleAfterTalk()
            return true
        }
        var (utterance, admission, recorder) = (utterance, admission, recorder)
        let registration = shared.withLock { state -> TurnRegistration? in
            guard !state.stopped, ownerActs == nil || ownerActs == state.instructions.ownerActs else { return nil }
            if let token {
                guard state.pending === token else { return nil }
                state.pending = nil
            }
            state.alerts.signs += 1
            if admission == .request, !followsInstruction {
                switch offerAnswer(utterance, state, now: timing.now()) {
                case .look(let sentence): (utterance, admission) = (sentence, .look)
                case .declined: admission = .declined
                case nil: break
                }
            }
            return register(utterance, dropsInstructions: !followsInstruction, onlyLooks: admission == .look, in: &state)
        }
        guard let registration else {
            settleIdle()
            return false
        }
        closeHelp()
        // The turn is the sentence the offer was about, not the «sì».
        if admission == .look { recorder.record.utterance = utterance }
        await runTurn(
            registration, utterance: utterance, recorder: recorder, prefetched: prefetched, startedWhileRunning: startedWhileRunning,
            priorSpendUSD: priorSpendUSD, followsInstruction: followsInstruction, admission: admission, standing: standing,
            listening: listening, prepared: prepared
        )
        return true
    }

    /// Makes `utterance` the session's turn, under the session's lock: from here on a stop reaches it, not the turn
    /// it replaces.
    func register(_ utterance: String, dropsInstructions: Bool, onlyLooks: Bool = false, in state: inout Shared) -> TurnRegistration {
        let control = TurnControl(onlyLooks: onlyLooks)
        let window = Double(timing.recentRunWindowMs) / 1_000
        // The window serves only the first utterance after an interruption.
        let recent = state.handsPause != nil || state.lastInterruptedAt.map { timing.now().timeIntervalSince($0) <= window } ?? false
        state.lastInterruptedAt = nil
        state.handsPause = nil
        // The newest command wins: what was said before it is dropped (before the turn it replaces ends, so it
        // is not passed on), and a sentence still being judged for that turn too (the epoch moves). An
        // instruction passed on as this turn is not a new command.
        if dropsInstructions { state.instructions.discardAll() }
        state.runningGoal = utterance
        state.memorySetAside = nil
        state.pauseSentAway = false
        // It may move the cursor and be over before anybody looks (`checkDictation`).
        state.dictation?.isUnsure = true
        defer {
            state.turn = control
            state.openMic.watch?.wake()
            tellPaused(in: &state)
        }
        return TurnRegistration(control: control, previous: state.turn, recent: recent)
    }

    /// Ends the turn `registration` replaces, if it still runs (as `endingPrevious` says; nil: a stop word or a new
    /// command), waits for it, and runs the new one.
    func runTurn(
        _ registration: TurnRegistration, utterance: String, recorder: TurnRecorder, prefetched: Result<UISnapshot, Error>? = nil,
        startedWhileRunning: Bool = false, priorSpendUSD: Double = 0, followsInstruction: Bool = false,
        admission: Admission = .request, standing: Standing = .unsure, listening: ListeningNote? = nil, endingPrevious: String? = nil,
        prepared: PreparedScreen? = nil
    ) async {
        let control = registration.control
        control.isOwners = standing != .unsure || followsInstruction || endingPrevious != nil
        await withdrawMemoryPanel()
        var wasRunning = startedWhileRunning || registration.recent
        let stops = deps.router.route(utterance, snapshot: nil, whileRunning: true) == .stop
        let ending = endingPrevious ?? (stops ? Messages.stoppedByVoice : Messages.replacedByCommand)
        // A stop word or a new command ends what was being written beside the task too.
        if !followsInstruction || endingPrevious != nil { cancelTalkBeside(reason: ending) }
        if let previous = registration.previous, !previous.isFinished {
            wasRunning = true
            previous.cancel(reason: ending)
            await previous.completion()
        }
        stopSpeech()
        let run = TurnRun(
            session: self, control: control, utterance: utterance, recorder: recorder,
            prefetched: prefetched, wasRunning: wasRunning, priorSpendUSD: priorSpendUSD,
            followsInstruction: followsInstruction, admission: admission, standing: standing, listening: listening,
            prepared: prepared
        )
        let task = Task { await run.execute() }
        control.attach(task)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            control.cancel(reason: Messages.cancelled)
        }
    }

    /// Called by the turn once its record is written. After a normal ending an instruction still waiting then
    /// becomes the next turn; after any other ending none does (`settleInstructions` already dropped them, and one
    /// accepted since is dropped here).
    func finishTurn(_ control: TurnControl, record: TurnRecord) {
        let now = timing.now()
        let interrupted = control.cancelReason != nil && record.route != Route.stop.name
        let isStopWord = record.route == Route.stop.name || Messages.says(control.cancelReason, Messages.stoppedByVoice)
        let isStop = isStopWord || Messages.says(control.cancelReason, Messages.pausedByVoice)
        let (next, stoppedAlert) = shared.withLock { state -> (ClaimedInstruction?, StandingAlert?) in
            defer { tellPaused(in: &state) }
            if state.activityGrace?.turn === control { state.activityGrace = nil }
            if state.answerGrace?.turn === control { state.answerGrace = nil }
            if state.ownerHands?.turn === control { state.ownerHands = nil }
            if state.confirmationPending === control { state.confirmationPending = nil }
            state.instructions.release(owner: ObjectIdentifier(control))
            if state.handsPause?.turn === control, state.handsPause?.task == nil { state.handsPause = nil }
            if let alert = control.firedAlert { state.alerts.acted = (alert.id, now) } else if record.route != Route.stop.name { state.alerts.acted = nil }
            guard state.turn === control else { return (nil, nil) }
            // Opens the window only if no other turn took over already (that one was the utterance that
            // followed the interruption, and was routed as "while running").
            if interrupted { state.lastInterruptedAt = now }
            // «Basta» is for what was about to start, too.
            if isStop { state.alerts.due = [] }
            let stoppedAlert = isStopWord ? takeStopped(&state, now: now) : nil
            state.turn = nil
            state.runningGoal = nil
            if state.capture == nil, state.pending == nil { transition(&state, to: restingState(state)) }
            guard control.completion == .normal else {
                state.instructions.discardAll(byTurnEnd: true)
                return (nil, stoppedAlert)
            }
            return (claimNextInstruction(&state), stoppedAlert)
        }
        emit(.finished(record))
        control.markFinished()
        if let stoppedAlert {
            let line = Messages.alertRemoved(stoppedAlert.purpose, line: stoppedAlert.line(now: now))
            emit(.aside(line, done: true))
            say(line)
        }
        if let next { runInstruction(next) }
        drawDueNumbers()
    }

    // MARK: - Input

    func receive(_ event: InputEvent) {
        guard !shared.withLock({ $0.stopped }) else { return }
        switch event {
        case .talkDown:
            holdRing()
            beginListening()
        case .talkUp: endListening()
        case .doubleEscape:
            // The kill switch: the turn stops and the microphone goes off too; the conversation ends, and nothing is waited for any more.
            let alerts = dropAlerts()
            cancelEverything(reason: Messages.cancelled)
            turnOffContinuousListening(reason: Messages.listeningOffByEscape)
            endConversation()
            emit(.killSwitch)
            if alerts > 0 { emit(.aside(Messages.alertsRemovedByEscape(alerts), done: true)) }
        case .userActivity:
            clearMarks()
            shared.withLock { state in
                // What was replaced stays: Esc is a key too, and «annulla» looks at the field first (`ReplacedText`).
                state.typedEnd = nil
                state.dictation?.isUnsure = true
            }
            ownerMovedUnderNumbers()
            if deps.helpIsUp?() == true { emit(.help(.ownerActs)) }
            suspendIfActing()
        case .talkCancelled: cancelListening()
        case .escapePressed:
            // For the app (it closes the written reply): what Esc does to a turn comes from the same press's
            // `userActivity`, a confirmation is answered by the panel, the kill switch by `doubleEscape`. Two
            // exceptions: during a guided wait («Tocca a te») Esc is not the owner's step, it ends the guided run; and
            // while the turn only waits, where other input does not end it, Esc still does.
            emit(.escapePressed)
            endGuidedWaitByEscape()
            suspendIfActing(byEscape: true)
            // The Esc that keeps a paused task from going on by itself leaves it paused, on the bar too; the next one sends that away.
            if !leavePaused() { sendPauseAway() }
            clearDrawings()
            takeNumbersAway()
            closeHelp()
        case .typing: noteTyping()
        }
    }

    /// Real mouse or keyboard input while acting suspends the turn, except during the grace
    /// that follows an approved confirmation. A guided run (`TurnRun+Guidance`) expects the owner's hands:
    /// their input is the step OnlySky waits for, never a takeover. While the turn only waits it is noted
    /// (`OwnerHands`), except Esc (`byEscape`), which counts only there: elsewhere the press's activity already did.
    private func suspendIfActing(byEscape: Bool = false) {
        let now = timing.now()
        let turn = shared.withLock { state -> TurnControl? in
            let onlyWaits = state.turn != nil && state.ownerHands?.turn === state.turn
            if byEscape {
                guard onlyWaits else { return nil }
            } else if noteGuidedActivity(state, at: now) {
                if onlyWaits { state.ownerHands?.note(now) }
                return nil
            }
            if !byEscape {
                noteHandsPause(now: now, in: &state)
                state.alerts.lastInput = now
                state.alerts.signs += 1
                state.openMic.watch?.wakeForHands()
            }
            guard state.state == .acting, let turn = state.turn, !turn.isCancelled else { return nil }
            if let grace = state.activityGrace, grace.turn === turn, now < grace.until { return nil }
            if let grace = state.answerGrace, grace.turn === turn, now < grace.until { return nil }
            if onlyWaits, !byEscape {
                state.ownerHands?.note(now)
                return nil
            }
            // The owner took over: nothing said for the turn is passed on.
            state.instructions.discardAll()
            if !byEscape { beginHandsPause(of: turn, now: now, in: &state) }
            return turn
        }
        turn?.cancel(reason: Messages.suspendedByUser)
    }

    /// Starts the grace after an approved confirmation of `control`'s current action.
    func beginActivityGrace(for control: TurnControl) {
        let until = timing.now().addingTimeInterval(Double(timing.activityGraceMs) / 1_000)
        shared.withLock { $0.activityGrace = (control, until) }
    }

    /// Starts the short grace after any answer to a confirmation of `control` (`SessionTiming.answerGraceMs`):
    /// Esc released after the panel closed is the answer itself, whatever the answer was.
    func beginAnswerGrace(for control: TurnControl) {
        let until = timing.now().addingTimeInterval(Double(timing.answerGraceMs) / 1_000)
        shared.withLock { $0.answerGrace = (control, until) }
    }

    /// Ends the grace: the approved action's `perform` returned, or the action is over.
    func endActivityGrace(for control: TurnControl) {
        shared.withLock { state in
            if state.activityGrace?.turn === control { state.activityGrace = nil }
        }
    }

    // MARK: - State and events

    func emit(_ event: SessionEvent) {
        channel.emit(event)
    }

    /// A turn's state change; applied only while `control` is the current turn and no voice capture runs.
    func setState(_ newState: SessionState, for control: TurnControl) {
        shared.withLock { state in
            guard state.turn === control, state.capture == nil else { return }
            transition(&state, to: newState)
        }
    }

    /// Back to rest (idle, or background while a background task runs) when no turn, no capture and no
    /// pending utterance are left. An instruction accepted while a hold or its utterance kept the session, and so claimed by
    /// nobody, runs now.
    func settleIdle() {
        let next = shared.withLock { state -> ClaimedInstruction? in
            guard state.turn == nil, state.capture == nil, state.pending == nil else { return nil }
            transition(&state, to: restingState(state))
            return state.openMic.dispatched == 0 ? claimNextInstruction(&state) : nil
        }
        if let next { runInstruction(next) }
    }

    /// Emitted under the lock, so state events are in the order of the transitions.
    func transition(_ state: inout Shared, to newState: SessionState) {
        guard state.state != newState else { return }
        state.state = newState
        channel.emit(.state(newState))
    }
}

/// A turn that is the session's current one but does not run yet, and the one it took the place of.
struct TurnRegistration: Sendable {
    let control: TurnControl
    let previous: TurnControl?
    /// It is the first utterance shortly after an interrupted turn.
    let recent: Bool
}

/// The identity of one released utterance while it is transcribed (compared by reference).
final class PendingUtterance: Sendable {}

/// The session's event stream. `yield` is thread-safe; the buffer is unbounded so no event is dropped.
final class EventChannel: Sendable {
    let stream: AsyncStream<SessionEvent>
    private let continuation: AsyncStream<SessionEvent>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: SessionEvent.self, bufferingPolicy: .unbounded)
    }

    func emit(_ event: SessionEvent) {
        continuation.yield(event)
    }

    func finish() {
        continuation.finish()
    }
}
