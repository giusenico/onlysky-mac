// OnlySkyAppCore — the bar's model: the reducer, the timers, and whether the bar may be on screen now.
//
// • A reply stays its reading time (2.5 s + 55 ms a character, 4…20 s), restarted when its text changes; a
//   question stays until the next turn (or Esc). VoiceOver gets each final reply once, as an announcement.
// • A warning or an error stays while the turn runs, then lingers 2.5 s (more for a long one, at most 12 s)
//   once the session rests; so does the rest of a finished turn (its sentence, its last action).
// • Ignored speech: faint, 2 s, then forgotten.
// • A reply given beside the running task (`aside`) has its own time, 4…15 s from when it is finished, whatever
//   the task does meanwhile: it outlives the task's end and stays under its final reply. An unfinished one
//   with no news for 15 s goes. The owner's stops and the talk key take it away at once, a new command only
//   once it has been up 2 s. VoiceOver gets it once, when finished.
// • A line about whose voice is listened to (`voiceNotice`) has a place of its own, under whatever is there, and its own
//   reading time. It never replaces anything, never brings the bar up while OnlySky acts in Azione, and is not up with an
//   approval panel, a sentence being heard or a reply being written: it waits at most 20 s for its place, or as long as it
//   takes when it says that who may command has changed.
// • While continuous listening is on and nothing else is going on: the small «In ascolto» pill.
// • Never over a click target: in agisci the bar is off screen while the session acts (from the moment
//   `.state(.acting)` arrives, which Kit sends before it judges and performs any action of that run) unless an
//   aside is up (Kit keeps `.acting` for a whole planner run: it would never be read) or continuous listening is on
//   (one small line says that it listens, what it hears and what it drops), and it steps aside from
//   the current action's target, from the squares Kit is about to hit-test and from the frame a confirmation is
//   about. Those stay keep-out zones until that action's own outcome (a line from another job does not end
//   them), the confirmation's from the moment the panel appears, so the bar cannot come back over an approved
//   target in the moment between the panel closing and `.state(.acting)`.
// • Never over the owner's work when there is another place: it goes by itself where it hides least (`BarPlacement`).
// • Never over Guida's mark: while one is up its square, OnlySky's cursor and the note bubble are frames the
//   bar moves away from (`BarPlacement`); it does not hide, since «Tocca a te» is what the owner reads.
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit

@MainActor
public final class BarModel: ObservableObject, HitTestClearing {
    // Reading time of a reply.
    public nonisolated static let baseReadingTime: TimeInterval = 2.5
    public nonisolated static let readingTimePerCharacter: TimeInterval = 0.055
    public nonisolated static let minReadingTime: TimeInterval = 4
    public nonisolated static let maxReadingTime: TimeInterval = 20
    /// The main text wraps to this many lines, then ends with «…» (the menu keeps the whole reply).
    public nonisolated static let maxLines = 6
    /// The longest reply kept (bar and menu); longer text ends with «…».
    public nonisolated static let maxStoredCharacters = 4000

    // Linger of a warning, an error or a finished turn once the session rests.
    public nonisolated static let lingerSeconds: TimeInterval = 2.5
    public nonisolated static let maxLingerSeconds: TimeInterval = 12
    nonisolated static let shortMessageCharacters = 60
    nonisolated static let secondsPerExtraCharacter: TimeInterval = 0.06
    public nonisolated static let ignoredLingerSeconds: TimeInterval = 2
    /// «Aggiunto: «…»» stays this long from the moment Kit queues the instruction, shown whenever the bar
    /// may be on screen meanwhile (in agisci not while acting); then it is dropped.
    public nonisolated static let queuedNoteSeconds: TimeInterval = 2.5

    /// A finished aside's longest stay.
    public nonisolated static let maxAsideTime: TimeInterval = 15
    /// An unfinished aside with no new text for this long goes: its end never came.
    public nonisolated static let asideStallTime: TimeInterval = 15
    /// A finished aside is not replaced, nor cleared by a new command, before this.
    public nonisolated static let asideProtectedTime: TimeInterval = 2

    /// The longest a line about whose voice is listened to waits for its place on the bar (`voiceNotice`): the longest
    /// reading time. Later it is old news, unless it says that who may command has changed.
    public nonisolated static let noticePatience: TimeInterval = 20

    /// A reply's reading time, at most 15 s: the task goes on meanwhile.
    public nonisolated static func asideTime(for text: String) -> TimeInterval {
        min(maxAsideTime, readingTime(for: text))
    }

    public nonisolated static func readingTime(for text: String) -> TimeInterval {
        let time = baseReadingTime + readingTimePerCharacter * Double(text.count)
        return min(maxReadingTime, max(minReadingTime, time))
    }

    /// 2.5 s, plus reading time beyond 60 characters, at most 12 s.
    public nonisolated static func linger(characters: Int) -> TimeInterval {
        let extra = Double(max(0, characters - shortMessageCharacters)) * secondsPerExtraCharacter
        return min(maxLingerSeconds, lingerSeconds + extra)
    }

    /// What the window shows, nil when the bar is off screen. Published before `state`.
    @Published public private(set) var display: BarDisplay?
    @Published public private(set) var state = BarState()
    /// The whole last reply, for the menu (in memory only).
    @Published public private(set) var lastReply: String?
    /// The frame a confirmation is about (top-left screen points), kept until the action's outcome.
    public private(set) var confirmationFrame: CGRect?
    /// Squares Kit is about to hit-test (`clear(boxes:)`), kept out of the bar's way until the action's outcome.
    public private(set) var clearedBoxes: [CGRect] = []
    /// While Guida's mark is up: its square, the cursor beside it and the note bubble (top-left points).
    public private(set) var guidanceFrames: [CGRect] = []
    private var guidanceWatch: AnyCancellable?
    /// Where the owner's work is (`WorkArea`), and what OnlySky last acted on in this turn: the bar keeps off both.
    public private(set) var work = BarWork()

    /// Continuous listening is on (set by the host from `ContinuousListeningModel.status`).
    public var continuousListening = false {
        didSet { publish() }
    }
    /// Where the owner wants the bar and how big (`SettingsModel.barLook`).
    public var look = BarLook() {
        didSet { publish() }
    }
    /// The running session's mode (set when the session is built).
    public var mode: ExecutionMode = .dryRun {
        didSet { commit(state) }
    }
    /// The host's element table, when it has one: names ids the route did not.
    public var elementLabel: ((Int) -> String?)?
    /// The app's preparation of the speech model (`VoicePreparationModel.phase`); nil when unknown.
    public var voicePhase: VoicePreparationModel.Phase?
    /// VoiceOver: called once per final reply.
    public var onAnnounce: ((String) -> Void)?

    private enum Timer: Equatable {
        case reading(BarMessage)
        case linger(BarMessage?, String)
        case ignored(BarMessage)
    }

    private let scheduler: Scheduling
    private var hideWork: ScheduledWork?
    private var timer: Timer?
    private var noteWork: ScheduledWork?
    /// The current aside's time (by its number), and each finished one's first 2 s.
    private var asideWork: (id: Int, work: ScheduledWork)?
    private var protectionWork: [Int: ScheduledWork] = [:]
    /// The voice line's time: on the bar, or waiting for its place.
    private var noticeWork: (notice: BarVoiceNotice, work: ScheduledWork)?
    /// Azione: the action under way, from its `willPerform` to its own outcome.
    private var inFlight: (action: Action, frame: CGRect?)?

    public init(scheduler: Scheduling) {
        self.scheduler = scheduler
    }

    public func apply(_ event: SessionEvent) {
        let next = BarReducer.reduce(state, event, mode: mode, elementLabel: elementLabel, voicePhase: voicePhase)
        updateKeepOut(for: event)
        // A finished aside still up has been read out already.
        let readOut = state.asides.filter { !$0.isWriting }.map(\.text)
        if case .spoke = event, let message = next.message, message.kind == .reply || message.kind == .question {
            lastReply = message.text
            if !readOut.contains(message.text) { onAnnounce?(message.text) }
        }
        if case .aside(_, done: true) = event, let aside = next.aside, aside.id == next.asideCount, next.asideCount != state.asideCount {
            lastReply = aside.text
            if !readOut.contains(aside.text) { onAnnounce?(aside.text) }
        }
        // VoiceOver: the step and the note, once when each wait begins.
        if case .guidanceWaiting(true) = event, !state.guidanceWaiting, let line = Self.yourTurnAnnouncement(next) {
            onAnnounce?(line)
        }
        commit(next)
        switch event {
        case .instructionQueued: startNoteTimer()
        case .ignoredSpeech where state.queuedNote != nil: startNoteTimer()
        default: break
        }
    }

    /// The menu's «Ferma tutto»: what was said beside the task goes at once, like everything else (the task's own
    /// end follows from Kit).
    public func ownerStopped() {
        guard state.aside != nil || state.voiceNotice != nil else { return }
        commit(state.withoutAsides().withoutVoiceNotice())
    }

    /// What the bar keeps clear of lasts until the outcome of the action it is for. In Azione, while an action
    /// is under way, a line that is not about it (listening switched off, a background job, the voice, another
    /// action) ends nothing.
    private func updateKeepOut(for event: SessionEvent) {
        switch event {
        case .heard: work.recent = nil
        case .willPerform(_, let frame?) where OverlayGeometry.isUsable(frame): work.recent = frame
        default: break
        }
        switch event {
        case .willPerform(let action, let frame):
            inFlight = mode == .act ? (action, frame.flatMap { OverlayGeometry.isUsable($0) ? $0 : nil }) : nil
            return
        case .performed(let action, _):
            if let inFlight, inFlight.action != action { return }
        case .skipped, .failed:
            if inFlight != nil { return }
        case .denied, .finished, .heard, .state(.idle), .state(.listening):
            break
        default:
            return
        }
        releaseKeepOut()
    }

    private func releaseKeepOut() {
        inFlight = nil
        confirmationFrame = nil
        clearedBoxes = []
    }

    /// The screen was read: the window in front, frames only.
    public func setWorkArea(_ area: WorkArea) {
        guard area.focus != work.focus || area.items != work.items else { return }
        work.focus = area.focus
        work.items = area.items
        publish()
    }

    /// Keeps out of the way of `guidance`'s mark while it is up.
    public func follow(_ guidance: GuidanceModel) {
        // `@Published` sends the new value before it is stored: use it, never `guidance.mark`.
        guidanceWatch = guidance.$mark.sink { [weak self] mark in self?.setGuidanceMark(mark) }
    }

    /// The mark now up (nil: none).
    public func setGuidanceMark(_ mark: GuidanceMark?) {
        let frames = mark.map(Self.frames(of:)) ?? []
        guard frames != guidanceFrames else { return }
        guidanceFrames = frames
        publish()
    }

    /// The square, the cursor beside it, and the bubble when there is a note.
    public nonisolated static func frames(of mark: GuidanceMark) -> [CGRect] {
        [mark.square, mark.cursor.frame, mark.bubble].filter(OverlayGeometry.isUsable)
    }

    /// The approval panel appeared for an action at `frame` (nil: no frame, e.g. the planner's own request).
    public func confirmationShown(frame: CGRect?) {
        confirmationFrame = frame.flatMap { OverlayGeometry.isUsable($0) ? $0 : nil }
        publish()
    }

    /// Kit is about to hit-test these squares: the bar steps aside from them at once (its window is ordered
    /// out in the same main-actor turn) and stays aside until the action's outcome.
    public func clear(boxes: [CGRect]) {
        let usable = boxes.filter(OverlayGeometry.isUsable)
        guard !usable.isEmpty else { return }
        clearedBoxes += usable
        publish()
    }

    /// Another session's events start now (`SessionCoordinator.onSessionShown`) and nothing more of the old one
    /// arrives, not even if it was given up on mid-turn: the bar goes to rest, drops its targets, and keeps
    /// what it was showing for its own time (the cut turn's «Impostazioni cambiate: mi fermo.» above all).
    public func sessionReplaced() {
        var next = state
        next.session = .idle
        next.transcript = nil
        next.targetFrame = nil
        next.targets = [:]
        next.pendingTarget = nil
        next.currentAction = nil
        next.listeningWithoutUtterance = false
        next.guidanceWaiting = false
        next.guidanceStep = nil
        next.guidanceNote = nil
        if next.message?.kind == .partial { next.message = nil }
        // An aside being written will never be finished; a finished one keeps its time.
        let finished = next.asides.filter { !$0.isWriting }
        next.aside = finished.last
        next.earlierAside = finished.dropLast().last
        releaseKeepOut()
        commit(next)
    }

    /// «Tocca a te: <step>. <note>» (or just one of them).
    static func yourTurnAnnouncement(_ state: BarState) -> String? {
        let parts = [state.guidanceStep, state.guidanceNote].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return "\(BarReducer.yourTurnTitle): " + parts.joined(separator: ". ")
    }

    /// A one-line message from the host (not from the session), shown as a warning.
    public func showNotice(_ text: String) {
        var next = state
        next.message = BarMessage(kind: .warning, text: DisplayText.clean(text, maxLength: BarReducer.maxMessage))
        commit(next)
    }

    private func commit(_ given: BarState) {
        var next = given
        let hasRoom = next.hasRoomForVoiceNotice && !isOutOfTheWay(next)
        next.voiceNotice?.isUp = hasRoom
        state = next
        if next.queuedNote == nil {
            noteWork?.cancel()
            noteWork = nil
        }
        publish()
        updateTimer()
        updateAsideTimers()
        updateNoticeTimer()
    }

    /// Azione: off screen while the session acts, so it can never sit over a click target (not during Guida's
    /// «Tocca a te»: OnlySky touches nothing then; nor while an aside is up: it steps aside from each target).
    private func isOutOfTheWay(_ state: BarState) -> Bool {
        mode == .act && state.session == .acting && !state.guidanceWaiting && state.aside == nil
    }

    private func startNoteTimer() {
        noteWork?.cancel()
        noteWork = scheduler.schedule(after: Self.queuedNoteSeconds) { [weak self] in
            guard let self else { return }
            self.noteWork = nil
            var next = self.state
            next.queuedNote = nil
            self.commit(next)
        }
    }

    /// The bar's own words («In ascolto», «Ci penso…») again, in the new language. What was said in the old one goes as it was said.
    public func languageChanged() { publish() }

    private func publish() {
        let next = computeDisplay()
        if next != display { display = next }
    }

    private func computeDisplay() -> BarDisplay? {
        let content = if isOutOfTheWay(state) {
            continuousListening ? BarContent.listeningWhileActing(state) : nil
        } else {
            BarContent(state: state) ?? (continuousListening ? .resting : nil)
        }
        guard let content else { return nil }
        var keepOut: [CGRect] = []
        for frame in [state.targetFrame, inFlight?.frame, confirmationFrame].compactMap({ $0 }) + clearedBoxes where !keepOut.contains(frame) {
            keepOut.append(frame)
        }
        return BarDisplay(content: content, keepOut: keepOut, avoid: guidanceFrames, work: work, look: look)
    }

    // MARK: - Timers

    private func desiredTimer() -> (Timer, TimeInterval)? {
        // A sentence forming in continuous listening: nothing goes meanwhile.
        if state.isFormingSentence { return nil }
        // «Tocca a te» stays until the wait ends (a warning or an error lingers out as usual).
        if state.guidanceWaiting, state.message.map({ $0.kind != .warning && $0.kind != .error }) ?? true { return nil }
        if let message = state.message {
            switch message.kind {
            case .reply, .partial:
                return (.reading(message), Self.readingTime(for: message.text))
            case .question:
                return nil
            case .ignored:
                return (.ignored(message), Self.ignoredLingerSeconds)
            case .warning, .error:
                guard state.session == .idle else { return nil }
                let rest = (state.utterance ?? "") + (state.actionLine ?? "")
                return (.linger(message, rest), Self.linger(characters: message.text.count + (message.detail?.count ?? 0)))
            }
        }
        // What is left of the turn goes with the line said under it.
        guard state.session == .idle, state.hasTurnContent, !state.saysVoiceNotice else { return nil }
        let rest = (state.utterance ?? "") + (state.actionLine ?? "")
        return (.linger(nil, rest), Self.linger(characters: (state.actionLine ?? state.utterance ?? "").count))
    }

    private func updateTimer() {
        let desired = desiredTimer()
        guard desired?.0 != timer else { return }
        hideWork?.cancel()
        hideWork = nil
        timer = desired?.0
        guard let (kind, delay) = desired else { return }
        hideWork = scheduler.schedule(after: delay) { [weak self] in
            guard let self, self.timer == kind else { return }
            self.hideWork = nil
            self.timer = nil
            self.expire(kind)
        }
    }

    private func expire(_ kind: Timer) {
        var next = state
        switch kind {
        case .reading, .ignored:
            next.message = nil
            // At rest nothing of the turn stays once its reply has gone.
            if next.session == .idle { next = next.cleared() }
        case .linger:
            next = next.cleared()
        }
        commit(next)
    }

    /// The current aside's own time, from its last text (paused, like a reply's, while a sentence forms), and the
    /// first 2 s of each finished one.
    private func updateAsideTimers() {
        let counted = state.isFormingSentence ? nil : state.aside
        if counted?.id != asideWork?.id {
            asideWork?.work.cancel()
            asideWork = counted.map { aside in
                let time = aside.isWriting ? Self.asideStallTime : Self.asideTime(for: aside.text)
                return (aside.id, scheduler.schedule(after: time) { [weak self] in self?.asideExpired(aside.id) })
            }
        }
        let protected = state.asides.filter(\.isProtected).map(\.id)
        for (id, work) in protectionWork where !protected.contains(id) {
            work.cancel()
            protectionWork[id] = nil
        }
        for id in protected where protectionWork[id] == nil {
            protectionWork[id] = scheduler.schedule(after: Self.asideProtectedTime) { [weak self] in self?.protectionEnded(id) }
        }
    }

    /// On the bar: its reading time, from when it got its place. Waiting: at most `noticePatience`, unless it says that who
    /// may command has changed.
    private func updateNoticeTimer() {
        guard state.voiceNotice != noticeWork?.notice else { return }
        noticeWork?.work.cancel()
        noticeWork = nil
        guard let notice = state.voiceNotice, notice.isUp || !notice.isChange else { return }
        let time = notice.isUp ? Self.asideTime(for: notice.text) : Self.noticePatience
        noticeWork = (notice, scheduler.schedule(after: time) { [weak self] in self?.noticeExpired(notice.id) })
    }

    private func noticeExpired(_ id: Int) {
        guard state.voiceNotice?.id == id else { return }
        noticeWork = nil
        var next = state.saysVoiceNotice ? state.cleared() : state
        next.voiceNotice = nil
        commit(next)
    }

    private func asideExpired(_ id: Int) {
        guard state.aside?.id == id else { return }
        asideWork = nil
        commit(state.withoutAsides())
    }

    private func protectionEnded(_ id: Int) {
        protectionWork[id] = nil
        var next = state
        if next.aside?.id == id { next.aside?.isProtected = false }
        if next.earlierAside?.id == id { next.earlierAside = nil }
        commit(next)
    }
}
