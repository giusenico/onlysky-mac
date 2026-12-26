// OnlySkyKit — what a stop ends. Whatever goes on by itself belongs in the first list; what a word stops too, in the second.
import OnlySkyContract
import OnlySkyCore

extension Session {
    /// All that goes on, at once: double Esc, the menu's «Ferma tutto», the end of the session.
    func cancelEverything(reason: String) {
        let (turn, capture) = shared.withLock { state -> (TurnControl?, VoiceCapture?) in
            defer {
                state.capture = nil
                state.pending = nil
                state.handsPause = nil
                state.pauseSentAway = true
                tellPaused(in: &state)
                // Nothing said for the stopped turn is passed on, nor what an alert was about to start.
                state.instructions.discardAll()
                state.alerts.due = []
                endRing(&state)
            }
            return (state.turn, state.capture)
        }
        turn?.cancel(reason: reason)
        endDictation(.stopped)
        haltBoard()
        takeNumbersAway()
        closeHelp()
        dropMemoryQuestion()
        cancelTalkBeside(reason: reason)
        capture?.abort()
        releasePushToTalkHold()
        stopSpeech()
        cancelBackground()
        settleIdle()
    }

    /// The same by a word, typed, said with the talk key or `heard`. It is for what is in front: the turn, which whoever took the word has stopped
    /// (`turnStopped`), or else a dictation or a drawing, or else the background tasks. «Ferma tutto» is for all of them. Returns the line about the
    /// background tasks: that they ended, or that they go on.
    func stopWhatGoesOn(_ word: String, turnStopped: Bool, heard: Bool = false) -> String? {
        stopSpeech()
        takeNumbersAway()
        let everything = deps.router.grammar.stopsEverything(word)
        let inFront = shared.withLock { $0.dictation != nil || $0.board?.isDrawing == true }
        if inFront, everything || !turnStopped {
            // Heard, it comes after the words dictated before it, which are written first.
            if heard { dictate([.end]) } else { endDictation(.stopped) }
            stopDrawing()
        }
        return everything || !turnStopped && !inFront ? cancelBackground() : backgroundContinuesLine
    }
}
