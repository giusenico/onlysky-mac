// OnlySkyKit — what a turn leaves in the session's memory and how far it got when a
// limit stops it.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The actions a turn really performed on the Mac (act mode, outcome `ok`).
struct TurnProgress: Sendable {
    /// Every performed action, one by one (a key typing one character included).
    var performed = 0
    /// Their summaries for the note, consecutive typing into the same place merged.
    var entries: [ActionSummary.Entry] = []
    /// A step, time or spend limit stopped the turn.
    var limitReached = false
    /// Which limit ended the turn, for the journal's `ended`: `steps`, `time`, `spend` or `monthly`.
    var limit: String?
    /// The planner stopped before finishing on its own (no reply, idle turns, a cut-off response…):
    /// «continua» picks the task up again, as after a limit. Carries what the note says about it.
    var incomplete: String?
    /// The planner waits for Claude to answer again (`Messages.modelAway`): a limit that falls meanwhile says so.
    var isModelAway = false

    var lines: [String] { entries.map(\.line) }
}

extension TurnRun {
    /// One action performed on the Mac: counted for the limit messages, summarized for the note.
    func noteProgress(_ action: Action, target: UIElement?, dropTarget: UIElement? = nil, dropApp: String? = nil) {
        let entry = ActionSummary.entry(for: action, target: target, dropTarget: dropTarget, dropApp: dropApp)
        progress.withLock { progress in
            progress.performed += 1
            if let entry { ActionSummary.append(entry, to: &progress.entries) }
        }
        // These leave nothing to undo: opening or scrolling something is how one looks at what a task did to a folder.
        switch action {
        case .open, .scroll, .wait, .say, .ask, .movePointer: break
        default: session.forgetFolderUndo(folderUndoBefore)
        }
    }

    /// The limit's message with how far the turn got; the turn is then remembered as stopped by a limit.
    func limitMessage(_ breach: LimitBreach) -> String {
        let (performed, isModelAway) = progress.withLock { progress in
            progress.limitReached = true
            if progress.limit == nil { progress.limit = Self.limitName(breach) }
            return (progress.performed, progress.isModelAway)
        }
        return Messages.limit(breach, session.limits, performed: performed, modelAway: isModelAway)
    }

    /// How the turn ended, for the note. A refusal (the gate, or the owner at a confirmation) that ended
    /// the turn is said without its reason: the gate's reasons can quote what was being typed.
    static func limitName(_ breach: LimitBreach) -> String {
        switch breach {
        case .time: return "time"
        case .spend: return "spend"
        }
    }

    var ending: TurnEnding {
        if let reason = control.cancelReason { return .stopped(reason) }
        if let incomplete = progress.withLock({ $0.incomplete }) { return .stopped(incomplete) }
        if let failure {
            if progress.withLock({ $0.limitReached }) { return .stopped(failure) }
            if lastDenial != nil, failure == stopReason { return .failed(Messages.memoryRefused) }
            return .failed(failure)
        }
        if let askedQuestion { return .asked(askedQuestion) }
        return leftForInstruction ? .stopped(Messages.leftForInstruction) : .done
    }

    /// Hands the turn to the session's memory (unless it was a stop word or started in an excluded app). A
    /// pause («aspetta»), a guided run ended by Esc and the owner's own input leave it resumable, like a limit.
    func rememberTurn() {
        guard remembersTurn else { return }
        let progress = self.progress.withLock { $0 }
        let ending = self.ending
        let paused = Messages.says(control.cancelReason, Messages.pausedByVoice) || Messages.says(control.cancelReason, Messages.guidanceEndedByEscape)
            || Messages.says(control.cancelReason, Messages.teachingEndedByEscape) || Messages.says(control.cancelReason, Messages.suspendedByUser)
        let resumable = progress.limitReached || progress.incomplete != nil || paused
        session.rememberTurn(TurnNote(
            utterance: utterance, route: recorder.record.route, actions: progress.lines, ending: ending,
            stoppedByLimit: resumable, endedAt: timing.now(),
            reply: memoryReply(ending), instructions: instructions.map(\.text), isRequest: !admission.isOnlyTalk,
            look: offersToLook || (admission == .look && resumable) ? utterance : nil,
            closing: ending == .done && !offersToLook ? shownReply.flatMap(ReplyClosing.init(of:)) : nil, isFromAlert: control.firedAlert != nil
        ))
    }

    /// What the turn told the owner: the sentences written beside the task, then its answer when it says more than the
    /// ending already does (a question asked, a stop's reason).
    private func memoryReply(_ ending: TurnEnding) -> String? {
        let reply = shownReply.map { Messages.scrub($0, maxLength: Messages.maxReplyLength) }
        let saysMore = switch ending {
        case .asked(let text), .stopped(let text), .failed(let text):
            reply.map { TurnMemory.clip($0, TurnMemory.maxTextLength) } != TurnMemory.clip(text, TurnMemory.maxTextLength)
        case .done:
            // «Fatto.» says no more than the ending.
            !Messages.says(reply, Messages.plannerDone(nil))
        }
        return TurnMemory.reply(told: told, reply: saysMore ? reply : nil)
    }
}
