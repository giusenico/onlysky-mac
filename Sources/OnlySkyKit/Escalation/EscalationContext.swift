// OnlySkyKit — what the session hands to what takes over a turn (`SessionEscalationHandling`: the vision
// planner and background tasks). Every action still runs through the turn's own pipeline (limits → target → gate → confirmation → actor); the handler also gets the result's
// kind (performed, denied, stopped), the turn's events, the limits between screenshots and the session's
// background tasks.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

/// How one action handed over by the escalation handler ended.
enum EscalationStep: Equatable, Sendable {
    /// Allowed by the gate (and confirmed when needed) and run by the actor; carries its outcome.
    case performed(ActionOutcome)
    /// The gate denied it, or the user did not confirm it. Already shown; the plan may go on another way.
    case denied(String)
    /// Not performed: the owner spoke before it and their words are for this turn (`TurnRun.heldForWords`).
    case ownerSpoke
    /// The turn is over: a limit, a cancellation (double Escape, `cancel()`, `stop()`, the user's own
    /// input), a failed action or a screen that cannot be read. Already reported to the user.
    case stopped(String)
}

/// What the turn says before a screenshot.
enum CapturePreparation: Sendable {
    /// Within the limits; carries the element table just read (the frontmost app as it is now) and, when that is still
    /// empty after the wait for it, what the window server says of its app.
    case ready(UISnapshot, front: WindowInFront)
    /// The turn stopped (a limit, a cancellation, a table that could not be read); already reported.
    case stopped(String)
}

/// One turn's escalation, as the session offers it. Every closure is inert once the handler returned.
struct EscalationContext: Sendable {
    var mode: ExecutionMode
    /// The session's step limit: the planner's own is the same.
    /// Why the element table could not be read (a readable message), nil when it was read.
    var screenUnavailable: String?
    /// Apps never captured nor driven: the safety policy's excluded set plus OnlySky itself.
    var excludedBundleIDs: Set<String>
    /// What to say when there is no planner (no key, or a key that cannot be read).
    var modelUnavailable: String
    /// Why model requests are refused right now (the monthly cap is reached, or its ledger cannot be read),
    /// or nil. Asked when the planner is about to start.
    var monthlyRefusal: @Sendable () -> String?
    /// The planner's first response has arrived: marks the turn's first-token clock (once).
    var responded: @Sendable () async -> Void
    /// Before every planner request: nil to go on, or why it may not go out (the turn is already ended
    /// with that reason).
    var mayRequest: @Sendable () async -> String? = { nil }
    /// Claude cannot be reached and the planner's request waits to go out again, or it answers again (`PlannerHost.modelIsAway`).
    var modelIsAway: @Sendable (Bool) async -> Void = { _ in }
    /// Act mode with secure keyboard input on: ends the turn with the secure-input line and returns true.
    var refuseForSecureInput: @Sendable () async -> Bool = { false }
    /// The session's note on its recent turns (`TurnMemory`), for the planner's `context:`; nil with none.
    var memoryNote: String? = nil
    /// The owner's lasting preferences, as they were when the turn started (`OwnerPreferences`).
    var preferences: [String] = []
    /// What the turn has already done on the Mac for this same request, before the planner took it over (the executor's
    /// plan, a web search: `ActionSummary` lines, `TurnRun.handOverNote`); nil when nothing.
    var alreadyDone: String? = nil
    /// The planner ended the turn with this question (already scrubbed): the next utterance is its answer.
    var asked: @Sendable (String) async -> Void = { _ in }
    /// The session's screen capturer (the planner's screenshots).
    var capturer: any ScreenCapturing
    /// Runs one action through the turn's pipeline; the second is what is planned right after it.
    var perform: @Sendable (Action, UpcomingAction) async -> EscalationStep
    /// The model is writing an action: the table it is judged on is read meanwhile (`TurnRun.readTableAhead`).
    var actionComing: @Sendable () async -> Void = {}
    /// Before a screenshot, and before the planner starts on an empty table: checks the time and spend limits (without
    /// counting a step), then reads a fresh element table, so the caller can see which app is in front right now; an
    /// empty one is waited for (`TurnRun.readTableForPlanner`). A limit exceeded or a table that cannot be read stops
    /// the turn.
    var prepareCapture: @Sendable () async -> CapturePreparation
    /// `prepareCapture` for what shows the model no screen (`read_text`): what it knows of the screen stays what its last
    /// screenshot said.
    var prepareReading: @Sendable () async -> CapturePreparation = { .stopped("") }
    /// All the text of the window in front, if its app is still the one just judged; nil: none to give.
    var readText: @Sendable (_ bundleID: String) async -> WindowText? = { _ in nil }
    /// The screen made ready before the turn (`PreparedScreen`), once, instead of a first `prepareCapture` and capture; nil
    /// when there is none that is still good.
    var preparedScreen: @Sendable () async -> PreparedObservation? = { nil }
    /// The names of the apps open now, the excluded ones left out: the screenshot shows only what is not covered.
    var openApps: @Sendable () -> [String] = { [] }
    /// Ends the turn with a visible `failed`; later actions are refused.
    var endTurn: @Sendable (String) async -> Void
    var isCancelled: @Sendable () -> Bool
    /// `spoke` plus the voice, without waiting for it.
    var speak: @Sendable (String) async -> Void
    /// A visible `failed`; the first one is the turn's error in the journal.
    var fail: @Sendable (String) async -> Void
    var skip: @Sendable (String) async -> Void
    /// What a background task needs before it starts: room for it, and the owner's click for the folders of theirs it names, with a task for
    /// each. None: nothing starts, and they were told why (`TurnRun.prepareBackground`).
    var prepareBackground: @Sendable (_ task: String) async -> [BackgroundWork]
    /// Starts `work` with `start` (called only if there is room for it and the turn is not cancelled). On `.started` the state is
    /// `.background` and `announcement`, if any, has been spoken.
    var launchBackground: @Sendable (
        _ work: BackgroundWork, _ announcement: String?, _ start: @escaping @Sendable () -> AsyncStream<BackgroundTaskUpdate>
    ) async -> BackgroundLaunch
    /// The planner's `request_confirmation`: the approval panel with the model's summary and, given a target
    /// (screen points), the control found there, to which the approval is bound (`TurnRun.confirmForPlanner`).
    var confirm: @Sendable (_ summary: String, _ target: CGPoint?) async -> PlannerConfirmation = { _, _ in .denied }
    /// The planner no longer counts on an approval no action used (`PlannerHost.dropApproval`): neither does the turn.
    var dropApproval: @Sendable () async -> Void = {}
    /// A model response starts streaming: the live reply line is cleared.
    var replyStarted: @Sendable () async -> Void = {}
    /// A piece of the model's text: written live (`.replyPartial`).
    var replyDelta: @Sendable (String) async -> Void = { _ in }
    /// How the planner run ended, for the journal's `ended`.
    var noteEnding: @Sendable (PlannerEnding) async -> Void = { _ in }
    /// The planner stopped before finishing: `reply` is the turn's reply (`.spoke`, never `.failed`); `error`,
    /// if any, becomes the turn's error in the journal; `resumeNote`, if any, makes «continua» pick the task
    /// up again, the session's note saying it with these words.
    var endEarly: @Sendable (_ reply: String, _ error: String?, _ resumeNote: String?) async -> Void = { _, _, _ in }
    /// The actions the turn performed on the Mac so far.
    var performedCount: @Sendable () -> Int = { 0 }
    /// The planner's reply to the owner (`.spoke`): the turn's answer, kept in the session's memory.
    var answer: @Sendable (String) async -> Void = { _ in }
    /// The planner's reply when the turn had already stopped right after it (`PlannerReport.stopAfterReply`): the
    /// reply is still the turn's answer, `note` (why it stopped) a second line under it.
    var answerWithNote: @Sendable (_ reply: String, _ note: String) async -> Void = { _, _ in }
    /// Words the planner took but no model response answered (`PlannerReport.undeliveredInstructions`): pending
    /// again, so the turn's ending decides what becomes of them.
    var returnInstructions: @Sendable ([String]) async -> Void = { _ in }
    /// The run only answered (replied, no action): journaled as `pureAnswer`.
    var notePureAnswer: @Sendable () async -> Void = {}
    /// The owner's instructions spoken since the last call, each once (`PlannerHost.pendingInstructions()`). Never
    /// waits for an action or a `wait` in progress.
    var pendingInstructions: @Sendable () async -> [String] = { [] }
    /// Returns when `pendingInstructions` would give something, or when the calling task is cancelled.
    var waitForInstruction: @Sendable () async -> Void = {}
    /// The planner's `tell_user`, or a reply it gave before more words came: written at once beside the running task
    /// (`.aside`), and remembered with the turn's reply.
    var tell: @Sendable (String) async -> Void = { _ in }
    /// The run may start with the current screen (`PlannerObservation`).
    var observationsAllowed = false
    /// The API rejected the screen sent with the first request (its error text): none is sent again in this
    /// session, and the text is journaled once.
    var observationRejected: @Sendable (String) async -> Void = { _ in }
    /// Guide mode: the planner is about to run in `PlannerMode.guide` (the guided run's cap starts, and the owner's
    /// clicks and keys become the steps it waits for instead of a takeover).
    var guidanceStarted: @Sendable () async -> Void = {}
    /// `point_at`: the mark at `point` (global screen points) with `note` (model text).
    var pointAt: @Sendable (_ point: CGPoint, _ note: String) async -> Void = { _, _ in }
    /// `wait_for_user`: the owner's step (`TurnRun.waitForOwnerStep`).
    var waitForOwner: @Sendable () async -> GuidanceWait = { .timedOut }
    /// The run showed or taught something: in act mode too, its own stop is then no error.
    var hasGuided: @Sendable () async -> Bool = { false }
    /// `draw_on_screen` (`Session.draw`).
    var draw: @Sendable (ScreenDrawingChange) async -> ScreenDrawingAnswer = { _ in .unavailable }
    /// `set_alert` (`TurnRun.setAlert`).
    var setAlert: @Sendable (PlannerAlert) async -> PlannerAlertAnswer = { _ in .refused(.unavailable) }
}

/// What takes over a turn: the vision planner and the background tasks, on `EscalationContext`.
protocol SessionEscalationHandling: Sendable {
    /// Whether there is a planner a turn already running can go on with.
    var canPlan: Bool { get }
    func run(_ request: EscalationRequest, in context: EscalationContext) async
    /// The long edge of the screenshot a run would start with, were `table` on screen; nil when it would not start, or may
    /// not capture (`CaptureGuard`).
    func firstCaptureEdge(for table: UISnapshot, excluding excluded: Set<String>) -> Int?
    /// Sends the first request of the run that `question` would start, before there is a turn (`PreparedScreen`); nil: it does not.
    func askAhead(_ question: AheadQuestion) -> PlannerAhead?
}

extension SessionEscalationHandling {
    func firstCaptureEdge(for table: UISnapshot, excluding excluded: Set<String>) -> Int? { nil }
    func askAhead(_ question: AheadQuestion) -> PlannerAhead? { nil }
}

/// What a planner run starts with, as `PlannerEscalation` gives it to the planner.
struct AheadQuestion: Sendable {
    let goal: String
    let mode: ExecutionMode
    let memoryNote: String?
    let alreadyDone: String?
    let observation: PlannerObservation
    var preferences: [String] = []
}

/// The vision planner as Kit uses it (`ComputerUsePlanner`; a fake in tests).
protocol VisionPlanning: Sendable {
    /// The same planner, told the owner's lasting preferences.
    func told(_ preferences: [String]) -> any VisionPlanning
    /// `context`: the session's note on its recent turns (`TurnMemory`), or nil. `observation`: the screen as
    /// the run starts (sent with the first request), or nil. `alreadyDone`: `EscalationContext.alreadyDone`.
    /// `mode`: `.act` in act mode, `.guide` in dry-run (it looks and points, the owner does each step). The outcome
    /// with which way the run ended, the model's last text and the run's counts.
    func runReport(
        goal: String, host: any PlannerHost, startEscalated: Bool, context: String?, alreadyDone: String?,
        observation: PlannerObservation?, mode: PlannerMode
    ) async -> PlannerReport
    /// Sends the first request of such a run now; its `observation.ahead` then has it.
    func askAhead(
        goal: String, startEscalated: Bool, context: String?, alreadyDone: String?, observation: PlannerObservation, mode: PlannerMode
    ) -> PlannerAhead?
}

extension VisionPlanning {
    func told(_ preferences: [String]) -> any VisionPlanning { self }
    func askAhead(
        goal: String, startEscalated: Bool, context: String?, alreadyDone: String?, observation: PlannerObservation, mode: PlannerMode
    ) -> PlannerAhead? { nil }
}

extension ComputerUsePlanner: VisionPlanning {
    func told(_ preferences: [String]) -> any VisionPlanning { knowing(preferences: preferences) }
}

/// The background runner as Kit uses it (`ClaudeCodeRunner`).
protocol BackgroundTaskRunning: Sendable {
    func run(task: String) -> AsyncStream<BackgroundTaskUpdate>
    /// It only looks at `folder`, and not at the `exceptions` there: its last update has the plan the Mac carries out.
    func run(task: String, in folder: URL, leaving exceptions: FolderExceptions) -> AsyncStream<BackgroundTaskUpdate>
}

extension ClaudeCodeRunner: BackgroundTaskRunning {}
