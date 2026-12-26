// OnlySkyKit — the live board: while people talk, what they say becomes a diagram.
//
// It opens on an order («fammi uno schema mentre parlo», «fammi uno schema del ciclo dell'acqua», «apri la lavagna»), admitted like every
// other: a turn of its own (`TurnRun+Board`), or beside the running task. From then on, until it stops drawing:
// - what the open microphone hears is material for the diagram, not a command: no judge, no planner, nothing on the bar. The words of the
//   sentence still being spoken count too, once they are settled (`heardForBoard`);
// - one small request at a time gets the diagram, the end of what was heard before and the new words (`BoardDrafting`); each line of its answer
//   changes the diagram as it arrives. What is said meanwhile goes with the next one;
// - these stay orders: a sentence that says OnlySky's name (unless it is about the diagram), stop words, the words that switch listening off or choose
//   who may command, and the board's own few (`BoardPhrases.command`). A stop word stops the running task first; with none, the drawing.
//
// Privacy. This is the one case in which words that were not said to OnlySky, and words of a sentence that is not over, leave the Mac: the owner
// asked for exactly that, the board always shows that it is listening, and it stops by itself after `boardIdleMs` without a change. They go to the
// model that draws and nowhere else: never journaled, logged, remembered or saved. When only the owner may command, only sentences in the
// owner's voice are drawn (whose it is is known once a sentence is over: none is read before).
// The model has no tools, and its answer can only become boxes and links (`BoardEdit`).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

/// What a sentence asks of the board.
enum BoardOrder: Equatable, Sendable {
    case open(BoardOpening)
    case command(BoardCommand)
    /// «Aggiungi un riquadro…», with the board open.
    case change
}

/// How an order to the board ended: a line for the owner.
enum BoardReply: Equatable, Sendable {
    case done(String)
    case refused(String)
}

extension Session {
    /// The journal's route of a turn that was for the board.
    static let boardRouteName = "board"
    static let maxBoardFailures = 3

    // MARK: - The board's own buttons

    /// Opens an empty board, or draws again on the open one.
    public func drawOnBoard() {
        guard deps.boardDrafter != nil else {
            emit(.failed(deps.modelUnavailableMessage))
            return
        }
        Task { [weak self] in
            guard let self, case .refused(let why) = await self.startDrawing(nil, saying: nil) else { return }
            self.emit(.failed(why))
        }
    }

    /// Nothing said from now on is drawn; what was said until now still is.
    public func stopDrawing() {
        endDrawing(why: nil)
    }

    public func undoOnBoard() {
        changeBoard { $0.undo(now: timing.now()) }
    }

    /// Gone, with all that was heard for it.
    public func closeBoard() {
        let givesBack = shared.withLock { state -> Bool in
            let givesBack = state.board?.startedListening == true
            state.board?.dropRequest()
            state.board?.watch?.cancel()
            state.board = nil
            emit(.boardHearing(""))
            emit(.board(nil))
            return givesBack
        }
        if givesBack { turnOffContinuousListening(reason: nil) }
    }

    /// The board as it is now; nil: closed.
    public var openBoard: BoardStatus? {
        shared.withLock { $0.board?.status }
    }

    /// Takes over the board of the session this one replaces (a settings change). Only the diagram: it does not listen until asked.
    public func keepBoard(_ kept: BoardStatus) {
        shared.withLock { state in
            guard !state.stopped, state.board == nil else { return }
            var board = BoardState(now: timing.now())
            board.status = kept
            board.status.canUndo = false
            if kept.phase == .drawing { board.status.phase = .stopped(why: Messages.boardSettingsChanged) }
            state.board = board
            emit(.board(board.status))
        }
    }

    // MARK: - Orders

    /// What `utterance`, surely said to OnlySky, asks of the board; nil: nothing. «Annulla» is the board's only while it draws, and only
    /// when heard: typed, or said with the talk key, it is what it always was.
    func boardOrder(_ utterance: String) -> BoardOrder? {
        guard deps.boardDrafter != nil else { return nil }
        if let isDrawing = shared.withLock({ $0.board?.isDrawing }) {
            if let command = BoardPhrases.command(utterance, drawing: false) { return .command(command) }
            if isDrawing, BoardPhrases.command(utterance, drawing: true) == .stop { return .command(.stop) }
            if BoardPhrases.isChange(utterance) { return .change }
        }
        return BoardPhrases.opening(utterance, isApp: Self.isAppName).map(BoardOrder.open)
    }

    func follow(_ order: BoardOrder, _ utterance: String) async -> BoardReply {
        switch order {
        case .open(let opening):
            return await startDrawing(opening, saying: utterance)
        case .command(.resume):
            return await startDrawing(nil, saying: nil)
        case .command(let command):
            obey(command)
            return .done(Messages.board(command))
        case .change:
            addToBoard(utterance, segment: nil)
            return .done(Messages.boardChanging)
        }
    }

    /// The same beside the running task.
    func followBeside(_ order: BoardOrder, _ utterance: String) {
        Task { [weak self] in
            guard let self else { return }
            switch await self.follow(order, utterance) {
            case .done(let line), .refused(let line):
                self.emit(.aside(line, done: true))
                self.say(line)
            }
        }
    }

    private func obey(_ command: BoardCommand) {
        switch command {
        case .close: closeBoard()
        case .stop: stopDrawing()
        case .resume: drawOnBoard()
        case .undo: undoOnBoard()
        case .copy: emit(.boardCopyAsked)
        case .clear:
            changeBoard {
                $0.clear(now: timing.now())
                return true
            }
        }
    }

    private static let appNames = Set(KnownAppNames.starter.map(TextNormalizer.normalize))

    private static func isAppName(_ word: String) -> Bool {
        appNames.contains(word)
    }

    // MARK: - Drawing on and off

    /// `opening` nil: goes on with the open board, or opens an empty one. Else a new diagram (the one that was there can be undone), unless it is
    /// drawing already: then the sentence is more of the same.
    private func startDrawing(_ opening: BoardOpening?, saying sentence: String?) async -> BoardReply {
        if let refusal = monthlyRefusal() { return .refused(refusal) }
        var started = false
        var noMicrophone: String?
        if !shared.withLock({ $0.openMic.isActive }) {
            do {
                try await startContinuousListening()
                started = true
            } catch {
                noMicrophone = (error as? ContinuousListeningUnavailable)?.message ?? Messages.listeningNotStarted(error)
            }
        } else if shared.withLock({ $0.openMic.isLost }) {
            // Still on, and coming back by itself: until then nothing is heard.
            noMicrophone = Messages.listeningLost
        }
        // What the sentence itself says can be drawn all the same.
        if let noMicrophone, opening != .subject { return .refused(noMicrophone) }
        let now = timing.now()
        let opened = shared.withLock { state -> Bool in
            guard !state.stopped else { return false }
            // What is said is for one of the two; the microphone stays on.
            let gaveMicrophone = endDictation(.stopped, in: &state)
            let wasDrawing = state.board?.isDrawing ?? false
            var board = state.board ?? BoardState(now: now)
            if opening != nil, !wasDrawing { board.clear(now: now) }
            // «Fammi uno schema mentre parlo» holds nothing to draw, unless it goes on.
            if let sentence, opening == .subject || BoardState.words(sentence).count > Self.longOpening { board.add(sentence) }
            board.status.phase = noMicrophone.map { .stopped(why: $0) } ?? .drawing
            board.startedListening = board.startedListening || started || gaveMicrophone
            board.failures = 0
            board.lastChangeAt = now
            state.board = board
            emit(.board(board.status))
            return true
        }
        guard opened else { return .refused(Messages.cancelled) }
        if noMicrophone == nil { watchBoard() }
        pumpBoard()
        return .done(noMicrophone != nil ? Messages.boardSubjectOnly : opening == .subject ? Messages.boardSubject : Messages.boardListening)
    }

    private static let longOpening = 9

    /// The drawing stops and the board stays. What was heard until now is still drawn, unless `dropsWords`.
    private func endDrawing(why: String?, dropsWords: Bool = false) {
        let givesBack = shared.withLock { endDrawing(why: why, dropsWords: dropsWords, in: &$0) }
        if givesBack { turnOffContinuousListening(reason: nil) }
    }

    /// The same under the session's lock. True: the board had switched the microphone on, the caller switches it off.
    @discardableResult
    func endDrawing(why: String?, dropsWords: Bool = false, in state: inout Shared) -> Bool {
        guard var board = state.board else { return false }
        if dropsWords {
            board.dropRequest()
            board.waiting = ""
            board.open = nil
        }
        guard board.isDrawing else {
            state.board = board
            return false
        }
        board.closeOpenSentence()
        board.status.phase = .stopped(why: why)
        board.watch?.cancel()
        board.watch = nil
        // What was said meanwhile was not said to OnlySky: what comes next is no follow-up.
        state.conversationUntil = nil
        state.actedUntil = nil
        defer {
            board.startedListening = false
            state.board = board
            emit(.boardHearing(""))
            emit(.board(board.status))
            if !dropsWords { Task { [weak self] in self?.pumpBoard() } }
        }
        return board.startedListening
    }

    /// The kill switch, or the end of the session: nothing more is sent.
    func haltBoard() {
        endDrawing(why: nil, dropsWords: true)
    }

    private func watchBoard() {
        let timing = self.timing
        let watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(timing.boardPollMs))
                guard !Task.isCancelled, let self else { return }
                let isIdle = self.shared.withLock { state in
                    state.board.map { $0.isDrawing && timing.now().timeIntervalSince($0.lastChangeAt) * 1_000 >= Double(timing.boardIdleMs) } ?? true
                }
                if isIdle {
                    self.endDrawing(why: Messages.boardIdle)
                    return
                }
            }
        }
        shared.withLock { state in
            state.board?.watch?.cancel()
            if state.board?.isDrawing == true { state.board?.watch = watch } else { watch.cancel() }
        }
    }

    /// `change` returns whether the diagram is another one.
    private func changeBoard(_ change: (inout BoardState) -> Bool) {
        shared.withLock { state in
            guard var board = state.board else { return }
            let isChanged = change(&board)
            state.board = board
            if isChanged { emit(.board(board.status)) }
        }
        pumpBoard()
    }

    // MARK: - What is heard

    /// A sentence heard by the open microphone, past the stop words and past who may command. True: it was the board's.
    func boardTakes(_ text: String, segment: Int?, running: Bool) -> Bool {
        guard let isDrawing = shared.withLock({ $0.board?.isDrawing }) else { return false }
        // While a task runs «annulla» is for that.
        if running, deps.router.grammar.isStop(text, whileRunning: true) { return false }
        if let command = BoardPhrases.command(text, drawing: isDrawing) {
            obey(command)
            return true
        }
        guard isDrawing else {
            guard BoardPhrases.isChange(text) else { return false }
            addToBoard(text, segment: nil)
            return true
        }
        if running, GuidancePhrases.isDone(text), noteGuidanceDone() { return true }
        guard !Conversation.saysName(text) || BoardPhrases.isChange(text) || BoardPhrases.opening(text, isApp: Self.isAppName) != nil else {
            return false
        }
        addToBoard(text, segment: segment)
        return true
    }

    private func addToBoard(_ text: String, segment: Int?) {
        shared.withLock { state in
            guard state.board != nil else { return }
            state.board?.close(text, segment: segment)
            // Until it is on the board, unless it already is (`draw`).
            let isWaiting = state.board?.waiting.isEmpty == false || state.board?.request != nil
            if state.board?.isDrawing == true { emit(.boardHearing(isWaiting ? Self.tail(text) : "")) }
        }
        pumpBoard()
    }

    /// Segment `id` is over, whatever became of it.
    func boardSentenceIsOver(_ id: Int, in state: inout Shared) {
        guard state.board?.open?.segment == id else { return }
        state.board?.open = nil
        emit(.boardHearing(""))
    }

    /// One partial of the open sentence. True: the board is drawing, and it is nobody else's.
    func heardForBoard(_ partial: SpeechPartial, text: String, listener: any ContinuousListening, generation: Int) -> Bool {
        // Whoever is near a locked Mac is not drawing on it.
        guard deps.screenIsLocked?() != true else { return false }
        let now = timing.now()
        guard let running = shared.withLock({ $0.board?.isDrawing == true && $0.enrolment == nil ? Self.turnRunning($0) : nil }) else { return false }
        let grammar = deps.router.grammar
        guard !Conversation.saysName(text), !(running && grammar.isStop(text, whileRunning: true)) else { return false }
        let filter = OpenMicFilter()
        let isOrder = grammar.isStop(text, whileRunning: running) || filter.isStopListening(text) || speakerMode(text) != nil
            || BarPhrases.isUnmistakable(text) || asksToClearDrawings(text) || BoardPhrases.command(text, drawing: true) != nil
        let hasAllWords = partial.isStable || partial.coversSpeech
        let closes = shared.withLock { state -> Bool in
            guard state.openMic.generation == generation, state.openMic.status == .on, !state.stopped, state.openMic.speaking == 0,
                  state.pushToTalkHold == nil, !state.openMic.isOwnVoice(text, now: now), state.board?.isDrawing == true else { return false }
            var tracked = state.openMic.partial.flatMap { $0.id == partial.segmentID ? $0 : nil }
                ?? PartialSegment(id: partial.segmentID, text: text, wordsSince: now)
            if tracked.text != text {
                tracked.text = text
                tracked.wordsSince = now
                tracked.closeAsked = nil
            }
            // Said to OnlySky until a moment ago («OnlySky» heard, then not): its line leaves the bar and the task goes on.
            clearPartialOnBar(&state)
            noteSpeechHold(segment: tracked.id, addressed: false, now: now, in: &state)
            // The rest of a sentence that stopped a task is not for the diagram.
            let closes = (isOrder || tracked.stoppedTurn) && hasAllWords && tracked.closeAsked == nil
            if closes { tracked.closeAsked = .certain }
            state.openMic.partial = tracked
            if !isOrder, !tracked.stoppedTurn, !state.onlyOwner {
                state.board?.hear(text, segment: partial.segmentID, isSettled: hasAllWords)
                emit(.boardHearing(Self.tail(text)))
            }
            return closes
        }
        if closes { listenerCalls.enqueue { await listener.closeSegmentEarly(partial.segmentID, confidence: .certain) } }
        pumpBoard()
        return true
    }

    private static func tail(_ text: String) -> String {
        text.count > 140 ? "…" + text.suffix(139) : text
    }

    // MARK: - Requests

    /// Sends what is waiting, if it is enough and no request is on its way.
    private func pumpBoard() {
        guard let drafter = deps.boardDrafter else { return }
        let next = shared.withLock { state -> (id: Int, draft: BoardDraft)? in
            guard !state.stopped, state.board?.request == nil, let taken = state.board?.take(), var board = state.board else { return nil }
            board.requests += 1
            board.request = BoardRequest(id: board.requests, words: taken.words)
            state.board = board
            return (board.requests, BoardDraft(diagram: board.status.diagram.text, heard: taken.heard, words: taken.words))
        }
        guard let next else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.draw(next.draft, request: next.id, drafter: drafter)
        }
        shared.withLock { state in
            if state.board?.request?.id == next.id { state.board?.request?.task = task } else { task.cancel() }
        }
    }

    private func draw(_ draft: BoardDraft, request id: Int, drafter: any BoardDrafting) async {
        if let refusal = monthlyRefusal() {
            giveUp(request: id, why: refusal)
            return
        }
        let startedAt = timing.now()
        var failure: Error?
        do {
            for try await line in drafter.lines(for: draft) {
                guard let edit = BoardEdit(line: line) else { continue }
                shared.withLock { state in
                    // Undone, cleared or closed meanwhile: these lines are nobody's.
                    guard state.board?.request?.id == id, state.board?.apply(edit, now: timing.now()) == true, let board = state.board else { return }
                    emit(.board(board.status))
                }
            }
        } catch {
            failure = error
        }
        guard shared.withLock({ $0.board?.request?.id == id }) else { return }
        if let warning = recordMonthlySpend() { announce(warning) }
        var restMs = Double(timing.boardIntervalMs) - timing.now().timeIntervalSince(startedAt) * 1_000
        if let failure {
            let failures = shared.withLock { state -> Int in
                guard state.board?.request?.id == id else { return 0 }
                // Words the model would not draw are not asked again.
                if failure as? BoardDraftError != .refused { state.board?.giveBack(draft.words) }
                state.board?.failures += 1
                return state.board?.failures ?? 0
            }
            if failures >= Self.maxBoardFailures || Self.isHopeless(failure) {
                giveUp(request: id, why: (failure as? BoardDraftError)?.message ?? talkFailure(failure))
                return
            }
            restMs = Self.pauseMs(after: failure, failures: failures)
        } else {
            shared.withLock { state in
                guard state.board?.request?.id == id else { return }
                state.board?.failures = 0
                state.board?.noteDrawn(draft.words)
                if state.board?.waiting.isEmpty == true, state.board?.open == nil { emit(.boardHearing("")) }
            }
        }
        if restMs >= 1 { await timing.sleep(Int(restMs)) }
        shared.withLock { state in
            if state.board?.request?.id == id { state.board?.request = nil }
        }
        pumpBoard()
    }

    /// No model draws any more: what waits is dropped, and the board says why.
    private func giveUp(request id: Int, why: String) {
        let givesBack = shared.withLock { state -> Bool in
            guard state.board?.request?.id == id else { return false }
            // The task that is running this: nothing to cancel.
            state.board?.request = nil
            guard state.board?.isDrawing != true else { return endDrawing(why: why, dropsWords: true, in: &state) }
            state.board?.waiting = ""
            state.board?.status.phase = .stopped(why: why)
            if let board = state.board { emit(.board(board.status)) }
            return false
        }
        if givesBack { turnOffContinuousListening(reason: nil) }
    }

    /// Asking again would end the same way.
    private static func isHopeless(_ error: Error) -> Bool {
        switch error as? ClaudeError {
        case .missingKey, .unauthorized: true
        default: false
        }
    }

    private static func pauseMs(after error: Error, failures: Int) -> Double {
        if case .rateLimited(let seconds?) = error as? ClaudeError, seconds.isFinite { return min(max(seconds, 1), 20) * 1_000 }
        return 1_000 * pow(2, Double(max(failures, 1) - 1))
    }
}
