// OnlySkyKit — the executor route: lines are parsed and acted on one by one while the stream continues.
//
// The executor cannot take words the owner says for the task meanwhile: the plan ends there (the model's stream is
// cancelled at once, an action in progress is never cut) and the same turn goes on with the planner
// (`goOnWithPlanner`), under the same budget.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

extension TurnRun {
    enum PlanEnd {
        case completed, stopped, stale
        /// The owner said something for this task.
        case ownerSpoke
        /// The answer broke off or was no plan: words instead of actions, too long, a line that cannot be read.
        case cutShort
        /// It would have typed another text than the one the owner dictated.
        case changedWords
    }

    /// Ends the plan's lines when the owner's words arrive.
    private struct OwnerSpoke: Error {}

    /// One plan, and on `staleTarget` exactly one more with a fresh snapshot; then stop.
    func runExecutor() async {
        if let snapshotError {
            fail(Messages.snapshotUnavailable(snapshotError))
            return
        }
        guard let executor = deps.executor else {
            fail(deps.modelUnavailableMessage)
            return
        }
        if let refusal = session.monthlyRefusal() {
            fail(refusal)
            return
        }
        var replanned = false
        while !isCancelled {
            switch await streamPlan(from: executor) {
            case .completed:
                guard leavesWork else { return }
                handOver = performedSteps.isEmpty ? "nothing-done" : "rest-left"
                handOverNote = Messages.restLeftToPlanner
                await goOnWithPlanner()
                return
            case .stopped:
                if leavesRest || takesCorrection() { await goOnWithPlanner() }
                return
            case .changedWords:
                handOver = "not-their-words"
                await goOnWithPlanner()
                return
            case .cutShort:
                guard mode == .act, canGoOnWithPlanner else {
                    fail(planFailure ?? Messages.planInterrupted)
                    return
                }
                handOver = "cut-short"
                handOverNote = Messages.restLeftToPlanner
                await goOnWithPlanner()
                return
            case .ownerSpoke:
                await goOnWithPlanner()
                return
            case .stale:
                if session.hasInstruction(for: control) {
                    await goOnWithPlanner()
                    return
                }
                guard !replanned else {
                    guard mayLeaveRest else {
                        fail(Messages.staleTwice)
                        return
                    }
                    // The table does not say what happens there: the planner, which sees the screen, goes on.
                    handOver = "stale-twice"
                    handOverNote = Messages.restLeftToPlanner
                    await goOnWithPlanner()
                    return
                }
                // A re-plan is one more request: not with the turn's spend already at the cap.
                if let limit = spendCapReached() {
                    stopBeforeFinishing(limit)
                    return
                }
                replanned = true
                guard await readAgain() else { return }
            }
        }
    }

    /// The owner's words came during the plan: the turn goes on with the planner, which gets the request the turn began
    /// with, what was done (`EscalationContext.alreadyDone`) and the words, still waiting in the queue
    /// (`pendingInstructions`). Steps, time and spend are the turn's and go on counting; the planner route's own checks
    /// come before any capture. With no planner the turn ends here and the words are the next one.
    func goOnWithPlanner() async {
        guard !isCancelled else { return }
        guard canGoOnWithPlanner else {
            leftForInstruction = true
            return
        }
        guard await readAgain(), !isCancelled else { return }
        await runEscalation(route: .executor)
    }

    var canGoOnWithPlanner: Bool { session.canPlan }

    /// The plan ended, in good order and without a word, short of what was asked (`UnfinishedPlan`).
    private var leavesWork: Bool {
        guard mode == .act, !isCancelled, failure == nil, shownReply == nil, !wasEscalated, canGoOnWithPlanner else { return false }
        return UnfinishedPlan.leavesWork(utterance, after: performedSteps)
    }

    /// A fresh table for the next model request, never an excluded app's. False: the turn has ended.
    func readAgain() async -> Bool {
        guard await refreshSnapshot() else { return false }
        guard isExcludedApp(snapshot) else { return true }
        fail(Messages.excludedApp)
        return false
    }

    /// Every line that does not parse is skipped. The unfinished tail is parsed only when the stream ended
    /// cleanly; after an error or a cancellation it is dropped.
    private func streamPlan(from executor: any ActionLineStreaming) async -> PlanEnd {
        modelSnapshot = snapshot
        defer { modelSnapshot = nil }
        let turn = ExecutorTurn(utterance: utterance, snapshot: snapshot, recentActions: recentActions, preferences: preferences)
        let ahead = prepared?.executor?.take(for: turn)
        prepared = nil
        if let ahead { executorAskedAheadMs = elapsedMs(since: ahead.askedAt) }
        let stream = ahead?.lines ?? executor.lines(for: turn)
        // Read beside the actions, so that the owner's words can cancel the model's request while nothing is coming.
        let (lines, pipe) = AsyncThrowingStream.makeStream(of: String.self, throwing: Error.self)
        let reader = Task {
            do {
                for try await element in stream { pipe.yield(element) }
                pipe.finish()
            } catch {
                pipe.finish(throwing: error)
            }
        }
        let watch = Task { [session, control] in
            await session.waitForInstruction(for: control)
            guard !Task.isCancelled else { return }
            pipe.finish(throwing: OwnerSpoke())
            reader.cancel()
        }
        defer {
            reader.cancel()
            watch.cancel()
        }
        var feeder = ExecutorLineFeeder()
        do {
            for try await element in lines {
                guard !isCancelled else { return .stopped }
                markOnce(.firstToken)
                for result in feeder.feed(element) {
                    markOnce(.firstLine)
                    if let end = await handle(result) { return end }
                }
            }
        } catch is OwnerSpoke {
            return isCancelled ? .stopped : .ownerSpoke
        } catch {
            guard !isCancelled else { return .stopped }
            if case .malformedStream? = error as? ClaudeError {
                planFailure = modelFailure(error)
                return .cutShort
            }
            fail(modelFailure(error))
            return .stopped
        }
        guard !isCancelled else { return .stopped }
        for result in feeder.finishCleanly() {
            markOnce(.firstLine)
            if let end = await handle(result) { return end }
        }
        return session.hasInstruction(for: control) ? .ownerSpoke : .completed
    }

    /// A request that found no key says why: the key is read at the first request, so «missing» or «the
    /// Keychain would not give it» is known only now.
    func modelFailure(_ error: Error) -> String {
        if case .missingKey? = error as? ClaudeError {
            return deps.keyUnavailableMessage?() ?? deps.modelUnavailableMessage
        }
        return Messages.model(error)
    }

    private func handle(_ result: Result<Action, ActionParseError>) async -> PlanEnd? {
        switch result {
        case .failure(let error) where error.startedWithVerb:
            // A line that begins with a DSL verb but does not parse (a raw line break inside a quoted
            // `type`, an over-long text): what follows may be its continuation, read as actions of their
            // own. The plan ends here; the journal records the fact, not the line.
            planFailure = Messages.planInterrupted
            return .cutShort
        case .failure(let error):
            // Prose or a blank line: skipped, the plan goes on.
            session.emit(.skipped(Messages.invalidLine(error)))
            return nil
        case .success(.clickPoint), .success(.pointerClick), .success(.drag), .success(.movePointer):
            // Coordinates are the vision planner's: the executor only sees the element table, and the gate
            // could only judge the smallest element around the point.
            session.emit(.skipped(Messages.clickPointReserved))
            return nil
        case .success(let action):
            // Words accepted during the last action: the lines already here are not run.
            if session.hasInstruction(for: control) { return .ownerSpoke }
            if mode == .act, canGoOnWithPlanner, let note = changedDictation(action) {
                handOverNote = note
                return .changedWords
            }
            switch await act(action) {
            case .proceed: return nil
            case .endTurn: return .completed
            case .stop: return .stopped
            case .stale: return .stale
            case .ownerSpoke: return .ownerSpoke
            }
        }
    }
}
