// What rings in a room where people talk, or while OnlySky has asked something or reads aloud: it is heard at least once, only words meant for it end it, and
// an answer meant for OnlySky still arrives.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("What rings, and what else goes on in the room")
struct RingInTheRoomTests {
    private let ring = RingDesk()
    private let timer = "timer di dieci minuti"

    /// The timer is set by `texts[0]`, and nothing has gone off yet.
    private func set(
        _ texts: [String], _ planner: FakePlanner = FakePlanner([]), judge: (any AddresseeJudging)? = nil, voices: FakeVoices? = nil, responder: FakeResponder? = nil
    ) async throws -> ListeningRig {
        let rig = try await ring.listening([timer] + texts, planner, judge: judge, voices: voices, responder: responder)
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        return rig
    }

    private func goesOff(_ rig: ListeningRig, after seconds: Double = 601) async {
        rig.harness.advance(seconds: seconds)
        #expect(await ring.isQuiet(rig.harness, after: 1))
    }

    private func isOver(_ rig: ListeningRig) async -> Bool { await eventually { rig.session.shared.withLock { $0.alerts.ringing == nil } } }

    private func remember(_ ending: TurnEnding, closing: ReplyClosing? = nil, in rig: ListeningRig) {
        rig.session.rememberTurn(TurnNote(
            utterance: "crea una nota", route: Route.planner.name, actions: [], ending: ending, stoppedByLimit: false, endedAt: rig.harness.clock.current, closing: closing
        ))
    }

    // MARK: - It sounds at least once

    @Test("What was being said as it went off is no answer to it", arguments: ["va bene", "ok", "basta", "più tardi", "altri cinque minuti"])
    func saidBefore(_ said: String) async throws {
        let rig = try await set([said], judge: FakeJudge([.notForAssistant]))
        #expect(await rig.sayPartial(said, segment: 1))
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.session.isRinging })
        #expect(await ring.staysQuiet())
        await rig.hear(1)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        #expect(rig.session.isRinging)
    }

    @Test("«Ferma il timer» is about it all the same")
    func saidBeforeOfIt() async throws {
        let rig = try await set(["ferma il timer"])
        #expect(await rig.sayPartial("ferma il timer", segment: 1))
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.session.isRinging })
        await rig.hear(1)
        #expect(await isOver(rig))
        #expect(await ring.staysQuiet() && ring.rings.current == 0)
    }

    @Test("A key, a click or an order before the first sound do not take it away; double Escape does")
    func touchedBefore() async throws {
        for stops in [false, true] {
            let ring = RingDesk(), rig = try await ring.listening([timer, "quando vedo Marco glielo dico"], judge: FakeJudge([.notForAssistant]))
            await rig.hear(0)
            #expect(await eventually { rig.session.alerts.count == 1 })
            #expect(await rig.sayPartial("quando vedo", segment: 1))
            rig.harness.advance(seconds: 601)
            #expect(await eventually { rig.session.isRinging })
            rig.harness.input.send(stops ? .doubleEscape : .userActivity)
            if stops {
                #expect(await isOver(rig))
                continue
            }
            await rig.harness.ask("che avvisi ho?")
            #expect(rig.session.isRinging)
            await rig.hear(1)
            #expect(await ring.isQuiet(rig.harness, after: 1))
        }
    }

    // MARK: - Whose words

    @Test("While people talk to each other an «ok» is theirs, unless it says OnlySky's name; what can only be about the sound still ends it", arguments: [
        ("va bene", false), ("ok, grazie", false), ("OnlySky, grazie", true), ("sono sveglio", true), ("basta", true), ("ferma il timer", true), ("ok, stop ringing", true),
    ])
    func othersTalk(_ said: String, _ ends: Bool) async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await set(["ieri siamo andati al mare con Marco", said], judge: judge)
        await goesOff(rig)
        await rig.hear(1)
        #expect(rig.session.peopleTalking(now: rig.harness.clock.current))
        let asked = judge.calls.count
        await rig.hear(2)
        #expect(rig.session.isRinging == !ends)
        #expect(judge.calls.count == asked && rig.events.records.isEmpty)
    }

    @Test("With «solo me» on, somebody else's «ok» is not the owner's; their «basta» is a stop, as ever", arguments: [("ok", false), ("arrivo", false), ("basta", true), ("sono sveglio", true), ("ferma il timer", true)])
    func onlyTheOwner(_ said: String, _ ends: Bool) async throws {
        let rig = try await set([said, "ok"], voices: FakeVoices([.owner, .other(1), .owner]))
        #expect(rig.session.setOnlyOwner(true))
        await goesOff(rig)
        await rig.hear(1)
        #expect(rig.session.isRinging == !ends)
        rig.session.endPeopleTalking()
        await rig.hear(2)
        #expect(await isOver(rig))
    }

    // MARK: - It does not wait for ever

    @Test("Talked over for a quarter of a minute it asks for the end of the sentence, then rings all the same")
    func talkedOver() async throws {
        let rig = try await set([])
        #expect(await rig.sayPartial("e allora gli ho detto", segment: 1))
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.session.isRinging })
        #expect(await ring.staysQuiet())
        rig.harness.advance(seconds: 10)
        #expect(await ring.staysQuiet())
        #expect(!rig.listener.partialCalls.contains(.closeEarly(1)))
        rig.harness.advance(seconds: 3)
        #expect(await eventually { rig.listener.partialCalls.contains(.closeEarly(1)) })
        #expect(ring.rings.current == 0)
        rig.harness.advance(seconds: 3)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        #expect(ring.heard.current == [.mute(true)])
        // The next one waits as long.
        #expect(await rig.sayPartial("che non ci andavo", segment: 2))
        rig.harness.advance(seconds: 5)
        #expect(await ring.staysQuiet())
        rig.harness.advance(seconds: 16)
        #expect(await ring.isQuiet(rig.harness, after: 2))
    }

    @Test("Between two sentences, late as it is, it does not wait for the first to be understood")
    func betweenSentences() async throws {
        let rig = try await set([])
        #expect(await rig.sayPartial("e allora gli ho detto", segment: 1))
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.session.isRinging })
        #expect(await ring.staysQuiet())
        rig.session.shared.withLock { $0.openMic.processing = true }
        rig.harness.advance(seconds: 13)
        #expect(await ring.staysQuiet())
        rig.session.shared.withLock { $0.openMic.partial = nil }
        rig.listener.closeOpenSegment()
        #expect(await eventually { ring.rings.current == 1 })
    }

    @Test("Dictated words are not lost under it")
    func dictating() async throws {
        let rig = try await set([])
        rig.harness.advance(seconds: 601)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        let field = DictationField(PlannerSample.snapshot(), field: nil, identity: nil), now = rig.harness.clock.current
        rig.session.shared.withLock { $0.dictation = DictationState(id: 1, field: field, text: DictatedText(after: ""), lastHeardAt: now, draft: 1) }
        #expect(await rig.sayPartial("e allora ti scrivo", segment: 1))
        rig.harness.advance(seconds: 5)
        #expect(await ring.staysQuiet())
        rig.harness.advance(seconds: 16)
        #expect(await eventually { ring.rings.current == 2 })
        #expect(ring.heard.current.last != .mute(true) && rig.session.shared.withLock { $0.openMic.partial != nil })
    }

    // MARK: - What OnlySky has asked

    @Test("«Sì» to OnlySky's own question quiets it and is the answer; «sono sveglio» is only for the ring")
    func question() async throws {
        for (said, answers) in [("sì", true), ("va bene", true), ("sono sveglio", false)] {
            let ring = RingDesk(), planner = FakePlanner([], outcome: .done(summary: "Fatto."))
            let rig = try await ring.listening([timer, said], planner)
            await rig.hear(0)
            #expect(await eventually { rig.session.alerts.count == 1 })
            rig.harness.advance(seconds: 590)
            remember(.asked("Lo creo in Note?"), in: rig)
            rig.harness.advance(seconds: 11)
            #expect(await ring.isQuiet(rig.harness, after: 1))
            await rig.hear(1)
            #expect(await isOver(rig))
            #expect(await eventually { rig.events.records.count == (answers ? 1 : 0) }, "\(said)")
            #expect(planner.runs.count == (answers ? 1 : 0), "\(said)")
        }
    }

    @Test("And to what a reply has offered, the look at the screen included")
    func offer() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "È una ricetta."))
        let rig = try await set(["chissà cosa c'è in questa pagina", "sì"], planner, judge: FakeJudge([.conversation]), responder: FakeResponder([.needsMac]))
        rig.harness.advance(seconds: 590)
        #expect(await rig.hearTurn(1))
        #expect(rig.events.spoken == [Messages.offerToLook])
        await goesOff(rig, after: 11)
        #expect(await rig.hearTurn(2))
        #expect(await isOver(rig))
        #expect(planner.runs.count == 1 && rig.events.spoken.last == "È una ricetta.")

        let other = RingDesk(), second = FakePlanner([], outcome: .done(summary: "Aggiunto."))
        let reply = try await other.listening([timer, "sì, grazie"], second)
        await reply.hear(0)
        #expect(await eventually { reply.session.alerts.count == 1 })
        reply.harness.advance(seconds: 590)
        remember(.done, closing: .offer, in: reply)
        reply.harness.advance(seconds: 11)
        #expect(await other.isQuiet(reply.harness, after: 1))
        #expect(await reply.hearTurn(1))
        #expect(await isOver(reply))
        #expect(second.runs.count == 1)
    }

    @Test("«Fatto», while a guided step waits for it, is that step done")
    func guidedStep() async throws {
        let planner = FakePlanner([.capture, .point(CGPoint(x: 400, y: 300), "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Ecco fatto."))
        let rig = try await set(["fatto"], planner)
        rig.harness.advance(seconds: 590)
        let turn = beginTurn(rig.harness, "insegnami a mettere la modalità scura")
        #expect(await guidanceWaiting(rig.harness))
        await goesOff(rig, after: 11)
        await rig.hear(1)
        #expect(await isOver(rig))
        #expect(await turnFinished(turn, rig.harness))
        #expect(planner.waits == [.acted])
    }

    // MARK: - While it reads aloud

    @Test("A long reading with the microphone off leaves it room between two passages")
    func reading() async throws {
        let log = Locked<[String]>([]), session = Locked<Session?>(nil), clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let ring = self.ring
        let voice = PassageVoice { index in
            log.withLock { $0.append("passage") }
            guard index == 0 else { return }
            clock.withLock { $0 += 601 }
            #expect(await eventually { session.current?.isRinging == true })
        }
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), clock: clock, spokenReplies: false,
            wiring: { deps in
                ring.wiring()(&deps)
                deps.speaker = voice
                deps.alertRing = AlertRing(milliseconds: RingDesk.ms, isOn: { true }) { log.withLock { $0.append("ring") } }
            }, tuning: { timing in
                RingDesk.quick(&timing)
                // Much longer than what passes by itself between two passages.
                timing.ringPollMs = 30
            }
        )
        try harness.session.start(preparingVoice: false)
        session.withLock { $0 = harness.session }
        await harness.ask(timer)
        harness.session.readAloud(String(repeating: "Il treno per Napoli parte ogni giorno alle otto e un quarto dal primo binario. ", count: 10))
        #expect(await eventually { harness.session.shared.withLock { $0.reading == nil } })
        #expect(Array(log.current.prefix(3)) == ["passage", "ring", "passage"] && log.current.count { $0 == "passage" } > 2)
    }

    // MARK: - In a call

    /// Something else has the microphone; the timer has gone off, in writing.
    private func duringCall(_ texts: [String] = []) async throws -> ListeningRig {
        let rig = try await ring.listening([timer] + texts, speaks: true)
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        ring.isInCall.withLock { $0 = true }
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.events.told.last == "Timer di 10 minuti finito." })
        return rig
    }

    @Test("In what seems a call: the soft sound every half minute for five, over whoever talks, and nothing aloud")
    func call() async throws {
        let rig = try await duringCall()
        #expect(await eventually { ring.soft.current == 1 })
        let start = rig.harness.clock.current
        #expect(await rig.sayPartial("allora ci sentiamo domani", segment: 1))
        for (index, at) in [30.0, 60, 90].enumerated() {
            rig.harness.clock.withLock { $0 = start.addingTimeInterval(at - 1) }
            #expect(await ring.staysQuiet())
            #expect(ring.soft.current == index + 1, "\(at)")
            rig.harness.clock.withLock { $0 = start.addingTimeInterval(at) }
            #expect(await eventually { ring.soft.current == index + 2 }, "\(at)")
        }
        #expect(rig.session.isRinging)
        rig.harness.clock.withLock { $0 = start.addingTimeInterval(300) }
        #expect(await isOver(rig))
        #expect(ring.rings.current == 0 && rig.harness.speaker.spoken.isEmpty)
    }

    @Test("A sign of the owner ends it there too", arguments: ["", "ok", "ferma il timer"])
    func callAnswered(_ said: String) async throws {
        let rig = try await duringCall([said])
        #expect(await eventually { ring.soft.current == 1 })
        if said.isEmpty { rig.harness.input.send(.userActivity) } else { await rig.hear(1) }
        #expect(await isOver(rig))
    }

    @Test("Once the call is over it rings as ever, and gives way to one that begins")
    func callEnds() async throws {
        let rig = try await duringCall()
        #expect(await eventually { ring.soft.current == 1 })
        rig.harness.advance(seconds: 10)
        #expect(await ring.staysQuiet())
        ring.isInCall.withLock { $0 = false }
        rig.harness.advance(seconds: 4)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        rig.harness.advance(seconds: 4)
        #expect(await ring.isQuiet(rig.harness, after: 2))
        #expect(ring.soft.current == 1)
        ring.isInCall.withLock { $0 = true }
        rig.harness.advance(seconds: 30)
        #expect(await eventually { ring.soft.current == 2 })
        #expect(await ring.staysQuiet())
        #expect(rig.session.isRinging)
    }

    @Test("With the Mac locked or its display off nobody is in a call, whatever has the microphone: not even once the alert has lit the display", arguments: [true, false])
    func asleep(_ isLocked: Bool) async throws {
        let rig = try await ring.listening([timer], speaks: true)
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        ring.isInCall.withLock { $0 = true }
        if isLocked { ring.desk.isLocked.withLock { $0 = true } } else { ring.isDisplayOn.withLock { $0 = false } }
        rig.harness.advance(seconds: 601)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        #expect(ring.isDisplayOn.current)
        rig.harness.advance(seconds: 4)
        #expect(await ring.isQuiet(rig.harness, after: 2))
        #expect(ring.soft.current == 0 && rig.harness.speaker.spoken.count == 1)
    }

    @Test("After a ring that nobody has answered the next one rings as ever, whatever has the microphone; from the first sign of the owner a call is a call", arguments: ["", "while it rings", "after"])
    func unanswered(_ comesBack: String) async throws {
        let rig = try await ring.listening([timer, "timer di venti minuti"], speaks: true)
        for index in 0...1 {
            await rig.hear(index)
            #expect(await eventually { rig.session.alerts.count == index + 1 })
        }
        ring.isInCall.withLock { $0 = true }
        ring.isDisplayOn.withLock { $0 = false }
        await goesOff(rig)
        #expect(ring.isDisplayOn.current)
        if comesBack == "while it rings" { rig.harness.input.send(.userActivity) } else { rig.harness.advance(seconds: 300) }
        #expect(await isOver(rig))
        if comesBack == "after" {
            let signs = rig.session.shared.withLock { $0.alerts.signs }
            rig.harness.input.send(.userActivity)
            #expect(await eventually { rig.session.shared.withLock { $0.alerts.signs > signs } })
        }
        rig.harness.advance(seconds: comesBack == "while it rings" ? 601 : 301)
        if comesBack.isEmpty {
            #expect(await ring.isQuiet(rig.harness, after: 2))
            #expect(ring.soft.current == 0 && rig.harness.speaker.spoken.count == 2)
        } else {
            #expect(await eventually { ring.soft.current == 1 })
            #expect(await ring.staysQuiet())
            #expect(ring.rings.current == 1 && rig.harness.speaker.spoken.count == 1)
        }
    }

    /// `sentences` have been said, something else has the microphone of a Mac in use, and all of them have just gone off: softly.
    private func goOffInCall(_ sentences: [String]) async throws -> Harness {
        let harness = try ring.harness(speaks: true)
        for said in sentences { await harness.ask(said) }
        ring.isInCall.withLock { $0 = true }
        harness.advance(seconds: 601)
        #expect(await eventually { ring.soft.current == 1 })
        harness.advance(seconds: 30)
        #expect(await eventually { ring.soft.current == 2 })
        return harness
    }

    @Test("A wake-up call is told softly for a minute: whoever asks for one is asleep, and then it rings, call or no call", arguments: [["svegliami fra dieci minuti"], ["timer di dieci minuti", "svegliami fra dieci minuti"]])
    func wakesInCall(_ sentences: [String]) async throws {
        let harness = try await goOffInCall(sentences)
        harness.advance(seconds: 29)
        #expect(await ring.staysQuiet())
        #expect(ring.rings.current == 0)
        // As any ring from its first sound: every four seconds, for five minutes, and then nobody has answered it.
        let start = harness.clock.current.addingTimeInterval(1)
        for (index, at) in [0.0, 4, 290].enumerated() {
            harness.clock.withLock { $0 = start.addingTimeInterval(at) }
            #expect(await ring.isQuiet(harness, after: index + 1), "\(at)")
        }
        #expect(harness.session.isRinging)
        harness.clock.withLock { $0 = start.addingTimeInterval(300) }
        #expect(await eventually { !harness.session.isRinging })
        #expect(ring.soft.current == 2 && !harness.session.seemsInCall && harness.speaker.spoken.isEmpty)
    }

    @Test("A sign of the owner within that minute ends it")
    func wakesInCallAnswered() async throws {
        let harness = try await goOffInCall(["svegliami fra dieci minuti"])
        harness.input.send(.userActivity)
        #expect(await eventually { !harness.session.isRinging })
        harness.advance(seconds: 31)
        #expect(await ring.staysQuiet())
        #expect(ring.rings.current == 0 && ring.soft.current == 2)
    }

    @Test("A timer and a reminder are told softly to the end", arguments: ["timer di dieci minuti", "ricordami fra dieci minuti di chiamare Anna"])
    func softToTheEnd(_ said: String) async throws {
        let harness = try await goOffInCall([said])
        for count in 3...10 {
            harness.advance(seconds: 30)
            #expect(await eventually { ring.soft.current == count })
        }
        harness.advance(seconds: 30)
        #expect(await eventually { !harness.session.isRinging })
        #expect(ring.rings.current == 0 && harness.session.seemsInCall)
    }

    @Test("Told softly for five minutes, whoever is in the call may well not touch the Mac: the next one is told softly too, and one on a locked or dark Mac still rings", arguments: [true, false])
    func nextInTheCall(_ isLocked: Bool) async throws {
        let rig = try await ring.listening([timer, "timer di venti minuti", "timer di mezz'ora"], speaks: true)
        for index in 0...2 {
            await rig.hear(index)
            #expect(await eventually { rig.session.alerts.count == index + 1 })
        }
        ring.isInCall.withLock { $0 = true }
        for _ in 1...2 {
            let before = ring.soft.current
            rig.harness.advance(seconds: before == 0 ? 601 : 301)
            #expect(await eventually { ring.soft.current == before + 1 })
            rig.harness.advance(seconds: 300)
            #expect(await isOver(rig))
        }
        #expect(ring.rings.current == 0 && rig.harness.speaker.spoken.isEmpty)
        if isLocked { ring.desk.isLocked.withLock { $0 = true } } else { ring.isDisplayOn.withLock { $0 = false } }
        rig.harness.advance(seconds: 301)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        #expect(rig.harness.speaker.spoken.count == 1)
    }

    // MARK: - Put off

    @Test("Once it is quiet, «più tardi» alone is about it only with nobody talking and nothing asked; with how long, it is", arguments: ["più tardi", "non ora", "not now", "rimanda"])
    func alone(_ said: String) async throws {
        let rig = try await set(["ieri siamo andati al mare con Marco"], judge: FakeJudge([.notForAssistant]))
        await goesOff(rig)
        let putsOff = { (said: String) in if case .snooze = rig.session.alertWords(said) { true } else { false } }
        remember(.asked("Lo creo in Note?"), in: rig)
        #expect(putsOff(said))
        rig.harness.input.send(.userActivity)
        #expect(await isOver(rig))
        #expect(!putsOff(said) && putsOff("rimanda di dieci minuti") && putsOff("altri dieci minuti"))
        rig.harness.advance(seconds: 61)
        #expect(putsOff(said))
        rig.session.notePeopleTalking()
        #expect(!putsOff(said) && putsOff("rimanda di dieci minuti"))
    }
}

/// Says each passage for as long as the test wants.
private final class PassageVoice: SpeechSynthesizing {
    private let count = Locked(0)
    private let speaks: @Sendable (Int) async -> Void

    init(_ speaks: @escaping @Sendable (Int) async -> Void) { self.speaks = speaks }

    func speak(_ text: String) async {
        await speaks(count.withLock { count in
            defer { count += 1 }
            return count
        })
    }

    func stop() {}
}
