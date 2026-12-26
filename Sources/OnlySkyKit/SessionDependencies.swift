// OnlySkyKit — everything a session needs, as contract protocols or Core/Models values, so tests inject fakes.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech

public struct SessionDependencies: Sendable {
    public var ui: any UIReading
    public var actor: any UIActing
    public var settler: any ScreenSettling
    /// Not used by the turn yet: the vision planner takes its screenshots here.
    public var capturer: any ScreenCapturing
    public var transcriber: any SpeechTranscribing
    public var speaker: any SpeechSynthesizing
    public var audio: any AudioCapturing
    public var input: any InputMonitoring
    public var confirmer: any ConfirmationAsking
    /// The model executor. `nil` means there is no API key: routes that need a model end with a readable
    /// `failed`, while instant commands and label matches keep working.
    public var executor: (any ActionLineStreaming)?
    public var gate: SafetyGate
    public var journal: any JournalWriting
    /// Spend of every model call (the client reports into it); the per-run budget reads its delta.
    public var costMeter: CostMeter
    /// Every request of the clients that report into `costMeter`, in numbers, for the journal.
    public var requestLog = RequestLog()
    public var router: Router
    /// The vision planner and the background tasks (`PlannerEscalation`), also for `escalate` lines. `nil` →
    /// those routes end with `failed("serve il planner…")`.
    var escalation: (any SessionEscalationHandling)?
    /// What model routes say when there is no model: the key is missing (default), or it exists but could
    /// not be read (`LiveComposition` sets that).
    var modelUnavailableMessage: String {
        get { modelUnavailable() }
        set { modelUnavailable = { newValue } }
    }
    /// Asked each time: the owner may change the interface's language meanwhile.
    var modelUnavailable: @Sendable () -> String = { Messages.missingKey }
    /// What a model route says when its request found no key: the key is read lazily, at the first request,
    /// so «missing» (absent or blank) or «unreadable» is known only then (`LiveComposition` sets it). nil:
    /// `modelUnavailableMessage`.
    var keyUnavailableMessage: (@Sendable () -> String)?
    /// The monthly API spend cap in dollars: a one-time warning at 80%, and at 100% the
    /// model-backed routes are refused while instant commands and label matches keep working. Applies only
    /// with a ledger (`LiveComposition` sets the real one); the per-run caps stay in `RunLimits`.
    public var monthlyCapUSD: Double = MonthlySpend.defaultCapUSD
    /// Replies are also spoken (`SharedSettings.spokenReplies`). False (the default): every reply is only
    /// emitted as `.spoke(text)` for the app to write on screen; `speaker` is called only for a text the owner asked to hear
    /// (`Session+ReadAloud`), the microphone is never muted around a reply and there is no self-echo window, so stop words are heard at all times.
    public var spokenReplies = false
    /// Continuous listening reacts while the owner is still speaking (`SharedSettings.quickReaction`): live
    /// partial transcripts of the open sentence are shown when they look like a command, a stop word in one
    /// stops the running turn at once, and a complete instant command or a question closes its sentence early. The final
    /// transcript stays the only thing that runs. False: only finished sentences count, as before.
    public var quickReaction = true
    /// Where the month's spend is kept across sessions; nil (tests, custom compositions): no monthly cap.
    var monthlyLedger: MonthlyLedger?
    /// Opens the HTTPS connection to the API ahead of a request (`ClaudeClient.prewarm()`: a bare HEAD, no
    /// key, no user data). Set by `LiveComposition` when a key is present; nil: never pre-opened.
    var prewarm: (@Sendable () async -> Void)?
    /// macOS secure keyboard input (a password field, Terminal's Secure Keyboard Entry): while it is on the
    /// double Escape could not reach OnlySky, so an act-mode turn performs no input action.
    public var secureInput: SecureInputProbe = .system
    /// Always-on listening without a wake word (`Session.setContinuousListening`). nil: not available.
    /// `LiveComposition` builds a `VADContinuousListener` on the push-to-talk microphone; it never starts
    /// on its own.
    public var continuousListener: (any ContinuousListening)?
    /// Asks a small model whether a doubtful sentence heard by continuous listening was said to OnlySky.
    /// nil (no API key): nobody decides, and each path has its own default (`Session+ContinuousListening`).
    public var addresseeJudge: (any AddresseeJudging)?
    /// Answers in words what only asks for words (small talk, a general question): one small text-only request with
    /// no tools, so it can never act (`Session+Talk`). nil (no API key): such sentences go to the planner, as
    /// questions do.
    public var conversationResponder: (any ConversationResponding)?
    /// Draws the live board from what is being said (`Session+Board`): small text-only requests with no tools. nil (no API key): no
    /// board, and a request for one goes the usual way.
    public var boardDrafter: (any BoardDrafting)?
    /// Changes or sums up the text the owner has selected (`TurnRun+SelectedText`): one small text-only request with no tools. nil (no API key):
    /// such a request goes to the planner.
    public var textEditor: (any TextEditing)?
    /// Tells the owner's voice from the others in what the open microphone hears (`Session+Speaker`). nil (the command line,
    /// tests): nobody's voice is looked at and nothing changes. The app sets `LiveComposition.speakerIdentifier`; until the
    /// owner has it learn a voice, it changes nothing either.
    public var speakerIdentifier: (any SpeakerIdentifying)?
    /// The app's overlays (cursor, bar): cleared from the points about to be hit-tested before every live
    /// hit-test and every pointer action (`OverlayClearing`). nil (the CLI, tests): nothing to clear.
    public var overlays: (any OverlayClearing)?
    /// Told where the work is each time the screen is read (`WorkArea`), so that the app keeps its bar off it. Called on any thread.
    public var workArea: (@Sendable (WorkArea) -> Void)?
    /// Whose window is in front and where, for an app whose element table stays empty: what the capture guard checks
    /// then, so the planner can go on by screenshot. nil: such an app is refused.
    public var frontWindow: (any FrontWindowLocating)?
    /// The apps open now, for the text beside the planner's first screenshot: a window covered by another is not in the
    /// picture, and an app with none is nowhere. Names only, the excluded apps left out before anything is sent. nil: not told.
    public var openApps: (@Sendable () -> [OpenApp])?
    /// The name `open` finds the owner's web browser by, for a web search (nil: Safari). May read the disk: called off the
    /// main actor.
    public var defaultBrowser: (@Sendable () -> String?)?
    /// Every name an app goes by, for its bundle ID: the Mac may be in English and its owner say «scacchi». May read the disk. nil: only
    /// the name it shows.
    public var appNames: (@Sendable (String) -> [String])?
    /// The app of the Mac that is called exactly so, open or not. May read the disk. nil: not known.
    var installedApp: (@Sendable (String) -> OpenApp?)?
    /// What the Mac knows by itself, for the questions that need no model (`Session+MacAnswers`). nil (the command line, tests): they go the usual way.
    var macFacts: MacFacts?
    /// The app that was in front before the one of this bundle ID. nil: not known.
    var previousApp: (@Sendable (String) -> OpenApp?)?
    /// What was asked in that time, from the activity log (`EarlierRequests`). nil: nobody can tell.
    var earlierRequests: (@Sendable (DateInterval) -> [EarlierRequest])?
    /// What the owner wants remembered for good (`Session+Preferences`). nil (the command line): nothing is, and asking for it is a request like others.
    public var ownerPreferences: OwnerPreferences?
    /// OnlySky's own menu is open, so the owner may be writing there. With it a task that the owner's hands suspended goes on by itself
    /// once they rest (`Session+HandsPause`); nil (the command line, tests): it waits for «continua».
    public var ownMenuIsInUse: (@Sendable () -> Bool)?
    /// The reply on the bar goes on past what is shown there: only then is «continua a leggere» for the bar (`Session+Bar`). nil (the command
    /// line, tests): there is no bar.
    public var replyIsCut: (@Sendable () -> Bool)?
    /// The list of what can be said is on the screen (`Session+Help`). nil (the command line, tests): there is nowhere to show it.
    public var helpIsUp: (@Sendable () -> Bool)?
    /// Where the Mac's pointer is: moving it suspends nothing, but a hand that moves it is not at rest (`Session+HandsPause`). nil: not known.
    var pointerLocation: (@Sendable () -> CGPoint?)?
    /// The screen is looked at all the time while listening is on, before anybody speaks (`ScreenWatch`): in memory only. Needs
    /// `frontWindow`. `LiveComposition` turns it on.
    var watchesScreen = false
    /// An alert may outlast the turn that sets it (`Session+Alerts`): the session stays to watch for it. False (the command line, which ends
    /// with its turn): none is set.
    public var keepsAlerts = false
    /// What an app's windows say, wherever they are, for the alerts; nil: no alert waits for a text.
    var appWindows: (any AppWindowsReading)?
    /// What is in the Downloads folder, by name; nil when macOS has not let OnlySky into it.
    var downloads: (@Sendable () -> [String]?)?
    /// Whether macOS would ask the owner for that folder now: it asks once. nil: it never does.
    var downloadsAreUndecided: (@Sendable () -> Bool)?
    /// Makes it ask; returns once they have answered.
    var askForDownloads: (@Sendable () async -> Void)?
    /// An alert is said aloud as well as written, whatever the replies are. nil (tests): it is.
    public var speaksAlerts: (@Sendable () -> Bool)?
    /// The Mac's output is muted: what is said would not be heard. nil: taken to be on.
    var soundIsOff: (@Sendable () -> Bool)?
    /// Another program has the microphone, as in a call. nil: taken not to be so.
    var seemsInCall: (@Sendable () -> Bool)?
    /// A soft sound for an owner who may not be looking: the line of an alert has just come up. nil (the command line, tests): none.
    public var alertSound: (@Sendable () -> Void)?
    /// What rings for a timer or a wake-up call, again and again (`Session+Ring`). nil (the command line, tests): the soft sound does.
    public var alertRing: AlertRing?
    /// Seconds since anybody last touched the Mac, which a locked one tells in no other way. nil (tests): not known.
    var secondsSinceInput: (@Sendable () -> Double)?
    /// Whether something is so on a screenshot, for the alerts that nothing cheaper can tell. nil (no API key): there are none of those.
    var screenJudge: (any ScreenJudging)?
    /// Whether the display is on; nil: taken to be.
    var screenIsOn: (@Sendable () -> Bool)?
    /// Whether the Mac is locked, when it takes no orders by voice but a stop; nil: taken not to be.
    var screenIsLocked: (@Sendable () -> Bool)?
    /// Each stream says when another app is in front, or the screen has come back or gone: the display, the lock, another desktop. nil
    /// (tests, custom compositions): nothing says so.
    var screenMayHaveChanged: (@Sendable () -> AsyncStream<Void>)?
    /// The Mac is closed and has no display of its own to light. nil: taken to be open.
    var lidIsClosed: (@Sendable () -> Bool)?
    /// Says to macOS that somebody is at the Mac, which a voice alone does not (`DisplayPower.ownerIsHere`). nil (tests): nobody does.
    var ownerIsHere: (@Sendable () -> Void)?
    /// Keeps the display from going off for idleness until what it returns is called (`DisplayPower.keepOn`): while a turn runs or a
    /// question waits for a click, never otherwise.
    var keepDisplayOn: (@Sendable () -> @Sendable () -> Void)?
    /// Each stream says when the microphone may be back: the Mac woke or was unlocked, another input device. nil (tests, custom
    /// compositions): it is only tried now and then.
    var microphoneMayBeBack: (@Sendable () -> AsyncStream<Void>)?
    /// The owner's folders a background task may work in (`TurnRun+FolderWork`). nil (tests): every task has only the empty one made for it.
    var folders: OwnerFolders?
    /// Planner turns start with the current screen (frame and the element table as text, `PlannerObservation`),
    /// so a question about the screen is answered in one request. Captured under the same rules as every
    /// planner screenshot; never after the API rejected one in this session. Tests that count captures turn it off.
    var plannerObservations = true

    init(
        ui: any UIReading,
        actor: any UIActing,
        settler: any ScreenSettling,
        capturer: any ScreenCapturing,
        transcriber: any SpeechTranscribing,
        speaker: any SpeechSynthesizing,
        audio: any AudioCapturing,
        input: any InputMonitoring,
        confirmer: any ConfirmationAsking,
        executor: (any ActionLineStreaming)?,
        gate: SafetyGate = SafetyGate(),
        journal: any JournalWriting,
        costMeter: CostMeter = CostMeter(),
        router: Router = Router(),
        escalation: (any SessionEscalationHandling)? = nil
    ) {
        self.ui = ui
        self.actor = actor
        self.settler = settler
        self.capturer = capturer
        self.transcriber = transcriber
        self.speaker = speaker
        self.audio = audio
        self.input = input
        self.confirmer = confirmer
        self.executor = executor
        self.gate = gate
        self.journal = journal
        self.costMeter = costMeter
        self.router = router
        self.escalation = escalation
    }
}

/// What the session hands to the escalation handler.
public struct EscalationRequest: Sendable {
    public let utterance: String
    /// `.planner`, `.background(task)`, or `.executor` when the executor answered `escalate`.
    public let route: Route
    /// The element table of the turn; nil when it could not be read.
    public let snapshot: UISnapshot?

    public init(utterance: String, route: Route, snapshot: UISnapshot?) {
        self.utterance = utterance
        self.route = route
        self.snapshot = snapshot
    }
}

/// Timeouts and the clock of a session. Tests replace `sleep` and `now` to stay fast and deterministic.
struct SessionTiming: Sendable {
    /// Elements per snapshot.
    var maxElements = 150
    /// `waitForSettle` after every successful action.
    var settleTimeoutMs = 1_500
    /// The same after an action a key follows at once (`SettlePace.brief`).
    var briefSettleMs = 250
    /// `wait` lines are capped here.
    var maxWaitMs = 5_000
    /// After an approved confirmation, how long to wait for the target app to be frontmost again.
    var refocusTimeoutMs = 600
    var refocusPollMs = 50
    /// After ⌘T a web search looks this long for the focus in the new tab, every `refocusPollMs` (`SearchFocus`).
    var searchFocusTimeoutMs = 1_500
    /// Snapshot reads while waiting for the app after an approval (the last one is the context read the
    /// re-check runs on). Platform keeps the Accessibility elements of its last
    /// `SystemActor.retainedSnapshotCount` snapshots and answers `.staleTarget` for an older one: the
    /// approved table plus at most this many reads keeps the approved row resolvable when the action runs.
    /// No other read happens in between: the re-read after a slow `.allow` (TurnRun+Act) is never on the
    /// confirmation path, and the action after it runs on that re-read itself.
    var refocusMaxReads = SystemActor.retainedSnapshotCount - 1
    /// The connection is pre-opened at most once in this many milliseconds (on talk-down, or while OnlySky is spoken to).
    var prewarmIntervalMs = 30_000
    /// After an approved confirmation, real input this soon is the approval itself (the click), not the
    /// user taking over. The grace also ends when the approved action's `perform` returns.
    var activityGraceMs = 750
    /// After ANY answer to a confirmation (approved, denied, Esc, timed out), real input this soon is the
    /// answering gesture (key up, modifiers released), never the user taking over. Unlike `activityGraceMs`
    /// it is not ended when the action returns: a denial ends the action at once, before Esc is up.
    var answerGraceMs = 400
    /// The table and screenshot made ready while the addressee judge thinks (`PreparedScreen`) are used up to this age.
    var preparedScreenMaxAgeMs = 1_500
    /// The same when the planner was asked ahead about that very screen: its answer is on the way, and the first action is compared with
    /// what is there then.
    var askedScreenMaxAgeMs = 4_000
    /// At most this many planner requests a minute are sent before their sentence is a turn.
    var aheadRequestsPerMinute = 10
    /// `ScreenWatch`: how often it checks what is in front while a turn runs and for a while after the owner's last click or key, and how
    /// old a look gets before the next: while somebody speaks, and otherwise, doubled up to the maximum while nothing changes.
    var screenWatchPollMs = 250
    var screenWatchHandsMs = 2_000
    var screenWatchSpeakingMs = 700
    var screenWatchIdleMs = 2_000
    var screenWatchIdleMaxMs = 8_000
    /// The same maximum once nobody has spoken or touched the Mac for this long.
    var screenWatchAloneMaxMs = 60_000
    var screenWatchAloneAfterMs = 60_000
    /// After a sentence that was not for OnlySky, people are taken to be talking to each other for this long
    /// (`Session+PeopleTalking`).
    var peopleTalkingMs = 45_000
    /// How long after a sentence's text the answer on whose voice it was still counts; then it is «not sure» (`SentenceSpeaker`).
    var speakerWaitMs = 80
    /// The same, counted from the end of the sentence: what a transcription and those 80 ms took, for a text that needed none.
    var speakerSinceHeardMs = 250
    /// Only the owner may command: a sentence that only leans to the owner goes on this soon after one that was surely theirs.
    var ownerHeardMs = 20_000
    /// How often the prints of other voices are looked at to drop the ones about to be a minute old, in real time (it compares
    /// session-clock times).
    var voicePrunePollMs = 1_000
    /// After real input during a `wait`, the next action on the Mac needs this long without any, and waits for it at most
    /// `handsQuietTimeoutMs`; then the turn ends as for input during an action (`OwnerHands`).
    var handsQuietMs = 1_000
    var handsQuietTimeoutMs = 10_000
    /// The first utterance submitted this soon after a turn was interrupted (user input, barge-in, cancel,
    /// double Escape) still counts as "while running": "annulla" then stops instead of undoing. Turns that
    /// complete normally, and `.stop` turns, open no window.
    var recentRunWindowMs = 2_000
    /// An app in front with an empty element table (still starting, or its elements just asked for) is read again this
    /// often, for at most this long, before the planner goes on without a table (`TurnRun.readTableForPlanner`).
    var emptyTableTimeoutMs = 6_000
    /// The same for an app with no window on screen that this turn did not open: nothing is coming.
    var noWindowTimeoutMs = 500
    var emptyTablePollMs = 250
    /// OnlySky's own window in front of a running task: looked at again this often until another app is in front, for at most
    /// this long; then the turn ends (`TurnRun.waitForAnotherApp`).
    var ownWindowTimeoutMs = 20_000
    var ownWindowPollMs = 250
    /// How often the turn watchdog compares `now()` with the run's deadline (`TurnWatchdog`). It sleeps in
    /// real time, not through `sleep`, so a test clock moved by the test is what decides.
    var watchdogPollMs = 250
    /// Kit's own bound on a confirmation: unanswered this long (by `now()`, polled every `watchdogPollMs`
    /// in real time) it counts as denied, whatever the confirmer does. The app's panel has its own 30 s;
    /// the command-line prompt has none.
    var confirmationTimeoutMs = 120_000
    /// The oldest a table may be when the gate judges an action on it: older (or of unknown age, like the
    /// one read ahead at talk-down) is read again first, so the gate sees the element the input will reach.
    var gateSnapshotMaxAgeMs = 300
    /// Continuous listening: how long to wait before each try to take the microphone back after its capture ended on its own.
    var listeningRetryMs = [300, 700, 1_500, 3_000, 5_000, 10_000]
    /// Then, for as long as the owner wants to be heard, a try this often.
    var listeningSlowRetryMs = 30_000
    /// Continuous listening: the words of a sentence are waited for as long as its audio lasts plus this, then given up.
    var recognitionSlackMs = 6_000
    /// How long a sentence waits for the recogniser to restart (its model comes from disk).
    var recogniserRestartMs = 8_000
    /// Continuous listening: the microphone stays muted this long after OnlySky stops speaking.
    var listeningUnmuteDelayMs = 300
    /// A transcript matching what OnlySky said this recently is its own voice, not a command.
    var selfEchoWindowMs = 5_000
    /// A sentence is the answer to OnlySky's question if the turn that asked ended this recently.
    var openMicAnswerWindowMs = 60_000
    /// At most this many addressee-judge calls per rolling minute; beyond, doubtful sentences are ignored.
    var addresseeJudgeCallsPerMinute = 20
    /// Of those, at most this many for sentences that are not likely orders, or while a task runs count only because OnlySky has just
    /// replied (the conversation window): voices in the room never leave the owner's own requests without a judge.
    var doubtfulJudgeCallsPerMinute = 12
    /// A sentence being spoken to OnlySky holds the running task before its next action at most this long after its
    /// last partial (`SpeechHold`).
    var speechHoldMs = 2_500
    /// A task that the owner's hands suspended goes on by itself after this long without any input (`Session+HandsPause`): within
    /// `handsQuietTimeoutMs`, or not at all.
    var handsResumeMs = 1_500
    /// How often it looks whether the owner is still speaking, or in OnlySky's menu.
    var handsPausePollMs = 250
    /// Sentences waiting to be transcribed; beyond this the oldest is dropped.
    var openMicBacklog = 3
    /// After OnlySky shows a reply, the open microphone hears follow-ups without a command verb («perché?», «e
    /// quello sotto?») for this long (`OpenMicContext.inConversation`). Ended early by listening off, the kill
    /// switch and `stop()`; a settings change rebuilds the session, so it ends too.
    var conversationWindowMs = 45_000
    /// «Ancora» does the last step again for this long after it (`Session+Repeat`).
    var repeatWindowMs = 20_000
    /// Before every live hit-test (the judging one and the action's own) the app clears its overlays from the
    /// points (`SessionDependencies.overlays`); Kit waits at most this long, in real time, then goes on
    /// (Platform still refuses a click that lands on OnlySky's own window).
    var overlayClearTimeoutMs = 150
    /// The live board: from the start of a request to the start of the next, at least this long.
    var boardIntervalMs = 1_000
    /// The live board stops listening after this long without a change, looked at this often (real time).
    var boardIdleMs = 600_000
    var boardPollMs = 2_000
    /// A text read aloud (`Session+ReadAloud`): between two passages it listens this long, and at most `readingPauseMaxMs` for what has begun.
    var readingPauseMs = 700
    var readingPauseMaxMs = 15_000
    var readingPausePollMs = 50
    /// A dictation ends after this long without a word. Every `dictationPollMs` (real time) it is looked at whether it still can go on.
    var dictationIdleMs = 120_000
    var dictationPollMs = 300
    /// What stands before the cursor is read again, this many times this far apart, when it is not what is about to be taken away.
    var dictationReads = 5
    var dictationReadMs = 60
    /// The waits before the screen is read again, when a read fails.
    var dictationRetryMs = [200, 500, 1_000]
    /// Its sentences waiting to be transcribed.
    var dictationBacklog = 40
    /// Guide mode («Guida», `TurnRun+Guidance`): a wait for the owner's step with no click or key for this long
    /// ends `.timedOut` (the planner then says where it stopped; two in a row end the run).
    var guidanceWaitTimeoutMs = 45_000
    /// Guide mode: after the owner's last click or key, this long with no other one means the step is done.
    var guidanceQuietMs = 800
    /// Guide mode: however much the owner keeps clicking or typing, the step counts as done this long after
    /// their first click or key (typing a long text, scrolling a long page).
    var guidanceActingMaxMs = 15_000
    /// Guide mode: after the owner's step, the screen gets at most this long to settle before the next look.
    var guidanceSettleTimeoutMs = 2_000
    /// Guide mode: the hard cap of a whole guided run, waits included (the turn's own time limit leaves the
    /// waits out); reaching it ends the run with a written reply and the «continua» hint.
    var guidanceRunMaxMs = 600_000
    /// Guide mode: how often the wait looks at the owner's activity, in real time (it compares session-clock
    /// times, so tests decide by moving the clock).
    var guidancePollMs = 100
    /// Marks drawn over the apps go after this long, a card after this long without a change (`Session+Drawings`).
    var drawnMarksMaxMs = 300_000
    var drawnCardMaxMs = 1_800_000
    /// While something is drawn: how often the window in front is looked at, in real time (as `guidancePollMs`).
    var drawingsPollMs = 500
    /// Standing alerts (`Session+AlertWatch`): a round of looks this often, in real time, doubled up to the maximum while nothing changes; and
    /// how often it is tried again to carry out what has happened.
    var alertPollMs = 1_500
    var alertPollMaxMs = 6_000
    var alertDuePollMs = 250
    /// The longest rest when there is nothing to look at but the hour: the Mac's clock may be set to another.
    var alertRestMs = 60_000
    /// The line of one that has gone off is written again this often while nobody is there: less than the least time a line stays on the bar.
    var alertLineMs = 3_000
    /// With written replies an alert is not read aloud for this long after somebody else was heard: the line may hold a name or a message.
    var overheardMs = 20_000
    /// While a timer rings (`Session+Ring`), how often it is seen, in real time, whether it is to sound again or the owner is there.
    var ringPollMs = 200
    /// By the session clock: how long an alert waits for what may never happen, and how long what is to be done then may wait for its turn.
    var alertMaxAgeMs = 14_400_000
    var alertDueMaxMs = 600_000
    /// How long one for a download waits for one to begin.
    var alertNoDownloadMs = 1_800_000
    /// The looks at the screen that a model is asked about: no more often than this, further and further apart, and so many for one alert.
    var alertLookMinMs = 20_000
    var alertMaxLooks = 48
    /// The numbers over the controls (`Session+Numbers`): they go after this long without a word.
    var numbersMaxMs = 20_000
    /// «Tieni i numeri»: this long.
    var numbersKeptMaxMs = 120_000
    /// How often the window in front is looked at while they are up, in real time, and how often its controls are read again.
    var numbersPollMs = 250
    var numbersLookMs = 1_000
    /// Elements per read of theirs: no model sees them.
    var numbersMaxElements = 400
    /// A number said this soon after they were drawn again was read off the ones before.
    var numbersReadingMs = 400
    /// The list of what can be said (`Session+Help`) waits this long, in real time, to know what the window in front holds.
    var helpReadMaxMs = 400
    var sleep: @Sendable (Int) async -> Void = { milliseconds in
        try? await Task.sleep(for: .milliseconds(max(0, milliseconds)))
    }
    /// The wait of what goes on for as long as nothing happens (the looks at the screen, the alerts), in real time: the session clock decides
    /// what is due. `AtRestTests` counts how often it ends.
    var rest: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0, tolerance: min($0 / 10, .milliseconds(500))) }
    var now: @Sendable () -> Date = { Date() }
    /// The seconds the Mac has slept so far: a task's time limit does not count them.
    var asleep: @Sendable () -> TimeInterval = TurnWatchdog.secondsAsleep

    static let live = SessionTiming()
}
