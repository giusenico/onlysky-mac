// OnlySkyKit — what is typed while a task runs. The rule is the one of what is said (`Session.heardWhileRunning`), without the doubt about whom
// it is for: a stop word stops the task, «aspetta» pauses it, «lascia stare, apri…» takes its place, what only wants words is answered beside
// it, and the rest is an instruction for it. Nothing typed answers an approval panel: a correction withdraws it, as said.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension Session {
    enum TypedMeanwhile {
        /// Nothing more to do with it.
        case taken
        /// A turn of its own: a stop word, or no task runs that could take it (none does, or it is being stopped).
        case turn(String)
    }

    func typedMeanwhile(_ text: String, recorder: TurnRecorder) async -> TypedMeanwhile {
        let filter = OpenMicFilter()
        var ticket = instructionTicket()
        let stop = [text, Self.bareWords(text)].first { deps.router.grammar.isStop($0, whileRunning: true) }
        if ticket.turn == nil, stop == nil, shared.withLock({ $0.handsPause != nil }) {
            if filter.isPauseRequest(text) {
                leavePaused()
                return .taken
            }
            if let request = filter.replacement(in: text) { return .turn(request) }
            if await goesOnForTyped(text) { ticket = instructionTicket() }
        }
        guard let turn = ticket.turn, !turn.isCancelled else { return .turn(text) }
        if let stop { return .turn(stop) }
        if changesSteadyScroll(text) { return .taken }
        if GuidancePhrases.isDone(text), noteGuidanceDone() { return .taken }
        if startsDictationLater(text) { return .taken }
        if isConfirmationPending, filter.onlyApproves(text) {
            emit(.voiceNotice(Messages.typedNotTaken(Messages.ignoredDuringConfirmation)))
            return .taken
        }
        if filter.isPauseRequest(text) {
            if isConfirmationPending {
                emit(.voiceNotice(Messages.typedNotTaken(Messages.ignoredDuringConfirmation)))
                return .taken
            }
            return pauseRunningTurn() ? .taken : .turn(text)
        }
        if let request = filter.replacement(in: text) {
            if case .started = replaceTurn(with: request, recorder: recorder, ticket: ticket) { return .taken }
            return .turn(request)
        }
        if let order = boardOrder(text) {
            followBeside(order, text)
            return .taken
        }
        if takesSound(text, recorder: recorder) { return .taken }
        if takesTalkRoute(text, whileRunning: true) {
            guard case .started(let reply) = startTalkBeside(text, admission: .request, recorder: recorder, ticket: ticket) else { return .turn(text) }
            await withTaskCancellationHandler {
                await reply.completion()
            } onCancel: {
                reply.cancel(reason: Messages.cancelled)
            }
            return .taken
        }
        switch queueInstruction(text, ticket: ticket) {
        case .accepted: return .taken
        case .full:
            emit(.voiceNotice(Messages.typedNotTaken(Messages.ignoredQueueFull)))
            return .taken
        case .turnOver: return .turn(text)
        }
    }
}
