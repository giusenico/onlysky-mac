// OnlySkyKit — what the journal keeps about a turn beyond `TurnRecord`: each confirmation
// asked (why, how long, how it ended), the total time spent in confirmation panels, the last reply shown and
// how a planner run ended.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

/// The journal's `ended` for a planner run:
/// - `done` (the model replied), `asked` (it asked the owner a question);
/// - `limit:time`, `limit:spend`, `limit:monthly` (a limit ended the run);
/// - `stopped` (the owner's stop word or double Escape, a new command, the session stopping it: an
///   excluded app, secure input, an unreadable screen, a failed action);
/// - `stopped:<why>` (the planner stopped before finishing on its own: `no-reply`, `idle-turns`,
///   `screenshot-loop`, `still-waiting`, `unreachable`, `two-denials`, `truncated`, `paused`, `refused`, `context-full`, `unexpected`);
/// - `changed` (any route: the owner dropped the task for another request, which is the next record) and
///   `instruction` (executor route: the plan was left at an action boundary for the owner's words, likewise);
/// - `suspended` (the owner used mouse or keyboard while it acted);
/// - `failed` (the API, the stream or the screen capture failed, or the planner could not start);
/// - `limit:guide-time` (a guided run reached its hard cap, `SessionTiming.guidanceRunMaxMs`);
/// - `dry-run` (the planner route in dry-run when the planner did not run as a guide: a plain escalation hook).
enum PlannerEnded {
    static func name(for ending: PlannerEnding) -> String {
        switch ending {
        case .replied: return "done"
        case .askedUser: return "asked"
        case .endedWithoutReply: return "stopped:no-reply"
        case .truncated: return "stopped:truncated"
        case .paused: return "stopped:paused"
        case .refused: return "stopped:refused"
        case .contextFull: return "stopped:context-full"
        case .unexpectedStop: return "stopped:unexpected"
        case .idleTurns: return "stopped:idle-turns"
        case .screenshotLoop: return "stopped:screenshot-loop"
        case .stillWaiting: return "stopped:still-waiting"
        case .twoDenials: return "stopped:two-denials"
        case .unreachable: return "stopped:unreachable"
        case .hostStopped, .cancelled: return "stopped"
        case .failed: return "failed"
        }
    }
}

extension TurnRun {
    /// Kit's reason code for the confirmation a coordinate click on an unidentified point needs (strict
    /// profile, sensitive apps, terminals).
    static let unidentifiedPointCode = "unidentified_point"
    /// The planner's own `request_confirmation`.
    static let plannerRequestedCode = "planner-requested"
    /// A send the gate would let go, with another text than the one approved.
    static let otherTextCode = "other-text"

    /// Records the confirmation of the action about to be handled (index = the next action's), answered
    /// after `waitMs` with `result`.
    func noteConfirmation(code: String, reason: String, waitMs: Int, result: JournalConfirmation.Result, via: String? = nil) {
        let index = recorder.record.actions.count
        confirmationIndex = index
        confirmationWaitMs += max(0, waitMs)
        confirmations[index] = JournalConfirmation(
            code: code, reason: Self.clipReason(reason), waitMs: max(0, waitMs), result: result, via: via
        )
    }

    /// The current action's approved confirmation turned out void: what was approved changed (`recheck`:
    /// Kit's re-check after the panel; `gate`: the re-check asked another confirmation; `platform`: the
    /// platform's own check at the click).
    func noteApprovalVoided(at stage: String) {
        guard let index = confirmationIndex, var entry = confirmations[index] else { return }
        entry.result = .changedAfterApproval
        entry.changedAt = stage
        confirmations[index] = entry
    }

    static func clipReason(_ reason: String) -> String {
        let flat = Messages.scrub(reason)
        let limit = OutcomeReason.maxMessageLength
        return flat.count <= limit ? flat : String(flat.prefix(limit - 1)) + "…"
    }

    /// The first words of a reply are on screen.
    func noteFirstWords() {
        if firstWordsMs == nil, control.cancelReason == nil { firstWordsMs = recorder.msSinceSpeech }
    }

    /// An outcome was just added to the record, whichever way: its time, on the clock of the record's marks.
    func noteActionTimes() {
        while actionMs.count < recorder.record.outcomes.count { actionMs.append(recorder.msSinceSpeech ?? 0) }
    }

    /// Milliseconds since `start` on the session clock.
    func elapsedMs(since start: Date) -> Int {
        max(0, Int((timing.now().timeIntervalSince(start) * 1_000).rounded()))
    }

    /// How long before the end of the sentence its app was asked to open, or its first step was taken.
    private var openedAheadMs: Int? {
        guard let head = listening?.headStart, recorder.record.actions.first == ActionParser.render(head.action) else { return nil }
        return max(0, Int((recorder.record.startedAt.timeIntervalSince(head.startedAt) * 1_000).rounded()))
    }

    var journalDetails: JournalDetails {
        let count = recorder.record.actions.count
        let voice = listening?.speaker?.measure
        return JournalDetails(
            outcomeReasons: journalOutcomeReasons,
            confirmations: (0..<count).map { confirmations[$0] },
            confirmationWaitMs: confirmationWaitMs,
            reply: recorder.hidesText ? nil : lastReply.map { ReasonedJSONLJournal.clip(Messages.scrub($0), JournalDetails.maxReplyLength) },
            ended: journalEnded,
            pureAnswer: pureAnswer,
            instructions: instructions,
            observationRejected: observationRejection,
            guided: guided,
            pointsShown: pointsShown,
            guidanceWaitMs: guidanceWaitMs,
            earlyClose: listening?.earlyClose ?? false,
            speechToRouteMs: speechToRouteMs,
            holds: holds,
            holdMs: holdMs,
            waitsCut: waitsCut,
            firstWordsMs: firstWordsMs,
            speaker: listening?.speaker?.label,
            speakerScore: voice?.score,
            speakerSeconds: voice?.seconds,
            speakerLate: voice?.isLate ?? false,
            actionMs: actionMs,
            judgeMs: listening?.judgeMs,
            judgedEarly: listening?.judgedEarly ?? false,
            headStartMs: openedAheadMs,
            askedAheadMs: executorAskedAheadMs ?? askedAhead.flatMap { $0.request.isTaken ? $0.ms : nil },
            handOver: handOver,
            letGo: listening == nil ? [:] : session.takeLetGo(),
            peopleTalking: listening?.peopleTalking ?? false,
            requests: session.takeRequests(),
            closingSilenceMs: listening?.closingSilenceMs,
            task: backgroundTask
        )
    }

    /// `PlannerEnded` for a turn that ran (or was routed to) the planner, and for any turn the owner's words ended
    /// (`changed`, `instruction`); nil otherwise.
    var journalEnded: String? {
        if Messages.says(control.cancelReason, Messages.changedByOwner) { return "changed" }
        if leftForInstruction { return "instruction" }
        guard plannerEnding != nil || recorder.record.route == Route.planner.name else { return nil }
        if Messages.says(control.cancelReason, Messages.suspendedByUser) { return "suspended" }
        if let limit = progress.withLock({ $0.limit }) { return "limit:\(limit)" }
        if let plannerEnding {
            if plannerEnding == .hostStopped || plannerEnding == .cancelled { return "stopped" }
            return PlannerEnded.name(for: plannerEnding)
        }
        if control.cancelReason != nil { return "stopped" }
        if failure != nil { return "failed" }
        // A guide always leaves a planner ending (or a stop or failure): only a hook that is not the session's
        // planner gets here in dry-run.
        return mode == .dryRun ? "dry-run" : "done"
    }
}

extension TurnRecorder {
    /// Whole milliseconds since the end of speech, as the record's marks count them.
    var msSinceSpeech: Int? {
        var probe = self
        probe.mark(.settled)
        return probe.record.marks[TurnClock.settled.rawValue]
    }
}
