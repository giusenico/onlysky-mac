// OnlySkyKit — non-voice confirmation, then waiting for the target app to be frontmost again.
//
// The approval panel takes focus, so after it closes the target app must come back before `perform`
// (otherwise every confirmed action would be `.staleTarget`). The wait is bounded by wall time (~600 ms)
// and by reads (at most 3, so the approved table stays in Platform's element retention). The fresh read is
// the context: same app, not excluded, secure input off, the target still the element the user approved
// (role and label, the frame for the focused element or among look-alikes), and the gate's deterministic
// layers allowing it or asking for the very confirmation the user approved. An approved `#N`, or a
// `click x y` on an identified row, then runs against the APPROVED table, so the platform acts on that exact
// row's element or answers stale (denied). A `click x y` is re-checked at the point itself: same window, and
// the same control there (role, label, frame within `TargetResolver.pointFrameTolerance`, from the table or
// the live hit-test), or nothing identifiable both before and after; the platform then clicks only while
// that same control (or nothing identifiable) is still there.
//
// The planner's own `request_confirmation` uses the same panel, keys, countdown and state.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

extension TurnRun {
    enum ConfirmationResult {
        /// Approved and back in front; carries the target as found in the fresh snapshot.
        case approved(UIElement?)
        /// Not approved, cancelled, or the app/target did not come back; already reported.
        case refused
    }

    enum ConfirmationAnswer: Equatable, Sendable {
        case answered(Bool)
        /// Nobody answered (the panel closed by itself, or `confirmationTimeoutMs` passed): not done, like a no.
        case timedOut
        /// The owner corrected by voice what the panel asked for (`Correction`): counts as denied, and the turn goes on with their words.
        case corrected

        var journaled: JournalConfirmation.Result {
            switch self {
            case .answered(let approved): return approved ? .approved : .denied
            case .timedOut: return .timeout
            case .corrected: return .corrected
            }
        }
    }

    /// What ends the wait without the panel: a correction waiting for this turn, or `confirmationTimeoutMs` passed on the session's clock
    /// (polled in real time, as the watchdog does); nil when cancelled first.
    private static func endWithoutPanel(since start: Date, _ timing: SessionTiming, _ session: Session, _ control: TurnControl) async -> ConfirmationAnswer? {
        let limit = TimeInterval(timing.confirmationTimeoutMs) / 1_000
        while !Task.isCancelled {
            if session.hasCorrection(for: control) { return .corrected }
            if timing.now().timeIntervalSince(start) >= limit { return .timedOut }
            try? await Task.sleep(for: .milliseconds(max(1, min(correctionPollMs, timing.watchdogPollMs))))
        }
        return nil
    }

    private static let correctionPollMs = 50

    /// What the approval panel outlines (screen points): for `click x y` the element hit when it identifies
    /// the click, else a 44×44 pt square centred on the point; for any other action its target's frame
    /// (element N, or the focused element for typing and plain keys); nil when nothing is known, and for
    /// ⌘/⌃ chords, which act on the app (its menus) rather than on the focused element.
    static func confirmationFrame(for action: Action, target: UIElement?) -> CGRect? {
        if let point = point(of: action) {
            // A coordinate action (a drag: its dragged item, or where it starts).
            if ClickTarget.identifies(target), let target { return target.frame }
            let side = Self.unknownPointSide
            return CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        }
        if case .key(let chord) = action, !chord.modifiers.isDisjoint(with: [.cmd, .ctrl]) { return nil }
        return target?.frame
    }

    /// The side of the square shown around an unknown point (a fingertip-sized target).
    static let unknownPointSide = 44.0

    private enum Refocus {
        case ready(UIElement?)
        case targetChanged
        case notFrontmost
        case cancelled
    }

    /// The approval panel: the state is `.awaitingConfirmation` while it is up, the time limit paused, Kit's
    /// own bound applied; then the short answer grace (`answerGraceMs`) and `.acting` again. Returns the
    /// answer and how long the panel was up (session clock).
    func askConfirmer(_ request: ConfirmationRequest) async -> (answer: ConfirmationAnswer, waitMs: Int) {
        session.setState(.awaitingConfirmation, for: control)
        let confirmer = deps.confirmer
        let timing = self.timing
        let start = timing.now()
        // The panel's wait is the user's time, not the run's: the time limit is paused while it is up. Kit
        // bounds it on its own (`confirmationTimeoutMs`, 120 s), whatever the confirmer does: the app's panel
        // closes a little earlier by itself, the command-line prompt never does. The refocus wait after it counts again.
        watchdog.pause()
        // While the panel is up nothing spoken or queued reaches the turn: instructions wait for the answer. Words never approve; a
        // correction withdraws the panel, even one accepted just before the click.
        session.setConfirmationPending(true, for: control)
        var answer = await awaitUnlessCancelled(fallback: ConfirmationAnswer.answered(false), racing: { [session, control] in
            await Self.endWithoutPanel(since: start, timing, session, control)
        }) {
            switch await confirmer.confirm(request) {
            case .approved: .answered(true)
            case .denied: .answered(false)
            case .unanswered: .timedOut
            }
        }
        if answer == .answered(true), session.hasCorrection(for: control) { answer = .corrected }
        session.setConfirmationPending(false, for: control)
        watchdog.resume()
        // Nothing of this turn waits for the app any more; the next turn does.
        if isCancelled { session.noteClosedPanel(over: snapshot.appName) }
        // Esc released after the panel closed is the answer itself, whatever the answer was.
        session.beginAnswerGrace(for: control)
        return (answer, elapsedMs(since: start))
    }

    /// `sent`: what the field holds now, when it is not what the owner approved sending; of any other send it is read here. Changed behind this panel,
    /// it is asked once more, and changed again behind that one (`isLast`) no more.
    func confirm(_ action: Action, target: UIElement?, reason: String, code: String, sent: FieldText? = nil, isLast: Bool = false) async -> ConfirmationResult {
        // What the deterministic layers said about what the user is approving (allow, when the
        // confirmation came from the decider). The re-check after the refocus compares against this.
        let approvedVerdict = await evaluateDeterministically(action, target: target)
        // The table the ring showed: an approved `#N` runs against it.
        let shown = snapshot
        // What is typed is on the panel already, and is not in the field yet.
        let isTyped = if case .type = action { true } else { false }
        let sends = sent != nil || !isTyped && (PlannerApproval.isSend(code) || target.map(ApprovedSend.isSendButton) == true)
        let field = sends && sent == nil ? await textInField() : sent
        let toSend = sends ? textToSend(field, unsaidIn: "") : nil
        guard !isCancelled else { return .refused }
        let request = ConfirmationRequest(
            action: action, targetLabel: target?.label, appName: snapshot.appName, reason: reason,
            targetFrame: Self.confirmationFrame(for: action, target: target), targetRole: target?.role,
            sentText: toSend?.text, sentRead: toSend?.read
        )
        let (answer, waitMs) = await askConfirmer(request)
        let approved = answer == .answered(true)
        if approved { session.beginActivityGrace(for: control) }
        session.setState(.acting, for: control)
        let answered: JournalConfirmation.Result = isCancelled ? .cancelled : answer.journaled
        noteConfirmation(code: code, reason: reason, waitMs: waitMs, result: answered)
        guard !isCancelled else { return .refused }
        guard approved else {
            let note = Messages.notConfirmed(answer == .timedOut ? Messages.confirmationTimedOut : answer == .corrected ? Messages.confirmationCorrected : reason)
            session.emit(.denied(action, note))
            recorder.appendDenied(action, reason: note, target: target)
            noteReason(answer == .timedOut ? .confirmationTimeout : .confirmationDenied, note)
            _ = stop(Messages.denied(note), emitting: false)
            lastDenial = note
            wasTurnedDown = true
            return .refused
        }
        guard Self.needsFrontmostApp(action) else {
            typedRunAfterApproval()
            return .approved(target)
        }

        let refreshed: UIElement?
        switch await waitForFrontmost(action, approved: target) {
        case .ready(let element):
            refreshed = element
        case .targetChanged:
            noteApprovalVoided(at: "recheck")
            _ = denyChangedAfterApproval(action, target: target)
            return .refused
        case .notFrontmost:
            let message = Messages.notFrontmost(snapshot.appName)
            recordSkipped(action, .notFrontmost, message)
            _ = stop(message)
            return .refused
        case .cancelled:
            return .refused
        }
        // The context on the fresh read: the same app (checked by the wait), not excluded, secure input off.
        if isExcludedApp(snapshot) {
            recordSkipped(action, .excludedApp, Messages.excludedApp)
            _ = stop(Messages.excludedApp)
            return .refused
        }
        if deps.secureInput.isEnabled {
            recordSkipped(action, .secureInput, Messages.secureInputOn)
            _ = stopForSecureInput()
            return .refused
        }
        let action = TargetResolver.action(action, on: refreshed)
        if sends, let now = await textInField(), !FieldText.areSame(field, now) {
            guard !isCancelled else { return .refused }
            guard isLast else { return await confirm(action, target: refreshed, reason: reason, code: code, sent: now, isLast: true) }
            noteApprovalVoided(at: "text")
            _ = denyChangedAfterApproval(action, target: refreshed, note: Messages.textKeepsChanging)
            return .refused
        }
        let result = await regate(action, refreshed: refreshed, approved: approvedVerdict)
        if case .approved = result {
            actionApproved = true
            approvedCode = code
            typedRunAfterApproval()
            // Found in another place, it is of the fresh table, and pressed there.
            let isInPlace = TargetResolver.elementID(of: action) == nil || refreshed.flatMap { new in target.map { $0.id == new.id && TargetResolver.closeFrames($0.frame, new.frame) } } ?? true
            if shown.bundleID == snapshot.bundleID, isInPlace, Self.runsOnApprovedTable(action, target: target) { approvedTable = shown }
        }
        return result
    }

    /// The deterministic layers again, on the refreshed target and the fresh snapshot's app. No second
    /// decider call: a model's new score (or a timeout) must not undo what the user approved, and the
    /// action must not wait seconds after the approval. Proceeds on allow, or on the very deterministic
    /// confirmation the user approved; a denial or a new confirmation stops it.
    private func regate(_ action: Action, refreshed: UIElement?, approved: GateJudgement) async -> ConfirmationResult {
        let judgement = await evaluateDeterministically(action, target: refreshed)
        guard !isCancelled else { return .refused }
        switch judgement.verdict {
        case .allow:
            return .approved(refreshed)
        case .confirm where judgement.recheckKey == approved.recheckKey:
            return .approved(refreshed)
        case .confirm(let reason):
            noteApprovalVoided(at: "gate")
            let note = Messages.changedAfterConfirmation(reason)
            recorder.appendDenied(action, reason: note, target: refreshed)
            noteReason(.changedAfterConfirmation, note)
            if inSessionEscalation {
                // The planner is told "denied" and may try another way: shown as a denial, not a turn error.
                session.emit(.denied(action, note))
                _ = stop(note, emitting: false)
            } else {
                _ = stop(note)
            }
            lastDenial = note
            return .refused
        case .deny(let reason):
            session.emit(.denied(action, reason))
            recorder.appendDenied(action, reason: reason, target: refreshed)
            noteReason(.denied, reason)
            _ = stop(Messages.denied(reason), emitting: false)
            lastDenial = reason
            return .refused
        }
    }

    private func waitForFrontmost(_ action: Action, approved: UIElement?) async -> Refocus {
        let poll = max(1, timing.refocusPollMs)
        let timeout = timing.refocusTimeoutMs
        let bundleID = snapshot.bundleID
        let maxReads = max(1, timing.refocusMaxReads)
        let start = timing.now()
        var reads = 0
        while true {
            guard !isCancelled else { return .cancelled }
            // A stand-in snapshot (no Accessibility) can never be verified: never perform blindly.
            let readAt = timing.now()
            let fresh = bundleID.isEmpty ? nil : try? await readTable()
            reads += 1
            guard !isCancelled else { return .cancelled }
            if let fresh, fresh.bundleID == bundleID {
                guard isStillNumbered(action, on: fresh) else {
                    session.numbersAreDue()
                    return .targetChanged
                }
                let revalidated: UIElement??
                if Self.dropPoint(of: action) != nil {
                    revalidated = await revalidateDrag(action, approved: approved, approvedIn: snapshot, in: fresh)
                } else if Self.isPointAction(action), let point = Self.point(of: action) {
                    revalidated = await revalidatePoint(action, at: point, approved: approved, approvedIn: snapshot, in: fresh)
                } else {
                    revalidated = TargetResolver.revalidate(action, approved: approved, approvedIn: snapshot, in: fresh)
                }
                guard !isCancelled else { return .cancelled }
                guard let target = revalidated else { return .targetChanged }
                snapshot = fresh
                snapshotReadAt = readAt
                snapshotIsLive = true
                needsFreshSnapshot = false
                return .ready(target)
            }
            let elapsed = Int((timing.now().timeIntervalSince(start) * 1_000).rounded())
            guard elapsed < timeout, reads < maxReads else { return .notFrontmost }
            // A quick retry (the app usually comes back at once), then the rest of the window before the last
            // read: few reads, so the approved table is not evicted from Platform's retention.
            let wait = reads < maxReads - 1 ? poll : timeout - elapsed
            await timing.sleep(min(wait, timeout - elapsed))
        }
    }

    /// An approved `click x y`, on the fresh table: the same window, and at the point the same control as
    /// approved (from the table, or, where the table identifies nothing, the live hit-test, which also
    /// becomes what the click must find), or nothing identifiable before and after. Nil: changed.
    func revalidatePoint(_ action: Action, at point: CGPoint, approved: UIElement?, approvedIn: UISnapshot, in fresh: UISnapshot) async -> UIElement?? {
        guard fresh.windowTitle == approvedIn.windowTitle else { return nil }
        var current = TargetResolver.hitTest(at: point, in: fresh)
        if pointCheck != nil, !ClickTarget.identifies(current), let tester = deps.actor as? any PointHitTesting {
            await clearOverlays(for: action, table: fresh)
            guard !isCancelled else { return nil }
            let live = await tester.liveElement(at: point)
            pointCheck = PointCheck(expected: live)
            if let live { current = live }
        }
        return TargetResolver.samePointTarget(approved: approved, current: current, of: approvedIn, in: fresh) ? .some(current) : nil
    }

    /// An approved `#N`, and a `click x y` on a point the table identifies: Platform finds the approved row
    /// through the approved table's retained element (for a point click it then requires the element hit at
    /// the point to be that row or inside it), so a look-alike that moved into place is stale, not clicked.
    /// A `click x y` on an unknown point runs at the point on the fresh table: the point itself was approved.
    static func runsOnApprovedTable(_ action: Action, target: UIElement?) -> Bool {
        if TargetResolver.elementID(of: action) != nil { return true }
        if checksPoint(action) { return ClickTarget.identifies(target) }
        return false
    }

    /// Input actions go to the frontmost app; `open`, the Mac's sound and the actions Kit handles itself do not.
    static func needsFrontmostApp(_ action: Action) -> Bool {
        if SoundKey(action) != nil { return false }
        switch action {
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .movePointer, .type, .key, .holdKey, .scroll: return true
        case .open, .wait, .say, .ask, .escalate, .done: return false
        }
    }
}

// MARK: - The planner's own request_confirmation

extension TurnRun {
    /// The planner asks the owner to approve its next step (`request_confirmation`): the same panel, keys,
    /// countdown and state as an action's confirmation, with `summary` (cleaned, at most 200 characters)
    /// under `PlannerConfirmationText.heading`. Dry-run, and a turn that may only look, ask nothing and answer
    /// `.denied`.
    ///
    /// With a `target` (screen points) the point is judged like a click's (a fresh table, no excluded app in
    /// front, secure input off, then the table's control there or, where it identifies nothing, the live
    /// hit-test with the overlays cleared first): refused with no panel when the app is excluded or secure
    /// input is on, and otherwise the panel shows the control found (label, role, frame) as what is approved,
    /// the summary as OnlySky's description. Approved: bound to that control (`PlannerApproval`), it covers
    /// only the next action, only if that action is a pointer action on the same control (`act`). Without a
    /// target, or with nothing identifiable there, the panel shows the summary only and binds no control. A summary
    /// that says something is sent covers the next action when that is what sends it (`ApprovedSend`).
    func confirmForPlanner(_ summary: String, target point: CGPoint? = nil) async -> PlannerConfirmation {
        guard !ended, !isCancelled else { return .stopped }
        let text = Self.clipReason(summary)
        let code = Self.plannerRequestedCode
        // A turn that may only look has nothing to approve: no panel.
        guard !admission.isOnlyTalk else {
            session.emit(.skipped(Messages.lookOnly))
            recordPlannerConfirmation(outcome: Self.skippedOutcome)
            noteReason(.lookOnly, Messages.lookOnly)
            return .denied
        }
        guard mode == .act else {
            session.emit(.skipped(Messages.dryRunPlannerConfirmation(text)))
            noteConfirmation(code: code, reason: text, waitMs: 0, result: .dryRun)
            recordPlannerConfirmation(outcome: "dryRun")
            return .denied
        }
        // A new request replaces an approval no action used.
        plannerApproval = nil
        var approvedControl: UIElement?
        var spot: DropSpot?
        if let point {
            switch await plannerTargetControl(at: point) {
            case .control(let element): approvedControl = element
            case .otherApp(let place): (approvedControl, spot) = (identified(place.element), place)
            case .stopped: return .stopped
            }
        }
        let gate: (reason: String, code: String, isSaid: Bool)?
        if let point, let spot {
            gate = await gateJudgement(ofDropOn: spot, at: point)
        } else {
            gate = await gateJudgement(ofClickAt: point, on: approvedControl)
        }
        let saysSending = SendingWords.saySending(text)
        // «Confermo», over a button that sends: what it sends is shown, and compared, all the same.
        let sends = saysSending || gate.map { PlannerApproval.isSend($0.code) } == true || approvedControl.map(ApprovedSend.isSendButton) == true
        // What the fields hold now, not a moment before the last text landed. With a point the screen was just read.
        if sends, point == nil {
            await makeUpSettle()
            guard await refreshSnapshot() else {
                recordPlannerConfirmation(outcome: "refused: screen")
                return .stopped
            }
        }
        guard !isCancelled else { return .stopped }
        let shown = snapshot
        // With no table that can be trusted no send is covered, and it is asked again. A drop in another app sends the file, not what a field holds.
        let coversSend = sends && snapshotIsLive && spot == nil
        let field = coversSend ? await textInField() : nil
        let sent = coversSend ? textToSend(field, unsaidIn: text) : gate?.code == GateReasonCode.dropUpload.rawValue ? (nil, .whole) : nil
        guard !isCancelled else { return .stopped }
        let request = PlannerConfirmationText.request(
            summary: text, appName: spot?.appName ?? shown.appName, control: approvedControl, sentText: sent?.text, sentRead: sent?.read,
            gateReason: gate.flatMap { $0.isSaid || saysSending && PlannerApproval.isSend($0.code) ? nil : $0.reason }
        )
        let (answer, waitMs) = await askConfirmer(request)
        session.setState(.acting, for: control)
        guard !isCancelled else {
            noteConfirmation(code: code, reason: text, waitMs: waitMs, result: .cancelled)
            recordPlannerConfirmation(outcome: "cancelled")
            return .stopped
        }
        switch answer {
        case .answered(true):
            noteConfirmation(code: code, reason: text, waitMs: waitMs, result: .approved)
            recordPlannerConfirmation(outcome: "ok")
            // The panel took the focus: the next step is judged on the app the owner approved it for.
            guard await waitForAppAfterPanel(shown) else { return .stopped }
            plannerApproval = PlannerApproval(
                control: approvedControl, send: coversSend && snapshotIsLive ? ApprovedSend(text: field, isSaid: saysSending, point: point, in: snapshot) : nil,
                bundleID: shown.bundleID, windowTitle: shown.windowTitle, summary: text, gateReason: gate?.reason,
                drop: spot.flatMap { spot in point.map { ApprovedDrop(point: $0, spot: spot) } }, table: shown
            )
            return .approved
        case .answered(false), .timedOut, .corrected:
            let timedOut = answer == .timedOut
            let note = answer == .corrected ? Messages.plannerConfirmationCorrected : Messages.plannerNotConfirmed(timedOut: timedOut)
            noteConfirmation(code: code, reason: text, waitMs: waitMs, result: answer.journaled)
            recordPlannerConfirmation(outcome: "denied: \(note)")
            noteReason(timedOut ? .confirmationTimeout : .confirmationDenied, note)
            session.emit(.skipped(note))
            return timedOut ? .timedOut : .denied
        }
    }

    /// What the gate would ask of a click there, for the planner's own panel; in the Open panel, where a single click only chooses the file, of a
    /// double one. `isSaid`: the control's own name tells it already.
    private func gateJudgement(ofClickAt point: CGPoint?, on control: UIElement?) async -> (reason: String, code: String, isSaid: Bool)? {
        guard let point, let control else { return nil }
        let (x, y) = (Int(point.x.rounded()), Int(point.y.rounded()))
        var judged = await evaluateDeterministically(.clickPoint(x: x, y: y), target: control)
        if judged.verdict == .allow, snapshot.choosesFile {
            judged = await evaluateDeterministically(.pointerClick(x: x, y: y, button: .left, count: 2, modifiers: []), target: control)
        }
        guard case .confirm(let reason) = judged.verdict else { return nil }
        guard judged.code == GateReasonCode.sensitiveWord.rawValue else { return (reason, judged.code, false) }
        // The word may be in its value, which the panel does not show.
        let bare = UIElement(id: control.id, role: control.role, label: control.label, value: nil, frame: control.frame, enabled: control.enabled, focused: control.focused, secure: control.secure)
        return (reason, judged.code, await evaluateDeterministically(.clickPoint(x: x, y: y), target: bare) == judged)
    }

    private static let fileRowRoles: Set<String> = ["AXCell", "AXRow", "AXStaticText", "AXTextField", "AXImage"]

    enum PlannerTarget {
        /// The control the owner will approve; nil: nothing identifiable there (the approval binds nothing).
        case control(UIElement?)
        /// Another app's window: a drop there is what they will approve.
        case otherApp(DropSpot)
        /// Refused before any panel (excluded app, secure input, unreadable screen) or cancelled; already said.
        case stopped
    }

    /// The control under the planner's target, found the way a click's point is judged. An excluded app in
    /// front or secure input on refuses the request (the turn ends, as it would for the click). OnlySky's own
    /// windows, and what is nothing to drop on, read as nothing identifiable, so such a request binds nothing.
    private func plannerTargetControl(at point: CGPoint) async -> PlannerTarget {
        await makeUpSettle()
        guard await refreshSnapshot(failure: Messages.screenBeforeClickFailed) else {
            recordPlannerConfirmation(outcome: "refused: screen")
            return .stopped
        }
        guard !isCancelled else { return .stopped }
        if isExcludedApp(snapshot) {
            recordPlannerConfirmation(outcome: "refused: \(Messages.excludedApp)")
            _ = stop(Messages.excludedApp)
            return .stopped
        }
        if deps.secureInput.isEnabled {
            recordPlannerConfirmation(outcome: "refused: \(Messages.secureInputOn)")
            _ = stopForSecureInput()
            return .stopped
        }
        if let spot = await otherApp(at: point) { return isCancelled ? .stopped : .otherApp(spot) }
        guard !isCancelled else { return .stopped }
        var element = TargetResolver.hitTest(at: point, in: snapshot)
        // In the Open panel the row of a file is what is approved, by its name.
        if snapshot.choosesFile, let row = element, Self.fileRowRoles.contains(row.role), !row.label.allSatisfy(\.isWhitespace) { return .control(row) }
        if !ClickTarget.identifies(element), let tester = deps.actor as? any PointHitTesting {
            let probe = Action.clickPoint(x: Int(point.x.rounded()), y: Int(point.y.rounded()))
            await clearOverlays(for: probe, table: snapshot)
            guard !isCancelled else { return .stopped }
            element = await tester.liveElement(at: point)
            guard !isCancelled else { return .stopped }
        }
        return .control(ClickTarget.identifies(element) ? element : nil)
    }

    /// The bound approval covers `action` only when it is a pointer action whose control on the table now (a
    /// drag: its drop end) is the control the owner approved: the same app and window, and the same identity
    /// and place (`TargetResolver.samePointTarget`, as when an approved click is re-checked). Or when it is the
    /// send they approved, or hands over the file they approved, whichever way (`code` and `reason`: why the gate asks). Never when the gate asks
    /// for something the panel did not say, nor when the text it would send is not the one the panel saw.
    func coverage(of action: Action, by approval: PlannerApproval, target: UIElement?, code: String, reason: String) async -> PlannerApproval.Coverage {
        guard snapshotIsLive, snapshot.bundleID == approval.bundleID, DictationField.isSameDocument(snapshot.windowTitle, approval.windowTitle) else { return .none }
        guard approval.send?.covers(action, code: code, target: target, in: snapshot) == true
            || coversControl(approval, action, target: target, code: code, reason: reason) else { return .none }
        // A named button sends what the field holds too. Nothing to be read now is no other text: the focus may have left the field.
        guard dropCheck == nil, let send = approval.send, let now = await textInField(), !FieldText.areSame(send.text, now) else { return .full }
        return .otherText(now)
    }

    private func coversControl(_ approval: PlannerApproval, _ action: Action, target: UIElement?, code: String, reason: String) -> Bool {
        if code == GateReasonCode.fileUpload.rawValue, reason == approval.gateReason { return true }
        let current: UIElement?
        switch action {
        case .clickPoint, .pointerClick:
            guard approval.isSameClick(action) else { return false }
            current = target
        // The panel showed where it ends: what is dragged must have been in the words.
        case .drag, .stroke:
            guard let end = Self.dropPoint(of: action), let dropCheck, approval.names(target), approval.isSameDrop(end, on: dropCheck.spot) else { return false }
            current = dropCheck.target.element
            // Of a page they approved the page: it may name nothing there.
            if dropCheck.spot != nil, code == GateReasonCode.dropUpload.rawValue {
                return TargetResolver.samePointTarget(approved: approval.control, current: current, of: nil, in: nil)
            }
        default: return false
        }
        guard approval.tells(code, reason), let approved = approval.control, let current, ClickTarget.identifies(current) else { return false }
        return TargetResolver.samePointTarget(approved: approved, current: current, of: approval.table, in: dropCheck?.spot == nil ? snapshot : nil)
    }

    /// The planner's request in the record: no `Action` of its own, and never its model-written text (the
    /// journal's `confirmations` keeps the cleaned summary).
    private func recordPlannerConfirmation(outcome: String) {
        recorder.record.actions.append(Self.plannerConfirmationLine)
        recorder.record.outcomes.append(outcome)
    }

    static let plannerConfirmationLine = "request_confirmation"

    /// After the planner's panel: the app it was shown for is frontmost again (bounded like the wait after
    /// an action's approval), and the table is read again. Not back in time: the turn ends.
    private func waitForAppAfterPanel(_ shown: UISnapshot) async -> Bool {
        guard snapshotIsLive, !shown.bundleID.isEmpty else { return true }
        let poll = max(1, timing.refocusPollMs)
        let timeout = timing.refocusTimeoutMs
        let start = timing.now()
        while true {
            guard !isCancelled else { return false }
            let readAt = timing.now()
            let fresh = try? await deps.ui.snapshot(maxElements: timing.maxElements)
            guard !isCancelled else { return false }
            if let fresh, fresh.bundleID == shown.bundleID {
                snapshot = fresh
                snapshotReadAt = readAt
                snapshotIsLive = true
                needsFreshSnapshot = false
                return true
            }
            let elapsed = elapsedMs(since: start)
            guard elapsed < timeout else {
                ended = true
                _ = stop(Messages.notFrontmost(shown.appName))
                return false
            }
            await timing.sleep(min(poll, timeout - elapsed))
        }
    }
}
