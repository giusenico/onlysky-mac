// OnlySkyKit — one turn: snapshot, route, the route's plan, then one journal record.
//
// Lives inside the turn's task (and, for the escalation hook, its sequential `perform` calls), so its
// mutable state needs no lock; what the planner reads or voids beside a call still running (`takeOwnerWords`)
// has one. The action pipeline is in `TurnRun+Act`, confirmations in
// `TurnRun+Confirmation`, the executor stream in `TurnRun+Executor`.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

final class TurnRun: @unchecked Sendable {
    let session: Session
    let control: TurnControl
    let utterance: String
    var recorder: TurnRecorder {
        didSet { noteActionTimes() }
    }
    /// When each entry of `recorder.record.outcomes` was recorded (`noteActionTimes`); journaled as `actionMs`.
    var actionMs: [Int] = []
    let prefetched: Result<UISnapshot, Error>?
    /// A turn was running when this utterance arrived: route it with `whileRunning: true`.
    let wasRunning: Bool
    /// The utterance is an instruction spoken during the previous turn and passed on: it goes to the planner,
    /// which has the session's memory, unless the grammar or a label takes it.
    let followsInstruction: Bool
    /// What was made ready while the addressee judge was thinking, until it is used or no longer good.
    var prepared: PreparedScreen?
    /// The planner's first request when it was sent before the turn took the screen, and how long before.
    var askedAhead: (request: PlannerAhead, ms: Int)?
    /// The planner, or a background task, had this turn: however it ended there, the executor does not hand it over again.
    private(set) var wasEscalated = false
    /// The same for the executor's (`ExecutorAhead`), when its answer was used.
    var executorAskedAheadMs: Int?
    /// What the utterance was admitted as: `.talk` gets words only, whatever it says; `.look` also looks at the screen.
    /// Changes only from `talkOrLook` to `look` (`converse`).
    var admission: Admission
    let standing: Standing

    var budget: RunBudget
    let startedAt: Date
    let costBaseline: Double
    var accountedSpend = 0.0

    /// The table actions are performed against: the turn's snapshot, then the freshest one.
    var snapshot: UISnapshot { didSet { session.noteWork(on: snapshot) } }
    /// False when the snapshot could not be read: `snapshot` is an empty stand-in and the actor gets nil.
    var snapshotIsLive = false
    var snapshotError: Error?
    /// OnlySky's own panel, closed for this turn, was still in front of this app when the wait for it was over.
    var panelStillOver: String?
    /// Set after a performed action that may have changed the screen: the next action reads a fresh table.
    var needsFreshSnapshot = false
    /// When the current table's read started (session clock); nil for the table read ahead at talk-down,
    /// whose age is unknown. Gating needs a table at most `gateSnapshotMaxAgeMs` old (`snapshotIsFresh`).
    var snapshotReadAt: Date?
    /// The table the current executor stream's `#N` refer to (nil outside the executor route).
    var modelSnapshot: UISnapshot? { didSet { stepsBeforeModelSnapshot = performedSteps.count } }
    private(set) var stepsBeforeModelSnapshot = 0
    /// Rendered actions done in this turn, for a re-plan.
    var recentActions: [String] = []

    /// The turn's error for the journal (the first one).
    var failure: String?
    /// Why the last step stopped the plan (for the escalation hook).
    var stopReason: String?
    /// The plan is over (stopped or ended); later escalation `perform` calls are refused.
    var ended: Bool {
        get { endedState.withLock { $0 } }
        set { endedState.withLock { $0 = newValue } }
    }
    private let endedState = LockedState(false)
    /// `staleTarget` results handed to the escalation hook: one retry, then the turn stops.
    var escalationStaleCount = 0
    /// So many of the planner's actions refused in a row, each because its target was no longer what the planner saw, end the turn. None
    /// of them did anything, and the time and spend limits go on counting. Fewer would end tasks nearly done.
    static let maxRefusedInARow = 4
    /// What was performed, in order, with what it landed on (`UnfinishedPlan`).
    var performedSteps: [(action: Action, target: UIElement?)] = []
    /// An action that surely did nothing (no such app, an element that cannot be checked) leaves the request to the planner instead of
    /// ending the turn: on the routes that can hand it over (`mayLeaveRest`). `handOverNote` says what it was.
    var mayLeaveRest = false
    var leavesRest = false
    /// The instant command may open a website when no app has its name (`KnownSites`), and the one it then named.
    var mayOpenSite = false
    var siteInstead: String?
    /// Set when the last action stopped because the gate denied it or the user did not confirm it (the
    /// reason, already shown): a session escalation handler is told "denied" and may go on.
    var lastDenial: String?
    /// A `SessionEscalationHandling` handler (the planner) is running this turn's actions.
    var inSessionEscalation = false
    /// The table read when the planner took its last screenshot, until its first action after it ran on an
    /// unchanged screen (`TurnRun+Act`): what the model saw, to compare with the screen at action time.
    var screenshotReference: UISnapshot?
    /// Apps in front whose empty table was already waited for in this turn (`readTableForPlanner`): not again.
    var appsWaitedFor: Set<String> = []
    /// An app was opened for this request: with no window yet, it is still starting.
    var hasOpenedApp = false
    /// The app opened while the sentence was still being said, until it was waited for (`takeHeadStart`), and what was in front before it.
    var openedAhead: (app: String, before: String?)?
    /// The step taken while the sentence was still being said, an app's opening included.
    var doneAhead: Action?
    /// The last `.stale` came from that comparison (not from a changed `#N` or the actor).
    var staleFromScreenChange = false
    /// The last action did not wait for the screen to settle, or not yet (`TurnRun+Settle`).
    var owedSettle: OwedSettle?
    /// The table of the action being written now (`TurnRun+TableAhead`).
    var tableAhead: TableAhead?
    /// The owner used mouse or keyboard during a `wait`, and the plan has not seen the screen since (`OwnerHands`).
    var ownerTouchedScreen = OwnerTouch.no
    /// The last `.stale` came from that, for the first time.
    var staleFromHands = false
    /// Why the platform refused the last action as stale (`PointHitTesting.lastRefusal`); nil when it did not.
    var platformRefusal: String?
    /// The click being done again is judged by what is on top at its point, whatever the table says (`actAgain`).
    var judgesWhatIsOnTop = false
    /// The current action was approved by the user: a stale result from the actor is a denial, not a re-plan.
    var actionApproved = false
    /// Why the gate asked about it.
    var approvedCode: String?
    /// The text typed into the focused element since the last non-typing action (`TurnRun+TypedRun`).
    var typedRun = ""
    /// Where `typedRun` was typed: a focus change seen in a later table starts a new run.
    var typedRunAnchor: TypedRunAnchor?
    /// The texts this turn left in apps and pages, in the order they were written (`GateContext.holdsDraft`): what an approved send would send
    /// (`TurnRun+Confirmation`).
    var drafts: [Draft] = []
    /// The plan's words are the owner's own («scrivi …»), one sentence after the other (`spaced`).
    var typesAsSaid = false
    /// The text being typed takes the place of the owner's own (`TurnRun+SelectedText`).
    var replacing: TextReplacement?
    /// The app this turn selected everything in, until anything else is clicked or typed (`GateContext.selectsAll`).
    var allSelectedIn: String?
    /// The table the user approved a `#N` action on: the action is performed against it, so the platform
    /// uses that exact row's retained element (or answers `.staleTarget`), never the row now at N.
    var approvedTable: UISnapshot?
    /// Why an outcome was not a plain success, by its index in `recorder.record.outcomes`
    /// (`TurnRun+OutcomeReasons`); journaled as `outcomeReasons`.
    var outcomeReasons: [Int: String] = [:]
    /// What the turn really performed on the Mac (`TurnRun+Memory`): counted in the limit messages and
    /// summarized in the session's memory. Read by the watchdog's task too, hence the lock.
    let progress = LockedState(TurnProgress())
    /// The planner's `open_app` did not bring its app to the front, or the app was not found (the message):
    /// the step is reported to the planner as failed and the turn goes on (`escalationStep`).
    var openFailure: String?
    /// A failure that surely did nothing (`PointHitTesting.lastFailureDidNothing`): the planner is told, and may take another way.
    var undoneFailure: String?
    /// The question the turn ended with (`ask`), for the session's memory.
    var askedQuestion: String?
    /// The instructions the owner spoke while this turn ran, read when it ends (journal and memory).
    var instructions: [JournalInstruction] = []
    /// False for a stop word and for a turn that started in an excluded app: not remembered.
    var remembersTurn = true
    /// When the turn's time limit falls, not counting the time spent waiting for a confirmation.
    let watchdog: TurnWatchdog
    /// Confirmations asked, by the index their action has (or will have) in `recorder.record.actions`
    /// (`TurnRun+Details`); journaled as `confirmations`.
    var confirmations: [Int: JournalConfirmation] = [:]
    /// The index of the current action's confirmation, while that action is handled.
    var confirmationIndex: Int?
    /// Time spent in confirmation panels (session clock), journaled as `confirmationWaitMs`.
    var confirmationWaitMs = 0
    /// The last reply shown to the owner (`speak`), journaled as `reply`.
    var lastReply: String?
    /// How the planner run ended, once it returned (`PlannerEscalation`); journaled as `ended`.
    var plannerEnding: PlannerEnding?
    /// The planner's approved `request_confirmation`, bound to the control the owner saw on the panel or to the one
    /// send it told them of (`PlannerApproval`); nil when none. Consumed by the next `act` whatever the action (but a
    /// `wait`); it covers that action's own confirmation only on the same control, or for that send. Dropped when the planner takes new words of the owner (`takeOwnerWords`): it was given for what
    /// was going on before them.
    var plannerApproval: PlannerApproval? {
        get { approvalState.withLock { $0 } }
        set { approvalState.withLock { $0 = newValue } }
    }
    private let approvalState = LockedState<PlannerApproval?>(nil)

    func takePlannerApproval() -> PlannerApproval? {
        approvalState.withLock { approval in
            defer { approval = nil }
            return approval
        }
    }

    /// The planner's text so far as it streams (`replyDelta`), written live as `.replyPartial`.
    var replyLine = ""
    /// The current `click x y` lands on a point the table does not identify: what the platform must still
    /// find there when it clicks (the live element judged, or nothing identifiable).
    var pointCheck: PointCheck?
    /// The current drag: what lies under its drop point (the live element judged, nil when nothing
    /// identifiable) and the drop target the gate judged with it.
    var dropCheck: DropCheck?
    /// The turn's answer to the owner (the planner's reply, a stop it explained, an executor's `say` or `ask`):
    /// kept in the session's memory and opens the conversation window. Not set by status lines, limits or stops.
    var shownReply: String?
    /// What the planner wrote beside the task (`tell_user`, a reply it gave before more words came), oldest first: kept
    /// in the session's memory with the reply.
    var told: [String] = []
    /// The turn ended with OnlySky's offer to look at the screen (`Messages.offerToLook`): remembered as such, and what
    /// is said next is judged as if nothing had been asked (no conversation window either).
    var offersToLook = false
    /// The plan of a route with no planner was left at an action boundary for the owner's words, which are the next turn.
    var leftForInstruction = false
    /// How many times, and how long in all, the turn waited before an action while the owner spoke (`SpeechHold`).
    var holds = 0
    var holdMs = 0
    /// From the end of speech to the first words of a reply on screen (`noteFirstWords`).
    var firstWordsMs: Int?
    /// Waits (`wait`) the owner's words ended early.
    var waitsCut = 0
    /// The last `wait` ended because the screen had changed, and nothing was done nor looked at since.
    var waitSawChange = false
    /// The `open` being performed is followed by more actions of its plan, meant for that app («apri una nuova scheda
    /// in Safari»): it is done only once the app is in front.
    var opensForMore = false
    /// What the planner is told, besides the actions done, when it goes on with a route's work (`EscalationContext.alreadyDone`).
    var handOverNote: String?
    /// Why the executor's plan was left to the planner, for the journal; and what is said when there is none to go on.
    var handOver: String?
    var planFailure: String?
    /// The owner's words for this turn (`TurnRun+Dictation`); the planner takes new ones beside a call still running, hence the lock.
    let ownersWords: LockedState<OwnersWords>
    /// The last action stopped because the owner turned its confirmation down.
    var wasTurnedDown = false
    /// The app that plan opened: the rest of it is for that app and stops when another one is in front.
    var opensForMoreIn: (name: String, bundleID: String)?
    /// What an alert has the Mac do by itself, while it does it (`AlertPlace`).
    var alertOrder: AlertOrder?
    /// The planner only answered (replied, no action performed): journaled as `pureAnswer`.
    var pureAnswer = false
    /// The background task it launched, for the journal.
    var backgroundTask: JournalTask?
    /// The API's text when it rejected the screen sent with the planner's first request: journaled once.
    var observationRejection: String?
    /// Guide mode («Guida», `TurnRun+Guidance`): the planner runs in `PlannerMode.guide` this turn.
    var guided = false
    /// Guide mode: the marks shown (journaled as `pointsShown`), and whether one is still up.
    var pointsShown = 0
    var guidanceMarkShown = false
    /// The owner did something since the newest mark: it has nothing more to say.
    var guidanceStepDone = false
    /// Guide mode: time spent waiting for the owner's steps (session clock), journaled as `guidanceWaitMs`.
    var guidanceWaitMs = 0
    /// Guide mode: the owner's side of the waits, while the guided run lasts.
    var guidanceWaiter: GuidanceWaiter?
    /// Guide mode: the whole guided run's hard cap (`SessionTiming.guidanceRunMaxMs`).
    var guidanceCap: TurnWatchdog?
    /// Continuous listening: how the sentence was heard (an early close, when its last words were in place).
    let listening: ListeningNote?
    /// Continuous listening with partials: from when the sentence's last words were in place to routing
    /// (session clock), journaled as `speechToRouteMs`; nil when it cannot be measured.
    var speechToRouteMs: Int?

    /// The owner's lasting preferences when the turn started: a change is for the next one.
    let preferences: [String]
    /// What «annulla» would have put back when the turn started.
    let folderUndoBefore: Set<UUID>

    var deps: SessionDependencies { session.deps }
    var mode: ExecutionMode { session.mode }
    var timing: SessionTiming { session.timing }
    var isCancelled: Bool { control.isCancelled || Task.isCancelled }

    init(
        session: Session, control: TurnControl, utterance: String, recorder: TurnRecorder,
        prefetched: Result<UISnapshot, Error>?, wasRunning: Bool, priorSpendUSD: Double = 0,
        followsInstruction: Bool = false, admission: Admission = .request, standing: Standing = .unsure, listening: ListeningNote? = nil,
        prepared: PreparedScreen? = nil
    ) {
        self.session = session
        preferences = session.preferences
        folderUndoBefore = session.folderUndoIDs
        self.prepared = prepared
        self.admission = admission
        self.standing = standing
        self.listening = listening
        self.control = control
        self.utterance = utterance
        // What goes on with a task has its words, too: what they dictate is still to be typed as it was said.
        ownersWords = LockedState(OwnersWords(session.taskGoingOn(utterance) ?? utterance))
        self.recorder = recorder
        self.prefetched = prefetched
        self.wasRunning = wasRunning
        self.followsInstruction = followsInstruction
        let now = session.timing.now()
        startedAt = now
        budget = RunBudget(limits: session.limits, now: now)
        // Spend made to admit the utterance (the addressee judge) is this turn's too: record and limits.
        costBaseline = session.deps.costMeter.totalUSD - max(0, priorSpendUSD)
        snapshot = UISnapshot(appName: "", bundleID: "", windowTitle: nil, elements: [], takenAt: now)
        watchdog = TurnWatchdog(clock: session.timing.now, startedAt: now, asleep: session.timing.asleep)
    }

    func execute() async {
        // What an alert starts is nobody at the Mac: it only needs a screen to work on.
        if control.firedAlert == nil { session.somebodyIsHere() } else { session.lightScreen() }
        let letDisplaySleep = deps.keepDisplayOn?()
        defer { letDisplaySleep?() }
        // The time limit holds during model requests too: the whole turn is cancelled when it falls.
        let control = self.control
        let limits = session.limits
        let progress = self.progress
        control.onHeardMore { [watchdog] in watchdog.renew() }
        watchdog.start(from: startedAt, limitSeconds: session.limits.maxSeconds, pollMs: timing.watchdogPollMs) {
            // Says how far the task got when the limit falls.
            let (performed, isModelAway) = progress.withLock { ($0.performed, $0.isModelAway) }
            let message = Messages.limit(.time, limits, performed: performed, modelAway: isModelAway)
            control.cancel(reason: message)
            if control.cancelReason == message {
                progress.withLock { progress in
                    progress.limitReached = true
                    if progress.limit == nil { progress.limit = "time" }
                }
            }
        }
        session.emit(.heard(control.resumedGoal ?? utterance))
        if control.resumedGoal != nil {
            session.emit(.aside(Messages.goesOnAfterHands, done: true))
            handOverNote = Messages.handsNote
        }
        session.setState(.thinking, for: control)
        await takeHeadStart()
        await route()
        finalize()
        // The last click may be long ago: once let go, the display would go off before the answer is read.
        if completion != .ownerStop, shownReply != nil || failure != nil, timing.now().timeIntervalSince(startedAt) >= Self.longTurnSeconds {
            session.somebodyIsHere()
        }
    }

    private static let longTurnSeconds: TimeInterval = 60

    private func route() async {
        guard !isCancelled else { return }
        let again = session.takeRepeated(utterance, now: timing.now())
        if let alert = control.firedAlert {
            await carryOut(alert)
            return
        }
        if let order = boardOrder {
            await takeToBoard(order)
            return
        }
        if await takesDictation() { return }
        let hasTable = SelectedTextPhrases.order(in: utterance) != nil
        if hasTable, await worksOnSelection() { return }
        // Admitted only as conversation: words, or a look at the screen, before and instead of any route.
        switch admission {
        case .talk:
            _ = await converse()
            return
        case .talkOrLook:
            if await converse() { return }
            await look()
            return
        case .look:
            await look()
            return
        case .numbered(let order):
            await pressNumbered(order)
            return
        case .request, .declined:
            break
        }
        // A stop needs no screen: answer it before reading anything.
        if deps.router.route(utterance, snapshot: nil, whileRunning: wasRunning) == .stop {
            record(.stop)
            // A stop word ends the task too: the next utterance starts afresh.
            forgetTurns()
            // «Annulla»/«cancel» never get here without a running turn: they are Undo.
            if let line = session.stopWhatGoesOn(utterance, turnStopped: wasRunning) { speak(line) }
            return
        }
        if admission == .declined {
            declineOffer()
            return
        }
        // «Aprilo», right after a background task ended.
        if await showsTaskResult() { return }
        // The answer to the last turn's question («Amazon» after «Dove vuoi cercare?»), or «continua» after a
        // limit: the planner carries on with the session's note, whatever the grammar or a label would match.
        let continues = again == nil && session.continuesLastTurn(utterance, now: timing.now())
        if !continues, await undoesFolderWork() { return }
        // Only words are wanted: no screen is read for them. An instruction passed on goes to the planner (what only
        // wants words was answered beside the task it was said during).
        var needsMac = false
        let trailing = continues ? nil : trailingCommand()
        // «Sì» to what the last reply asked or offered: whoever wrote it knows what it is about.
        let takesUp = continues || followsInstruction ? nil : session.takesUpReply(utterance, now: timing.now())
        if again == nil, trailing == nil, !continues, !followsInstruction, takesUp != .byTask,
           takesUp == .byTalk || session.takesTalkRoute(utterance, whileRunning: wasRunning) {
            if await converse() { return }
            needsMac = true
        }
        if !hasTable || snapshotReadAt == nil { await loadSnapshot() }
        guard !isCancelled else { return }
        if snapshotIsLive, isExcludedApp(snapshot) {
            // Nothing of the earlier turns goes to a model from here on either.
            if panelStillOver == nil { forgetTurns() }
            await runInExcludedApp(trailing: trailing, again: again?.actions)
            return
        }
        if let again, snapshotIsLive, !again.isFor(snapshot.bundleID) {
            refuseToRepeat()
            return
        }
        var route = again.map { Route.instant($0.actions) } ?? session.route(
            for: utterance, snapshot: snapshotIsLive ? snapshot : nil, whileRunning: wasRunning, preferences: preferences, continues: continues,
            takesUp: takesUp != nil, now: timing.now()
        )
        // A question or chat is answered by the planner (`Conversation`), never matched to a label or handed to the
        // executor; an instruction passed on from the last turn needs the session's memory, which only the
        // planner gets (a label match keeps its route).
        if Self.isTableRoute(route), needsMac || Conversation.asksForAnswer(utterance) || (followsInstruction && route == .executor) {
            route = .planner
        }
        if let trailing { route = takeTrailing(trailing) }
        mayLeaveRest = trailing == nil && mode == .act && canGoOnWithPlanner
        record(route)
        switch route {
        case .stop:
            session.stopSpeech()
            forgetTurns()
        case .instant(let actions):
            if let scroll = again?.scroll ?? SteadyScroll.start(utterance), actions == [scroll.step], await runSteadyScroll(scroll) { break }
            if mode == .act, let words = FindInPage.words(of: actions) {
                // ⌘F pressed while the sentence was still being said: where the cursor was before is not known.
                if doneAhead == actions[0] { await runPlannerRoute() } else if await !runFind(words) { await goOnWithPlanner() }
                break
            }
            mayOpenSite = mode == .act
            await runInstant(withoutDoneAhead(actions))
            if let site = siteInstead { await runSite(site) } else if leavesRest || takesCorrection() { await goOnWithPlanner() }
            if failure == nil, !isCancelled, performedSteps.map(\.action) == actions { session.noteRepeatable(actions, in: snapshot.bundleID) }
        case .element(let match):
            await runElement(match)
            if leavesRest || takesCorrection() { await goOnWithPlanner() }
        case .executor:
            await runExecutor()
        case .webSearch(let query):
            await runWebSearch(query)
        case .planner:
            await runPlannerRoute()
        case .background:
            await runEscalation(route: route)
        }
    }

    /// «Ancora», but not where the last step was done.
    private func refuseToRepeat() {
        recorder.record.route = Route.instant([]).name
        recorder.mark(.routed)
        noteSpeechToRoute()
        shownReply = Messages.nothingToRepeatHere
        speak(Messages.nothingToRepeatHere)
    }

    /// A yes to «Vuoi che guardi lo schermo?»: the planner answers the sentence the offer was about. Whatever that
    /// sentence says, nothing takes it but the planner, which can only look here (`refusesToAct`).
    private func look() async {
        await loadSnapshot()
        guard !isCancelled else { return }
        if snapshotIsLive, isExcludedApp(snapshot) {
            if panelStillOver == nil { forgetTurns() }
            fail(excludedAppMessage)
            return
        }
        record(.planner)
        await runPlannerRoute()
    }

    func runPlannerRoute() async {
        if deps.escalation == nil, let snapshotError {
            fail(Messages.snapshotUnavailable(snapshotError))
        } else {
            await runEscalation(route: .planner)
        }
    }

    /// Clears the session's memory; this turn is not remembered either.
    func forgetTurns() {
        session.forgetTurns()
        remembersTurn = false
    }

    /// The frontmost app is excluded: nothing about its UI leaves the machine and nothing
    /// acts on it — no model request (executor, planner, risk scorer), no screenshot, no background task,
    /// and no local action either. Its table was read here, locally, only to learn which app is in front;
    /// it is not routed, matched, sent or journaled. Stop words were answered before reading anything; the
    /// only things that still run are the Mac's sound and the instant `open <app>` («apri Safari»), which switches away without
    /// reading or touching the excluded app. Anything else ends the turn with one readable message.
    private func runInExcludedApp(trailing: [Action]?, again: [Action]?) async {
        let previous = session.previousApp(utterance, inFront: snapshot.bundleID).map { [Action.open(app: $0.name)] }
        let route = (trailing ?? previous ?? again).map(Route.instant) ?? deps.router.route(utterance, snapshot: nil, whileRunning: wasRunning)
        if case .instant(let actions) = route, !actions.isEmpty, actions.allSatisfy({ Self.isOpen($0) || SoundKey($0) != nil }), !AlertPhrases.isForLater(utterance) {
            if trailing != nil { _ = takeTrailing(actions) }
            record(route)
            await runInstant(actions)
            return
        }
        fail(excludedAppMessage)
    }

    /// The command at the end of a longer sentence («…devo consegnarlo, però aprimi una nuova finestra su Firefox»), which then
    /// runs alone and at once. Only for a sentence known to be OnlySky's (`Standing`), never for one that nobody could judge;
    /// nil when the whole sentence has a route that needs no model. The gate and the journal keep the whole sentence.
    private func trailingCommand() -> [Action]? {
        guard admission == .request, standing != .unsure, !followsInstruction, !AlertPhrases.isForLater(utterance) else { return nil }
        return deps.router.grammar.trailingCommand(utterance)
    }

    /// What came before the command, heard by the open microphone, was said to somebody else, unless it says OnlySky's name.
    private func takeTrailing(_ actions: [Action]) -> Route {
        if standing == .heard { session.notePeopleTalking(after: utterance, by: listening?.speaker) }
        return .instant(actions)
    }

    var excludedAppMessage: String {
        panelStillOver.map(Messages.notBackAfterPanel) ?? Messages.excludedApp
    }

    /// The policy's excluded apps plus OnlySky itself, with the policy's own matching (helpers included).
    func isExcludedApp(_ table: UISnapshot) -> Bool {
        CaptureGuard.isExcluded(table.bundleID, by: excludedBundleIDs)
    }

    /// The policy's excluded apps plus OnlySky itself.
    var excludedBundleIDs: Set<String> {
        deps.gate.policy.offLimitsBundleIDs
    }

    /// The routes that work on the element table without a screenshot: the label matcher and the executor.
    static func isTableRoute(_ route: Route) -> Bool {
        switch route {
        case .element, .executor: return true
        case .stop, .instant, .webSearch, .planner, .background: return false
        }
    }

    static func isBackground(_ route: Route) -> Bool {
        if case .background = route { return true }
        return false
    }

    static func isOpen(_ action: Action) -> Bool {
        if case .open = action { return true }
        return false
    }

    func record(_ route: Route) {
        recorder.record.route = route.name
        recorder.mark(.routed)
        noteSpeechToRoute()
        session.emit(.routed(route))
        if route != .planner, route != .executor { prepared = nil }
    }

    /// The prefetched snapshot (voice), the one made ready while the addressee judge was thinking, or a fresh one. A failure leaves an empty stand-in: instant commands
    /// still work, routes that need elements fail readably. When this turn's sentence, or a stop just before it, closed
    /// an approval panel, OnlySky's own panel may still be in front: the app under it is waited for, as after an answer
    /// (`waitForAppAfterPanel`).
    func loadSnapshot() async {
        let panelApp = session.takeClosedPanel()
        // Read at talk-down: good for routing and the executor's prompt, too old for the gate.
        if let prefetched, panelApp == nil || !Self.showsOnlySky(prefetched) {
            use(prefetched)
            return
        }
        if panelApp == nil, let table = await preparedTable() {
            use(.success(table))
            return
        }
        if panelApp == nil, await readAppOpenedAhead() { return }
        let start = timing.now()
        while true {
            snapshotReadAt = timing.now()
            let read: Result<UISnapshot, Error>
            do {
                read = .success(try await deps.ui.snapshot(maxElements: timing.maxElements))
            } catch {
                read = .failure(error)
            }
            use(read)
            guard let panelApp, Self.showsOnlySky(read), !isCancelled else { return }
            let left = timing.refocusTimeoutMs - elapsedMs(since: start)
            guard left > 0 else {
                panelStillOver = panelApp
                return
            }
            await timing.sleep(min(max(1, timing.refocusPollMs), left))
        }
    }

    private static func showsOnlySky(_ read: Result<UISnapshot, Error>) -> Bool {
        guard case .success(let table) = read else { return false }
        return isOwnWindow(table)
    }

    private func use(_ read: Result<UISnapshot, Error>) {
        switch read {
        case .success(let table):
            snapshot = table
            snapshotIsLive = true
        case .failure(let error):
            snapshotError = error
            snapshotIsLive = false
        }
    }

    // MARK: - Routes without a model

    func runInstant(_ actions: [Action]) async {
        if await undoesReplacement(actions) { return }
        typesAsSaid = true
        await runSteps(actions)
        typesAsSaid = false
        opensForMoreIn = nil
    }

    /// One action after the other; false when one of them ended the turn. `opened`: the app the plan opens for its other
    /// actions is in front. It stays theirs (`opensForMoreIn`) until the caller says otherwise.
    @discardableResult
    func runSteps(_ actions: [Action], opened: () -> Void = {}) async -> Bool {
        for (index, action) in actions.enumerated() {
            opensForMore = Self.isOpen(action) && index < actions.count - 1
            defer { opensForMore = false }
            switch await act(action, next: index + 1 < actions.count ? .action(actions[index + 1]) : .nothing) {
            case .proceed:
                guard opensForMore, mode == .act, case .open(let app) = action else { continue }
                opensForMoreIn = (app, snapshot.bundleID)
                opened()
            case .endTurn, .stop: return false
            case .stale:
                fail(Messages.staleNoReplan)
                return false
            case .ownerSpoke:
                leftForInstruction = true
                return false
            }
        }
        return true
    }

    /// A stale label match is matched once more against a fresh snapshot, then stops.
    private func runElement(_ match: ElementMatch) async {
        // The match's `#N` refer to the table it was made on, which a fresher read may renumber.
        modelSnapshot = snapshot
        defer { modelSnapshot = nil }
        switch await act(match.action) {
        case .stale: break
        case .ownerSpoke:
            leftForInstruction = true
            return
        case .proceed, .endTurn, .stop: return
        }
        guard await refreshSnapshot() else { return }
        guard let again = deps.router.matcher.match(utterance, in: snapshot) else {
            fail(Messages.targetGone)
            return
        }
        modelSnapshot = snapshot
        switch await act(again.action) {
        case .stale: fail(Messages.staleTwice)
        case .ownerSpoke: leftForInstruction = true
        case .proceed, .endTurn, .stop: break
        }
    }

    // MARK: - Escalation

    /// Hands the turn to the planner or the background tasks (`runSessionEscalation`); without a handler, `failed("serve il planner…")`.
    /// Returns whether it ran.
    @discardableResult
    func runEscalation(route: Route) async -> Bool {
        guard let handler = deps.escalation else {
            fail(Messages.plannerNeeded)
            return false
        }
        wasEscalated = true
        await runSessionEscalation(handler, route: route)
        return true
    }

    // MARK: - Ending

    /// Reports a turn error (the first one goes to the journal).
    func fail(_ message: String) {
        if failure == nil { failure = message }
        session.emit(.failed(message))
    }

    /// The turn stopped before finishing and nothing broke — a limit of the turn (steps, time, spend), or the
    /// owner stopping it or taking over: `sentence` is the turn's reply (`.spoke`, the live line cleared
    /// first), never `.failed`. It is still the turn's error in the journal, so `ended`, the note and
    /// «continua» are as before. `voiced: false` for stops the owner caused. `saying`: what the owner reads instead.
    @discardableResult
    func stopBeforeFinishing(_ sentence: String, saying shown: String? = nil, voiced: Bool = true) -> StepResult {
        stopReason = sentence
        if failure == nil { failure = sentence }
        startReplyLine()
        speak(shown ?? sentence, voiced: voiced)
        return .stop
    }

    /// Stops the plan with `reason`; `emitting: false` when an event (e.g. `denied`) already told the user.
    func stop(_ reason: String, emitting: Bool = true) -> StepResult {
        stopReason = reason
        if emitting {
            fail(reason)
        } else if failure == nil {
            failure = reason
        }
        return .stop
    }

    /// How the turn ended, for its queued instructions: the owner's own stop (a stop word, a cancellation that
    /// is not the time limit or the guided run's cap), cut short (a limit, a denial, an error, an incomplete
    /// planner run, the guide's own stop), or normal.
    var completion: TurnCompletion {
        if recorder.record.route == Route.stop.name { return .ownerStop }
        if control.cancelReason != nil {
            let byWatchdog = progress.withLock { progress in
                progress.limitReached && (progress.limit == "time" || progress.limit == Self.guidedLimitName)
            }
            return byWatchdog ? .cutShort : .ownerStop
        }
        if failure != nil || progress.withLock({ $0.incomplete }) != nil { return .cutShort }
        return .normal
    }

    /// The reply that ended the turn gains a line naming the instructions it will not run (written only). The
    /// reply is the last line shown when it ends with the turn's error (a limit said as the reply, an answer kept
    /// with its note), otherwise the error itself (a failure, a denial).
    private func nameNotDone(_ texts: [String]) {
        let shown = lastReply.flatMap { reply in failure.map(reply.hasSuffix) == true ? reply : nil }
        guard let base = shown ?? failure ?? lastReply else { return }
        speak(Messages.replyWithNote(base, Messages.notDone(texts)), voiced: false)
    }

    func markOnce(_ clock: TurnClock) {
        if recorder.record.marks[clock.rawValue] == nil { recorder.mark(clock) }
    }

    private func finalize() {
        watchdog.stop()
        dropSettling()
        dropTableAhead()
        guidanceCap?.stop()
        var goesOn = false
        if Messages.says(control.cancelReason, Messages.changedByOwner) {
            // The owner went on to something else: no error and no reply, the new request speaks for itself.
            startReplyLine()
        } else if let reason = control.cancelReason, failure == nil {
            // Every cancellation is a stop, not a failure: the time limit or the guided run's cap (said like the
            // other limits) or the owner (a stop word, a new command, Esc, taking over, talking over OnlySky),
            // written only.
            let byWatchdog = progress.withLock { progress in
                progress.limitReached && (progress.limit == "time" || progress.limit == Self.guidedLimitName)
            }
            goesOn = Messages.says(reason, Messages.suspendedByUser) && [Route.planner.name, Route.executor.name].contains(recorder.record.route)
                && session.goesOnAfterHands(control, goal: control.resumedGoal ?? utterance, bundleID: snapshot.bundleID)
            stopBeforeFinishing(reason, saying: goesOn ? Messages.pausedForHands : nil, voiced: byWatchdog)
        }
        // What was said for this turn meanwhile: the next turn after a normal ending; otherwise not run, and named
        // in the reply unless the owner stopped the turn.
        let notRun = session.settleInstructions(for: control, completion: completion)
        if !notRun.isEmpty { nameNotDone(notRun) }
        recorder.record.costUSD = max(0, deps.costMeter.totalUSD - costBaseline)
        if let warning = session.recordMonthlySpend() { speak(warning) }
        recorder.record.error = failure
        // Next to the clocks: a panel answered before the first action delays `marks.executed` by its wait.
        if confirmationWaitMs > 0 { recorder.record.marks[JournalDetails.confirmationWaitMark] = confirmationWaitMs }
        instructions = session.journalInstructions(for: control)
        rememberTurn()
        // A reply shown, or why the task ended before its end, and the owner did not stop the turn: follow-ups are heard for a while.
        if completion != .ownerStop, !offersToLook {
            if shownReply != nil || failure != nil {
                session.openConversationWindow()
            } else if !performedSteps.isEmpty, standing != .unsure {
                session.noteActed()
            }
        }
        if let journal = deps.journal as? any ReasonedJournalWriting {
            journal.append(recorder.record, details: journalDetails)
        } else {
            deps.journal.append(recorder.record)
        }
        session.tellOfUnwrittenJournal()
        session.finishTurn(control, record: recorder.record)
        if goesOn { session.waitForRestedHands(after: control) }
    }
}
