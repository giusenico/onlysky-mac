// OnlySkyKit — an order to the live board as a turn of its own (`Session+Board`): it opens, stops or changes the board and says so in a line. No
// screen is read, nothing is captured, nothing is performed on the Mac. What is drawn afterwards belongs to no turn.
import OnlySkyCore

extension TurnRun {
    /// What the utterance asks of the board, if it was surely said to OnlySky.
    var boardOrder: BoardOrder? {
        switch admission {
        case .request: session.boardOrder(utterance)
        // «Fammi uno schema del ciclo dell'acqua» may sound like a wish for words.
        case .talk, .talkOrLook: standing == .unsure ? nil : session.boardOrder(utterance)
        case .look, .declined, .numbered: nil
        }
    }

    func takeToBoard(_ order: BoardOrder) async {
        recorder.record.route = Session.boardRouteName
        recorder.mark(.routed)
        noteSpeechToRoute()
        let reply = await session.follow(order, utterance)
        guard !isCancelled else { return }
        switch reply {
        case .done(let line):
            shownReply = line
            speak(line)
        case .refused(let why):
            fail(why)
        }
    }
}
