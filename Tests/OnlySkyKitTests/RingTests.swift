// A timer or a wake-up call rings until its owner is there (`Session+Ring`): how often, what holds it and what ends it, and that the microphone never
// hears it.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// What rings in a test: how many times it has, and what the owner's switch and the Mac say.
final class RingDesk: Sendable {
    static let ms = 1_000
    let desk = AlertDesk()
    let rings = Locked(0), soft = Locked(0)
    /// How many times the Mac was asked whether its sound is off.
    let soundLooks = Locked(0)
    let isOn = Locked(true), isMuted = Locked(false), isInCall = Locked(false), isDisplayOn = Locked(true), idle = Locked(100_000.0)
    /// At each ring: the last thing the listener was told.
    let heard = Locked<[FakeListener.Call?]>([])

    func wiring(_ listener: FakeListener? = nil, speaks: Bool = false) -> @Sendable (inout SessionDependencies) -> Void {
        desk.wiring { [self] deps in
            deps.alertSound = { self.soft.withLock { $0 += 1 } }
            deps.alertRing = AlertRing(milliseconds: Self.ms, isOn: { self.isOn.current }) {
                self.heard.withLock { $0.append(listener?.calls.last) }
                self.rings.withLock { $0 += 1 }
            }
            deps.soundIsOff = {
                self.soundLooks.withLock { $0 += 1 }
                return self.isMuted.current
            }
            deps.seemsInCall = { self.isInCall.current }
            deps.screenIsOn = { self.isDisplayOn.current }
            deps.ownerIsHere = { self.isDisplayOn.withLock { $0 = true } }
            deps.speaksAlerts = { speaks }
            deps.secondsSinceInput = { self.idle.current }
        }
    }

    static let quick: @Sendable (inout SessionTiming) -> Void = { timing in
        AlertDesk.quick(&timing)
        timing.ringPollMs = 2
    }

    func harness(_ planner: FakePlanner = FakePlanner([]), speaks: Bool = false) throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: false, wiring: wiring(speaks: speaks), tuning: Self.quick
        )
        try harness.session.start(preparingVoice: false)
        return harness
    }

    func listening(
        _ texts: [String], _ planner: FakePlanner = FakePlanner([]), judge: (any AddresseeJudging)? = nil, speaks: Bool = false, voices: FakeVoices? = nil,
        responder: FakeResponder? = nil
    ) async throws -> ListeningRig {
        let listener = FakeListener()
        return try await ListeningRig.make(
            texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            listener: listener, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder, voices: voices,
            wiring: wiring(listener, speaks: speaks), tuning: Self.quick
        )
    }

    /// The last ring is over, and the microphone listens again.
    func isQuiet(_ harness: Harness, after count: Int) async -> Bool {
        await eventually { self.rings.current == count && harness.sleeps.current.count { $0 == Self.ms } == count && harness.session.shared.withLock { $0.openMic.speaking == 0 } }
    }

    /// The session has looked again and again, and it has not rung.
    func staysQuiet() async -> Bool {
        let before = rings.current
        _ = await desk.looksAgain(\.lockLooks)
        _ = await desk.looksAgain(\.lockLooks)
        return rings.current == before
    }
}

@Suite("What was asked with a time rings")
struct RingTests {
    private let ring = RingDesk()

    private func goesOff(_ said: String = "timer di dieci minuti", after seconds: Double = 601, in harness: Harness) async {
        await harness.ask(said)
        harness.advance(seconds: seconds)
        #expect(await ring.isQuiet(harness, after: 1))
    }

    private func isOver(_ harness: Harness) async -> Bool { await eventually { harness.session.shared.withLock { $0.alerts.ringing == nil } } }

    @Test("Every four seconds for half a minute, every half minute for five")
    func howOften() async throws {
        let harness = try ring.harness()
        await harness.ask("timer di dieci minuti")
        let start = harness.clock.current.addingTimeInterval(601)
        harness.clock.withLock { $0 = start }
        #expect(await ring.isQuiet(harness, after: 1))
        for (index, at) in [4.0, 8, 12, 16, 20, 24, 28, 32, 62, 92, 122].enumerated() {
            harness.clock.withLock { $0 = start.addingTimeInterval(at - 0.5) }
            #expect(await ring.staysQuiet(), "\(at)")
            harness.clock.withLock { $0 = start.addingTimeInterval(at) }
            #expect(await ring.isQuiet(harness, after: index + 2), "\(at)")
        }
        harness.clock.withLock { $0 = start.addingTimeInterval(300) }
        #expect(await isOver(harness))
        // The line stays; the soft sound was not needed.
        #expect(ring.rings.current == 12 && ring.soft.current == 0 && harness.session.shared.withLock { $0.alerts.shown?.lines } == ["Timer di 10 minuti finito."])
    }

    @Test("A wake-up call, a reminder and «avvisami fra…» too", arguments: ["svegliami fra dieci minuti", "ricordami fra dieci minuti di chiamare Anna", "avvisami fra dieci minuti", "wake me up in ten minutes"])
    func kinds(_ said: String) async throws {
        let harness = try ring.harness()
        await goesOff(said, in: harness)
    }

    @Test("What has no time does not ring: one soft sound")
    func others() async throws {
        let harness = try ring.harness()
        await harness.ask("avvisami quando si chiude Mail")
        ring.desk.quit(AlertDesk.mail)
        #expect(await eventually { ring.soft.current == 1 })
        #expect(ring.rings.current == 0 && !harness.session.isRinging)
    }

    @Test("Never with the sound off, or on a muted Mac; turned off while it rings, it ends")
    func switchedOff() async throws {
        for keyPath in [\RingDesk.isOn, \.isMuted] {
            let ring = RingDesk(), harness = try ring.harness()
            await harness.ask("timer di dieci minuti")
            await harness.ask("timer di mezz'ora")
            harness.advance(seconds: 601)
            #expect(await ring.isQuiet(harness, after: 1))
            ring[keyPath: keyPath].withLock { $0.toggle() }
            #expect(await isOver(harness))
            harness.advance(seconds: 1_300)
            #expect(await eventually { harness.events.told.last?.contains("Timer di 30 minuti finito") == true })
            #expect(!harness.session.isRinging && ring.rings.current == 1)
        }
    }

    // MARK: - On a muted Mac

    /// The Mac is muted, and the timer has gone off: in writing. Who asks for it lights the display, which may be off again by then.
    private func goesOffMuted(inTheDark: Bool = false, in harness: Harness) async {
        await harness.ask("timer di dieci minuti")
        ring.isMuted.withLock { $0 = true }
        if inTheDark { ring.isDisplayOn.withLock { $0 = false } }
        harness.advance(seconds: 601)
        #expect(await eventually { harness.events.told.last?.contains("finito.") == true })
        #expect(await ring.staysQuiet())
        #expect(ring.rings.current == 0 && !harness.session.isRinging)
    }

    @Test("Gone off on a muted Mac, it rings if the sound comes back within five minutes, and from there as ever")
    func soundComesBack() async throws {
        let harness = try ring.harness()
        await goesOffMuted(in: harness)
        harness.advance(seconds: 200)
        #expect(await ring.staysQuiet())
        ring.isMuted.withLock { $0 = false }
        #expect(await ring.isQuiet(harness, after: 1))
        harness.advance(seconds: 4)
        #expect(await ring.isQuiet(harness, after: 2))
        #expect(harness.session.alertWords("altri dieci minuti") != nil)
        harness.input.send(.userActivity)
        #expect(await isOver(harness))
    }

    @Test("Not once its line has been read, nor later, nor when it is stopped", arguments: 0..<5)
    func soundComesTooLate(_ why: Int) async throws {
        let harness = try ring.harness()
        await goesOffMuted(in: harness)
        switch why {
        case 0: harness.input.send(.userActivity)
        case 1: harness.input.send(.doubleEscape)
        case 2: await harness.ask("ferma il timer")
        case 3: ring.isOn.withLock { $0 = false }
        default: harness.advance(seconds: 300)
        }
        #expect(await isOver(harness))
        // As with no ring at all: two minutes from when it went off.
        if why == 4 { #expect(harness.session.alertWords("altri dieci minuti") == nil) }
        ring.isOn.withLock { $0 = true }
        ring.isMuted.withLock { $0 = false }
        #expect(await ring.staysQuiet())
        #expect(ring.rings.current == 0 && !harness.session.isRinging)
    }

    @Test("In a call it comes back softly; and what nobody could hear has not been left unanswered")
    func soundComesBackInCall() async throws {
        let harness = try ring.harness(speaks: true)
        await harness.ask("timer di venti minuti")
        await goesOffMuted(in: harness)
        harness.advance(seconds: 300)
        #expect(await isOver(harness))
        ring.isInCall.withLock { $0 = true }
        let before = ring.soft.current
        harness.advance(seconds: 300)
        #expect(await eventually { harness.events.told.last?.contains("Timer di 20 minuti finito.") == true })
        #expect(await ring.staysQuiet())
        let told = ring.soft.current
        ring.isMuted.withLock { $0 = false }
        #expect(await eventually { ring.soft.current == told + 1 })
        #expect(await ring.staysQuiet())
        #expect(told >= before && ring.rings.current == 0 && harness.speaker.spoken.isEmpty)
    }

    @Test("Two on a Mac that is muted and dark: the display that the first has lit makes no call of a recorder left open")
    func soundComesBackAtNight() async throws {
        let harness = try ring.harness()
        await harness.ask("timer di dodici minuti")
        ring.isInCall.withLock { $0 = true }
        await goesOffMuted(inTheDark: true, in: harness)
        #expect(ring.isDisplayOn.current)
        harness.advance(seconds: 120)
        #expect(await eventually { harness.events.told.last?.contains("Timer di 12 minuti finito.") == true })
        ring.isMuted.withLock { $0 = false }
        #expect(await ring.isQuiet(harness, after: 1))
    }

    // MARK: - The owner is there

    @Test("Any sign of the owner ends it: a key or a click, something written, the stop in the menu, double Escape", arguments: 0..<4)
    func signs(_ sign: Int) async throws {
        let harness = try ring.harness()
        await goesOff(in: harness)
        switch sign {
        case 0: harness.input.send(.userActivity)
        case 1: await harness.ask("che avvisi ho?")
        case 2: harness.session.cancel()
        default: harness.input.send(.doubleEscape)
        }
        #expect(await isOver(harness))
        #expect(ring.rings.current == 1)
    }

    @Test("The talk key silences it, and what is said then is about it: no turn")
    func talkKey() async throws {
        let harness = try ring.harness()
        await goesOff(in: harness)
        harness.input.send(.talkDown)
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.ringing?.heldSince != nil } })
        // Time for more sounds, not for the key to be let go of (`talkSeconds`): there is no microphone here.
        harness.advance(seconds: RingingAlerts.talkSeconds - 5)
        #expect(harness.session.isRinging && harness.session.isAboutItself("ok grazie") && harness.session.isAboutItself("basta") && harness.session.isAboutItself("ferma il timer"))
        #expect(!harness.session.isAboutItself("apri Safari"))
        harness.input.send(.talkCancelled)
        harness.advance(seconds: 10)
        #expect(await isOver(harness))
        #expect(ring.rings.current == 1)
    }

    @Test("A locked Mac tells of no key: a touch or the unlocking ends it, what came before does not")
    func locked() async throws {
        for unlocks in [false, true] {
            let ring = RingDesk(), harness = try ring.harness()
            await harness.ask("svegliami fra dieci minuti")
            ring.desk.isLocked.withLock { $0 = true }
            harness.advance(seconds: 601)
            #expect(await ring.isQuiet(harness, after: 1))
            harness.advance(seconds: 4)
            #expect(await ring.isQuiet(harness, after: 2))
            if unlocks { ring.desk.isLocked.withLock { $0 = false } } else { ring.idle.withLock { $0 = 0.5 } }
            #expect(await isOver(harness))
        }
    }

    // MARK: - The microphone

    @Test("It hears no ring: muted before each, listening again after")
    func muted() async throws {
        let rig = try await ring.listening(["timer di dieci minuti"])
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        rig.harness.advance(seconds: 601)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        rig.harness.advance(seconds: 4)
        #expect(await ring.isQuiet(rig.harness, after: 2))
        #expect(ring.heard.current == [.mute(true), .mute(true)])
        #expect(await eventually { rig.listener.calls.suffix(4) == [.mute(true), .mute(false), .mute(true), .mute(false)] })
        #expect(rig.harness.sleeps.current.suffix(2) == [RingDesk.ms, SessionTiming.live.listeningUnmuteDelayMs])
    }

    @Test("Not over a sentence being heard, nor over OnlySky's own line")
    func held() async throws {
        // Said to somebody else: words to OnlySky would end the ring.
        let rig = try await ring.listening(["timer di dieci minuti", "quando vedo Marco glielo dico"], judge: FakeJudge([.notForAssistant]), speaks: true)
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        #expect(await rig.sayPartial("quando vedo", segment: 1))
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.session.isRinging })
        #expect(await ring.staysQuiet())
        await rig.hear(1)
        #expect(await eventually { ring.rings.current > 0 })
    }

    @Test("Whoever answers it answers OnlySky: no name, no judge, no turn", arguments: ["ok", "grazie", "sono sveglio", "basta", "ferma il timer", "spegni la sveglia", "annulla l'avviso", "got it, thanks", "stop the timer"])
    func answers(_ said: String) async throws {
        let judge = FakeJudge([.notForAssistant])
        for isLocked in [false, true] {
            let ring = RingDesk(), rig = try await ring.listening(["timer di dieci minuti", said], judge: judge)
            await rig.hear(0)
            #expect(await eventually { rig.session.alerts.count == 1 })
            ring.desk.isLocked.withLock { $0 = isLocked }
            rig.harness.advance(seconds: 601)
            #expect(await ring.isQuiet(rig.harness, after: 1))
            await rig.hear(1)
            #expect(!rig.session.isRinging)
            #expect(await isOver(rig.harness))
            #expect(judge.calls.isEmpty && rig.events.records.isEmpty && rig.events.ignoredSpeech.isEmpty)
        }
    }

    @Test("What is said to somebody else does not end it")
    func otherWords() async throws {
        let rig = try await ring.listening(["timer di dieci minuti", "ieri siamo andati al mare con Marco"], judge: FakeJudge([.notForAssistant]))
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        rig.harness.advance(seconds: 601)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        await rig.hear(1)
        #expect(rig.session.isRinging)
        rig.harness.advance(seconds: 4)
        #expect(await eventually { ring.rings.current > 1 })
    }

    @Test("«Ferma il timer» is about the one that rings, not the one that is still running")
    func whichOne() async throws {
        let rig = try await ring.listening(["timer di dieci minuti per la pasta", "timer di mezz'ora per il forno", "ferma il timer", "ferma il timer del forno"])
        for index in 0..<2 { await rig.hear(index) }
        #expect(await eventually { rig.session.alerts.count == 2 })
        rig.harness.advance(seconds: 601)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        await rig.hear(2)
        #expect(await isOver(rig.harness))
        #expect(rig.session.alerts.count == 1)
        rig.harness.advance(seconds: 1_200)
        #expect(await ring.isQuiet(rig.harness, after: 2))
        await rig.hear(3)
        #expect(await isOver(rig.harness))
        #expect(rig.session.alerts.isEmpty)
    }

    @Test("While a task runs «ok» ends the ring alone; «basta» stops the task as well", arguments: [("ok", false), ("ferma il timer", false), ("basta", true)])
    func besideTask(_ said: String, _ stops: Bool) async throws {
        let entered = Latch(), release = Latch()
        let rig = try await ring.listening(["timer di dieci minuti", said], FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Ok.")))
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        rig.harness.advance(seconds: 590)
        let session = rig.session
        let turn = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await entered.wait()
        rig.harness.advance(seconds: 11)
        #expect(await ring.isQuiet(rig.harness, after: 1))
        await rig.hear(1)
        #expect(await isOver(rig.harness))
        #expect(await eventually { session.shared.withLock { $0.turn?.isCancelled ?? stops } == stops })
        release.signal()
        await turn.value
    }

    // MARK: - Once more

    @Test("Put off while it rings, with no name and no judge, on a locked Mac too: the same alert again", arguments: [
        ("timer di dieci minuti per la pasta", "rimanda di cinque minuti", 300.0, "Timer di 5 minuti per la pasta finito."), ("svegliami fra dieci minuti", "altri dieci minuti", 600, "è ora di svegliarsi."),
        ("ricordami fra dieci minuti di chiamare Anna", "snooze", 300, "Promemoria: chiamare Anna."), ("svegliami fra dieci minuti", "five more minutes", 300, "è ora di svegliarsi."),
    ])
    func putOff(_ set: String, _ said: String, _ seconds: Double, _ line: String) async throws {
        for isLocked in [false, true] {
            let ring = RingDesk(), judge = FakeJudge([.notForAssistant])
            let rig = try await ring.listening([set, said], judge: judge)
            await rig.session.handle(utterance: set)
            #expect(await eventually { rig.session.alerts.count == 1 })
            ring.desk.isLocked.withLock { $0 = isLocked }
            rig.harness.advance(seconds: 601)
            #expect(await ring.isQuiet(rig.harness, after: 1))
            await rig.hear(1)
            #expect(await eventually { rig.session.alerts.count == 1 && !rig.session.isRinging })
            #expect(judge.calls.isEmpty && rig.events.records.isEmpty)
            ring.desk.isLocked.withLock { $0 = false }
            rig.harness.advance(seconds: seconds - 5)
            #expect(await ring.staysQuiet())
            rig.harness.advance(seconds: 6)
            #expect(await ring.isQuiet(rig.harness, after: 2))
            #expect(await eventually { rig.events.told.last?.hasSuffix(line) == true }, "\(rig.events.told)")
        }
    }

    @Test("Right after, too: with the sound off, or once a click has ended it; two minutes later it is about something else")
    func rightAfter() async throws {
        ring.isOn.withLock { $0 = false }
        let harness = try ring.harness()
        await harness.ask("timer di dieci minuti")
        #expect(harness.session.alertWords("altri dieci minuti") == nil && !harness.session.isAboutItself("rimanda"))
        harness.advance(seconds: 601)
        #expect(await eventually { harness.events.told.last == "Timer di 10 minuti finito." })
        harness.input.send(.userActivity)
        harness.advance(seconds: 60)
        await harness.ask("ferma il timer")
        #expect(harness.events.told.last == "Ha già suonato: non c'è altro da fermare.")
        await harness.ask("altri dieci minuti")
        #expect(harness.events.told.last?.hasPrefix("Timer di 10 minuti: finisce ") == true && harness.session.alerts.count == 1)
        #expect(harness.session.alertWords("altri dieci minuti") == nil)
        harness.advance(seconds: 601)
        #expect(await eventually { harness.events.told.last == "Timer di 10 minuti finito." })
        harness.advance(seconds: 121)
        #expect(harness.session.alertWords("altri dieci minuti") == nil && harness.session.alertWords("ferma il timer") == nil)
    }

    @Test("Once it is quiet «altri dieci minuti» may be said to anybody: the judge says")
    func judged() async throws {
        for verdict in [AddresseeVerdict.notForAssistant, .forAssistant] {
            let ring = RingDesk(), judge = FakeJudge([verdict])
            let rig = try await ring.listening(["timer di dieci minuti", "altri dieci minuti"], judge: judge)
            await rig.hear(0)
            #expect(await eventually { rig.session.alerts.count == 1 })
            rig.harness.advance(seconds: 601)
            #expect(await ring.isQuiet(rig.harness, after: 1))
            rig.harness.input.send(.userActivity)
            #expect(await isOver(rig.harness))
            // The line of the alert has opened a conversation, which is over by then.
            rig.harness.advance(seconds: 100)
            await rig.hear(1)
            #expect(judge.calls.count == 1)
            #expect(rig.session.alerts.count == (verdict == .forAssistant ? 1 : 0))
        }
    }
}
