// OnlySkyKit — timers, wake-up calls and reminders ring (`AlertRing`): one soft sound wakes nobody. Only what was asked with a time does, and only to
// be told: every few seconds for the first half minute, then every half minute, for five minutes at most.
//
// - Once it has sounded it ends at the first sign of the owner: a key, a click, a scroll, a word to OnlySky, any touch or the unlocking of a locked Mac.
//   What they did or said before its first sound is no answer to it: only «ferma il timer», or a stop from the menu or the keyboard, ends it unheard.
//   The talk key silences it at once and leaves it there for the words that follow.
// - While it rings whoever talks about it talks to OnlySky, with no name, no judge and no turn, on a locked Mac too: «ok», «grazie», «ferma il
//   timer» end it, and nothing else. An «ok» is not for it when people are talking to each other, nor in another voice when only the owner may
//   command; «sono sveglio», «basta», «ferma il timer» always are. An «ok» that OnlySky was waiting for, to a question or for a guided step, ends it and
//   is the answer all the same. A stop word also stops what runs, as ever. «Rimanda di cinque minuti», then or right after: the same alert again.
// - It never sounds while the talk key is down, while OnlySky speaks, or with the sound switch off; muting the Mac ends it. Gone off on a muted Mac it is
//   there in writing only: if the sound comes back within the five minutes, with no sign of the owner since, it rings from there. A sentence being heard or read
//   holds it for a quarter of a minute at most, for some rooms are never quiet: near the end the listener is asked to end the sentence at the next
//   breath, and then it sounds over whoever is talking. What is being dictated is not lost under it.
// - In what seems a call it does not ring: the soft sound of any other alert, every half minute, for as long and with the same end. Whatever has the
//   microphone seems one, a recorder left open too: so never with the Mac locked or its display off, nor after a ring that nobody has answered until
//   the owner gives a sign. One told softly is no such ring: whoever listens to a call touches nothing. Once the call is over the ring goes on from there.
//   A wake-up call is told softly for a minute only, and then rings as ever: who asked for it is asleep, and in a call somebody gives a sign by then.
// - The open microphone is muted before each sound and until its echo is over, as for OnlySky's voice: it is no sentence, nor a doorbell or an alarm
//   clock that another alert waits for.
import Foundation
import OnlySkyCore

/// The sound that rings, and whether the owner wants sounds.
public struct AlertRing: Sendable {
    let milliseconds: Int
    let isOn: @Sendable () -> Bool
    let play: @Sendable () -> Void

    /// `play` returns at once; the sound lasts at most `milliseconds`.
    public init(milliseconds: Int, isOn: @escaping @Sendable () -> Bool, play: @escaping @Sendable () -> Void) {
        (self.milliseconds, self.isOn, self.play) = (milliseconds, isOn, play)
    }
}

struct RingingAlerts: Sendable {
    static let maxSeconds = 300.0
    /// How long the words said with the talk key may take to come.
    static let talkSeconds = 20.0
    /// How long after it «rimanda» is still about it.
    static let snoozeSeconds = 120.0
    /// How long what is being said holds a sound back, and after how long it is asked for a breath.
    static let waitSeconds = 15.0
    static let breathSeconds = 12.0
    /// How often it is told in a call, and how soon the end of the call is seen.
    static let softSeconds = 30.0
    static let callSeconds = 4.0
    /// How long a wake-up call is told softly.
    static let softWakeSeconds = 60.0

    let alerts: [StandingAlert]
    /// Whether anybody was at the Mac when it went off: the alert itself lights the display. No longer, once a wake-up call has been told softly in vain.
    var mayBeCall: Bool
    /// When it went off, then when it first sounded.
    var since: Date
    /// `AlertsState.signs` at its first sound, or as it went off on a muted Mac: what came before is no answer to it. Nil: it has not sounded yet.
    var signs: Int?
    var next: Date
    /// What is being said has held it back since then.
    var waitsSince: Date?
    /// The talk key was pressed then.
    var heldSince: Date?
    var isSounding = false
    /// The last soft sound in place of a ring.
    var softAt: Date?
    /// It went off on a muted Mac, which still is: nothing rings.
    var waitsForSound: Bool
    let task: Task<Void, Never>

    /// How long after a sound the next one comes.
    func pause(at now: Date) -> TimeInterval { now.timeIntervalSince(since) < 30 ? 4 : 30 }

    /// Told softly for long enough: from here it is a ring like any other, from its first sound.
    mutating func wakesAloud(at now: Date) {
        guard mayBeCall, signs != nil, now.timeIntervalSince(since) >= Self.softWakeSeconds, alerts.contains(where: { $0.purpose == .wake }) else { return }
        (mayBeCall, softAt, since) = (false, nil, now)
    }

    mutating func isHeard(at now: Date, signs: Int) {
        if self.signs == nil { (since, self.signs) = (now, signs) }
    }
}

extension Session {
    var isRinging: Bool { shared.withLock { ringing($0) != nil } }

    /// Under the lock: what rings, or is about to, with no sign of the owner since its first sound.
    func ringing(_ state: Shared) -> RingingAlerts? { ringingOrMuted(state).flatMap { $0.waitsForSound ? nil : $0 } }

    private func ringingOrMuted(_ state: Shared) -> RingingAlerts? {
        state.alerts.ringing.flatMap { $0.signs == nil || $0.signs == state.alerts.signs ? $0 : nil }
    }

    /// The owner has just said something to OnlySky, whatever became of it.
    func ownerIsHeard() { shared.withLock { $0.alerts.signs += 1 } }

    /// `fired` have just gone off, and are told.
    func ring(for fired: [StandingAlert]) {
        let timed = fired.filter { $0.date != nil }
        guard !timed.isEmpty else { return }
        let now = timing.now(), isLocked = deps.screenIsLocked?() == true, isOn = isRingOn, isMuted = isOn && deps.soundIsOff?() == true
        let isSomebodyThere = self.isSomebodyThere
        shared.withLock { state in
            guard !state.stopped else { return }
            let before = ringingOrMuted(state), alerts = (before?.alerts ?? []) + timed
            let mayBeCall = isSomebodyThere && before?.mayBeCall != false
            endRing(&state)
            state.alerts.rang = (alerts, now)
            guard isOn else { return }
            let task = Task { [weak self] in
                var wasLocked = isLocked
                while let pause = self?.ringIfDue(&wasLocked) { try? await Task.sleep(for: pause) }
            }
            state.alerts.ringing = RingingAlerts(
                alerts: alerts, mayBeCall: mayBeCall, since: now, signs: isMuted ? state.alerts.signs : nil, next: now, waitsForSound: isMuted, task: task
            )
        }
    }

    func endRing(_ state: inout Shared) {
        guard let ring = state.alerts.ringing else { return }
        ring.task.cancel()
        state.alerts.ringing = nil
        if !ring.waitsForSound { state.alerts.rang?.at = timing.now() }
    }

    /// The talk key goes down.
    func holdRing() {
        let now = timing.now()
        shared.withLock { if $0.alerts.ringing?.signs != nil { $0.alerts.ringing?.heldSince = now } }
    }

    private var isRingOn: Bool { deps.alertRing?.isOn() == true }

    var isSomebodyThere: Bool { deps.screenIsLocked?() != true && deps.screenIsOn?() != false }

    /// Whoever is at the other end would hear what sounds here.
    var seemsInCall: Bool { isSomebodyThere && !hasLeftRingUnanswered && deps.seemsInCall?() == true }

    private var hasLeftRingUnanswered: Bool { shared.withLock { $0.alerts.unanswered == $0.alerts.signs } }

    // MARK: - The sound

    /// It waits only for silence, or sounds right now.
    var isRingDue: Bool {
        let now = timing.now()
        return shared.withLock { ringing($0).map { $0.isSounding || $0.heldSince == nil && now >= $0.next } ?? false }
    }

    private func soundIsOver() { shared.withLock { $0.alerts.ringing?.isSounding = false } }

    private enum RingStep {
        case end, wait, sound, softSound
        /// The sentence of this segment is asked to end at the next breath.
        case breathe(Int)
    }

    /// Nil: it is over. Else how long until it is seen again, in real time: the session clock decides when it sounds.
    private func ringIfDue(_ wasLocked: inout Bool) -> Duration? {
        let now = timing.now(), isLocked = deps.screenIsLocked?() == true
        let isUnlocked = wasLocked && !isLocked
        wasLocked = isLocked
        // A locked Mac tells of no key and no click.
        let lastTouch = isLocked ? deps.secondsSinceInput?() : nil
        let isInCall = isRingDue && seemsInCall
        let isOn = isRingOn, isMuted = isOn && deps.soundIsOff?() == true, segment = deps.continuousListener?.openSegmentID
        let (step, mute) = shared.withLock { state -> (RingStep, OwnSoundMute?) in
            guard !Task.isCancelled else { return (.end, nil) }
            let elapsed = state.alerts.ringing.map { now.timeIntervalSince($0.since) } ?? .infinity
            let isTouched = state.alerts.ringing?.signs != nil && (isUnlocked || lastTouch ?? .infinity < elapsed)
            guard isOn, !isTouched, !state.stopped, var ring = ringingOrMuted(state), !isMuted || ring.waitsForSound, elapsed < RingingAlerts.maxSeconds else {
                let signsOfLoud = ringing(state).flatMap { $0.softAt == nil ? $0.signs : nil }
                if !isTouched, elapsed >= RingingAlerts.maxSeconds, let signsOfLoud { state.alerts.unanswered = signsOfLoud }
                endRing(&state)
                return (.end, nil)
            }
            if let held = ring.heldSince {
                let isOver = state.capture == nil && state.pending == nil && now.timeIntervalSince(held) >= RingingAlerts.talkSeconds
                if isOver { endRing(&state) }
                return (isOver ? .end : .wait, nil)
            }
            if ring.waitsForSound {
                // Whether it would sound into a call is asked at the next look.
                if !isMuted { (ring.waitsForSound, ring.since, ring.next) = (false, now, now) }
                state.alerts.ringing = ring
                return (.wait, nil)
            }
            guard now >= ring.next, state.capture == nil, state.openMic.speaking == 0, state.alerts.voices == 0 else {
                state.alerts.ringing?.waitsSince = nil
                return (.wait, nil)
            }
            if isInCall { ring.wakesAloud(at: now) }
            if isInCall, ring.mayBeCall {
                let isDue = ring.softAt.map { now.timeIntervalSince($0) >= RingingAlerts.softSeconds } ?? true
                if isDue { ring.softAt = now }
                ring.waitsSince = nil
                ring.isHeard(at: now, signs: state.alerts.signs)
                ring.next = min(now.addingTimeInterval(RingingAlerts.callSeconds), (ring.softAt ?? now).addingTimeInterval(RingingAlerts.softSeconds))
                state.alerts.ringing = ring
                return (isDue ? .softSound : .wait, nil)
            }
            let isTalkedOver = segment != nil || state.openMic.partial != nil
            // A sentence of before the first sound that is about to be a turn would else end it right after.
            let isTurnBeginning = state.pending != nil || state.openMic.dispatched > 0 && state.turn?.isFinished ?? true
            if isTalkedOver || state.openMic.processing || !state.openMic.backlog.isEmpty || isTurnBeginning {
                let since = ring.waitsSince ?? now, waited = now.timeIntervalSince(since)
                ring.waitsSince = since
                state.alerts.ringing = ring
                if waited < RingingAlerts.breathSeconds { return (.wait, nil) }
                if isTalkedOver, waited < RingingAlerts.waitSeconds { return (segment.map(RingStep.breathe) ?? .wait, nil) }
            }
            ring.waitsSince = nil
            ring.isHeard(at: now, signs: state.alerts.signs)
            ring.isSounding = true
            ring.next = now.addingTimeInterval(ring.pause(at: now))
            state.alerts.ringing = ring
            // Muting drops the sentence being said.
            return (.sound, isTalkedOver && state.dictation != nil ? nil : muteForOwnSound(&state))
        }
        if case .breathe(let segment) = step, let listener = deps.continuousListener {
            listenerCalls.enqueue { await listener.closeSegmentEarly(segment, confidence: .certain) }
        }
        if case .sound = step, let ring = deps.alertRing {
            // Not this task's: the end of the ring leaves nothing muted.
            Task {
                await mute?.done.value
                ring.play()
                await timing.sleep(ring.milliseconds)
                await endMute(mute)
                soundIsOver()
            }
        }
        if case .softSound = step { deps.alertSound?() }
        if case .end = step { return nil }
        return .milliseconds(timing.ringPollMs)
    }

    // MARK: - What is said of it

    private enum RingWords {
        /// «Ok», «sono sveglio»: heard.
        case heard(RingPhrases.Answer)
        /// «Ferma il timer»: this one, which no longer stands.
        case end
        /// «Basta»: whatever there is to stop.
        case stop
    }

    /// Nil: nothing rings, or `text` is about something else. `mayBeForOthers`: an «ok» in it may have been said to somebody in the room.
    private func ringWords(_ text: String, mayBeForOthers: Bool) -> RingWords? {
        guard let ring = shared.withLock({ ringing($0) }) else { return nil }
        if isAbout(ring.alerts, text) { return .end }
        guard ring.signs != nil else { return nil }
        if [text, Self.bareWords(text)].contains(where: { deps.router.grammar.isStop($0, whileRunning: true) }) { return .stop }
        return RingPhrases.answer(text).flatMap { $0 == .everyday && mayBeForOthers ? nil : .heard($0) }
    }

    private func isAmongOthers(_ text: String) -> Bool { !Conversation.saysName(text) && peopleTalking(now: timing.now()) }

    /// «Ferma il timer», «spegni la sveglia», «annulla l'avviso»: with others standing, those are meant only when they are the ones that are called so.
    private func isAbout(_ alerts: [StandingAlert], _ text: String) -> Bool {
        let now = timing.now()
        let isNamed = { (about: String) in !AlertPhrases.lines(about: about, in: alerts.map { $0.knownAs(now: now) }).isEmpty }
        if let command = TimerCommand(text) {
            guard command != .howLong else { return false }
            let stands = !standing(for: command).isEmpty
            return switch command {
            case .remove(_, let about?): isNamed(about) || !stands
            case .remove(_, nil): alerts.contains { $0.isMeant(by: command) } || !stands
            case .removeAll, .howLong: !stands
            }
        }
        return switch AlertPhrases.command(text) {
        case .remove(let about?): isNamed(about)
        case .remove(nil): true
        case .removeAll: self.alerts.isEmpty
        case .list, nil: false
        }
    }

    /// Ends what rings when `text` says so. True: nothing more to do with it. `afterItsStop`: its first word has already stopped a task.
    func quietsRing(_ text: String, mayBeForOthers: Bool = false, afterItsStop: Bool = false) -> Bool {
        guard let words = ringWords(text, mayBeForOthers: mayBeForOthers) else { return false }
        return shared.withLock { state in
            state.alerts.signs += 1
            endRing(&state)
            return isAllSaid(words, state, afterItsStop: afterItsStop)
        }
    }

    /// The same for a sentence heard by the open microphone.
    func quietsRing(_ text: String, by speaker: SentenceSpeaker?, afterItsStop: Bool) async -> Bool {
        guard isRinging else { return false }
        let isSomeoneElse = shared.withLock({ $0.onlyOwner }) ? await speaker?.verdict(timing: timing) == .other : false
        return quietsRing(text, mayBeForOthers: isSomeoneElse || isAmongOthers(text), afterItsStop: afterItsStop)
    }

    /// It would, with nothing done.
    func isAboutRing(_ text: String) -> Bool {
        ringWords(text, mayBeForOthers: isAmongOthers(text)).map { words in shared.withLock { isAllSaid(words, $0) } } ?? false
    }

    // MARK: - Once more

    /// The ones that ring, or that rang a moment ago: «rimanda» and «ferma il timer» can only be about them.
    var haveJustRung: [StandingAlert] {
        let now = timing.now()
        return shared.withLock { state in
            guard let rang = state.alerts.rang else { return [] }
            if let ring = ringing(state) { return ring.signs == nil ? [] : rang.alerts }
            return now.timeIntervalSince(rang.at) < RingingAlerts.snoozeSeconds ? rang.alerts : []
        }
    }

    /// «Più tardi», «non ora», «rimanda», and no more. Once it is quiet they may answer anybody, and anything that OnlySky has asked.
    var laterIsAboutRing: Bool {
        let now = timing.now()
        return shared.withLock { state in
            state.dictation == nil && (ringing(state) != nil || !peopleTalking(state, now: now) && !awaitsAnswer(state, now: now))
        }
    }

    /// Said to the open microphone while it rings: by whoever may command, on a locked Mac too. True: nothing more to do with `text`.
    func snoozesRing(_ text: String, by speaker: SentenceSpeaker?, generation: Int) async -> Bool {
        guard isRinging, case .snooze = alertWords(text) else { return false }
        if await mayCommand(speaker, generation: generation) { takesOwnWords(text) }
        return true
    }

    /// The same alerts again, in `seconds`.
    func snooze(_ seconds: Int, words: String) {
        let now = timing.now()
        let again = haveJustRung
        let lines = shared.withLock { state -> [String?] in
            endRing(&state)
            state.alerts.rang = nil
            return again.map { alert in
                let purpose = if case .timer(_, let label) = alert.purpose { AlertPurpose.timer(seconds: seconds, label: label) } else { alert.purpose }
                return stand(AlertWatch(.time(now.addingTimeInterval(Double(seconds))), setAt: now), purpose, words: alert.words, now: now, in: &state)
            }
        }
        let known = lines.compactMap(\.self)
        let warning = known.isEmpty ? "" : soundNote(for: .time(now), .tell)
        let line = (known + (known.count < lines.count ? [Messages.tooManyAlerts(AlertsState.max)] : [])).joined(separator: " ") + warning
        note(words, action: TurnRun.setAlertLine, outcome: known.isEmpty ? "error: too many" : "ok: time, tell", reply: line)
        tell(line)
    }

    private func isAllSaid(_ words: RingWords, _ state: Shared, afterItsStop: Bool = false) -> Bool {
        switch words {
        case .end: true
        // In a dictation it is text.
        case .heard(let answer): state.dictation == nil && (answer == .clear || !awaitsAnswer(state, now: timing.now()))
        case .stop:
            !afterItsStop && state.turn?.isFinished ?? true && state.openMic.dispatched == 0 && state.background.isEmpty && state.dictation == nil
                && state.handsPause?.task == nil && state.board?.isDrawing != true
        }
    }
}
