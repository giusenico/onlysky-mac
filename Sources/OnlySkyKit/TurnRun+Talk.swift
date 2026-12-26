// OnlySkyKit — the talk route as a turn of its own (`Session+Talk`): the reply streams like any reply and opens the
// conversation window; no table is read, nothing is captured, nothing is performed.
import Foundation
import OnlySkyCore

extension TurnRun {
    /// Replies in words. False when the Mac is needed after all and may be used: nothing was shown, and the planner takes
    /// over in this same turn, for a request to do it, for `Admission.talkOrLook` only to look.
    func converse() async -> Bool {
        recordTalkRoute()
        control.isTalk = true
        if session.macAnswer(utterance) == nil, let refusal = session.monthlyRefusal() {
            fail(refusal)
            return true
        }
        startReplyLine()
        let outcome = await session.talk(utterance, runningTask: nil) { [self] written in
            guard !isCancelled else { return }
            markOnce(.firstToken)
            noteFirstWords()
            replyLine = written
            session.emit(.replyPartial(written))
        }
        guard !isCancelled else { return true }
        switch outcome {
        case .reply(let text):
            shownReply = text
            speak(text)
        case .needsMac:
            if admission == .talkOrLook {
                admission = .look
                control.becomeLook()
                return false
            }
            guard admission == .talk else {
                control.isTalk = false
                return false
            }
            offersToLook = true
            shownReply = Messages.offerToLook
            speak(Messages.offerToLook)
        case .failed(let error):
            startReplyLine()
            fail(session.talkFailure(error))
        case .cancelled:
            break
        }
        return true
    }

    /// The owner said no to «Vuoi che guardi lo schermo?»: nothing is looked at and no model is asked.
    func declineOffer() {
        recordTalkRoute()
        shownReply = Messages.offerDeclined
        speak(Messages.offerDeclined)
    }

    private func recordTalkRoute() {
        recorder.record.route = Session.talkRouteName
        recorder.mark(.routed)
        noteSpeechToRoute()
    }
}
