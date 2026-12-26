// OnlySkyKit — a number over every control of the window in front («mostra i numeri»), for what has no name to say. Then «dodici» presses that
// control (`TurnRun+Numbers`), with no judge and no model; «clicca 12» with no numbers up is still about a label.
//
// A number belongs to the control it was drawn on, never to a place: it is looked for again when it is said, and if it is gone nothing is
// pressed. The numbers are drawn again and the owner is told.
//
// They go after a press («tieni i numeri»: they are drawn again after it), and at once with the owner's own click, scroll or key, with Esc,
// a stop word, another app in front, secure keyboard input, `numbersMaxMs` without a word (kept: `numbersKeptMaxMs`), or anything else
// OnlySky does on the Mac. While they are up the window is watched: when what they are on has changed they are drawn again, but not while
// somebody is speaking, who may be reading one.
//
// Not over OnlySky's own window nor an excluded app, and not with secure keyboard input: said why. While a task runs they wait for its end.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

/// What the app draws (`SessionEvent.numbers`), in global screen points.
public struct ShownNumbers: Equatable, Sendable {
    public struct Control: Equatable, Sendable {
        public let number: Int
        public let frame: CGRect
        /// How many characters are written in it, which the number must not cover; 0 for an icon.
        public let textLength: Int

        public init(number: Int, frame: CGRect, textLength: Int) {
            self.number = number
            self.frame = frame
            self.textLength = textLength
        }
    }

    public var controls: [Control]
    /// Where the window has text of its own.
    public var texts: [CGRect]

    public init(controls: [Control] = [], texts: [CGRect] = []) {
        self.controls = controls
        self.texts = texts
    }
}

struct NumbersState {
    struct Drawn {
        let table: UISnapshot
        let items: [NumberedItem]

        /// `number` was on `element` of the newer `fresh`.
        func had(_ number: Int, on element: UIElement, of fresh: UISnapshot) -> Bool {
            items.first { $0.number == number }.flatMap { NumberedControls.find($0, drawnFrom: table, in: fresh) }?.id == element.id
        }
    }

    struct Shown {
        let table: UISnapshot
        let items: [NumberedItem]
        /// Of `pages`, from 0 (`Session+NumberPages`).
        let page: Int
        let pages: Int
        /// nil: not known.
        var front: FrontWindow?
        let since: Date
        /// The ones they took the place of: a number said as these came up was read off those.
        let before: Drawn?
        var lookedAt: Date

        var drawn: Drawn { Drawn(table: table, items: items) }

        func item(_ number: Int) -> NumberedItem? { items.indices.contains(number - 1) ? items[number - 1] : nil }
    }

    var shown: Shown?
    /// «Tieni i numeri».
    var keeps = false
    /// The page asked for, and the window it is of.
    var page = 0
    var pageOf: UISnapshot?
    /// The owner knows that not everything has a number.
    var hasToldOfMore = false
    /// What was up when OnlySky last took them down to draw them again.
    var last: Drawn?
    /// To be drawn when the running turn is over; `dueIn`: only if that app is still in front.
    var isDue = false
    var dueIn: String?
    /// Moved by whatever asks for them or takes them away: a read still going on for an earlier one draws nothing.
    var asked = 0
    var lastWordAt = Date.distantPast
    var watch: Task<Void, Never>?
}

/// What a sentence is to the numbers that are up.
enum NumberPick {
    /// Nothing: no numbers, or it is about something else.
    case none
    case order(NumberedOrder)
    /// No such number, or it was read off the ones just replaced: the owner was told.
    case refused
}

extension Session {
    // MARK: - «Mostra i numeri»

    /// What `text` asks of the numbers; «togli i numeri» only while there are some to take away, «altri numeri» while some are up.
    func numbersCommand(_ text: String) -> NumbersCommand? {
        guard let command = NumberPhrases.command(text) else { return nil }
        return shared.withLock { state in
            switch command {
            case .show, .keep: true
            case .hide: state.numbers.shown != nil || state.numbers.isDue || state.numbers.keeps
            case .more, .previous: state.numbers.shown != nil
            }
        } ? command : nil
    }

    /// False: it is about something else. Never a turn, as `movesBar`.
    func changesNumbers(_ text: String) -> Bool {
        switch numbersCommand(text) {
        case .show: showNumbers()
        case .keep: keepNumbers()
        case .hide: takeNumbersAway()
        case .more: turnNumbers(by: 1)
        case .previous: turnNumbers(by: -1)
        case nil: return false
        }
        return true
    }

    private func keepNumbers() {
        let areUp = shared.withLock { state in
            state.numbers.keeps = true
            return state.numbers.shown != nil
        }
        if areUp { emit(.aside(Messages.numbersKept, done: true)) } else { showNumbers() }
    }

    func showNumbers(page: Int = 0) {
        let now = timing.now()
        let ask = shared.withLock { state -> Int? in
            state.numbers.page = page
            state.numbers.asked += 1
            state.numbers.lastWordAt = now
            state.numbers.isDue = Self.turnRunning(state)
            state.numbers.dueIn = nil
            return state.numbers.isDue ? nil : state.numbers.asked
        }
        guard let ask else {
            emit(.aside(Messages.numbersWhenDone, done: true))
            return
        }
        Task { await self.drawNumbers(ask) }
    }

    /// Reads the controls and puts the numbers on them, if nothing else was asked since `ask`. `onlyIn`: only over that app.
    private func drawNumbers(_ ask: Int, onlyIn: String? = nil) async {
        func isWanted(_ state: Shared) -> Bool { state.numbers.asked == ask && !state.stopped }
        let front = await deps.frontWindow?.frontWindow()
        // Judged before anything is read, then on what was read.
        var refusal = numbersRefusal(over: front?.bundleID)
        var table: UISnapshot?
        if refusal == nil {
            do { table = try await everyControl() } catch { refusal = Messages.snapshotUnavailable(error) }
        }
        if refusal == nil { refusal = numbersRefusal(over: table?.bundleID) }
        let wanted = shared.withLock { $0.numbers.page(on: table) }
        let pages = table.map { NumberedControls.pageCount(of: $0) } ?? 0
        let page = max(0, min(wanted, pages - 1))
        let items = table.map { NumberedControls.choose(from: $0, page: page) } ?? []
        if refusal == nil, items.isEmpty { refusal = Messages.noNumbers }
        let now = timing.now()
        let (refused, told) = shared.withLock { state -> (String?, String?) in
            guard isWanted(state) else { return (nil, nil) }
            // Another app came in front: they were for the one before.
            let isElsewhere = onlyIn != nil && table.map { $0.bundleID != onlyIn } ?? true
            guard refusal == nil, !isElsewhere, let table else {
                takeNumbersAway(&state)
                return (refusal, nil)
            }
            let isNew = state.numbers.shown == nil
            let before = state.numbers.isTurning(to: page, of: table) ? nil : state.numbers.shown?.drawn ?? state.numbers.last
            state.numbers.shown = NumbersState.Shown(table: table, items: items, page: page, pages: pages, front: front, since: now, before: before, lookedAt: now)
            (state.numbers.page, state.numbers.pageOf) = (page, table)
            if isNew { state.numbers.lastWordAt = now }
            emit(.numbers(ShownNumbers(items, of: table)))
            watchNumbers(&state)
            return (nil, state.numbers.tellsOfMore())
        }
        if let refused { refuseNumbers(refused) }
        if let told { emit(.aside(told, done: true)) }
    }

    /// Whoever says them may be looking at the window, not at the bar.
    func refuseNumbers(_ line: String) {
        emit(.aside(line, done: true))
        say(line)
    }

    /// Why there are none over the app `bundleID`; nil: there may be.
    private func numbersRefusal(over bundleID: String?) -> String? {
        if deps.secureInput.isEnabled { return Messages.numbersSecureInput }
        if deps.ownMenuIsInUse?() == true { return Messages.numbersOwnWindow }
        guard let bundleID else { return nil }
        if CaptureGuard.isExcluded(bundleID, by: [CaptureGuard.ownBundleID]) { return Messages.numbersOwnWindow }
        return CaptureGuard.isExcluded(bundleID, by: deps.gate.policy.offLimitsBundleIDs) ? Messages.numbersExcludedApp : nil
    }

    /// The table with the controls that have no name too, if the reader can tell.
    func everyControl() async throws -> UISnapshot {
        guard let reader = deps.ui as? any EveryControlReading else { return try await deps.ui.snapshot(maxElements: timing.maxElements) }
        return try await reader.everyControl(maxElements: timing.numbersMaxElements)
    }

    // MARK: - Away

    /// Nothing is up nor kept nor due any more.
    func takeNumbersAway() { shared.withLock { takeNumbersAway(&$0) } }

    private func takeNumbersAway(_ state: inout Shared) {
        hideNumbers(&state)
        state.numbers.keeps = false
        state.numbers.forgetPage()
    }

    private func hideNumbers(_ state: inout Shared) {
        state.numbers.asked += 1
        state.numbers.isDue = false
        state.numbers.last = nil
        guard state.numbers.shown != nil else { return }
        state.numbers.shown = nil
        emit(.numbers(ShownNumbers()))
    }

    /// OnlySky is about to do something on the Mac: what they are on may move. Kept, they are drawn again at the end of the turn.
    func numbersGiveWay() { shared.withLock { numbersGiveWay(&$0) } }

    func numbersGiveWay(_ state: inout Shared) {
        guard let shown = state.numbers.shown else { return }
        guard state.numbers.keeps else { return takeNumbersAway(&state) }
        hideNumbers(&state)
        (state.numbers.isDue, state.numbers.dueIn, state.numbers.last) = (true, shown.table.bundleID, shown.drawn)
    }

    /// The owner's own click, scroll or key. Not the click that answers OnlySky's panel.
    func ownerMovedUnderNumbers() {
        let now = timing.now()
        shared.withLock { state in
            let answers = state.confirmationPending != nil || [state.activityGrace?.until, state.answerGrace?.until].contains { $0.map { now < $0 } ?? false }
            if !answers { takeNumbersAway(&state) }
        }
    }

    /// Drawn again at the end of this turn, whose number was on something that is gone.
    func numbersAreDue() {
        shared.withLock { ($0.numbers.isDue, $0.numbers.dueIn) = (true, nil) }
    }

    /// The end of a turn.
    func drawDueNumbers() {
        let due = shared.withLock { state -> (ask: Int, app: String?)? in
            guard state.numbers.isDue, state.turn == nil, !state.stopped else { return nil }
            state.numbers.isDue = false
            state.numbers.asked += 1
            return (state.numbers.asked, state.numbers.dueIn)
        }
        if let due { Task { await self.drawNumbers(due.ask, onlyIn: due.app) } }
    }

    // MARK: - «Dodici»

    /// `text` is an order for the numbers that are up. Not while OnlySky's panel waits for an answer, nor while the board draws.
    func isForNumbers(_ text: String) -> Bool {
        shared.withLock { isForNumbers(text, $0) }
    }

    private func isForNumbers(_ text: String, _ state: Shared) -> Bool {
        state.numbers.shown != nil && state.confirmationPending == nil && state.board?.isDrawing != true && NumberPhrases.order(text) != nil
    }

    /// Takes the order that `text` is: from here on the numbers are down. `since`: when it began to be said.
    func pickNumbered(_ text: String, since: Date? = nil) -> NumberPick {
        let (pick, told) = shared.withLock { state -> (NumberPick, String?) in
            guard isForNumbers(text, state), let shown = state.numbers.shown, let order = NumberPhrases.order(text) else { return (.none, nil) }
            var items: [NumberedItem] = []
            for number in order.numbers {
                guard let item = shown.item(number) else { return (.refused, Messages.noSuchNumber(number)) }
                if let since, since.timeIntervalSince(shown.since) * 1_000 < Double(timing.numbersReadingMs),
                   shown.before?.had(number, on: item.element, of: shown.table) == false {
                    return (.refused, Messages.numbersJustChanged)
                }
                items.append(item)
            }
            numbersGiveWay(&state)
            return (.order(NumberedOrder(order: order, items: items, table: shown.table)), nil)
        }
        if let told { refuseNumbers(told) }
        return pick
    }

    /// Said to the open microphone, by somebody who may command: the numbers asked for, or one of them. While people talk to each other a number
    /// is theirs, unless OnlySky is named, and the judge is asked about the rest. True: nothing more to do with `text`.
    func takesNumbersBySpeech(
        _ text: String, item: HeardSegment, recorder: TurnRecorder, note: ListeningNote, running: Bool, speaker: SentenceSpeaker?, generation: Int
    ) async -> Bool {
        let othersTalk = peopleTalking(now: timing.now()) && !Conversation.saysName(text)
        if isForNumbers(text) {
            guard !othersTalk else {
                ignore(text, Messages.ignoredNotSure, wasForIt: false)
                return true
            }
            switch pickNumbered(text, since: item.saidSince) {
            case .none: return false
            case .refused: return true
            case .order(let order):
                dispatch(
                    text, recorder: recorder, ownerActs: nil, startedWhileRunning: running, admission: .numbered(order), standing: .direct, listening: note
                )
                return true
            }
        }
        guard numbersCommand(text) != nil, !shared.withLock({ $0.board?.isDrawing == true }) else { return false }
        if othersTalk {
            let verdict = await verdictWhileRunning(text, speaker: speaker).verdict
            guard isListening(generation) else { return true }
            guard verdict == .forAssistant || verdict == .conversation else {
                ignore(text, Messages.ignoredNotSure, wasForIt: false)
                return true
            }
            endPeopleTalking()
        }
        closeHelp()
        guard changesNumbers(text) else { return false }
        ownerIsHeard()
        somebodyIsHere()
        return true
    }

    /// Something was said: whoever speaks may still be choosing.
    func noteWordOverNumbers() {
        let now = timing.now()
        shared.withLock { $0.numbers.lastWordAt = now }
    }

    // MARK: - The watch

    private func watchNumbers(_ state: inout Shared) {
        guard state.numbers.watch == nil else { return }
        let pollMs = timing.numbersPollMs
        state.numbers.watch = Task { [weak self] in
            repeat {
                // In real time, like the watchdog: the session clock decides what is over.
                try? await Task.sleep(for: .milliseconds(pollMs))
            } while await self?.checkNumbers() == true
        }
    }

    private enum NumbersCheck { case over, fine, look(NumbersState.Shown), redraw(ask: Int, app: String) }

    /// False: there are none any more, and the watch is over.
    private func checkNumbers() async -> Bool {
        let front = await windowUnderNumbers()
        let now = timing.now()
        let isSpeaking = deps.continuousListener?.openSegmentID != nil
        let isSecure = deps.secureInput.isEnabled
        let check = shared.withLock { state -> NumbersCheck in
            guard var shown = state.numbers.shown, !state.stopped else {
                state.numbers.watch = nil
                return .over
            }
            let maxMs = state.numbers.keeps ? timing.numbersKeptMaxMs : timing.numbersMaxMs
            let isOld = now.timeIntervalSince(state.numbers.lastWordAt) * 1_000 >= Double(maxMs) && !isSpeaking
            if isOld || isSecure || front.map({ $0.bundleID != shown.table.bundleID }) == true {
                takeNumbersAway(&state)
                state.numbers.watch = nil
                return .over
            }
            // The running turn takes them down when it does something.
            guard !isSpeaking, !Self.turnRunning(state) else { return .fine }
            if let front, let was = shown.front, was != front { return redraw(&state, shown) }
            if shown.front == nil { shown.front = front }
            let looks = now.timeIntervalSince(shown.lookedAt) * 1_000 >= Double(timing.numbersLookMs)
            if looks { shown.lookedAt = now }
            state.numbers.shown = shown
            return looks ? .look(shown) : .fine
        }
        switch check {
        case .over: return false
        case .fine: return true
        case .redraw(let ask, let app): await drawNumbers(ask, onlyIn: app)
        case .look(let shown):
            guard let fresh = try? await everyControl(), NumberedControls.hasChanged(shown.items, drawnFrom: shown.table, page: shown.page, to: fresh) else { return true }
            let check = shared.withLock { state -> NumbersCheck in
                guard let now = state.numbers.shown, now.table == shown.table, deps.continuousListener?.openSegmentID == nil else { return .fine }
                return redraw(&state, now)
            }
            if case .redraw(let ask, let app) = check { await drawNumbers(ask, onlyIn: app) }
        }
        return true
    }

    private func redraw(_ state: inout Shared, _ shown: NumbersState.Shown) -> NumbersCheck {
        state.numbers.asked += 1
        return .redraw(ask: state.numbers.asked, app: shown.table.bundleID)
    }

    /// nil when it is not known, or it is OnlySky's own (its menu): nothing has moved.
    private func windowUnderNumbers() async -> FrontWindow? {
        guard let front = await deps.frontWindow?.frontWindow(), front.bundleID != CaptureGuard.ownBundleID else { return nil }
        return front
    }
}

extension ShownNumbers {
    init(_ items: [NumberedItem], of table: UISnapshot) {
        let numbered = Set(items.map(\.element.id))
        controls = items.map { item in
            // An empty field shows its name, or nothing.
            let value = NumberedControl.isField(item.element) ? TurnRun.gateText(item.element.value ?? "") : nil
            return Control(number: item.number, frame: item.element.frame, textLength: (value ?? TurnRun.gateText(item.element.label) ?? "").count)
        }
        texts = table.elements.filter { $0.role == "AXStaticText" && !numbered.contains($0.id) }.map(\.frame)
    }
}

extension HeardSegment {
    /// When it began to be said, or a little before.
    var saidSince: Date { heardAt.addingTimeInterval(-segment.duration - segment.closingSilence) }
}
