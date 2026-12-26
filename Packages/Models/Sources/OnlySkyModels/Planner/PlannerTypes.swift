// OnlySkyModels — public types of the vision planner (levels 5–6).
import Foundation
import OnlySkyContract

/// What the host did with one action the planner asked for.
public enum PlannerActionResult: Equatable, Sendable {
    /// The action went through the gate and ran (or was simulated in dry-run).
    case performed(ActionOutcome)
    /// The user or a policy declined it. The text says why; it is shown to the model.
    case denied(String)
    /// Not performed: the owner spoke before it, and their words are for this run (`pendingInstructions()` has them).
    /// Neither a failure nor a refusal: nothing is counted, the calls after it are not run, and an approval given for
    /// it no longer holds (the model is told; the host must have forgotten it too). Never the answer to a `wait`.
    case ownerSpoke
    /// A limit was hit (time, spend) or the run was cancelled: the run ends now.
    case stopped(String)
}

/// What comes right after an action, as far as the planner knows when it hands that action over.
public enum UpcomingAction: Equatable, Sendable {
    /// Nothing follows, or something other than an action does: a screenshot, a zoom, a confirmation, a question, a
    /// call that will be refused.
    case nothing
    /// The action right after this one: the next call's, the next repeat of a key, the scroll after its pointer move.
    case action(Action)
    /// As `.action`, and both belong to one `type` of several lines (a line and its Return, a Return and the next line).
    case sameText(Action)
    /// The response is still being written and its next call is not complete yet: nobody knows.
    case unknown
}

/// What the planner does with the Mac.
public enum PlannerMode: String, Equatable, Sendable {
    /// The planner operates the Mac through the host (the default). Asked to show or teach, it points and waits for the
    /// owner as in `guide`, in the same run.
    case act
    /// Guidance: the planner only looks, draws and points (`PlannerHost.point(at:note:)`) and explains each step;
    /// the owner does it, and the planner waits (`PlannerHost.waitForUser()`). The toolset offers only
    /// screenshot, zoom and wait, `open_app` and `request_confirmation` are not offered, and the batch
    /// refuses any other call without asking the host: `perform` and `confirm` are never called.
    case guide
}

/// How waiting for the owner to do a guided step ended (`PlannerHost.waitForUser()`).
public enum GuidanceWait: Equatable, Sendable {
    /// The owner did something and the screen has settled: the planner takes a fresh screenshot.
    case acted
    /// Nothing happened in time: the model is told to end with a short reply saying where it stopped.
    case timedOut
    /// The run must end now (cancelled, or a limit was hit while waiting).
    case stopped
}

/// The user's answer to `request_confirmation`.
public enum PlannerConfirmation: Equatable, Sendable {
    /// The user approved the action the summary describes.
    case approved
    /// The user said no.
    case denied
    /// No answer in time.
    case timedOut
    /// The run must end now (cancelled, or a limit was hit while asking).
    case stopped
}

/// The side of the planner that touches the Mac. Kit implements it: capture at long edge 1280,
/// and every action through the gate, the limits, dry-run and the executor.
public protocol PlannerHost: Sendable {
    func captureFrame() async throws -> CapturedFrame
    func perform(_ action: Action) async -> PlannerActionResult
    /// `perform(_:)` with what comes right after it in the same response when this one succeeds, so that the host can
    /// tell a run of keys from a last one; the planner calls this one. It is only what is planned, not a promise: a
    /// failure, the owner's words, cancellation or a response that ends badly may still come first, and `captureFrame()`,
    /// or nothing at all, then follows this action directly. `next` is judged when its own turn comes, never here. After
    /// `.unknown` the next action comes when the model has written it, or `captureFrame()` when the response ends there.
    /// The default forwards to `perform(_:)`.
    /// Called while the response is still being written: `replyDelta(_:)` may be called meanwhile.
    func perform(_ action: Action, next: UpcomingAction) async -> PlannerActionResult
    /// The model is writing a call that acts on the screen: get ready what its judgement needs. It comes in a moment, or never (the
    /// response breaks off, the owner speaks), and calls before it may still be running. Return at once: the response is read on
    /// only then. The default does nothing.
    func actionComing() async
    /// Asked before every model request of the run (the first, and the fresh one after escalation,
    /// included). nil: go on. A string: the run ends with `.stopped(thatString)` and the request is not
    /// sent (for example the per-turn spend cap, which a run of turns with no host call would otherwise
    /// never meet).
    func mayRequest() async -> String?
    /// true: a request came to nothing (Claude is busy, or the network is gone) and goes out again after a wait, unless the
    /// run is cancelled meanwhile; said once for all the tries in a row. false: Claude answers again.
    func modelIsAway(_ isAway: Bool) async
    /// The model asks the user to approve the next action (`request_confirmation`). `summary` is one
    /// sentence written by the model (it may echo screen content): one line, control and format
    /// characters removed, 1–200 characters. Show it to the user and return the answer.
    func confirm(summary: String) async -> PlannerConfirmation
    /// `confirm(summary:)` with the control the model says its next action will use: `target` is the point
    /// the model gave (`request_confirmation`'s `coordinate`), in global screen points, mapped from the latest screenshot it has seen and inside it; nil when it gave
    /// none (a key press or typing). Show the control found there next to the summary, and let the approval
    /// cover only the next action on that same control. The planner calls this one; the default forwards
    /// to `confirm(summary:)`, dropping the target.
    func confirm(summary: String, target: CGPoint?) async -> PlannerConfirmation
    /// An approval no action has used yet no longer counts: the run goes on in a fresh conversation, which knows
    /// nothing of it (escalation). Forget it: the model asks again before that action.
    func dropApproval() async
    /// A model response is about to stream: text from `replyDelta` after this call belongs to it (the
    /// text of a response that goes on to call tools is narration; the last response's text is the reply).
    /// Text shown since the previous call may belong to a response the owner's words then dropped: clear what
    /// was not a finished reply.
    func replyStarted() async
    /// A piece of the model's text as it streams, for writing it on screen live. Model text (it may echo
    /// screen content): control and format characters replaced by spaces, at most the planner's
    /// `maxReplyLength` characters per response in all. Shown as plain text, never interpreted. The calls of the
    /// response run while the rest of it is being written: this may be called while `perform`, a capture, a confirmation or
    /// `waitForUser` is still going on. The response is read on only once it returns.
    func replyDelta(_ text: String) async
    /// The owner's words heard since the last call, oldest first, while the run goes on (they amend or
    /// redirect the task). Asked after `mayRequest` before every model request, and once
    /// more when the model has replied and the turn would end (one more round then runs with them, within
    /// the idle limit). Return each utterance once: what is returned is taken. Pass only words
    /// addressed to OnlySky (the addressee judge's job); they are trusted like the goal, but never count
    /// as a confirmation. Returning words voids an approval no action has used yet (the model is told so; the
    /// host must forget it too): it is never carried over to what comes after them.
    /// Also asked between two calls of a batch, and right after `waitForInstruction()` returns: possibly while
    /// `perform(.wait)` or a model request is still going on, so it must not wait for either to end. Return
    /// nothing while the words may not be taken (an approval panel is up): the run then goes on undisturbed.
    func pendingInstructions() async -> [String]
    /// Returns when the owner's words are waiting to be taken (at once if they already are), or as soon as the
    /// calling task is cancelled. The planner waits here beside every `wait` and every model request (until the first
    /// call of its response is complete: after that it asks between two calls); when it returns, it takes the words
    /// with `pendingInstructions()` and lets them interrupt what is in progress: it cancels the task running
    /// `perform(.wait)` (that ends the wait, not the run: answer `.performed(.ok)` promptly; a `.stopped` answered to
    /// a wait cut this way does not end the run, a real stop is met again at the next call), or the model request. No
    /// other action, and no confirmation, is ever cancelled by words.
    /// Called many times in a run, never twice at the same time.
    func waitForInstruction() async
    /// Writes a sentence to the owner at once, while the run goes on (`tell_user`): the answer to a question they
    /// asked meanwhile, or something they should know before the end. Also a reply the model had finished when the
    /// owner spoke again: one more round follows, and this keeps what it answered first. Not the turn's reply, unless
    /// the run ends with nothing more to say: the report's reply is then this same text, already written. Model text
    /// (it may echo screen content): one line, control and format characters removed, at most the planner's
    /// `maxReplyLength` characters. Show it as plain text; it asks for nothing.
    func tell(_ text: String) async
    /// Whether more than one display is connected; asked once, when a run starts with no screen to tell by.
    func hasOtherDisplays() async -> Bool
    /// The display with that name (`DisplayLayout.names`), whatever window is in front, under the rules of
    /// `captureFrame()`. nil: no display has it.
    func captureDisplay(named name: String) async throws -> CapturedFrame?
    /// A closer look at part of the screen (the `zoom` member). `region` is in global screen points.
    /// Return that region captured at the display's full
    /// resolution and scaled to fit within the usual screenshot size (aspect ratio kept); its geometry is
    /// never used for coordinates. nil: the planner crops a regular `captureFrame()` instead, which holds
    /// no more detail than the screenshot.
    func captureZoom(region: CGRect) async throws -> CapturedFrame?
    /// All the text of the window in front, what is scrolled out of view included (`read_text`), under the rules of a
    /// screenshot. nil: this window, or this host, gives none, and the model goes on with the screenshots.
    func readText() async throws -> PlannerText?
    /// Show the owner where something is, or where to act (in act mode only when they asked to be shown). `point` is in
    /// global screen points, like the coordinates of actions (mapped from the latest screenshot and
    /// inside it). `note` is model text (it may echo screen content): one line, control and format
    /// characters removed, whitespace collapsed, 1–80 characters; show it as plain text next to the mark.
    /// A new call replaces the previous mark. Nothing is clicked.
    func point(at point: CGPoint, note: String) async
    /// Wait for the owner to do the step just explained and for the screen to settle.
    /// `.acted`: the planner then captures a frame with `captureFrame()` and shows it to the model.
    func waitForUser() async -> GuidanceWait
    /// Both modes: draw over the apps (`draw_on_screen`), change what is drawn or take it away. A picture only: nothing
    /// is clicked and no app changes. Answer with everything that is up afterwards.
    func draw(_ change: ScreenDrawingChange) async -> ScreenDrawingAnswer
    /// Both modes: leave an alert that outlives the run (`set_alert`), if the owner's own words ask for one.
    func setAlert(_ alert: PlannerAlert) async -> PlannerAlertAnswer
}

extension PlannerHost {
    /// Default: `perform(_:)`, without what follows.
    public func perform(_ action: Action, next: UpcomingAction) async -> PlannerActionResult { await perform(action) }
    /// Default: nothing.
    public func actionComing() async {}
    /// Default: never refuses.
    public func mayRequest() async -> String? { nil }
    /// Default: nothing.
    public func modelIsAway(_ isAway: Bool) async {}
    /// Default: denied (a host that cannot ask never approves).
    public func confirm(summary: String) async -> PlannerConfirmation { .denied }
    /// Default: `confirm(summary:)`, without the target.
    public func confirm(summary: String, target: CGPoint?) async -> PlannerConfirmation { await confirm(summary: summary) }
    /// Default: nothing.
    public func dropApproval() async {}
    /// Default: nothing.
    public func replyStarted() async {}
    /// Default: nothing.
    public func replyDelta(_ text: String) async {}
    /// Default: no words.
    public func pendingInstructions() async -> [String] { [] }
    /// Default: no words ever come: suspends until the task is cancelled.
    public func waitForInstruction() async {
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3_600)) }
    }
    /// Default: nothing.
    public func tell(_ text: String) async {}
    /// Default: only one.
    public func hasOtherDisplays() async -> Bool { false }
    /// Default: nil (no display has any name).
    public func captureDisplay(named name: String) async throws -> CapturedFrame? { nil }
    /// Default: nil (the planner crops a regular frame).
    public func captureZoom(region: CGRect) async throws -> CapturedFrame? { nil }
    /// Default: nil (no text to give).
    public func readText() async throws -> PlannerText? { nil }
    /// Default: nothing shown.
    public func point(at point: CGPoint, note: String) async {}
    /// Default: `.timedOut` (a host that cannot watch never reports an action).
    public func waitForUser() async -> GuidanceWait { .timedOut }
    /// Default: no drawings.
    public func draw(_ change: ScreenDrawingChange) async -> ScreenDrawingAnswer { .unavailable }
    /// Default: no alerts.
    public func setAlert(_ alert: PlannerAlert) async -> PlannerAlertAnswer { .refused(.unavailable) }
}

/// What the host can show the planner up front, so that the first request already sees the screen and a
/// question about it is answered in one request. It reaches the model as the result of a screenshot call
/// OnlySky writes into the conversation itself (screen content stays inside tool results, where the
/// API's prompt-injection classifiers scan it).
public struct PlannerObservation: Sendable {
    /// The current screen, captured like `PlannerHost.captureFrame()`. A frame with no data, no size or no
    /// valid scale is ignored: the run then starts as without an observation.
    public let frame: CapturedFrame
    /// The screen's text as the host read it (accessibility), or nil. Untrusted data like the screenshot;
    /// line breaks kept, tags neutralised, at most 4000 characters sent.
    public let screenText: String?
    /// The run's first request, already sent with this screen (`ComputerUsePlanner.askAhead`); nil: the run sends it.
    public var ahead: PlannerAhead?

    public init(frame: CapturedFrame, screenText: String? = nil, ahead: PlannerAhead? = nil) {
        self.frame = frame
        self.screenText = screenText
        self.ahead = ahead
    }
}

/// Which model plans, and when the run moves to the stronger one.
public struct PlannerModels: Equatable, Sendable {
    public var primary: String
    public var escalation: String
    /// After this many steps the run continues on `escalation`, in a fresh conversation (goal + a
    /// progress note OnlySky writes from its own action log). Rounds that only wait or
    /// take a screenshot are not counted: waiting is not a sign of a hard task.
    public var escalateAfterSteps: Int

    /// `claude-fable-5-2` is never a default: pass it explicitly ("only on explicit request").
    public init(
        primary: String = "claude-sonnet-5-6",
        escalation: String = "claude-opus-5-6",
        escalateAfterSteps: Int = 10
    ) {
        self.primary = primary
        self.escalation = escalation
        self.escalateAfterSteps = escalateAfterSteps
    }
}

/// Which way a planner run ended, for the host to tell a finished request from one cut short.
public enum PlannerEnding: Equatable, Sendable {
    /// The model ended its turn (`end_turn` / `stop_sequence`, no tool call) with a reply.
    case replied
    /// The model ended its turn with no tool call and no text: it may have stopped before finishing.
    case endedWithoutReply
    /// The model asked the user a question (`ask_user`).
    case askedUser
    /// `stop_reason: max_tokens`: the response was cut off.
    case truncated
    /// `stop_reason: pause_turn`: the response was paused before the end.
    case paused
    /// `stop_reason: refusal`.
    case refused
    /// `stop_reason: model_context_window_exceeded`.
    case contextFull
    /// Any other stop reason without tool calls, or tool calls under a stop other than `tool_use`
    /// (they are never run).
    case unexpectedStop
    /// Three turns in a row with nothing performed and no screenshot returned.
    case idleTurns
    /// Three screenshot-only turns in a row.
    case screenshotLoop
    /// Twelve rounds in a row only waited (`ComputerUsePlanner.maxWaitOnlyTurns`): what was waited for has not come.
    case stillWaiting
    /// Two declined actions or denied confirmations in a row.
    case twoDenials
    /// The host ended the run: an action or a confirmation answered `.stopped`, or `mayRequest` refused.
    case hostStopped
    /// The run's task was cancelled.
    case cancelled
    /// The API, the stream or the screen capture failed.
    case failed
    /// Claude could not be reached for the whole of `ComputerUsePlanner.outageDelays`.
    case unreachable
}

/// A planner run's outcome, which way it ended, the model's last text, and what the run did.
public struct PlannerReport: Equatable, Sendable {
    public let outcome: PlannerOutcome
    public let ending: PlannerEnding
    /// The text of the last model response of the run (one line, at most the planner's `maxReplyLength`
    /// characters), nil when it had none or no response arrived. With `.replied` it is the reply (what `tell_user`
    /// had just said, when the model ended with no text right after it); with
    /// other endings it may be narration of an action in progress.
    public let finalText: String?
    /// Actions the host ran for the run (`perform` answered `.performed`, whatever the outcome; `open_app`
    /// included). Screenshots, zooms, confirmations and declined actions are not actions. Always 0 in
    /// guide mode, where `perform` is never called.
    public let actionsPerformed: Int
    /// The owner's words taken from `pendingInstructions()` and added to the conversation (blank ones
    /// dropped), those in `undeliveredInstructions` included.
    public let instructionsReceived: Int
    /// Model requests sent during the run, a request the API rejected included.
    public let modelRequests: Int
    /// When the API rejected the first request because of the initial observation (HTTP 400) and the run
    /// started again once without it: the error as shown to the user (with the API's scrubbed
    /// detail), for the journal. nil otherwise.
    public let observationRejection: String?
    /// Marks shown to the owner (`point(at:note:)` calls).
    public let pointsShown: Int
    /// The mode the run was started in.
    public let mode: PlannerMode
    /// The owner's words, exactly as `pendingInstructions()` returned them (blank ones dropped), that the run
    /// took but no model response ever answered: it ended (a cap, a stop, cancellation or an error) before a
    /// request carrying them was answered. A response that broke off after something of it was done has answered them
    /// in part, and they are not here: handing them on would do it twice. Every word taken is either answered or here,
    /// never both. Hand them on (for example as the next turn). Empty otherwise.
    public let undeliveredInstructions: [String]
    /// The model had already replied when the extra round for the owner's late words could not complete:
    /// `mayRequest` refused it (the reason, as given), or its request failed before anything of it was done (the
    /// error; afterwards the run ends as `.failed` instead). The
    /// outcome stays that reply (`.done`, `.replied` or `.endedWithoutReply`) and the words are in
    /// `undeliveredInstructions`. nil otherwise.
    public let stopAfterReply: String?

    /// The turn ended with a reply, nothing was done on the Mac and nothing was pointed at: a question or
    /// conversation answered.
    public var isPureAnswer: Bool { ending == .replied && actionsPerformed == 0 && pointsShown == 0 }
    /// The API rejected the initial observation and the run went on without it: stop passing one for the
    /// rest of the session.
    public var observationRejected: Bool { observationRejection != nil }

    public init(
        outcome: PlannerOutcome,
        ending: PlannerEnding,
        finalText: String?,
        actionsPerformed: Int = 0,
        instructionsReceived: Int = 0,
        modelRequests: Int = 0,
        observationRejection: String? = nil,
        pointsShown: Int = 0,
        mode: PlannerMode = .act,
        undeliveredInstructions: [String] = [],
        stopAfterReply: String? = nil
    ) {
        self.outcome = outcome
        self.ending = ending
        self.finalText = finalText
        self.actionsPerformed = actionsPerformed
        self.instructionsReceived = instructionsReceived
        self.modelRequests = modelRequests
        self.observationRejection = observationRejection
        self.pointsShown = pointsShown
        self.mode = mode
        self.undeliveredInstructions = undeliveredInstructions
        self.stopAfterReply = stopAfterReply
    }
}

/// How a planner run ended. Every text is ready to be shown to the user.
public enum PlannerOutcome: Equatable, Sendable {
    /// The model finished; `summary` is its closing sentence, if it wrote one.
    case done(summary: String?)
    /// The model needs an answer from the user (`ask_user`). The run ends; Kit asks and may start a new one.
    case ask(String)
    /// The host stopped the run, two actions in a row were declined, the run went on without getting anywhere
    /// (`PlannerEnding`), or it was cancelled.
    case stopped(String)
    /// The API, the stream or the screen capture failed. Never contains the key.
    case failed(String)
}
