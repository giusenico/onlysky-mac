// OnlySkyKit — the escalation handler of the live session (levels 5–6):
// - `.planner` route and the executor's `escalate`: the vision planner, with every action through the
//   turn's pipeline and screenshots through the session's capturer;
// - `.background(task)` route: the user's Claude Code in the background, kept by the session.
// Dry-run never launches a process. Its planner turns are guided («Guida»): the planner runs in
// `PlannerMode.guide`, looks at the screen (screenshots under the same rules as in act mode), points and waits
// for the owner to do each step; it never acts.
//
// What the planner and Claude Code write (a `done` summary, an `ask` question, a task's result) is model
// output that may echo screen or web content: it is only shown and spoken (scrubbed, capped), never routed
// as an utterance, parsed as DSL or put in a gate context.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

final class PlannerEscalation: SessionEscalationHandling, Sendable {
    /// Long edge of the planner's screenshots (1280×720).
    static let captureLongEdge = 1280

    /// nil without an API key: the planner path then fails readably.
    private let planner: (any VisionPlanning)?
    private let runner: any BackgroundTaskRunning
    private let displays: @Sendable () -> DisplayLayout

    /// - Parameter displays: those connected now.
    init(
        planner: (any VisionPlanning)?, runner: any BackgroundTaskRunning,
        displays: @escaping @Sendable () -> DisplayLayout = { ConnectedDisplays.layout() }
    ) {
        self.planner = planner
        self.runner = runner
        self.displays = displays
    }

    var canPlan: Bool { planner != nil }

    func firstCaptureEdge(for table: UISnapshot, excluding excluded: Set<String>) -> Int? {
        let guardrail = CaptureGuard(excludedBundleIDs: excluded, displays: displays)
        return canPlan && guardrail.refusal(for: table) == nil ? Self.captureLongEdge : nil
    }

    func askAhead(_ question: AheadQuestion) -> PlannerAhead? {
        planner?.told(question.preferences).askAhead(
            goal: question.goal, startEscalated: EscalationPhrases.requestsDeepThinking(question.goal), context: question.memoryNote,
            alreadyDone: question.alreadyDone, observation: question.observation, mode: Self.plannerMode(question.mode)
        )
    }

    /// Dry-run is guide mode: the planner shows the owner how and never acts.
    private static func plannerMode(_ mode: ExecutionMode) -> PlannerMode { mode == .act ? .act : .guide }

    func run(_ request: EscalationRequest, in context: EscalationContext) async {
        if case .background(let task) = request.route {
            await runBackground(task, context)
        } else {
            await runPlanner(goal: request.utterance, table: request.snapshot, context)
        }
    }

    // MARK: - Planner

    private func runPlanner(goal: String, table: UISnapshot?, _ context: EscalationContext) async {
        let mode = Self.plannerMode(context.mode)
        // Without the element table no input action may run (it would go to whatever app is in front,
        // unchecked), nor can a guide see which app is in front: do not send a screenshot.
        if let screen = context.screenUnavailable {
            await context.fail(screen)
            return
        }
        let guardrail = CaptureGuard(excludedBundleIDs: context.excludedBundleIDs, displays: displays)
        // An excluded app or a window off the screen: do not even start (checked again before each screenshot, as
        // the frontmost app can change during the run). An empty table is waited for below.
        if let table, let refusal = guardrail.refusal(for: table), !table.elements.isEmpty || guardrail.isExcluded(table) {
            await context.fail(refusal)
            return
        }
        guard let planner else {
            await context.fail(context.modelUnavailable)
            return
        }
        if let refusal = context.monthlyRefusal() {
            await context.fail(refusal)
            return
        }
        // Not while secure keyboard input is on, in either mode: the planner acts, and both modes capture the
        // screen and send it (a guide too). Nothing is captured or requested.
        if await context.refuseForSecureInput() { return }
        // Spoken without waiting: the first screenshot and request take seconds.
        await context.speak(mode == .guide ? Messages.guidanceStarting : Messages.plannerStarting)
        if mode == .guide { await context.guidanceStarted() }
        // No element yet (the app is starting): waited for, then judged like every screenshot. Nothing of the screen is
        // sent for it, and with nothing to go on the planner does not start.
        if let table, table.elements.isEmpty {
            switch await context.prepareCapture() {
            case .stopped:
                return
            case .ready(let ready, let front):
                if let refusal = guardrail.refusal(for: ready, front: front) {
                    await context.endTurn(refusal)
                    return
                }
            }
        }
        let host = SessionPlannerHost(context: context, guardrail: guardrail, longEdge: Self.captureLongEdge)
        // The current screen rides with the first request, so a question about it needs one round trip.
        let observation: PlannerObservation?
        switch await host.initialObservation() {
        case .observed(let screen): observation = screen
        case .none: observation = nil
        case .stopped: return
        }
        let report = await planner.told(context.preferences).runReport(
            goal: goal, host: host, startEscalated: EscalationPhrases.requestsDeepThinking(goal), context: context.memoryNote,
            alreadyDone: context.alreadyDone, observation: observation, mode: mode
        )
        if let rejection = report.observationRejection { await context.observationRejected(rejection) }
        // Words taken that no response answered: pending again, whatever ended the run.
        await context.returnInstructions(report.undeliveredInstructions)
        await context.noteEnding(report.ending)
        await self.report(report, host: host, context)
    }

    /// Every way a run ends leaves a visible line: the reply, the question, an error, or — when the planner
    /// stopped before finishing on its own — a reply saying what happened and how many actions ran (after
    /// the model's last text, if any), after which «continua» picks the task up again (except after a refusal).
    private func report(_ report: PlannerReport, host: SessionPlannerHost, _ context: EscalationContext) async {
        guard !context.isCancelled() else { return }
        // The model had replied before the extra round for late words could not complete (a refused
        // `mayRequest`, a request error): the owner sees that reply, with the reason as a second line, even though
        // the session already ended the turn.
        if let note = report.stopAfterReply, let reply = Self.replyKept(report, performed: context.performedCount()) {
            await context.responded()
            await context.answerWithNote(reply, Messages.scrub(note, maxLength: Messages.detailedErrorMaxLength))
            return
        }
        // The session already said why the turn ended (limit, cancellation, failed action): nothing to add.
        guard !host.turnStopped else { return }
        // A guide, or a run that was teaching, that stopped by itself (the owner did not do the step twice in a row): nothing broke, so a
        // written reply, never `.failed`; «continua» picks the guide up again.
        if report.ending == .hostStopped, case .stopped(let reason) = report.outcome {
            let guided = await context.hasGuided()
            if report.mode == .guide || guided {
                await context.responded()
                let what = Messages.scrub(reason)
                await context.endEarly(report.mode == .guide ? Messages.guidanceEndedEarly(what) : Messages.teachingEndedEarly(what), what, what)
                return
            }
        }
        switch (report.outcome, report.ending) {
        case (.done(let summary), .replied):
            await context.responded()
            // A question or chat: the answer is the outcome (journaled as such, no "nothing done" wording).
            if report.isPureAnswer, context.performedCount() == 0 { await context.notePureAnswer() }
            await context.answer(Messages.plannerDone(summary))
        case (.ask, _), (_, .failed), (_, .hostStopped), (_, .cancelled):
            await legacyReport(report.outcome, host: host, context)
        case (.failed, _) where host.captureError != nil:
            await legacyReport(report.outcome, host: host, context)
        default:
            await context.responded()
            let performed = context.performedCount()
            let what: String?
            switch report.outcome {
            case .stopped(let reason): what = Messages.scrub(reason)
            case .failed(let message): what = Messages.scrub(message, maxLength: Messages.detailedErrorMaxLength)
            case .done, .ask: what = nil
            }
            let resumable = report.ending != .refused
            let own = report.ending == .endedWithoutReply
                ? Messages.plannerEndedWithoutReply(performed: performed)
                : Messages.plannerEndedEarly(what ?? "", performed: performed, resumable: resumable)
            // The model's last text, when it left one, comes first in the same reply: Kit's line says why it
            // stopped (nothing broke, so never `.failed`).
            let finalText = report.finalText.map { Messages.scrub($0, maxLength: Messages.maxReplyLength) }
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            await context.endEarly(
                Messages.plannerEndedReply(modelText: finalText, kitLine: own), what,
                resumable ? (what ?? Messages.memoryNoReply) : nil
            )
        }
    }

    /// The reply a run kept when `stopAfterReply` is set: its answer (`.replied`), or the model's last text with
    /// Kit's line (`.endedWithoutReply`); nil for any other outcome.
    static func replyKept(_ report: PlannerReport, performed: Int) -> String? {
        guard case .done(let summary) = report.outcome else { return nil }
        switch report.ending {
        case .replied:
            return Messages.plannerDone(summary)
        case .endedWithoutReply:
            let finalText = report.finalText.map { Messages.scrub($0, maxLength: Messages.maxReplyLength) }
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            return Messages.plannerEndedReply(modelText: finalText, kitLine: Messages.plannerEndedWithoutReply(performed: performed))
        default:
            return nil
        }
    }

    /// The outcome alone (the ending adds nothing): as before endings existed.
    private func legacyReport(_ outcome: PlannerOutcome, host: SessionPlannerHost, _ context: EscalationContext) async {
        switch outcome {
        case .done(let summary):
            await context.responded()
            await context.answer(Messages.plannerDone(summary))
        case .ask(let question):
            await context.responded()
            await context.asked(Messages.scrub(question))
            await context.answer(Messages.scrub(question))
        case .stopped(let reason):
            await context.fail(Messages.scrub(reason))
        case .failed(let message):
            if let error = host.captureError {
                await context.fail(Messages.screenCaptureFailed(error))
            } else {
                // The planner's failure texts are fixed, or carry the API's own detail (`ClaudeError.api`,
                // up to 300 characters): kept whole for the HUD and the journal.
                await context.fail(Messages.scrub(message, maxLength: Messages.detailedErrorMaxLength))
            }
        }
    }

    // MARK: - Background

    private func runBackground(_ task: String, _ context: EscalationContext) async {
        guard context.mode == .act else {
            await context.skip(Messages.backgroundDryRun(task))
            return
        }
        let runner = self.runner
        let works = await context.prepareBackground(task)
        let leaving = works.flatMap { $0.folder?.except.names ?? [] }
        for (index, work) in works.enumerated() {
            // Said once, for all of them.
            let launch = await context.launchBackground(work, index == 0 ? Messages.backgroundStarted(task, leaving: leaving) : nil) {
                work.folder.map { runner.run(task: work.task, in: $0.url, leaving: $0.except) } ?? runner.run(task: work.task)
            }
            guard !context.isCancelled() else { return }
            switch launch {
            case .started:
                continue
            case .busy:
                await context.fail(Messages.backgroundBusy)
            case .failed(let message):
                await context.fail(message)
            }
            return
        }
    }
}
