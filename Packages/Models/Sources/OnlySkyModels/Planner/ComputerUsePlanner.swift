// OnlySkyModels — the vision planner (levels 5–6): Claude with the computer-use toolset
// drives the Mac through a host that owns the gate, the limits and the executor.
//
// Loop: request (goal, optional note on the recent turns; toolset + ask_user + open_app +
// request_confirmation + tell_user) → the model asks for a screenshot, which comes back inside a
// tool_result (screen content is untrusted, so it never rides in a user message) → each tool call of a
// turn becomes a contract action and goes through `host.perform` → tool_results (with a
// fresh screenshot) → next request. A request whose response had anything run is never sent again.
//
// Claude out of reach (`outageDelays`): a request that came to nothing (busy server, lost connection, a response broken off
// before its first complete call) goes out again, the same or with what the owner said meanwhile, after longer and longer
// waits. The host is told (`modelIsAway`) and asked (`mayRequest`) as before every request; a cancellation ends the wait. The
// client's own quick retries come first. When it lasts longer the run ends `.unreachable`.
//
// While it is written: a response's calls run one at a time, in order, each as soon as it is complete and the one
// before has ended, while the stream goes on being read beside them (`answer`, `PlannerCallFeed`). The results are
// made once the response has ended and its last call is done. A response that ends with anything but `tool_use` (cut
// off, refused, an error) starts no further call from that moment: what ran is counted, and the run ends the way that
// end says. What is decided from the whole response (what kind of turn it was) is decided when it has ended.
//
// Steps: every turn that runs tool calls is a step, except that screenshot-only turns in a row count
// once; three of them in a row end the run (`tell_user` beside other calls does not change what the turn
// is). The number of steps has no limit of its own: the host's (`mayRequest`: time, spend) and the guards against turns
// that get nowhere are what ends a run. Turns of only `wait` and `screenshot` are no progress: they do not count for
// `escalateAfterSteps`, and `maxWaitOnlyTurns` of them with a `wait`, with nothing but screenshots between them, end
// the run (`stillWaiting`), unless the owner has spoken. After `escalateAfterSteps` other steps the run continues on the
// escalation model in a FRESH conversation (which models read each other's thinking blocks depends on the pair, and
// each has its own effort): the goal plus a progress note OnlySky writes from its own
// action log. No assistant turn or thinking block is carried over, nor an approval no action has used (the host
// is told to drop its own); the two-denial counter continues.
//
// Text: each response's text streams to the host (`replyStarted`, `replyDelta`) so the session can write
// it on screen live; `runReport` says which way the run ended (`PlannerEnding`) with the last text.
//
// Spend: the host is asked (`mayRequest`) before every request, so a run of turns that never reaches
// `perform` or `captureFrame` still meets the per-turn cap; three turns in a row in which nothing was
// performed and no screenshot returned end the run.
//
// Conversation: with the host's initial observation (`PlannerObservation`) the first request already
// holds the screen, in a screenshot call OnlySky writes followed by its result, so a question about the
// screen is answered in one request (two without it: a screenshot round, then the answer).
//
// The owner's words: before every request the host is asked for words spoken since (`pendingInstructions`); they
// go in that request's user message, after its tool_results (in the first one, after the goal). They also interrupt
// what is in progress (`OwnerWords`): a wait, the rest of a batch, and a request in flight, which is cancelled
// and sent again with them until its first tool call or text block is complete. A response dropped this way is
// not in the conversation (its request was never answered, so the last user message may still grow) and its
// spend is recorded by the client; from its first complete block on, a response is read to its end and the words
// stop its calls after the one in progress, then ride on the next request. At most `maxRestarts` restarts per
// answered response. A turn the words stopped before anything ran is a step but not an idle turn. When the model
// has replied and the host still has words, one more round runs with them, only while it fits within
// the idle limit (it counts as a step and an idle turn, like the nudge), so a stream of speech
// cannot keep a turn going; the reply it follows is written for good (`tell`) before that round goes out. Words
// taken count as delivered only once a request carrying them is answered (in full, or in part when something of the
// response was done before it broke off); a run that ends first (cancellation, a refusal, an error) returns them in
// `undeliveredInstructions`.
// If the extra round after a reply cannot complete (`mayRequest` refuses, or its request fails before anything of it
// was done), the run ends with that reply, and the reason goes in `stopAfterReply`.
//
// The first request may have been sent ahead (`PlannerAhead`, in the observation): a run whose first request is that very one takes its
// response instead of asking again. Everything else here is the same: the calls run, and the words are shown, only from then on.
//
// Safety net for the observation: the first request of a run that carries it holds a screenshot call
// OnlySky wrote itself. If the API rejects that request with HTTP 400, the run starts again once from
// the beginning without the observation (the model then asks for its own screenshot). The report blames
// the observation (`observationRejection`) only if the rerun's first request did not get a 400 as well:
// a 400 on both (a bad model id, no credit) is unrelated and is reported as the request error it is.
// Only that request (sent again for the owner's words included), only a 400, only once; any other error ends
// the run as before. A 400 is answered before anything streams, so it bills nothing; it is counted in
// `modelRequests` as an attempt.
//
// Guide mode (`PlannerMode.guide`): the model only looks and points. Its own system prompt and tools
// (a second cached prefix): the toolset offers screenshot, zoom and wait only, plus ask_user, point_at
// (a mark with a short note, through `host.point(at:note:)`), tell_user and wait_for_user (`host.waitForUser()`,
// a fresh screenshot when the owner has acted). The batch refuses any other call without asking the
// host, so `perform` and `confirm` are never called; wait is timed by the planner itself. Steps, caps,
// `mayRequest`, the owner's words and escalation work as in act mode.
import Foundation
import OnlySkyContract

public final class ComputerUsePlanner: Sendable {
    let client: ClaudeClient
    let models: PlannerModels
    private let maxReplyLength: Int
    /// The user's lasting preferences, for the first message of each run.
    let preferences: [String]
    private let outageDelays: [TimeInterval]
    private let wait: @Sendable (TimeInterval) async throws -> Void

    /// The live app's `outageDelays`: with the client's own, not quite a minute.
    public static let usualOutageDelays: [TimeInterval] = [2, 5, 10, 20]

    /// Usage has exactly one source: the `UsageReporting` given to `client`. The client reports every
    /// response of the run — complete ones with their final counts (cache reads and writes included),
    /// interrupted ones with what was known when the stream broke — and the planner reports nothing
    /// itself, so no response can be counted twice. A client built without a reporter counts nothing.
    ///
    /// `maxReplyLength`: the most characters of model text per response that reach the host
    /// (`replyDelta`), the report's `finalText` and the done summary (default 1000, room for a few
    /// sentences answering a question), and of a `tell_user` text. Never less than 1000: a reply that ends
    /// normally is not cut below that. The `ask_user` question stays at 300.
    /// `outageDelays`: the seconds before each new try while Claude cannot be reached; none by default.
    public init(
        client: ClaudeClient, models: PlannerModels = .init(), maxReplyLength: Int = 1000, preferences: [String] = [],
        outageDelays: [TimeInterval] = [], wait: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.client = client
        self.models = models
        self.maxReplyLength = max(PlannerMessages.defaultMaxReplyLength, maxReplyLength)
        self.preferences = preferences
        self.outageDelays = outageDelays
        self.wait = wait
    }

    /// The same planner for a run with these lasting preferences of the user's (one per line; none: as without them).
    public func knowing(preferences: [String]) -> ComputerUsePlanner {
        ComputerUsePlanner(
            client: client, models: models, maxReplyLength: maxReplyLength, preferences: preferences, outageDelays: outageDelays, wait: wait
        )
    }

    /// Screenshot-only turns in a row that end the run.
    static let maxScreenshotOnlyTurns = 3
    /// Wait-only turns in a row (screenshot-only ones between them do not count) that end the run. The system prompt
    /// says this number.
    static let maxWaitOnlyTurns = 12
    /// Turns in a row with nothing performed and no screenshot returned that end the run.
    static let maxIdleTurns = 3
    /// Times in a row the owner's words may drop a request in flight; the next one runs to its end.
    static let maxRestarts = 3

    /// `context`: OnlySky's short note on the previous turns of this conversation (what the user asked,
    /// what was done, how it ended). It goes in the first user turn, and again after escalation, as data
    /// for resolving references; nil or blank leaves the first turn exactly as without it.
    /// `mode`: `.act` (the default) operates the Mac; `.guide` only points and explains (see `PlannerMode`).
    public func run(
        goal: String,
        host: any PlannerHost,
        startEscalated: Bool = false,
        context: String? = nil,
        mode: PlannerMode = .act
    ) async -> PlannerOutcome {
        await runReport(goal: goal, host: host, startEscalated: startEscalated, context: context, observation: nil, mode: mode).outcome
    }

    /// `run` with the host's initial observation (see `runReport(goal:host:startEscalated:context:observation:)`).
    public func run(
        goal: String,
        host: any PlannerHost,
        startEscalated: Bool = false,
        context: String? = nil,
        observation: PlannerObservation?,
        mode: PlannerMode = .act
    ) async -> PlannerOutcome {
        await runReport(goal: goal, host: host, startEscalated: startEscalated, context: context, observation: observation, mode: mode).outcome
    }

    /// `run` with which way the run ended and the model's last text (see `PlannerEnding`): a reply with
    /// no tool call is `.replied` (or `.endedWithoutReply` when it has no text); a cut-off, paused or
    /// refused response is never reported as done.
    public func runReport(
        goal: String,
        host: any PlannerHost,
        startEscalated: Bool = false,
        context: String? = nil,
        mode: PlannerMode = .act
    ) async -> PlannerReport {
        await runReport(goal: goal, host: host, startEscalated: startEscalated, context: context, observation: nil, mode: mode)
    }

    /// `observation`: the screen as the host sees it now (a frame captured like `captureFrame()`, and its
    /// text when the host has it). The first request then already holds it, as the result of a screenshot
    /// call OnlySky writes, and the model can answer or act at once; nil (or an invalid frame) starts the
    /// run as without one. The fresh conversation of an escalation opens with the latest screen instead. If the API rejects
    /// that first request with HTTP 400, the run starts again once without it (`observationRejected`).
    /// `alreadyDone`: what was done for this same request before the run (the host's own summaries, on one line).
    public func runReport(
        goal: String,
        host: any PlannerHost,
        startEscalated: Bool = false,
        context: String? = nil,
        alreadyDone: String? = nil,
        observation: PlannerObservation?,
        mode: PlannerMode = .act
    ) async -> PlannerReport {
        let usable = observation.flatMap { Self.isUsable($0.frame) ? $0 : nil }
        var firstRejected: String?
        let first = await attempt(
            goal: goal, host: host, startEscalated: startEscalated, context: context, alreadyDone: alreadyDone, observation: usable, mode: mode,
            firstRequestRejected: &firstRejected
        )
        guard usable != nil, let rejection = firstRejected else { return first }
        var retryRejected: String?
        // No request of the first attempt was answered: the words it took go with the first one of the second.
        let retry = await attempt(
            goal: goal, host: host, startEscalated: startEscalated, context: context, alreadyDone: alreadyDone, observation: nil, mode: mode,
            carriedWords: first.undeliveredInstructions, firstRequestRejected: &retryRejected
        )
        return PlannerReport(
            outcome: retry.outcome, ending: retry.ending, finalText: retry.finalText,
            actionsPerformed: retry.actionsPerformed, instructionsReceived: retry.instructionsReceived,
            modelRequests: first.modelRequests + retry.modelRequests,
            observationRejection: retryRejected == nil ? rejection : nil,
            pointsShown: retry.pointsShown, mode: mode,
            undeliveredInstructions: retry.undeliveredInstructions,
            stopAfterReply: retry.stopAfterReply
        )
    }

    /// Whether this error, on the first request of a run carrying an observation, means the API refused
    /// the request itself (HTTP 400: `invalid_request_error`, from the response or as a stream event).
    static func rejectsObservation(_ error: Error) -> Bool {
        switch error as? ClaudeError {
        case .api(let status, _, _)?: status == 400
        case .http(let status)?: status == 400
        default: false
        }
    }

    /// One run from the start. A 400 before any request was answered sets `firstRequestRejected` (the error's
    /// text); with an observation, `runReport` then starts again without it. `carriedWords`: the owner's words an
    /// earlier attempt took, for the first request.
    private func attempt(
        goal: String,
        host: any PlannerHost,
        startEscalated: Bool,
        context: String?,
        alreadyDone: String?,
        observation: PlannerObservation?,
        mode: PlannerMode,
        carriedWords: [String] = [],
        firstRequestRejected: inout String?
    ) async -> PlannerReport {
        let context = PlannerBackground(recentTurns: context, preferences: preferences)
        var escalated = startEscalated
        var conversation = PlannerConversation()
        // The owner's words taken so far, and which of them were sent and answered.
        let words = OwnerWords(host: host, carried: carriedWords)
        var batch = PlannerBatch(words: words, mode: mode, maxReplyLength: maxReplyLength)
        var ahead = observation?.ahead
        // Settled here for the whole run: the tools stand before everything that is cached.
        let severalDisplays: Bool
        if let observation, Self.isUsable(observation.frame) {
            severalDisplays = observation.frame.displays.hasOthers
            conversation = Self.opening(goal: goal, context: context, alreadyDone: alreadyDone, observation: observation, mode: mode)
            batch.observe(observation.frame)
        } else {
            severalDisplays = await host.hasOtherDisplays()
            conversation.appendUser([.text(PlannerPrompt.firstTurn(goal: goal, context: context, alreadyDone: alreadyDone, mode: mode))])
        }
        var stepsUsed = 0
        // Those that were not only waiting or looking: what `escalateAfterSteps` counts.
        var workSteps = 0
        var screenshotOnlyTurns = 0
        var waitOnlyTurns = 0
        var idleTurns = 0
        var finalText: String?
        var requests = 0
        // A response of this attempt was used.
        var answered = false
        // Requests in a row dropped for the owner's words.
        var restarts = 0
        // Requests in a row sent again because Claude could not be reached.
        var retries = 0
        // The empty-ending nudge was sent in this conversation (escalation starts a new one).
        var nudged = false
        // The reply the model gave before the extra round for late words; nil once that round is answered.
        // `written`: the host has it for good (`tell`).
        var replyInHand: (outcome: PlannerOutcome, ending: PlannerEnding, written: Bool)?

        func end(_ outcome: PlannerOutcome, _ ending: PlannerEnding, stopAfterReply: String? = nil) -> PlannerReport {
            PlannerReport(
                outcome: outcome, ending: ending, finalText: finalText,
                actionsPerformed: batch.performedCount, instructionsReceived: words.all.count, modelRequests: requests,
                pointsShown: batch.pointsShown, mode: mode, undeliveredInstructions: words.unanswered, stopAfterReply: stopAfterReply
            )
        }
        /// The extra round after a reply cannot complete: the run ends with that reply, `reason` reported apart.
        func keepReply(_ reason: String) -> PlannerReport? {
            replyInHand.map { end($0.outcome, $0.ending, stopAfterReply: reason) }
        }
        /// The block with every word not sent yet, for the next request; nil when there is none.
        func ownerUpdate() -> String? {
            guard words.hasUnsent else { return nil }
            batch.heardMore()
            waitOnlyTurns = 0
            return PlannerPrompt.ownerUpdate(words.send(), approvalDropped: batch.takeUnusedApproval())
        }
        let cancelled = PlannerOutcome.stopped(PlannerMessages.cancelled)

        while true {
            if Task.isCancelled { return end(cancelled, .cancelled) }
            if !escalated, workSteps >= models.escalateAfterSteps {
                escalated = true
                if stepsUsed > 0 {
                    conversation = PlannerConversation()
                    // The screen the next request would have shown the other model: looking again would cost a whole round.
                    let screen = batch.screenNow
                    let note = mode == .guide
                        ? PlannerPrompt.guideProgressNote(stepsUsed: stepsUsed, pointsShown: batch.pointsShown, observed: screen != nil)
                        : PlannerPrompt.progressNote(stepsUsed: stepsUsed, performed: batch.performedLog, pointsShown: batch.pointsShown, observed: screen != nil)
                    var first: [PlannerBlock] = [
                        .text(PlannerPrompt.firstTurn(goal: goal, context: context, alreadyDone: alreadyDone, observed: screen != nil, mode: mode)), .text(note),
                    ]
                    if let update = PlannerPrompt.ownerUpdate(words.all) { first.append(.text(update)) }
                    _ = words.send() // all of them are in the block above
                    // This conversation knows of no approval: neither side keeps one.
                    _ = batch.takeUnusedApproval()
                    await host.dropApproval()
                    batch.heardMore() // nor of what was told
                    conversation.appendUser(first)
                    if let screen {
                        conversation.appendAssistant([PlannerPrompt.observationCall])
                        conversation.appendUser([PlannerPrompt.observationResult(screen, screenText: nil)])
                    } else {
                        batch.forgetScreen()
                    }
                    screenshotOnlyTurns = 0
                    nudged = false
                }
            }

            if let refusal = await host.mayRequest() { return keepReply(refusal) ?? end(.stopped(refusal), .hostStopped) }
            // The owner's words since the last request ride after this request's tool_results.
            _ = await words.take()
            if let update = ownerUpdate() { conversation.appendToLastUser([update]) }
            if Task.isCancelled { return end(cancelled, .cancelled) }
            if waitOnlyTurns >= Self.maxWaitOnlyTurns { return end(.stopped(PlannerMessages.stillWaiting), .stillWaiting) }

            let model = escalated ? models.escalation : models.primary
            if let reply = replyInHand, !reply.written, case .done(let text?) = reply.outcome {
                // The extra round goes out: its text takes the place of the reply being shown, so that one is
                // written for good first. (A round that is refused leaves it as the run's own reply.)
                replyInHand?.written = true
                await host.tell(text)
            }
            await host.replyStarted()
            requests += 1
            let deedsBefore = batch.deeds
            let reading: Result<PlannerResponse, Error>
            let ran: PlannerBatch.Result?
            let request = request(model: model, conversation, mode: mode, severalDisplays: severalDisplays)
            let sent = ahead?.take(for: request)
            ahead = nil
            switch await answer(to: request, sent: sent, words: words, mayDrop: restarts < Self.maxRestarts, batch: &batch) {
            case .dropped:
                restarts += 1
                continue
            case .read(let result, let batchResult):
                (reading, ran) = (result, batchResult)
            }
            let whole = try? reading.get()
            if whole != nil || batch.deeds > deedsBefore {
                // The model has seen every word sent so far, and has answered the extra round if there was one. So has a
                // response that broke off after something of it was done: its words are not handed back to be done
                // again, the run does not start again, and it ends as the failure it is, not with an earlier reply.
                words.noteAnswered()
                answered = true
                restarts = 0
                replyInHand = nil
                if retries > 0 {
                    retries = 0
                    await host.modelIsAway(false)
                }
            }
            if let whole {
                let text = PlannerMessages.spoken(whole.text, maxLength: maxReplyLength)
                finalText = text.isEmpty ? nil : text
            }
            // What the host ended stays ended that way, however the response went on. A question is asked only when
            // the response that holds it ended well (below).
            if case .finished(let outcome, let ending)? = ran, ending != .askedUser { return end(outcome, ending) }
            if Task.isCancelled { return end(cancelled, .cancelled) }
            let response: PlannerResponse
            switch reading {
            case .success(let whole):
                response = whole
            case .failure(let error):
                let outcome = PlannerMessages.outcome(for: error)
                // A response that gave a call to run was no refusal of the request, even if nothing was done on the Mac: an
                // approval given in it is still the host's, and a new conversation would know nothing of it.
                if !answered, ran == nil, Self.rejectsObservation(error), case .failed(let text) = outcome {
                    firstRequestRejected = text
                }
                if case .failed(let text) = outcome, let kept = keepReply(text) { return kept }
                // `ran` is nil: no call of the response was complete, so nothing of it was done.
                if ran == nil, let longest = outageDelays.last, let asked = ClaudeClient.mayPass(error), asked <= longest {
                    guard retries < outageDelays.count else {
                        finalText = nil // of a response long answered
                        return end(outcome, .unreachable)
                    }
                    if retries == 0 { await host.modelIsAway(true) }
                    retries += 1
                    try? await wait(max(outageDelays[retries - 1], asked))
                    continue
                }
                return end(outcome, outcome == cancelled ? .cancelled : .failed)
            }
            guard !response.toolCalls.isEmpty else {
                var outcome = PlannerMessages.outcome(forStop: response.stopReason, text: response.text, maxLength: maxReplyLength)
                // An empty ending right after `tell_user`: that sentence was the reply, and it is already written.
                let told = outcome == .done(summary: nil) ? batch.lastTold : nil
                if let told {
                    outcome = .done(summary: told)
                    finalText = told
                }
                if case .done(let summary) = outcome, summary == nil, !nudged, !batch.performedLog.isEmpty || batch.toldCount > 0 {
                    // An empty ending after actions, or with words of the owner left unanswered: the model may have
                    // stopped before finishing. One nudge (a turn like any other for the idle limit). The empty turn is
                    // not echoed — an assistant message with no content is invalid, and its thinking, if any, is the
                    // newest, which may be left out — so the nudge follows the last tool_results.
                    nudged = true
                    stepsUsed += 1
                    workSteps += 1
                    screenshotOnlyTurns = 0
                    waitOnlyTurns = 0
                    idleTurns += 1
                    if idleTurns >= Self.maxIdleTurns { return end(.stopped(PlannerMessages.idleTurns), .idleTurns) }
                    conversation.appendToLastUser([PlannerPrompt.emptyReplyNudge])
                    continue
                }
                // The owner spoke while the model was answering: one more round with their words, when it
                // fits within the idle limit (otherwise the words stay with the host).
                if case .done(let summary) = outcome, idleTurns + 1 < Self.maxIdleTurns,
                   await words.take() || words.hasUnsent, let update = ownerUpdate() {
                    replyInHand = (outcome, summary == nil ? .endedWithoutReply : .replied, written: told != nil)
                    stepsUsed += 1
                    workSteps += 1
                    screenshotOnlyTurns = 0
                    idleTurns += 1
                    if response.blocks.contains(where: { !PlannerBlock.raw($0).isThinking }) {
                        // The reply goes back verbatim (thinking included), then the words as a new user turn.
                        conversation.appendAssistant(response.blocks.map(PlannerBlock.raw))
                        conversation.appendUser([.text(update)])
                    } else {
                        // Nothing to echo (an assistant message needs content): as with the nudge.
                        conversation.appendToLastUser([update])
                    }
                    continue
                }
                switch outcome {
                case .done(let summary): return end(outcome, summary == nil ? .endedWithoutReply : .replied)
                default: return end(outcome, PlannerMessages.ending(forStop: response.stopReason))
                }
            }
            guard response.stopReason == "tool_use" else {
                return end(.failed(PlannerMessages.failure(forStop: response.stopReason)), PlannerMessages.ending(forStop: response.stopReason))
            }
            let results: [PlannerBlock]
            let progressed: Bool, interrupted: Bool
            switch ran {
            case .results(let blocks, let anything, let spoken)?:
                (results, progressed, interrupted) = (blocks, anything, spoken)
            case .finished(let outcome, let ending)?:
                return end(outcome, ending) // the question
            case .unfinished?, nil:
                return end(cancelled, .cancelled) // only a cancellation leaves the calls of such a response undone
            }

            // Talking to the owner is no work of its own: what else the response does says what the turn is.
            let work = response.toolCalls.filter { !$0.isTellUser }
            if !work.isEmpty, work.allSatisfy({ $0.isComputerAction && $0.name == "screenshot" }) {
                screenshotOnlyTurns += 1
                if screenshotOnlyTurns >= Self.maxScreenshotOnlyTurns { return end(.stopped(PlannerMessages.screenshotLoop), .screenshotLoop) }
                if screenshotOnlyTurns == 1 { stepsUsed += 1 }
            } else {
                screenshotOnlyTurns = 0
                stepsUsed += 1
                if !work.isEmpty, work.allSatisfy(\.isWaitOrScreenshot) {
                    waitOnlyTurns += 1
                } else {
                    waitOnlyTurns = 0
                    workSteps += 1
                }
            }

            if progressed {
                idleTurns = 0
            } else if !interrupted {
                idleTurns += 1
            }
            if interrupted { screenshotOnlyTurns = 0 }
            if idleTurns >= Self.maxIdleTurns { return end(.stopped(PlannerMessages.idleTurns), .idleTurns) }
            // The assistant turn goes back verbatim, before its tool_results.
            conversation.appendAssistant(response.blocks.map(PlannerBlock.raw))
            conversation.appendUser(results)
        }
    }

    private enum Answer {
        /// The response has ended: what it was, or what broke it off. `batch`: what became of its calls, nil when the
        /// batch had none to run.
        case read(Result<PlannerResponse, Error>, batch: PlannerBatch.Result?)
        /// The owner's words took its place (`words` holds them, unsent): nothing of it is kept, and nothing of it ran.
        case dropped
    }

    /// Sends one request, reads its response and runs its calls (`batch`) while the rest of it is being written, unless
    /// the owner's words come first (`mayDrop`): before its first tool call or text block is complete they cancel it.
    ///
    /// The reader is a child task of this call: it feeds the calls to the batch, which runs here, in the run's own task,
    /// and it never outlives this call. Dropped, or with the run cancelled, it is cancelled (and the HTTP request with
    /// it) and has ended when this returns; in every other case, a batch that ended the run included, the response is
    /// read to its end, so that its usage is counted whole. A cancellation ends the batch's wait for the next call too.
    /// `sent`: the response to this request when it was sent ahead.
    private func answer(
        to request: MessageRequest, sent: AsyncThrowingStream<ResponseStreamEvent, Error>?, words: OwnerWords, mayDrop: Bool,
        batch: inout PlannerBatch
    ) async -> Answer {
        let gate = ResponseGate()
        let feed = PlannerCallFeed()
        let host = words.host
        async let reading = Self.read(
            sent ?? client.streamWithContentBlocks(request), maxForwarded: maxReplyLength, host: host, gate: gate, feed: feed
        )
        // The watch for the owner's words ends with the first complete call: from then on the batch asks for them.
        let first = await words.race({ await feed.call(0) != nil }, interrupts: { mayDrop && gate.isOpen }, cut: { gate.drop() })
        if first.cut { return .dropped }
        let ran = first.value ? await batch.run(feed, ownerSpoke: first.spoken) : nil
        return .read(await reading, batch: ran)
    }

    /// Reads one response to its end, handing over its calls.
    private static func read(
        _ stream: AsyncThrowingStream<ResponseStreamEvent, Error>, maxForwarded: Int, host: any PlannerHost,
        gate: ResponseGate, feed: PlannerCallFeed
    ) async -> Result<PlannerResponse, Error> {
        do {
            let response = try await PlannerResponse.collect(
                stream, maxForwarded: maxForwarded, use: { gate.use() }, onCall: { feed.append($0) },
                onStart: { await host.actionComing() }, onText: { await host.replyDelta($0) }
            )
            feed.finish(whole: response.stopReason == "tool_use")
            return .success(response)
        } catch {
            gate.use() // a failed request is reported, not sent again, unless the words were first
            feed.finish(whole: false)
            return .failure(error)
        }
    }

    /// The conversation a run with the host's observation opens with.
    static func opening(
        goal: String, context: PlannerBackground, alreadyDone: String?, observation: PlannerObservation, mode: PlannerMode
    ) -> PlannerConversation {
        var conversation = PlannerConversation()
        conversation.appendUser([.text(PlannerPrompt.firstTurn(goal: goal, context: context, alreadyDone: alreadyDone, observed: true, mode: mode))])
        conversation.appendAssistant([PlannerPrompt.observationCall])
        conversation.appendUser([PlannerPrompt.observationResult(observation.frame, screenText: observation.screenText)])
        return conversation
    }

    /// A frame the model can be shown and its coordinates mapped from.
    static func isUsable(_ frame: CapturedFrame) -> Bool {
        !frame.jpeg.isEmpty && frame.pixelWidth > 0 && frame.pixelHeight > 0
            && frame.pointsPerPixel.isFinite && frame.pointsPerPixel > 0
    }

    func request(model: String, _ conversation: PlannerConversation, mode: PlannerMode = .act, severalDisplays: Bool = false) -> MessageRequest {
        let profile = PlannerProfile.forModel(model)
        return MessageRequest(
            model: model,
            maxTokens: profile.maxTokens,
            // The tools and these rules are the same in every run, and the next one may be many minutes away.
            system: [.init(mode == .guide ? PlannerPrompt.guideSystem : PlannerPrompt.system, cacheBreakpoint: true, lastsAnHour: true)],
            messages: conversation.render(),
            tools: PlannerPrompt.tools(for: mode, severalDisplays: severalDisplays),
            effort: profile.effort,
            thinking: profile.thinking
        )
    }
}
