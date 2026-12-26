// OnlySkyKit — the turn's side of a `SessionEscalationHandling` handler (the planner, background tasks):
// the context it runs on, each action's richer result, and the limits checked between screenshots.
//
// Every closure of the context goes through one `EscalationBridge`: one call at a time, inert once the
// handler returned. The exceptions are the owner's words (`waitForInstruction`, `pendingInstructions`): the planner
// asks for them while a `wait` it may cut is still running, so they never queue behind it. A denial (gate or user) does not end the turn, so the planner may try another way;
// anything else that stops an action ends it, as on the executor route (a failed action is never retried).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

extension TurnRun {
    func runSessionEscalation(_ handler: any SessionEscalationHandling, route: Route) async {
        let handed = snapshotIsLive ? snapshot : nil
        let request = EscalationRequest(utterance: utterance, route: route, snapshot: handed)
        // The handler's `#N` (if any) refer to the table it was handed, not to an executor stream's.
        let streamSnapshot = modelSnapshot
        modelSnapshot = handed
        let bridge = EscalationBridge()
        inSessionEscalation = true
        await handler.run(request, in: makeEscalationContext(bridge))
        await bridge.close()
        endGuidedRun()
        inSessionEscalation = false
        screenshotReference = nil
        modelSnapshot = streamSnapshot
    }

    /// The actions already done for this request, and what the route that did them has to add.
    private func workDoneBefore() -> String? {
        let done = progress.withLock { $0.lines.isEmpty ? nil : TurnMemory.actionsLine($0.lines) }
        let parts = [done, control.firedAlert.map { _ in Messages.alertNote }, handOverNote].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    private func makeEscalationContext(_ bridge: EscalationBridge) -> EscalationContext {
        let session = self.session
        let control = self.control
        let over = Messages.turnOver
        return EscalationContext(
            mode: mode,
            screenUnavailable: snapshotIsLive ? nil : Messages.snapshotUnavailable(snapshotError ?? EscalationTableMissing()),
            excludedBundleIDs: deps.gate.policy.offLimitsBundleIDs,
            modelUnavailable: deps.modelUnavailableMessage,
            monthlyRefusal: { session.monthlyRefusal() },
            responded: { [self] in
                await bridge.call(closed: ()) { self.markOnce(.firstToken) }
            },
            mayRequest: { [self] in
                await bridge.call(closed: Optional(over)) { self.plannerMayRequest() }
            },
            modelIsAway: { [self] isAway in
                await bridge.call(closed: ()) {
                    self.progress.withLock { $0.isModelAway = isAway }
                    if isAway { session.emit(.aside(Messages.modelAway, done: true)) }
                }
            },
            refuseForSecureInput: { [self] in
                await bridge.call(closed: true) {
                    guard self.deps.secureInput.isEnabled else { return false }
                    self.ended = true
                    // A guide never acts but captures the screen and sends it: secure input protects what is on
                    // the screen while the owner types a secret, so a guide is refused too.
                    _ = self.stopForSecureInput(self.mode == .act ? Messages.secureInputOn : Messages.secureInputNoLook)
                    return true
                }
            },
            memoryNote: plannerNote(),
            preferences: preferences,
            alreadyDone: workDoneBefore(),
            asked: { [self] question in
                // A look's question opens nothing: what is said next is judged on its own.
                await bridge.call(closed: ()) { if self.admission != .look { self.askedQuestion = question } }
            },
            capturer: deps.capturer,
            perform: { [self] action, next in
                await bridge.call(closed: EscalationStep.stopped(over)) { await self.escalationStep(action, next: next) }
            },
            actionComing: { [self] in
                await bridge.call(closed: ()) { self.readTableAhead() }
            },
            prepareCapture: { [self] in
                await bridge.call(closed: CapturePreparation.stopped(over)) { await self.prepareCapture() }
            },
            prepareReading: { [self] in
                await bridge.call(closed: CapturePreparation.stopped(over)) { await self.prepareCapture(isLook: false) }
            },
            readText: { [self] bundleID in
                await bridge.call(closed: WindowText?.none) { await self.readWindowText(of: bundleID) }
            },
            preparedScreen: { [self] in
                await bridge.call(closed: PreparedObservation?.none) { await self.takePreparedScreen() }
            },
            openApps: { [self] in self.openAppNames() },
            endTurn: { [self] message in
                await bridge.call(closed: ()) { self.endEscalatedTurn(message) }
            },
            isCancelled: { [self] in self.isCancelled },
            speak: { [self] text in
                await bridge.call(closed: ()) { self.speak(text) }
            },
            fail: { [self] message in
                await bridge.call(closed: ()) { self.fail(message) }
            },
            skip: { message in
                await bridge.call(closed: ()) { session.emit(.skipped(message)) }
            },
            prepareBackground: { [self] task in
                await bridge.call(closed: [BackgroundWork]()) { await self.prepareBackground(task) }
            },
            launchBackground: { work, announcement, start in
                let onStarted = Self.backgroundStarted(session, control: control, announcement: announcement)
                return await bridge.call(closed: BackgroundLaunch.failed(over)) {
                    await session.launchBackground(work, start: start, isCancelled: { control.isCancelled }, onStarted: onStarted)
                }
            },
            confirm: { [self] summary, target in
                await bridge.call(closed: PlannerConfirmation.stopped) {
                    self.takeOverFromOwner()
                    return await self.confirmForPlanner(summary, target: target)
                }
            },
            dropApproval: { [self] in
                await bridge.call(closed: ()) { self.plannerApproval = nil }
            },
            replyStarted: { [self] in
                await bridge.call(closed: ()) { self.startReplyLine() }
            },
            replyDelta: { [self] text in
                await bridge.call(closed: ()) { self.appendReplyDelta(text) }
            },
            noteEnding: { [self] ending in
                await bridge.call(closed: ()) { self.plannerEnding = ending }
            },
            endEarly: { [self] reply, error, resumeNote in
                await bridge.call(closed: ()) { self.endEarly(reply: reply, error: error, resumeNote: resumeNote) }
            },
            performedCount: { [progress] in progress.withLock { $0.performed } },
            answer: { [self] text in
                await bridge.call(closed: ()) {
                    self.shownReply = text
                    self.speak(text)
                }
            },
            answerWithNote: { [self] reply, note in
                await bridge.call(closed: ()) { self.answerWithNote(reply, note: note) }
            },
            returnInstructions: { texts in
                session.returnInstructions(texts, for: control)
            },
            notePureAnswer: { [self] in
                await bridge.call(closed: ()) { self.pureAnswer = true }
            },
            pendingInstructions: { [self] in
                bridge.beside(closed: []) { self.takeOwnerWords() }
            },
            waitForInstruction: {
                await session.waitForInstruction(for: control)
            },
            tell: { [self] text in
                await bridge.call(closed: ()) {
                    guard !self.ended, !self.isCancelled else { return }
                    self.noteFirstWords()
                    if let shown = session.tellBeside(text) { self.told.append(shown) }
                }
            },
            observationsAllowed: session.plannerObservationsAllowed,
            observationRejected: { [self] text in
                await bridge.call(closed: ()) {
                    session.stopPlannerObservations()
                    if self.observationRejection == nil { self.observationRejection = Messages.scrub(text, maxLength: Messages.detailedErrorMaxLength) }
                }
            },
            guidanceStarted: { [self] in
                await bridge.call(closed: ()) { self.startGuidedRun() }
            },
            pointAt: { [self] point, note in
                await bridge.call(closed: ()) { self.showGuidancePoint(point, note: note) }
            },
            waitForOwner: { [self] in
                await bridge.call(closed: GuidanceWait.stopped) { await self.waitForOwnerStep() }
            },
            hasGuided: { [self] in
                await bridge.call(closed: false) { self.guided }
            },
            draw: { [self] change in
                await bridge.call(closed: ScreenDrawingAnswer.unavailable) { await self.draw(change) }
            },
            setAlert: { [self] alert in
                await bridge.call(closed: PlannerAlertAnswer.refused(.unavailable)) { await self.setAlert(alert) }
            }
        )
    }

    /// The session's note on the recent turns, after what this turn may not do.
    private func plannerNote() -> String? {
        let lines = [admission == .look ? Messages.lookOnlyNote : nil, session.plannerContext(for: utterance, now: timing.now())].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The owner's words the planner may take now (`Session.takeInstructions`). Runs beside a `wait` in progress. New
    /// words void an approval no action used: the planner tells the model so.
    private func takeOwnerWords() -> [String] {
        guard !ended, !isCancelled else { return [] }
        let words = session.takeInstructions(for: control)
        if !words.isEmpty {
            plannerApproval = nil
            ownersWords.withLock { $0.add(words) }
        }
        return words
    }

    /// A new model response starts: what was written live was narration of a step, not the reply.
    func startReplyLine() {
        guard !replyLine.isEmpty else { return }
        replyLine = ""
        session.emit(.replyPartial(""))
    }

    /// The reply so far, written live (whole, not the delta). Model text: shown as plain text only.
    func appendReplyDelta(_ text: String) {
        guard !text.isEmpty, !isCancelled, !ended else { return }
        noteFirstWords()
        replyLine = Messages.clip(replyLine + text, Self.maxReplyLineLength)
        session.emit(.replyPartial(Messages.scrub(replyLine, maxLength: Self.maxReplyLineLength)))
    }

    /// The longest live line kept: the planner's own bound per response (`Messages.maxReplyLength`).
    static let maxReplyLineLength = Messages.maxReplyLength

    /// The planner had replied when the turn stopped (a limit or an error in the extra round for late words,
    /// `PlannerReport.stopAfterReply`): the reply is the answer again (the stop had cleared the live line), the
    /// stop's reason a second line. The turn's error stays that reason.
    func answerWithNote(_ reply: String, note: String) {
        startReplyLine()
        shownReply = reply
        speak(Messages.replyWithNote(reply, note), voiced: told.last != reply)
    }

    /// The planner stopped before finishing (`EscalationContext.endEarly`): the reply only, never `.failed`;
    /// `error` is the turn's error in the journal.
    func endEarly(reply: String, error: String?, resumeNote: String?) {
        startReplyLine()
        speak(reply)
        shownReply = reply
        if let error, failure == nil { failure = error }
        if let resumeNote { progress.withLock { $0.incomplete = resumeNote } }
    }

    /// Runs on the session's consumer task, before any later update is handled. Kept for the task's
    /// lifetime: holds neither the turn nor the session.
    private static func backgroundStarted(
        _ session: Session, control: TurnControl, announcement: String?
    ) -> @Sendable () -> Void {
        { [weak session] in
            guard let session else { return }
            session.setState(.background, for: control)
            if let announcement { session.announceBackground(announcement) }
        }
    }

    /// A click or a move of the pointer the platform refused for what lies on top at its point, once: another app's window beside the one in
    /// front comes to the front, as with a click of the hand; another control than the table's row is judged itself. All of `act` runs again,
    /// the gate included. nil: not such a refusal, or nothing to do about it; the model is told, at the price of its next round.
    private func actAgain(_ action: Action, next: UpcomingAction) async -> StepResult? {
        guard mode == .act, !staleFromHands, !staleFromScreenChange, !isCancelled(for: action), Self.dropPoint(of: action) == nil,
              let point = Self.point(of: action), let why = platformRefusal, [PointRefusal.rowCovered, PointRefusal.otherApp].contains(why)
        else { return nil }
        if let window = await deps.frontWindow?.window(at: point), window.bundleID != snapshot.bundleID {
            guard !CaptureGuard.isExcluded(window.bundleID, by: excludedBundleIDs) else { return nil }
            guard case .proceed = await act(.open(app: window.appName), next: .nothing) else {
                openFailure = nil
                return isCancelled(for: action) ? .stop : nil
            }
        } else if why != PointRefusal.rowCovered {
            return nil
        }
        judgesWhatIsOnTop = true
        defer { judgesWhatIsOnTop = false }
        needsFreshSnapshot = snapshotIsLive
        return await act(action, next: next)
    }

    /// One action of the handler through `act`. Every action (all kinds) is judged on a table read right
    /// before it, never on the one read at screenshot time: a dialog that appeared while the model was
    /// thinking must not receive a `key return` judged against the old focus. The first action after a
    /// screenshot is also compared with what the model saw (`TurnRun+Act`).
    func escalationStep(_ action: Action, next: UpcomingAction = .nothing) async -> EscalationStep {
        guard !ended, !isCancelled(for: action) else { return .stopped(escalationStopReason) }
        if !Self.isWait(action) { takeOverFromOwner() }
        lastDenial = nil
        openFailure = nil
        undoneFailure = nil
        staleFromScreenChange = false
        staleFromHands = false
        // Another text than the dictated one: the model is told, and nothing is typed.
        if let message = changedDictation(action) { return .performed(.failed(message)) }
        needsFreshSnapshot = snapshotIsLive
        let failureBefore = failure
        let step: EscalationStep
        platformRefusal = nil
        var result = await act(action, next: next)
        if case .stale = result, let again = await actAgain(action, next: next) { result = again }
        switch result {
        case .proceed:
            // Refusals in a row are counted: `maxRefusedInARow` stop the turn.
            escalationStaleCount = 0
            step = .performed(.ok)
        case .endTurn:
            ended = true
            return .performed(.ok)
        case .stale where staleFromHands:
            // The owner moved something while the plan waited: looked at again, no strike.
            step = .performed(.staleTarget)
        case .stale:
            escalationStaleCount += 1
            guard escalationStaleCount < Self.maxRefusedInARow else {
                let message = staleFromScreenChange ? Messages.screenChangedTwice : Messages.staleTwice
                ended = true
                _ = stop(message)
                return .stopped(message)
            }
            // Nothing was done: the planner may look again and take another way.
            needsFreshSnapshot = snapshotIsLive
            step = .performed(.staleTarget)
        case .ownerSpoke:
            // The planner takes the words with its next request, which this result goes back with. The approval the
            // action had is gone too (`act`): the planner tells the model.
            step = .ownerSpoke
        case .stop:
            if let message = openFailure, !isCancelled {
                // The planner's `open_app` found no app, or its app did not come to the front: already in the
                // record; the planner is told and the turn goes on.
                openFailure = nil
                step = .performed(.failed(message))
                break
            }
            if let message = undoneFailure, !isCancelled {
                undoneFailure = nil
                // As a refusal: nothing was done, and so many in a row end the turn.
                escalationStaleCount += 1
                guard escalationStaleCount < Self.maxRefusedInARow else {
                    let message = Messages.actionFailed(message)
                    ended = true
                    _ = stop(message)
                    return .stopped(message)
                }
                needsFreshSnapshot = snapshotIsLive
                step = .performed(.failed(message))
                break
            }
            guard let denial = lastDenial, !isCancelled else {
                ended = true
                return .stopped(escalationStopReason)
            }
            // Already shown (`denied`, or the failed re-check after a confirmation) and in the record's
            // actions; the plan goes on, so it is not the turn's error (yet).
            stopReason = nil
            failure = failureBefore
            step = .denied(denial)
        }
        // Whatever this step returns, the planner's next move is another request: not with the turn's
        // spend already at the cap. The step reports `stopped`, so no request follows.
        if let limit = spendCapReached() {
            endEscalatedTurn(limit, beforeFinishing: true)
            return .stopped(limit)
        }
        return step
    }

    /// Before every planner capture (the first screen, a screenshot, a zoom): the time and spend limits without
    /// counting a step (screenshots and model requests between actions cost time and money too), then a fresh
    /// element table, so the caller sees the app that is in front now, then secure input (`endIfSecureInput`).
    /// The host then applies the capture guard to the table. Act mode and guide mode (dry-run) alike. `isLook`: the model
    /// will see this screen, so its next action is judged on it: the table is read before the picture is taken, never beside it, or what
    /// moves in between would pass for what the model saw.
    func prepareCapture(isLook: Bool = true) async -> CapturePreparation {
        if ended || isCancelled { return .stopped(escalationStopReason) }
        waitSawChange = false
        syncSpend()
        if let breach = budget.breach(now: watchdog.now()) {
            let message = limitMessage(breach)
            endEscalatedTurn(message, beforeFinishing: true)
            return .stopped(message)
        }
        // A screenshot is sent with the next request: not with the turn's spend already at the cap.
        if let limit = spendCapReached() {
            endEscalatedTurn(limit, beforeFinishing: true)
            return .stopped(limit)
        }
        await makeUpSettle()
        return await readTableForPlanner(isLook: isLook)
    }

    /// The longest text read of a window: a long book, or the scrollback of a terminal, goes no further.
    static let maxWindowText = 400_000

    /// The planner's `read_text`, once the window has been judged. The journal says how much was read, never what.
    func readWindowText(of bundleID: String) async -> WindowText? {
        guard let reader = deps.ui as? any WindowTextReading else { return nil }
        let text = try? await reader.windowText(of: bundleID, maxCharacters: Self.maxWindowText)
        let found = text.flatMap { $0.text.isEmpty ? nil : $0 }
        recorder.record.actions.append(Self.readTextLine)
        let read = found.map { found in
            tr("ok: \(found.text.count) caratteri", found.text.count == 1 ? "ok: 1 character" : "ok: \(found.text.count) characters")
                + (found.isComplete ? "" : tr(", non tutto", ", not all of it"))
        }
        recorder.record.outcomes.append(read ?? tr("nessun testo", "no text"))
        return found
    }

    static let readTextLine = "read_text"

    /// A fresh element table for a planner's screenshot. An empty one is not the end: an app still starting, or one
    /// whose elements were only just asked for, is read again every `emptyTablePollMs` for up to `emptyTableTimeoutMs`,
    /// once per app in a turn and said once on the bar. Still empty, the window in front goes with it, for the checks the
    /// table was for. An app with no window has nothing to be read, unless this turn has just opened one: only
    /// `noWindowTimeoutMs`, and nothing said. A stop, secure input or an excluded app in front ends the wait at once; OnlySky's own window in front
    /// is waited for (`waitForAnotherApp`), then all of this starts again.
    private func readTableForPlanner(isLook: Bool) async -> CapturePreparation {
        var start = timing.now()
        var reads = 0
        var timeoutMs = timing.emptyTableTimeoutMs
        while true {
            let readAt = timing.now()
            do {
                snapshot = try await deps.ui.snapshot(maxElements: timing.maxElements)
                snapshotReadAt = readAt
                snapshotIsLive = true
                needsFreshSnapshot = false
                if isLook {
                    screenshotReference = snapshot
                    ownerTouchedScreen = .no
                    session.noteLook(for: control)
                }
            } catch {
                let message = Messages.screenBeforeCaptureFailed(error)
                endEscalatedTurn(message)
                return .stopped(message)
            }
            guard !isCancelled else { return .stopped(escalationStopReason) }
            // Checked last, right before the capture: secure input may have come on since the run started.
            if let stop = endIfSecureInput() { return .stopped(stop) }
            if isBehindOwnWindow {
                switch await waitForAnotherApp() {
                case .anotherApp, .secureInput:
                    // Read, and checked, from the beginning.
                    (start, reads, timeoutMs) = (timing.now(), 0, timing.emptyTableTimeoutMs)
                    continue
                case .over: return .stopped(escalationStopReason)
                case .timedOut:
                    endEscalatedTurn(Messages.ownWindowStillInFront)
                    return .stopped(Messages.ownWindowStillInFront)
                }
            }
            guard snapshot.elements.isEmpty, !isExcludedApp(snapshot) else { return .ready(snapshot, front: .unknown) }
            guard !appsWaitedFor.contains(snapshot.bundleID) else { break }
            if reads == 0, !hasOpenedApp, await windowInFront() == .noWindow { timeoutMs = min(timeoutMs, timing.noWindowTimeoutMs) }
            let left = timeoutMs - elapsedMs(since: start)
            guard left > 0 else { break }
            reads += 1
            if reads == 2, timeoutMs == timing.emptyTableTimeoutMs { session.emit(.aside(Messages.waitingForApp(snapshot.appName), done: true)) }
            await timing.sleep(min(max(1, timing.emptyTablePollMs), left))
            guard !isCancelled else { return .stopped(escalationStopReason) }
        }
        appsWaitedFor.insert(snapshot.bundleID)
        let front = await windowInFront()
        guard !isCancelled else { return .stopped(escalationStopReason) }
        if let stop = endIfSecureInput() { return .stopped(stop) }
        return .ready(snapshot, front: front)
    }

    private func windowInFront() async -> WindowInFront {
        guard let locator = deps.frontWindow else { return .unknown }
        return await locator.frontWindow().map(WindowInFront.window) ?? .noWindow
    }

    private func openAppNames() -> [String] { session.openAppNames() }

    /// Secure keyboard input is on (a password field, Terminal's Secure Keyboard Entry): nothing is captured, and
    /// the run (act mode or a guide) ends with a written reply and the «continua» hint, which is returned.
    func endIfSecureInput() -> String? {
        guard deps.secureInput.isEnabled else { return nil }
        let message = Messages.secureInputMidRun(guided: mode != .act)
        endEscalatedTurn(message, beforeFinishing: true)
        return message
    }

    /// Before every planner request (`PlannerHost.mayRequest`): the turn's time or spend cap reached,
    /// the month's cap reached or its ledger unreadable, the turn cancelled or over, or an excluded app in
    /// the latest table → the turn ends with that reason, which is returned. A run of planner turns that
    /// never reaches `perform` or a screenshot is bounded this way too.
    func plannerMayRequest() -> String? {
        if isCancelled || ended { return escalationStopReason }
        syncSpend()
        let reason: String?
        // The turn's own limits stop it before finishing (a reply); the month's cap and an excluded app are
        // refusals (`.failed`).
        var beforeFinishing = true
        if let breach = budget.breach(now: watchdog.now()) {
            reason = limitMessage(breach)
        } else if let limit = spendCapReached() {
            reason = limit
        } else if let refusal = session.monthlyRefusal() {
            beforeFinishing = false
            progress.withLock { if $0.limit == nil { $0.limit = "monthly" } }
            reason = refusal
        } else if snapshotIsLive, isExcludedApp(snapshot) {
            // The latest table (read before the last screenshot or action) shows an excluded app.
            beforeFinishing = false
            reason = Messages.excludedApp
        } else {
            reason = nil
        }
        guard !isCancelled else { return escalationStopReason }
        guard let reason else { return nil }
        endEscalatedTurn(reason, beforeFinishing: beforeFinishing)
        return reason
    }

    /// Ends the turn: later actions of the handler are refused. `beforeFinishing`: a limit of the turn, said
    /// as the reply (`stopBeforeFinishing`); otherwise a visible `failed`.
    func endEscalatedTurn(_ message: String, beforeFinishing: Bool = false) {
        guard !ended else { return }
        ended = true
        if beforeFinishing { stopBeforeFinishing(message) } else { _ = stop(message) }
    }

    private var escalationStopReason: String {
        control.cancelReason ?? stopReason ?? Messages.turnOver
    }
}

/// Stands in for the reason when the table is not live but no read error was kept.
private struct EscalationTableMissing: Error, LocalizedError {
    var errorDescription: String? { tr("tabella degli elementi non disponibile", "the element table isn’t available") }
}
