// OnlySkyKit — the planner's side of the Mac (`PlannerHost`), backed by the turn.
//
// Screenshots: before each one the turn checks its limits (a run of screenshots alone is bounded too), reads a
// fresh element table and checks secure keyboard input (a password field: nothing captured, the run ends with a
// written reply); the frontmost app must not be excluded and its window must be on the main display
// (`CaptureGuard`, by the table, or by the window in front when the table stays empty), otherwise nothing is captured
// and the turn ends. Coordinates: the planner's
// are pixels of the captured frame, i.e. of the MAIN display (`CapturedFrame` has no display origin);
// `pointsPerPixel` turns them into points of the main display, whose origin is the global origin, so they
// are global points the actor and the hit-test can use as they are.
//
// Actions: every one goes through the turn's pipeline. The host remembers what the planner cannot tell
// Kit: that the session already stopped the turn (and said why), and why a capture failed. The model's own
// confirmation request goes to the turn's approval panel; its text streams to the app as it is written.
//
// The first screen (`initialObservation`) is captured before the run under exactly the rules of every
// screenshot (limits, a fresh table, no excluded app, the main display), or is the one made ready while the addressee judge
// was thinking (`PreparedScreen`), with the table's text beside it; the
// owner's words spoken meanwhile come through `pendingInstructions`, each once, never while a panel is up;
// `waitForInstruction` wakes the planner as soon as there are some, so they end a wait or a request in flight.
//
// Guide mode (dry-run), and act mode when the owner asked to be shown or taught: `point(at:note:)` shows the mark (`.guidancePoint`, already in global points like an
// action's coordinates) and `waitForUser()` waits for the owner's own step (`TurnRun.waitForOwnerStep`). The
// capturer leaves OnlySky's own windows out of every frame, so the model never sees its mark.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyModels
import OnlySkyPlatform

final class SessionPlannerHost: PlannerHost, Sendable {
    private let context: EscalationContext
    private let guardrail: CaptureGuard
    private let longEdge: Int
    private let state = LockedState(State())

    private struct State {
        var turnStopped = false
        var captureError: Error?
    }

    init(context: EscalationContext, guardrail: CaptureGuard, longEdge: Int) {
        self.context = context
        self.guardrail = guardrail
        self.longEdge = longEdge
    }

    /// The session stopped the turn (and said why): the planner's own outcome adds nothing.
    var turnStopped: Bool { state.withLock { $0.turnStopped } }
    /// The last capture failure (Screen Recording missing, no display, …).
    var captureError: Error? { state.withLock { $0.captureError } }

    func captureFrame() async throws -> CapturedFrame {
        try await prepareCapture()
        do {
            return try await context.capturer.captureFrame(maxLongEdge: longEdge)
        } catch {
            if !(error is CancellationError) { state.withLock { $0.captureError = error } }
            throw error
        }
    }

    /// The planner's zoom: `region` (screen points of the main display, whose origin is the global one)
    /// captured at the display's resolution and fitted to the screenshot's long edge, under exactly the
    /// rules of a screenshot (limits, a fresh table, no excluded app, the main display). nil when the
    /// capturer cannot capture a region: the planner then crops a regular screenshot.
    func captureZoom(region: CGRect) async throws -> CapturedFrame? {
        try await prepareCapture()
        guard let regional = context.capturer as? any RegionCapturing else { return nil }
        do {
            return try await regional.captureRegion(region, maxLongEdge: longEdge)
        } catch {
            if !(error is CancellationError) { state.withLock { $0.captureError = error } }
            throw error
        }
    }

    /// The planner's `read_text`: the whole text of the window in front, under exactly the rules of a screenshot.
    func readText() async throws -> PlannerText? {
        let table = try await prepareCapture(context.prepareReading)
        guard let window = await context.readText(table.bundleID) else { return nil }
        return PlannerText(text: window.text, isComplete: window.isComplete)
    }

    /// What every capture goes through first: the turn's limits and a fresh table, then the capture guard
    /// (an excluded app or a window off the main display ends the turn). Throws `CancellationError` when
    /// the turn stopped. Returns the table.
    @discardableResult
    private func prepareCapture(_ prepare: (@Sendable () async -> CapturePreparation)? = nil) async throws -> UISnapshot {
        guard !context.isCancelled() else { throw CancellationError() }
        // The planner calls this only for something the model asked for: the first response is arriving.
        await context.responded()
        switch await (prepare ?? context.prepareCapture)() {
        case .stopped:
            markStopped()
            throw CancellationError()
        case .ready(let table, let front):
            if let refusal = guardrail.refusal(for: table, front: front) {
                await context.endTurn(refusal)
                markStopped()
                throw CancellationError()
            }
            return table
        }
    }

    func perform(_ action: Action) async -> PlannerActionResult {
        await perform(action, next: .nothing)
    }

    func perform(_ action: Action, next: UpcomingAction) async -> PlannerActionResult {
        await context.responded()
        switch await context.perform(action, next) {
        case .performed(let outcome):
            return .performed(outcome)
        case .denied(let reason):
            return .denied(reason)
        case .ownerSpoke:
            return .ownerSpoke
        case .stopped(let reason):
            markStopped()
            return .stopped(reason)
        }
    }

    func mayRequest() async -> String? {
        guard let refusal = await context.mayRequest() else { return nil }
        markStopped()
        return refusal
    }

    func confirm(summary: String) async -> PlannerConfirmation {
        await confirm(summary: summary, target: nil)
    }

    /// The panel shows the control under `target` (judged like a click's point) with the summary as OnlySky's
    /// description; the approval covers only the next action, and only on that control (`TurnRun.act`).
    func confirm(summary: String, target: CGPoint?) async -> PlannerConfirmation {
        let answer = await context.confirm(summary, target)
        if answer == .stopped { markStopped() }
        return answer
    }

    func dropApproval() async {
        await context.dropApproval()
    }

    func replyStarted() async {
        await context.replyStarted()
    }

    func pendingInstructions() async -> [String] {
        await context.pendingInstructions()
    }

    func waitForInstruction() async {
        await context.waitForInstruction()
    }

    func tell(_ text: String) async {
        await context.responded()
        await context.tell(text)
    }

    func point(at point: CGPoint, note: String) async {
        await context.responded()
        await context.pointAt(point, note)
    }

    func waitForUser() async -> GuidanceWait {
        let answer = await context.waitForOwner()
        // Stopped: the session already said why (a stop, the kill switch, the guided run's cap).
        if answer == .stopped { markStopped() }
        return answer
    }

    func draw(_ change: ScreenDrawingChange) async -> ScreenDrawingAnswer {
        await context.responded()
        return await context.draw(change)
    }

    /// What the run starts with.
    enum Observation {
        /// The current screen, captured under the screenshot rules, with the element table as text.
        case observed(PlannerObservation)
        /// None: not allowed in this session, or the capture failed (the planner's own screenshot then says why).
        case none
        /// The turn ended before anything was captured (a limit, an excluded app); already reported.
        case stopped
    }

    /// The screen for the run's first request, like `captureFrame` (but not marking a response: none came yet).
    func initialObservation() async -> Observation {
        guard context.observationsAllowed, !context.isCancelled() else { return .none }
        if let ready = await context.preparedScreen(), guardrail.refusal(for: ready.table) == nil {
            return .observed(ready.observation)
        }
        let (table, window): (UISnapshot, WindowInFront)
        switch await context.prepareCapture() {
        case .stopped:
            markStopped()
            return .stopped
        case .ready(let ready, let front):
            if let refusal = guardrail.refusal(for: ready, front: front) {
                await context.endTurn(refusal)
                markStopped()
                return .stopped
            }
            (table, window) = (ready, front)
        }
        guard let frame = try? await context.capturer.captureFrame(maxLongEdge: longEdge), !context.isCancelled() else {
            return .none
        }
        return .observed(PlannerObservation(frame: frame, screenText: ObservationText.render(table, front: window, openApps: context.openApps())))
    }

    func replyDelta(_ text: String) async {
        // Text streams as it arrives: the first piece is the first response.
        await context.responded()
        await context.replyDelta(text)
    }

    private func markStopped() {
        state.withLock { $0.turnStopped = true }
    }
}
