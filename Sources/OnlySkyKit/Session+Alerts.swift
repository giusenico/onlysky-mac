// OnlySkyKit — standing alerts: «quando finisce il download avvisami», «quando batto le mani metti in pausa la musica». The Mac sets by itself
// the ones whose words leave no doubt (`Session+AlertWords`), the planner turns the other sentences into a check (`set_alert`, `TurnRun+Alerts`);
// the session watches for it after that turn is over (`Session+AlertWatch`), and when it happens says so, or starts a turn with the owner's own
// sentence.
//
// - They belong to the session: in memory only, at most `AlertsState.max`, each gone once it goes off, after `alertMaxAgeMs`, or with the
//   session (a settings change hands them over, `Session+KeptAlerts`). «Ogni volta che…» goes off until it is removed, at most `maxTimes` times
//   and never twice within `restSeconds`: what it starts may make it happen again. Other tasks, «basta» and the stop button leave them, but «basta» to what one is doing, or has just done, takes that one away; double Escape, the menu and «togli tutti gli avvisi» do not.
// - Told: a line in the bar, on a screen that nobody can see once they can, that stays until the owner gives a sign of being there (a key, a click, a
//   word to OnlySky), with a soft sound; what was asked with a time rings (`Session+Ring`). Spoken even when replies are only written, unless its own switch is off, but to a muted Mac, in a dictation or over somebody who is speaking,
//   nor then with somebody else near, who would hear a name or a message.
// - Done: a turn like any other, through the same gate, in the words the owner had said, never the model's nor the screen's. It waits until nothing
//   else runs, nobody is speaking, dictating or using the mouse, and the Mac is not locked; after `alertDueMaxMs` it is not done any more, and that is said.
//   A stop drops it. With no planner it is done only where it was asked, and after a sound with a click (`AlertPlace`). A sound near a locked Mac starts nothing, then or later: that is said too, and the alert stands.
// - The journal has the kind of what was waited for, never its text.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

/// One alert, as the app lists it.
public struct AlertSummary: Identifiable, Equatable, Sendable {
    public let id: Int
    public let text: String
    /// When it goes off, for one asked with a time.
    public let date: Date?

    public init(id: Int, text: String, date: Date? = nil) {
        self.id = id
        self.text = text
        self.date = date
    }
}

struct StandingAlert: Sendable {
    let id: Int
    let purpose: AlertPurpose
    /// What the owner said, whole.
    let words: String
    var expiresAt: Date
    var watch: AlertWatch
    /// Where it was asked, for one that the Mac carries out by itself there.
    var place: AlertPlace?
    /// Nothing was being downloaded when it was set: until something is, it waits less.
    var awaitsDownload = false
    /// The owner knows that with the listening off it is not heard.
    var isKnownUnheard = false
    /// How many times it may still go off, for one that does every time; and not before when. Nil: once.
    var timesLeft: Int?
    var restsUntil = Date.distantPast
    /// The looks at the screen a model was asked about, and how many it answered; when the next one is due; what the last one showed, and what they cost.
    var looks = 0
    var answers = 0
    var nextLook: Date
    var lastFrame: Data?
    var spentUSD = 0.0

    var check: AlertCheck { watch.check }
    /// It is to be done then, not only told.
    var acts: Bool { purpose == .act }
    var rings: Bool { check.rings(for: purpose) }
    var hasHappened: Bool { restsUntil > .distantPast }
    /// It does not go off again.
    var isOver: Bool { timesLeft ?? 0 == 0 }
    func isDueForLook(at now: Date) -> Bool { if case .screen = check { now >= nextLook } else { false } }
    var date: Date? { if case .time(let date) = check { date } else { nil } }

    /// How the owner knows it: their own words for what is to be done, the Mac's for what is to be told.
    func line(now: Date) -> String {
        acts ? Messages.scrub(words, maxLength: 120) + (timesLeft.map(Messages.alertTimes) ?? "") : Messages.alertSet(check, purpose: purpose, timesLeft: timesLeft, now: now)
    }
}

struct AlertsState {
    static let max = 5
    static let maxTimes = 20
    static let restSeconds = 10.0
    /// «Ferma» this soon after an alert has done something is about it.
    static let stopSeconds = 10.0

    var standing: [StandingAlert] = []
    /// It has happened, and what was asked waits for its turn. `since`: when it was to be done, on a Mac that slept long before it could be.
    var due: [(alert: StandingAlert, since: Date)] = []
    /// The one whose turn ended last, and when, with no other task since.
    var acted: (id: Int, at: Date)?
    /// Lines that nobody could have read yet.
    var unread: [String] = []
    /// The lines on the bar since they went off, with no sign of the owner after them.
    var shown: ShownLines?
    /// The owner's clicks, keys and words so far.
    var signs = 0
    /// How many lines are being said, these or any other (`Session.voice`): heard though replies are only written.
    var voices = 0
    var lastID = 0
    var watch: Task<Void, Never>?
    /// The sleep of `watch` between two looks.
    var nap: Nap?
    /// The look at the screen under way.
    var looking: Task<Void, Never>?
    /// What the listener was told to listen for.
    var sounds: Set<AwaitedSound> = []
    var hasAskedForDownloads = false
    /// How many times all of them were removed: what was still being set then is not set.
    var removals = 0
    /// The owner's last click or key.
    var lastInput: Date?
    var ringing: RingingAlerts?
    /// The ones asked with a time that went off last, and when it was or when they stopped ringing: «rimanda» is about them.
    var rang: (alerts: [StandingAlert], at: Date)?
    /// `signs` when a ring last ended with nobody there: no more than that, nobody has come back.
    var unanswered: Int?
    var sound = RingSound.unseen

    var isEmpty: Bool { standing.isEmpty && due.isEmpty && unread.isEmpty && shown == nil }
}

struct ShownLines {
    var lines: [String]
    let signs: Int
    var at: Date
}

extension Session {
    /// The route of an alert that was told, in the journal and in the memory of the last turns.
    static let alertRouteName = "alert"

    // MARK: - For the app

    /// The ones waiting, oldest first.
    public var alerts: [AlertSummary] {
        let now = timing.now()
        return shared.withLock { $0.alerts.standing.map { AlertSummary(id: $0.id, text: $0.line(now: now), date: $0.date) } }
    }

    public func removeAlert(_ id: Int) {
        shared.withLock { state in
            state.alerts.standing.removeAll { $0.id == id }
            // One that goes off every time may have something waiting to be done.
            state.alerts.due.removeAll { $0.alert.id == id }
            alertsChanged(&state)
        }
    }

    public func removeAllAlerts() { dropAlerts() }

    /// Every one of them, and what they were about to start. Returns how many there were.
    @discardableResult
    func dropAlerts() -> Int {
        shared.withLock { state in
            let count = state.alerts.standing.count + state.alerts.due.count
            (state.alerts.standing, state.alerts.due, state.alerts.unread, state.alerts.shown) = ([], [], [], nil)
            endRing(&state)
            state.alerts.rang = nil
            state.alerts.removals += 1
            alertsChanged(&state)
            return count
        }
    }

    /// Under the lock, after any change: whoever looks starts again with the ones there are, or stops; and the listener is told which sounds.
    func alertsChanged(_ state: inout Shared) {
        watchAlerts(&state)
        if state.alerts.standing.isEmpty { state.alerts.looking?.cancel() }
        let sounds = Set(state.alerts.standing.compactMap { if case .sound(let sound) = $0.check { sound } else { nil } })
        guard sounds != state.alerts.sounds, let listener = deps.continuousListener else { return }
        state.alerts.sounds = sounds
        let targets = sounds.map(\.rawValue).sorted().compactMap(SoundTarget.named)
        let heard: @Sendable (String) -> Void = { [weak self] name in self?.heardSound(name) }
        listenerCalls.enqueue { _ = await listener.listen(for: targets, heard: heard) }
    }

    // MARK: - It has happened

    /// Under the lock: takes the alerts that `goesOff` says have gone off. What is to be done waits for its turn; what is to be told is for the caller.
    /// One that goes off every time stays, and is not looked at while it rests: what changes meanwhile is news after.
    func takeFired(_ state: inout Shared, now: Date, _ goesOff: (inout StandingAlert) -> Bool) -> [StandingAlert] {
        var fired: [StandingAlert] = []
        for index in state.alerts.standing.indices where now >= state.alerts.standing[index].restsUntil && goesOff(&state.alerts.standing[index]) {
            // What it did the last time still waits for its turn: once is enough.
            if state.alerts.due.contains(where: { $0.alert.id == state.alerts.standing[index].id }) { continue }
            state.alerts.standing[index].timesLeft = state.alerts.standing[index].timesLeft.map { $0 - 1 }
            state.alerts.standing[index].restsUntil = now.addingTimeInterval(AlertsState.restSeconds)
            fired.append(state.alerts.standing[index])
        }
        guard !fired.isEmpty else { return [] }
        state.alerts.standing.removeAll { alert in fired.contains { $0.id == alert.id && $0.isOver } }
        state.alerts.due += fired.filter(\.acts).map { ($0, $0.date ?? now) }
        state.alerts.unread += fired.filter { $0.acts && $0.timesLeft == 0 }.map { Messages.alertUsedUp($0.words) }
        return fired.filter { !$0.acts }
    }

    func tell(of fired: [StandingAlert]) {
        guard !fired.isEmpty else { return }
        let lines = fired.map { alert in
            Messages.alertHappened(alert.check, purpose: alert.purpose, words: alert.words, now: timing.now()) + (alert.timesLeft == 0 ? " " + Messages.alertUsedUp(alert.words) : "")
        }
        // Only one that has asked a model has any request: another task's stay for its own line.
        for (alert, line) in zip(fired, lines) {
            note(alert.words, action: Self.firedAction(alert), outcome: "ok", reply: line, costUSD: alert.spentUSD, requests: alert.looks > 0 ? takeRequests() : [])
        }
        let line = lines.joined(separator: " ")
        let now = timing.now()
        let isHearing = deps.continuousListener?.openSegmentID != nil
        let somebodySpeaks = shared.withLock { state in
            isListenedTo(state, isHearing: isHearing) || peopleTalking(state, now: now) || !deps.spokenReplies && isOverheard(state, isHearing: isHearing, now: now)
        }
        // In a call it would be said to whoever is at the other end.
        if !somebodySpeaks, deps.speaksAlerts?() ?? true, deps.soundIsOff?() != true, !seemsInCall { say(line, evenIfWritten: true) }
        ring(for: fired)
        lightScreen()
        write(line)
    }

    static func firedAction(_ alert: StandingAlert) -> String { "alert_fired \(alert.check.kind)" }

    /// What was set or told with no turn: a line in the journal, and in the memory of the last turns, for «aprila» or «anzi, venti» may come next.
    /// No request of its own: nothing of it is still to be done.
    func note(_ words: String, action: String, outcome: String, reply: String, costUSD: Double = 0, requests: [RequestReport] = []) {
        var recorder = TurnRecorder(utterance: words, startedAt: timing.now())
        recorder.record.route = Self.alertRouteName
        recorder.record.costUSD = costUSD
        recorder.record.actions = [action]
        recorder.record.outcomes = [outcome]
        if let journal = deps.journal as? any ReasonedJournalWriting {
            journal.append(recorder.record, details: JournalDetails(requests: requests))
        } else {
            deps.journal.append(recorder.record)
        }
        rememberTurn(TurnNote(
            utterance: words, route: Self.alertRouteName, actions: [], ending: .done, stoppedByLimit: false, endedAt: timing.now(), reply: reply, isRequest: false
        ))
        tellOfUnwrittenJournal()
    }

    /// In the bar, now or as soon as it can be seen.
    func write(_ line: String) {
        shared.withLock { state in
            guard !state.stopped else { return }
            state.alerts.unread.append(line)
            if state.alerts.watch == nil { watchAlerts(&state) } else { state.alerts.nap?.wake() }
        }
        showUnread()
    }

    func showUnread() {
        guard deps.screenIsLocked?() != true, deps.screenIsOn?() ?? true else { return }
        let now = timing.now()
        let (lines, isNew, isFree) = shared.withLock { state -> ([String], Bool, Bool) in
            if let shown = state.alerts.shown, shown.signs != state.alerts.signs { state.alerts.shown = nil }
            let isNew = !state.alerts.unread.isEmpty
            guard isNew || state.alerts.shown.map({ now.timeIntervalSince($0.at) * 1_000 >= Double(timing.alertLineMs) }) == true else { return ([], false, false) }
            // With the ones that nobody has come back to yet: each once, the last few.
            let unread = state.alerts.unread
            let lines = Array(((state.alerts.shown?.lines ?? []).filter { !unread.contains($0) } + unread).suffix(AlertsState.max))
            state.alerts.shown = ShownLines(lines: lines, signs: state.alerts.signs, at: now)
            state.alerts.unread = []
            return (lines, isNew, !Self.turnRunning(state))
        }
        guard !lines.isEmpty else { return }
        let rings = isRinging
        emit(.aside(lines.joined(separator: " "), done: true))
        guard isNew else { return }
        if !rings { deps.alertSound?() }
        if isFree { openConversationWindow() }
    }

    /// Starts the oldest thing that waits to be done, if nothing is in its way.
    func carryOutDue() {
        guard shared.withLock({ !$0.alerts.due.isEmpty }) else { return }
        let now = timing.now()
        let isInTheWay = deps.screenIsLocked?() == true || deps.ownMenuIsInUse?() == true
        let (late, start) = shared.withLock { state -> ([StandingAlert], (StandingAlert, TurnRegistration)?) in
            guard !Task.isCancelled, !state.stopped else { return ([], nil) }
            let isLate = { (since: Date) in now.timeIntervalSince(since) * 1_000 >= Double(self.timing.alertDueMaxMs) }
            let late = state.alerts.due.filter { isLate($0.since) }.map(\.alert)
            state.alerts.due.removeAll { isLate($0.since) }
            guard !isInTheWay, let next = state.alerts.due.first?.alert, isFreeForAlerts(state, now: now) else { return (late, nil) }
            state.alerts.due.removeFirst()
            let registration = register(next.words, dropsInstructions: false, in: &state)
            registration.control.firedAlert = next
            return (late, (next, registration))
        }
        for alert in late { write(Messages.alertNotDone(alert.words, at: alert.date)) }
        guard let (alert, registration) = start else { return }
        Task { [weak self] in
            guard let self else { return }
            var recorder = TurnRecorder(utterance: alert.words, startedAt: timing.now())
            recorder.mark(.speechEnd)
            await runTurn(registration, utterance: alert.words, recorder: recorder, followsInstruction: true)
        }
    }

    /// No task runs or is paused, no answer is awaited, nothing is being dictated, and the owner is neither speaking nor using the mouse or the keyboard.
    private func isFreeForAlerts(_ state: Shared, now: Date) -> Bool {
        !Self.turnRunning(state) && state.handsPause?.task == nil && state.enrolment == nil && state.dictation == nil
            && state.openMic.partial == nil && !state.openMic.processing && state.openMic.backlog.isEmpty
            && !state.memory.askedWithin(Double(timing.openMicAnswerWindowMs) / 1_000, now: now)
            && (state.alerts.lastInput.map { now.timeIntervalSince($0) * 1_000 >= Double(timing.handsResumeMs) } ?? true)
    }

    func hasJustActed(_ state: Shared, now: Date) -> Bool {
        guard let acted = state.alerts.acted, state.alerts.standing.contains(where: { $0.id == acted.id }) else { return false }
        return now.timeIntervalSince(acted.at) <= AlertsState.stopSeconds
    }

    /// Under the lock, at a stop word: the alert that was doing something, or had just done it, would do it again. Nil: none.
    func takeStopped(_ state: inout Shared, now: Date) -> StandingAlert? {
        guard hasJustActed(state, now: now), let index = state.alerts.standing.firstIndex(where: { $0.id == state.alerts.acted?.id }) else { return nil }
        let alert = state.alerts.standing.remove(at: index)
        state.alerts.acted = nil
        alertsChanged(&state)
        return alert
    }

    // MARK: - Sounds

    /// The listener, in its own audio. Whoever is near a locked Mac is not known to be its owner: nothing is done for them.
    private func heardSound(_ name: String) {
        guard let sound = AwaitedSound(rawValue: name) else { return }
        let isLocked = deps.screenIsLocked?() == true
        let now = timing.now()
        let (told, notDone) = shared.withLock { state -> ([StandingAlert], [String]) in
            guard !state.stopped, state.openMic.isActive, state.openMic.speaking == 0 else { return ([], []) }
            let before = (state.alerts.standing.count, state.alerts.due.count)
            // Once for as long as nobody has read it.
            let notDone = state.alerts.standing.filter { isLocked && $0.acts && $0.check == .sound(sound) && now >= $0.restsUntil }
                .map { Messages.alertNotDoneLocked(sound, words: $0.words) }.filter { !state.alerts.unread.contains($0) }
            let told = takeFired(&state, now: now) { !($0.acts && isLocked) && $0.watch.look(.heard(sound), at: now) }
            // Who looks starts again at once, with what is to be done now.
            if (state.alerts.standing.count, state.alerts.due.count) != before { alertsChanged(&state) }
            return (told, notDone)
        }
        tell(of: told)
        for line in notDone { write(line) }
    }

    /// The listening is over, and some alerts need it: said once for each.
    func tellOfUnheardSounds() {
        let isNews = shared.withLock { state -> Bool in
            guard !state.stopped else { return false }
            var isNews = false
            for index in state.alerts.standing.indices where !state.alerts.standing[index].isKnownUnheard {
                guard case .sound = state.alerts.standing[index].check else { continue }
                state.alerts.standing[index].isKnownUnheard = true
                isNews = true
            }
            return isNews
        }
        if isNews { emit(.aside(Messages.soundsNeedListening, done: true)) }
    }

    /// The owner's own listening: a microphone that OnlySky has opened by itself, for a dictation, the board or a voice to learn, goes with it.
    var hearsSounds: Bool {
        shared.withLock {
            $0.openMic.isActive && $0.dictation?.startedListening != true && $0.board?.startedListening != true && $0.enrolment?.startedListening != true
        }
    }
}
