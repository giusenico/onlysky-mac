// OnlySkyKit — one action: (the owner's hands: `OwnerHands`) → (the owner is speaking: `SpeechHold`) → limits → target → gate → (confirmation) →
// willPerform → perform → performed → settle.
//
// Dry-run never calls `perform`, never asks for confirmation, never sleeps or waits for the screen, and
// never re-reads it. In act mode, after any outcome other than `.ok` the rest of the plan stops: later
// lines assume the earlier one took effect. `.failed` is never retried (an uncertain press included).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

enum StepResult: Equatable {
    /// Go on with the next action.
    case proceed
    /// The plan ended normally (`done`, `ask`, a completed escalation).
    case endTurn
    /// The plan stops here (denied, failed, limit, cancelled); the reason is already reported.
    case stop
    /// The target changed (`staleTarget`): the caller may re-plan once.
    case stale
    /// Not performed: the owner's words, accepted while it was held, come first (`SpeechHold`).
    case ownerSpoke
}

extension TurnRun {
    /// `next`: what is planned right after this one (`SettlePace`). It is judged when its own turn comes.
    func act(_ planned: Action, next: UpcomingAction = .nothing) async -> StepResult {
        var action = planned
        // A confirmation's grace never outlives the action it approved; nor does what it approved.
        defer {
            session.endActivityGrace(for: control)
            actionApproved = false
            approvedCode = nil
            approvedTable = nil
            confirmationIndex = nil
            pointCheck = nil
            dropCheck = nil
        }
        // The planner's approved `request_confirmation` is consumed by this action, whatever happens to it; it
        // covers it only on the control the owner saw (`covers`). A `wait` acts on nothing and leaves it.
        let approval = Self.isWait(action) ? nil : takePlannerApproval()
        guard !isCancelled(for: action) else { return .stop }
        if case .done = action { return .endTurn }
        if refusesToAct(action) {
            recordSkipped(action, .lookOnly, Messages.lookOnly)
            session.emit(.skipped(Messages.lookOnly))
            lastDenial = Messages.lookOnly
            return stop(Messages.lookOnly, emitting: false)
        }
        // Before everything that judges it: what runs after the hold is judged on the screen as it is then.
        guard case .quiet(let waitedForHands) = await restHands(before: action), !isCancelled(for: action) else { return .stop }
        if chosenBeforeHands(action) { return .stale }
        if await heldForWords(action, waitedForHands: waitedForHands, approved: approval != nil) { return .ownerSpoke }
        guard !isCancelled(for: action) else { return .stop }

        // A `wait` does nothing on the Mac: it costs time (and the request that asked for it money), never a step.
        syncSpend()
        if let breach = budget.breach(now: watchdog.now()) {
            return stopBeforeFinishing(limitMessage(breach))
        }
        if mode == .act, Self.usesScreen(action) {
            await makeUpSettle(before: action)
            guard !isCancelled(for: action) else { return .stop }
        }
        let plannedFor = snapshotIsLive ? snapshot.bundleID : nil
        if mode == .act, Self.isPointAction(action) {
            // A coordinate action is hit-tested on the screen as it is now, and the actor checks the app
            // against that same table.
            guard await refreshBeforeAction(failure: Messages.screenBeforeClickFailed) else { return .stop }
        } else if Self.usesScreen(action), needsFreshSnapshot || (mode == .act && snapshotIsLive && !snapshotIsFresh) {
            // Every action is judged on the screen as it is now: focus may have moved while the user spoke
            // or the model answered (a sheet, a page calling focus(), the owner's click). `#N` from the
            // older table are re-resolved by identity in the fresh one (`TargetResolver`).
            guard await refreshBeforeAction() else { return .stop }
        }
        // OnlySky's own window came to the front: waited for, then judged on the table read after it. An app opened while the owner writes in
        // OnlySky's field would take the keyboard from under their fingers; it depends on no app in front.
        let opensApp = if case .open = action { true } else { false }
        if Self.touchesFrontmostApp(action) ? isBehindOwnWindow || ownFieldIsOpen : opensApp && ownFieldIsOpen,
           let result = await waitOutOwnWindow(before: action, plannedFor: opensApp ? nil : plannedFor, approved: approval != nil) { return result }
        // The frontmost app became excluded mid-run (the turn started elsewhere): nothing acts on it and the
        // plan ends here, so no further model request (re-plan, the planner's next step) carries its table.
        if snapshotIsLive, Self.touchesFrontmostApp(action), isExcludedApp(snapshot) {
            recordSkipped(action, .excludedApp, Messages.excludedApp)
            return stop(Messages.excludedApp)
        }
        // The rest of a plan that opened an app is for that app («aprimi una nuova finestra su Firefox», a web search).
        if mode == .act, snapshotIsLive, let opened = opensForMoreIn, Self.touchesFrontmostApp(action), snapshot.bundleID != opened.bundleID {
            let message = Messages.leftOpenedApp(opened.name)
            recordSkipped(action, .notFrontmost, message)
            return stop(message)
        }
        if let alertOrder, isElsewhere(action) { return stopElsewhere(action, alertOrder) }
        // The planner's `open_app` of an excluded app (by its name; one that comes to the front under another
        // name ends the turn once it is there, `waitForOpenedApp`).
        if inSessionEscalation, case .open(let app) = action, OpenedApp.namesExcludedApp(app, excluded: excludedBundleIDs) {
            recordSkipped(action, .excludedApp, Messages.excludedApp)
            return stop(Messages.excludedApp)
        }
        // `open` is left out: it lands on no element of the screen the model saw, and the app it brings to
        // the front is its expected result, not a change the model missed.
        if mode == .act, Self.touchesFrontmostApp(action), let reference = screenshotReference {
            // The planner's first action after a screenshot: the model chose it on that screen. Another app
            // in front, or (for what lands on the focus) another focused element, means it would land
            // somewhere the model never saw. The reference stays until the screen matches again or a new
            // screenshot replaces it; after a match, later changes are the planner's own actions' doing.
            guard Self.sameScreen(reference, snapshot, for: action) else {
                session.emit(.skipped(Messages.screenChangedSinceScreenshot))
                recorder.append(action, outcome: .staleTarget)
                noteReason(.screenChangedSinceScreenshot, Messages.screenChangedSinceScreenshot)
                staleFromScreenChange = true
                return .stale
            }
            screenshotReference = nil
        }

        guard isStillNumbered(action, on: snapshot) else {
            recorder.append(action, outcome: .staleTarget)
            return .stale
        }
        var target: UIElement?
        let last = performedSteps.dropFirst(stepsBeforeModelSnapshot).last { $0.target != nil }?.target
        switch TargetResolver.resolve(action, in: snapshot, modelSnapshot: modelSnapshot, last: last) {
        case .missing(let id):
            session.emit(.skipped(Messages.missingElement(id)))
            recordSkipped(action, .elementMissing, Messages.missingElement(id))
            return .proceed
        case .stale(let id):
            session.emit(.skipped(Messages.changedElement(id)))
            recorder.append(action, outcome: .staleTarget)
            noteReason(.elementChanged, Messages.changedElement(id))
            return .stale
        case .target(let resolved):
            target = SoundKey(action) == nil ? resolved : nil
            // From here on `#N` is of this table: what is judged, shown and pressed is one control.
            action = TargetResolver.action(action, on: target)
        }
        // A point the table does not identify (nothing there, or a plain container): the control really under
        // it, by live hit-test, is what the gate judges and what the click must still find (`PointCheck`). A
        // drag: both ends, always live (`DropCheck`).
        if case .stopped = await lookUpPoints(action, target: &target) { return .stop }

        // Without a readable screen an input action would go to whatever app is in front, unchecked.
        if mode == .act, !snapshotIsLive, Self.needsFrontmostApp(action) {
            let message = Messages.inputWithoutScreen(action, snapshotError)
            recordSkipped(action, .screenUnreadable, message)
            return stop(message)
        }
        // Secure keyboard input on: the double Escape could not reach OnlySky, so no input action runs (the
        // actor would refuse it too); asked before the gate, so no decider is paid for it.
        if mode == .act, Self.needsFrontmostApp(action), deps.secureInput.isEnabled {
            recordSkipped(action, .secureInput, Messages.secureInputOn)
            return stopForSecureInput()
        }

        if mode == .act, Self.isWait(action) { session.letHandsWork(for: control) }
        session.setState(.acting, for: control)
        action = spaced(action)
        let judgement = await evaluate(action, target: target)
        guard !isCancelled(for: action) else { return .stop }

        switch judgement.verdict {
        case .allow:
            // A decider's answer can take seconds: a key or text for the focused element is judged again on
            // the screen as it is now if the table aged meanwhile. `#N`, and a point on a control of the table, are that very element for the
            // platform; one that the table leaves out it knows by its name, which may be that of every row.
            let isByName = dropCheck == nil && pointCheck?.expected.map { !TargetResolver.isAlone($0, in: snapshot) } == true
            if mode == .act, snapshotIsLive, TargetResolver.isFocusAction(action) || isByName, !snapshotIsFresh {
                switch await recheckFocus(action, judged: target) {
                case .ready(let refreshed): target = refreshed
                case .changed:
                    session.emit(.skipped(Messages.focusChangedBeforeAction))
                    recorder.append(action, outcome: .staleTarget)
                    noteReason(.focusChangedDuringCheck, Messages.focusChangedBeforeAction)
                    return .stale
                case .stopped: return .stop
                }
            }
            if let approval {
                let now = await otherText(than: approval, sentBy: action, target: target)
                guard !isCancelled else { return .stop }
                guard let now else { break }
                guard case .approved(let refreshed) = await confirm(action, target: target, reason: Messages.sendsOtherText, code: Self.otherTextCode, sent: now) else {
                    typedRunAfterRefusal(action)
                    return .stop
                }
                target = refreshed
                action = TargetResolver.action(action, on: refreshed)
            }
        case .deny(let reason):
            session.emit(.denied(action, reason))
            recorder.appendDenied(action, reason: reason, target: target)
            noteReason(.denied, reason)
            lastDenial = reason
            typedRunAfterRefusal(action)
            return stop(Messages.denied(reason), emitting: false)
        case .confirm(let reason):
            if mode == .dryRun {
                emitActionTarget(action, target: target)
                session.emit(.willPerform(action, frame: Self.frame(for: action, target: target)))
                session.emit(.skipped(Messages.dryRunConfirmation(reason)))
                noteConfirmation(code: judgement.code, reason: reason, waitMs: 0, result: .dryRun)
                recorder.append(action, outcome: tr("dryRun: richiederebbe conferma — \(reason)", "dryRun: would ask for approval — \(reason)"), target: target)
                markOnce(.executed)
                return .proceed
            }
            var coverage = PlannerApproval.Coverage.none
            if let approval { coverage = await self.coverage(of: action, by: approval, target: target, code: judgement.code, reason: reason) }
            guard !isCancelled else { return .stop }
            if coverage == .full {
                // The owner just approved this very control, or this very send, on the planner's panel: not asked twice. Still
                // judged (a denial above stays a denial) and still checked by the platform at the click.
                noteConfirmation(code: judgement.code, reason: reason, waitMs: 0, result: .approved, via: Self.plannerRequestedCode)
                actionApproved = true
                approvedCode = judgement.code
                return await execute(action, target: target, next: next)
            }
            let sent: FieldText? = if case .otherText(let now) = coverage { now } else { nil }
            guard case .approved(let refreshed) = await confirm(action, target: target, reason: reason, code: judgement.code, sent: sent) else {
                typedRunAfterRefusal(action)
                return .stop
            }
            target = refreshed
            action = TargetResolver.action(action, on: refreshed)
        }
        return await execute(action, target: target, next: next)
    }

    /// A turn that may only look (`Admission.look`) does nothing on the Mac, whatever the model asks: it waits and
    /// talks. Before any judgement, so nothing is asked of the owner either.
    private func refusesToAct(_ action: Action) -> Bool {
        guard admission.isOnlyTalk else { return false }
        switch action {
        case .wait, .say, .ask, .done: return false
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .movePointer, .type, .key, .holdKey, .scroll, .open, .escalate: return true
        }
    }

    enum FocusRecheck {
        case ready(UIElement?)
        case changed
        case stopped
    }

    /// After an `.allow` that took long: a fresh read, the focused element, or what is under the point, (and its window) still the one
    /// judged, and the deterministic layers still allowing it. Anything else: changed, not performed. A ⌘/⌃
    /// chord (an app-level shortcut) needs the same app only: a page loading changes the window title and
    /// moves the focus between nothing, the web area and a field, and the shortcut does not care. It is
    /// judged again on the fresh focused element (a password field that took the focus still refuses ⌘V).
    private func recheckFocus(_ action: Action, judged target: UIElement?) async -> FocusRecheck {
        let judgedTable = snapshot
        guard await refreshSnapshot() else { return .stopped }
        guard !isCancelled else { return .stopped }
        let refreshed: UIElement?
        if TargetResolver.isAppLevelChord(action) {
            guard snapshot.bundleID == judgedTable.bundleID else { return .changed }
            refreshed = TargetResolver.focusedElement(in: snapshot)
        } else if let point = Self.point(of: action) {
            guard case .some(let element) = await revalidatePoint(action, at: point, approved: target, approvedIn: judgedTable, in: snapshot) else {
                return .changed
            }
            refreshed = element
        } else {
            guard case .some(let element) = TargetResolver.revalidate(action, approved: target, approvedIn: judgedTable, in: snapshot) else {
                return .changed
            }
            refreshed = element
        }
        let verdict = await evaluateDeterministically(action, target: refreshed).verdict
        guard !isCancelled else { return .stopped }
        return verdict == .allow ? .ready(refreshed) : .changed
    }

    // MARK: - Execution

    private func execute(_ action: Action, target: UIElement?, next: UpcomingAction) async -> StepResult {
        if !Self.isWait(action) { waitSawChange = false }
        switch action {
        case .say(let text):
            speak(text)
            shownReply = text
            recorder.append(action, outcome: .ok)
            recentActions.append(ActionParser.render(action))
            return .proceed
        case .ask(let text):
            speak(text)
            shownReply = text
            recorder.append(action, outcome: .ok)
            askedQuestion = Messages.scrub(text)
            return .endTurn
        case .done:
            return .endTurn
        case .escalate:
            recorder.append(action, outcome: "escalate")
            return await runEscalation(route: .executor) ? .endTurn : .stop
        case .wait(let milliseconds):
            return await wait(action, milliseconds: milliseconds)
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .movePointer, .type, .key, .holdKey, .scroll, .open:
            return await perform(action, target: target, next: next)
        }
    }

    private func perform(_ action: Action, target: UIElement?, next: UpcomingAction) async -> StepResult {
        emitActionTarget(action, target: target)
        session.emit(.willPerform(action, frame: Self.frame(for: action, target: target)))
        guard mode == .act else {
            recorder.append(action, outcome: "dryRun", target: target)
            recordTypedRun(action, performed: true, target: target)
            markOnce(.executed)
            return .proceed
        }
        // Last check: a double Escape during the gate, the confirmation or a snapshot read stops it here.
        guard !isCancelled else { return .stop }
        dropTableAhead()
        // The settle after it, and the planner's screenshot, begin with a capture.
        (deps.capturer as? any CapturePreparing)?.prepareToCapture()
        let appBefore = snapshotIsLive ? snapshot.bundleID : ""
        // The in-process AXUIReader snapshot, never a stand-in: with nil the actor skips its app check. An
        // approved `#N` runs against the table the user approved (the platform re-reads that row's element).
        let table = approvedTable ?? (snapshotIsLive ? snapshot : nil)
        // What is marked on the screen was marked on the screen of before.
        if !Self.isWait(action) {
            session.clearMarks()
            session.numbersGiveWay()
        }
        // The app's cursor went to the target on `willPerform`: it must not be what the platform hits.
        await clearOverlays(for: action, table: table)
        guard !isCancelled else { return .stop }
        // A new text goes only over the one it was made of.
        if let isStillSelected = replacing?.isStillSelected, !(await isStillSelected()) {
            recorder.append(action, outcome: .staleTarget, target: target)
            return .stale
        }
        guard !isCancelled else { return .stop }
        var outcome: ActionOutcome
        let tester = deps.actor as? any PointHitTesting
        if let spot = dropCheck?.spot, let tester {
            // As below, on another app's window. A page may show where to drop only while something is dragged over it: once the owner
            // approved the drop on that page, the page is enough. In a list of chats or of folders it is not: they change places.
            let onPage = actionApproved && approvedCode == GateReasonCode.dropUpload.rawValue && deps.gate.isBrowser(spot.bundleID)
            outcome = await tester.perform(action, snapshot: table, expectedAtPoint: pointCheck?.expected, drop: spot, anywhereInWindow: onPage)
        } else if let dropCheck, let tester {
            // Both ends must still be what the gate judged (or nothing identifiable) when the button goes down
            // and when it is released.
            outcome = await tester.perform(action, snapshot: table, expectedAtPoint: pointCheck?.expected, expectedAtDrop: dropCheck.expected)
        } else if let pointCheck, let tester {
            // The click runs only while the control judged (or nothing identifiable) is still at the point;
            // the judged table catches an app switch in between.
            outcome = await tester.perform(action, snapshot: table, expectedAtPoint: pointCheck.expected)
        } else {
            outcome = await deps.actor.perform(action, snapshot: table)
        }
        if mayOpenSite, case .open(let app) = action, MissingApp.isAnswer(outcome), KnownSites.address(of: app) != nil {
            // No such app, but a website that everybody calls so: nothing failed.
            recorder.append(action, outcome: outcome, target: target)
            siteInstead = app
            return .stop
        }
        recordTypedRun(action, performed: outcome == .ok, target: target)
        noteTypedEnd(action, performed: outcome == .ok, target: target)
        if outcome == .ok {
            noteDraft(action, target: target)
            noteSelection(action, target: target)
        }
        session.endActivityGrace(for: control)
        if outcome == .staleTarget, actionApproved {
            // Nothing was performed: what the user approved is gone, relabelled or moved. Not re-planned.
            noteApprovalVoided(at: "platform")
            return denyChangedAfterApproval(action, target: target)
        }
        markOnce(.executed)
        // The planner's `open_app` is done only once its app is in front: the planner's next move is a
        // screenshot, which must show that app. So is an open with a key for that app after it (`opensForMore`),
        // whose window must be there too.
        var opening: String?
        if outcome == .ok, inSessionEscalation || opensForMore, case .open(let app) = action { opening = app }
        // Told at once, while the screen still settles; an open whose app is waited for, only when that is known.
        if opening == nil { session.emit(.performed(action, outcome)) }
        // The settle compares captured frames: not while secure keyboard input is on (a click that focused a
        // password field), as in a guide's wait.
        if outcome == .ok, !isCancelled, !deps.secureInput.isEnabled, SoundKey(action) == nil {
            if await settle(after: action, next: next) { markOnce(.settled) }
        }
        var arrival: OpenedApp.Arrival?
        if let app = opening, !isCancelled {
            let result = await waitForOpenedApp(app, leaving: appBefore)
            if result == .notFrontmost {
                outcome = .failed(Messages.openedAppNotFrontmost(app))
            } else {
                arrival = result
                if opensForMore, result == .frontmost, !deps.secureInput.isEnabled {
                    _ = await deps.settler.waitForSettle(timeoutMs: timing.settleTimeoutMs)
                }
            }
        }
        if opening != nil { session.emit(.performed(action, outcome)) }
        recorder.append(action, outcome: outcome, target: target)
        if outcome == .staleTarget {
            platformRefusal = await tester?.lastRefusal()
            noteReason(.actorStale, platformRefusal)
        } else if SecureInputProbe.isRefusal(outcome) {
            noteReason(.secureInput, Messages.secureInputOn)
        } else if case .open(let app) = action, case .failed(let message) = outcome, Messages.says(message, Messages.openedAppNotFrontmost(app)) {
            noteReason(.notFrontmost, Messages.openedAppNotFrontmost(app))
        }
        recentActions.append("\(ActionParser.render(action)) → \(Self.describe(outcome))")
        if case .open = action, outcome == .ok { hasOpenedApp = true }
        if outcome == .ok {
            noteProgress(action, target: target, dropTarget: dropCheck?.target.element, dropApp: dropCheck?.appName)
            performedSteps.append((action, target))
        }
        guard !isCancelled else { return .stop }
        switch outcome {
        case .ok:
            needsFreshSnapshot = snapshotIsLive
            if let arrival { return finishOpen(arrival) }
            return .proceed
        case .staleTarget:
            return .stale
        case .failed where SecureInputProbe.isRefusal(outcome):
            return stopForSecureInput()
        case .failed(let message):
            if inSessionEscalation, case .open = action {
                // Not found, or not in front: the planner is told and may try another name or way.
                openFailure = message
                return .stop
            }
            if mayLeaveRest, case .open(let app) = action, MissingApp.isAnswer(outcome) {
                leavesRest = true
                handOverNote = Messages.missingAppLeftToPlanner(app)
                return .stop
            }
            if inSessionEscalation || mayLeaveRest, await tester?.lastFailureDidNothing() == true {
                if inSessionEscalation {
                    undoneFailure = message
                } else {
                    leavesRest = true
                    handOverNote = Messages.undoneLeftToPlanner(message)
                }
                return .stop
            }
            return stop(Messages.actionFailed(message))
        }
    }

    /// `.actionTarget` for the element `action` lands on, when Kit knows it (`actionTargetEvent`).
    func emitActionTarget(_ action: Action, target: UIElement?) {
        if let event = Self.actionTargetEvent(for: action, target: target) { session.emit(event) }
    }

    /// A target's label shown to the app: at most this many characters, on one line.
    static let actionTargetLabelLength = 200

    /// The target's label (one line, clipped; nil when blank, or when it holds the text a `type` writes) and
    /// its Accessibility role (nil when blank); nil without a target or with neither.
    static func actionTargetEvent(for action: Action, target: UIElement?) -> SessionEvent? {
        guard let target else { return nil }
        var label: String? = TurnMemory.clip(target.label, actionTargetLabelLength)
        if label?.isEmpty == true { label = nil }
        if case .type(_, let text) = action, let shown = label, Self.mayHold(shown, typed: text) { label = nil }
        let role = target.role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard label != nil || !role.isEmpty else { return nil }
        return .actionTarget(label: label, role: role.isEmpty ? nil : role)
    }

    /// Whether `label` shows what is being typed (a field whose title echoes its text): the typed text, at
    /// least 3 characters once trimmed, inside the label (case ignored).
    private static func mayHold(_ label: String, typed text: String) -> Bool {
        let typed = TurnMemory.clip(text, Int.max).lowercased()
        guard typed.count >= 3 else { return false }
        return label.lowercased().contains(typed)
    }

    /// The approved element changed before the action ran: denied, nothing performed.
    func denyChangedAfterApproval(_ action: Action, target: UIElement?, note: String = Messages.changedAfterApproval) -> StepResult {
        session.emit(.denied(action, note))
        recorder.appendDenied(action, reason: note, target: target)
        noteReason(.changedAfterApproval, note)
        lastDenial = note
        return stop(Messages.denied(note), emitting: false)
    }

    /// Secure input is on: the turn ends with one line, shown and spoken (`secureInputNoLook` for a guide).
    func stopForSecureInput(_ message: String = Messages.secureInputOn) -> StepResult {
        speak(message)
        return stop(message, emitting: false)
    }

    /// The turn's reply: written at once (`.spoke`) and, when replies are spoken, said (never waited for), unless the
    /// planner had just told it. `voiced: false` writes it only (a stop the owner caused: OnlySky never talks over a stop
    /// word, a barge-in or the owner's hands).
    func speak(_ text: String, voiced: Bool = true) {
        lastReply = text
        // «Guardo lo schermo.» says what OnlySky does, it answers nothing.
        if !Messages.says(text, Messages.plannerStarting) { noteFirstWords() }
        session.emit(.spoke(text))
        // Said already, in one go or in several.
        if voiced, !told.indices.contains(where: { told[$0...].joined(separator: " ") == text }) { session.say(text) }
    }

    // MARK: - Gate

    /// The safety gate's verdict on the current table with its reason code, plus Kit's own rule: a `click x y`
    /// on a point neither the table nor the live hit-test identifies (`ClickTarget`) needs confirmation
    /// whatever a decider would score, in the strict profile and, in both profiles, in sensitive apps and
    /// terminals (`forcesPointConfirmation`). In the relaxed profile such a click gets the gate's verdict like
    /// any other action. (Return, enter or space with no known focused element is the gate's own rule.)
    func evaluate(_ action: Action, target: UIElement?) async -> GateJudgement {
        if let judgement = await judgeReplacement(action, target: target) { return judgement }
        // Over the monthly cap (or with an unreadable ledger) the risk scorer is not asked, as it costs a
        // request: an action it would score gets the gate's "decider unavailable" confirmation instead.
        guard session.monthlyRefusal() == nil else {
            return await evaluate(action, target: target, with: SafetyGate(policy: deps.gate.policy, scorer: MonthlyCapScorer()))
        }
        return await evaluate(action, target: target, with: deps.gate)
    }

    /// The same verdict from the deterministic layers only: the gate's policy without the decider, plus
    /// Kit's rules. Never calls a model.
    func evaluateDeterministically(_ action: Action, target: UIElement?) async -> GateJudgement {
        if let judgement = await judgeReplacement(action, target: target) { return judgement }
        return await evaluate(action, target: target, with: SafetyGate(policy: deps.gate.policy))
    }

    /// The gate's own rule for a text that takes the place of the owner's; nil: judged like any other.
    private func judgeReplacement(_ action: Action, target: UIElement?) async -> GateJudgement? {
        guard let replacing, case .type(nil, _) = action,
              let decision = await deps.gate.decideReplacement(
                  of: replacing.original, with: replacing.text, target: target, context: gateContext(for: action, target: target)
              ) else { return nil }
        return judgement(of: decision)
    }

    private func evaluate(_ action: Action, target: UIElement?, with gate: SafetyGate) async -> GateJudgement {
        let context = gateContext(for: action, target: target)
        if dropCheck?.isRefused == true {
            return GateJudgement(verdict: .deny(Messages.dropRefused), code: GateReasonCode.excludedApp.rawValue)
        }
        // A drag is judged on both ends; without a drop target (no live table) Core asks.
        let drop = dropCheck?.target
        if Self.asksOnUnknownPoint(action), !ClickTarget.identifies(target), Self.forcesPointConfirmation(gate.policy, context: context) {
            // An unknown point: no element, or a container that may hold an unlisted control. The decider
            // cannot judge what it cannot see, so the policy's own rules (app exclusions, sensitive apps,
            // the container's label) still apply and the user decides whatever a score says.
            let known = Messages.unidentifiedPoint(in: target)
            let policyOnly = SafetyGate(policy: gate.policy, scorer: NoRiskScorer())
            let decision = await policyOnly.decide(action, target: target, context: context)
            let judged = judgement(of: decision)
            // After an approval only the policy's part is compared: the container named in the text may
            // differ between two reads of a page.
            switch judged.verdict {
            case .deny:
                return judged
            case .allow:
                return GateJudgement(verdict: .confirm(known), code: Self.unidentifiedPointCode, recheckKey: .confirm(Self.unidentifiedPointCode))
            case .confirm(let reason):
                return GateJudgement(
                    verdict: .confirm("\(known) — \(reason)"), code: decision.reasonCode,
                    recheckKey: .confirm("\(Self.unidentifiedPointCode) — \(reason)")
                )
            }
        }
        if let drop, !ClickTarget.identifies(target) || !ClickTarget.identifies(drop.element),
           Self.forcesPointConfirmation(gate.policy, context: context) || Self.dropForcesConfirmation(gate.policy, drop, context: context) {
            // A drag with an end nothing identifies, where an unknown point always asks (strict, a sensitive
            // app, a terminal): the policy's own rules, then the owner decides.
            let policyOnly = SafetyGate(policy: gate.policy, scorer: NoRiskScorer())
            let judged = judgement(of: await policyOnly.decide(action, target: target, dropTarget: drop, context: context))
            guard judged.verdict == .allow else { return judged }
            let code = GateReasonCode.dragUnidentifiedEnd.rawValue
            return GateJudgement(verdict: .confirm(Messages.dragUnidentifiedEnd), code: code, recheckKey: .confirm(code))
        }
        let judged = judgement(of: await gate.decide(action, target: target, dropTarget: drop, context: context))
        guard judged.verdict == .allow, waitsForClickAtSound(action) else { return judged }
        return GateJudgement(verdict: .confirm(Messages.soundAlertAsks), code: Self.soundAlertCode, recheckKey: .confirm(Self.soundAlertCode))
    }

    /// The gate's decision as Kit shows it: the pointer gestures' reason codes get Kit's own short
    /// text (`Messages.gestureReason`, naming the drop target when known); the re-check after an approval
    /// still compares Core's verdict.
    private func judgement(of decision: GateDecision) -> GateJudgement {
        let code = decision.reasonCode
        let drop = dropCheck.flatMap { Messages.dropName(element: $0.target.element, app: $0.appName) }
        guard let text = Messages.gestureReason(code: code, drop: drop) else {
            return GateJudgement(verdict: decision.verdict, code: code)
        }
        switch decision.verdict {
        case .allow: return GateJudgement(verdict: .allow, code: code)
        case .confirm: return GateJudgement(verdict: .confirm(text), code: code, recheckKey: decision.verdict)
        case .deny: return GateJudgement(verdict: .deny(text), code: code, recheckKey: decision.verdict)
        }
    }

    /// Clicks whose unknown point always asks where `forcesPointConfirmation` says so: `click x y`, press and hold, and a left
    /// or middle `pointerClick`. A right click only opens a menu (Core's own rules judge it), a hover never
    /// asks, a drag has its own rule.
    static func asksOnUnknownPoint(_ action: Action) -> Bool {
        switch action {
        case .clickPoint: return true
        case .pointerClick(_, _, let button, _, _): return button != .right
        case .stroke: return dropPoint(of: action) == nil
        default: return false
        }
    }

    /// A coordinate click on an unidentified point always asks: in the strict profile, and in both profiles
    /// in a sensitive app or a terminal (by bundle ID or app name, like the gate's own terminal rule), but for a harmless pane of the settings.
    static func forcesPointConfirmation(_ policy: SafetyPolicy, context: GateContext) -> Bool {
        if policy.profile == .strict { return true }
        if SafetyPolicy.matches(context.bundleID, anyOf: policy.sensitiveBundleIDs) { return !SafetyGate.showsHarmlessPane(context) }
        return isTerminalApp(bundleID: context.bundleID, appName: context.appName)
    }

    /// As the gate knows them.
    static func isTerminalApp(bundleID: String, appName: String) -> Bool {
        SafetyPolicy.isTerminalApp(bundleID: bundleID, appName: appName)
    }

    /// The gate's context from the current table: what contains the click point or the target, and the
    /// window's static texts (the gate reads them for generic buttons and activation keys); and whether the owner
    /// said more for this task after `utterance`. Nothing of an excluded app (X1 stops earlier; this keeps it so).
    func gateContext(for action: Action, target: UIElement?) -> GateContext {
        let laterWords = session.hasLaterWords(for: control)
        guard snapshotIsLive, !isExcludedApp(snapshot) else {
            return GateContext(utterance: utterance, appName: snapshot.appName, bundleID: snapshot.bundleID, hasLaterWords: laterWords)
        }
        return GateContext(
            utterance: utterance, appName: snapshot.appName, bundleID: snapshot.bundleID,
            containerLabels: Self.containerLabels(for: action, target: target, in: snapshot),
            windowTexts: Self.windowTexts(in: snapshot, near: Self.anchor(for: action, target: target, in: snapshot)),
            typedRun: typedRun(for: action), hasLaterWords: laterWords, holdsDraft: holdsDraft,
            appNames: Self.quits(action) ? deps.appNames?(snapshot.bundleID) ?? [] : [],
            pageHost: snapshot.pageHost, choosesFile: snapshot.choosesFile, selectsAll: allSelectedIn == snapshot.bundleID, windowTitle: snapshot.windowTitle
        )
    }

    /// Only for ⌘Q the gate reads the app's other names («chiudi scacchi»).
    private static func quits(_ action: Action) -> Bool {
        guard case .key(let chord) = action else { return false }
        return chord.modifiers.contains(.cmd) && chord.key.lowercased() == "q"
    }

    /// The real static texts of the window, at most `windowTextLimit`, each at most `gateTextLength`
    /// characters. Not fewer: the gate treats a window with few texts as a dialog.
    static let windowTextLimit = 60
    static let gateTextLength = 200

    /// Containers that act when clicked: what a click inside them may trigger. Plain groups, lists, rows,
    /// scroll and web areas, windows hold user content (a mail subject), not an action of their own. The
    /// table does not say whether a row or cell supports press, so rows and cells are left out.
    static let actionableContainerRoles: Set<String> = [
        "AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXPopUpButton",
        "AXCheckBox", "AXRadioButton", "AXTab", "AXDisclosureTriangle",
    ]
    /// At most this many containers, the smallest first.
    static let containerLimit = 5

    /// Labels of the actionable elements whose frame contains the click point (`click x y`) or the target's
    /// frame, the target itself excluded: the 5 smallest, smallest first, blank labels left out.
    static func containerLabels(for action: Action, target: UIElement?, in table: UISnapshot) -> [String] {
        if let point = point(of: action) { return containerLabels(at: point, excluding: target, in: table) }
        guard let target else { return [] }
        return containerLabels(excluding: target, in: table) { $0.frame.contains(target.frame) }
    }

    /// As `containerLabels(for:target:in:)`, around a screen point (a coordinate action, a drag's drop point).
    static func containerLabels(at point: CGPoint, excluding element: UIElement?, in table: UISnapshot) -> [String] {
        containerLabels(excluding: element, in: table) { $0.frame.contains(point) }
    }

    private static func containerLabels(excluding target: UIElement?, in table: UISnapshot, where contains: (UIElement) -> Bool) -> [String] {
        let containers = table.elements.filter {
            $0.id != target?.id && actionableContainerRoles.contains($0.role) && contains($0) && gateText($0.label) != nil
        }
        // Stable: on equal areas the table order stays.
        let sorted = containers.enumerated().sorted { lhs, rhs in
            let (left, right) = (area(lhs.element.frame), area(rhs.element.frame))
            return left == right ? lhs.offset < rhs.offset : left < right
        }
        return sorted.prefix(containerLimit).compactMap { gateText($0.element.label) }
    }

    /// Where the action lands, to order the window's texts by: the target, else the click point, else the
    /// focused element; nil (table order) when none is known.
    static func anchor(for action: Action, target: UIElement?, in table: UISnapshot) -> CGPoint? {
        if let target { return CGPoint(x: target.frame.midX, y: target.frame.midY) }
        if let point = point(of: action) { return point }
        return TargetResolver.focusedElement(in: table).map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
    }

    /// The window's static texts, nearest first to `anchor` (distance between frame centres; ties keep the
    /// table order), then the first `windowTextLimit`, each at most `gateTextLength` characters. The gate
    /// reads the first ones for activation keys, so a dialog's text next to the focus comes first.
    static func windowTexts(in table: UISnapshot, near anchor: CGPoint? = nil) -> [String] {
        var texts = table.elements.enumerated().filter { $0.element.role == "AXStaticText" && gateText($0.element.label) != nil }
        if let anchor {
            func distance(_ element: UIElement) -> CGFloat { hypot(element.frame.midX - anchor.x, element.frame.midY - anchor.y) }
            texts.sort { lhs, rhs in
                let (left, right) = (distance(lhs.element), distance(rhs.element))
                return left == right ? lhs.offset < rhs.offset : left < right
            }
        }
        return texts.prefix(windowTextLimit).compactMap { gateText($0.element.label) }
    }

    private static func area(_ frame: CGRect) -> CGFloat { frame.width * frame.height }

    static func gateText(_ label: String) -> String? {
        guard !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return String(label.prefix(gateTextLength))
    }

    // MARK: - Snapshot and budget

    /// Reads a fresh table; on failure stops the turn with a readable error.
    func refreshSnapshot(failure message: (Error) -> String = Messages.snapshotRefreshFailed) async -> Bool {
        let start = timing.now()
        do {
            snapshot = try await readTable()
            snapshotReadAt = start
            snapshotIsLive = true
            needsFreshSnapshot = false
            return true
        } catch {
            _ = stop(message(error))
            return false
        }
    }

    /// The table was read at most `gateSnapshotMaxAgeMs` ago (session clock).
    var snapshotIsFresh: Bool {
        guard let readAt = snapshotReadAt else { return false }
        return timing.now().timeIntervalSince(readAt) * 1_000 <= Double(timing.gateSnapshotMaxAgeMs)
    }

    /// The turn's spend is at or over its cap, if it has one: no further model request may go out (the executor's re-plan,
    /// the planner's next request). The limit message, or nil.
    func spendCapReached() -> String? {
        syncSpend()
        guard let cap = session.limits.maxUSD, budget.spentUSD >= cap - 1e-9 else { return nil }
        return limitMessage(.spend)
    }

    /// The run's spend is what the cost meter gained since the turn started.
    func syncSpend() {
        let spent = deps.costMeter.totalUSD - costBaseline
        budget.recordSpend(spent - accountedSpend)
        accountedSpend = max(accountedSpend, spent)
    }

    // MARK: - Helpers

    /// Actions that read or act on the frontmost app (`escalate` hands it to a handler that looks at it);
    /// `open` only switches to another app.
    static func touchesFrontmostApp(_ action: Action) -> Bool {
        if SoundKey(action) != nil { return false }
        switch action {
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .movePointer, .type, .key, .holdKey, .scroll, .escalate: return true
        case .open, .say, .ask, .wait, .done: return false
        }
    }

    /// Actions whose target, gate context or hand-over depend on the current table.
    static func usesScreen(_ action: Action) -> Bool {
        if SoundKey(action) != nil { return false }
        switch action {
        case .say, .ask, .wait, .done: return false
        default: return true
        }
    }

    /// How far the focused element's origin and size may move between the screenshot and the action and
    /// still be "the same": a page still settling its layout must not stale twice and stop the run.
    static let focusFrameTolerance: CGFloat = TargetResolver.frameTolerance

    /// Same frontmost app and, for an action that depends on it (`dependsOnFocus`), the same focused element
    /// (role and label exactly; origin and size each within `focusFrameTolerance`; none in both counts as
    /// the same, none in one only as changed). Under a point, not the same button of another row. UISnapshot carries no pid: the bundle ID
    /// stands for the app.
    static func sameScreen(_ before: UISnapshot, _ now: UISnapshot, for action: Action) -> Bool {
        guard before.bundleID == now.bundleID else { return false }
        guard dependsOnFocus(action) else {
            return ![point(of: action), dropPoint(of: action)].contains { $0.map { TargetResolver.isOtherRow(at: $0, before, now) } ?? false }
        }
        let focusedBefore = before.elements.first(where: \.focused)
        let focusedNow = now.elements.first(where: \.focused)
        switch (focusedBefore, focusedNow) {
        case (nil, nil):
            return true
        case (let old?, let new?):
            return old.role == new.role && old.label == new.label && TargetResolver.closeFrames(old.frame, new.frame)
                && !TargetResolver.isOtherRow(new, in: now, than: old, in: before)
        default:
            return false
        }
    }

    /// Whether the screenshot-reference check compares the focused element too. Not for a point click or a
    /// scroll (what is under the point is read and judged on the fresh table, and hit-tested by the
    /// platform), nor for a ⌘/⌃ chord (an app-level shortcut): the same app is enough. Return, Tab, Space,
    /// plain keys, focused typing and `#N` actions keep the focus comparison.
    static func dependsOnFocus(_ action: Action) -> Bool {
        switch action {
        case .clickPoint, .pointerClick, .drag, .stroke, .movePointer, .scroll: return false
        case .key, .holdKey: return !TargetResolver.isAppLevelChord(action)
        default: return true
        }
    }

    /// The target's frame; for a coordinate action a 24 pt square around the point (where the click lands; a
    /// drag: where it starts).
    static func frame(for action: Action, target: UIElement?) -> CGRect? {
        if let point = point(of: action) {
            return CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
        }
        return target?.frame
    }

    static func describe(_ outcome: ActionOutcome) -> String {
        switch outcome {
        case .ok: return "ok"
        case .staleTarget: return "staleTarget"
        case .failed(let message): return "failed: \(message)"
        }
    }
}

/// Scores every action 0 and calls no model: with it the gate gives the verdict of its policy alone.
/// A gate verdict with its stable reason code ("" for allow): Core's `GateDecision.reasonCode`, or Kit's
/// `unidentified_point`.
struct GateJudgement: Equatable, Sendable {
    let verdict: GateVerdict
    let code: String
    /// What the re-check after an approval compares (`regate`): the verdict itself, except for a point
    /// nothing identifies, where only the policy's part counts.
    let recheckKey: GateVerdict

    init(verdict: GateVerdict, code: String, recheckKey: GateVerdict? = nil) {
        self.verdict = verdict
        self.code = code
        self.recheckKey = recheckKey ?? verdict
    }
}

/// What a coordinate click on a point the table does not identify must still find there when it runs:
/// the live element judged (`expected`), or nothing identifiable (nil).
struct PointCheck: Equatable, Sendable {
    let expected: UIElement?
}

private struct NoRiskScorer: RiskScoring {
    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double { 0 }
}
