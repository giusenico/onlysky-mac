// An alert that goes off while its owner is away (`Session.showUnread`): its line stays, with one soft sound, and it is said aloud even when replies
// are only written. And «annulla l'avviso» beside a task: the alert goes, the task goes on.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private let rings = "Timer di 10 minuti finito."

@Suite("An alert for who is away")
struct AlertPresenceTests {
    private let sounds = Locked(0)

    private func make(_ desk: AlertDesk = AlertDesk(), spokenReplies: Bool = false, soundIsOff: Bool = false, speaksAlerts: Bool = true) throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: spokenReplies,
            wiring: desk.wiring { [sounds] deps in
                deps.alertSound = { sounds.withLock { $0 += 1 } }
                deps.soundIsOff = { soundIsOff }
                deps.speaksAlerts = { speaksAlerts }
            },
            tuning: { timing in
                AlertDesk.quick(&timing)
                timing.alertLineMs = 5
            }
        )
        try harness.session.start(preparingVoice: false)
        return harness
    }

    private func count(_ line: String, in harness: Harness) -> Int { harness.events.told.count { $0 == line } }

    @Test("Its line stays until a key or a click; one sound, however long")
    func stays() async throws {
        let harness = try make()
        await harness.ask("timer di dieci minuti")
        #expect(sounds.current == 0)
        harness.advance(seconds: 601)
        #expect(await eventually { count(rings, in: harness) == 1 })
        for time in 2...4 {
            harness.advance(seconds: 1)
            #expect(await eventually { count(rings, in: harness) == time })
        }
        #expect(sounds.current == 1)
        harness.input.send(.userActivity)
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.isEmpty && $0.alerts.watch == nil } })
        harness.advance(seconds: 60)
        #expect(count(rings, in: harness) == 4)
    }

    @Test("A word to OnlySky is a sign too; what went off meanwhile is all on the bar, each once")
    func words() async throws {
        let desk = AlertDesk(), harness = try make(desk)
        await harness.ask("timer di dieci minuti")
        await harness.ask("avvisami quando si chiude Mail")
        harness.advance(seconds: 601)
        #expect(await eventually { count(rings, in: harness) == 1 })
        desk.quit(AlertDesk.mail)
        #expect(await eventually { harness.events.told.last == rings + " L'app Mail si è chiusa." })
        #expect(sounds.current == 2)
        await harness.ask("che avvisi ho?")
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.shown == nil } })
    }

    @Test("Said aloud even when replies are only written: a stop silences it; nothing else is spoken")
    func aloud() async throws {
        let harness = try make()
        await harness.ask("timer di dieci minuti")
        harness.advance(seconds: 601)
        #expect(await eventually { harness.speaker.spoken == [rings] })
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.voices == 0 } })
    }

    @Test("A muted Mac says nothing: the line is there")
    func muted() async throws {
        let harness = try make(soundIsOff: true)
        await harness.ask("timer di dieci minuti")
        harness.advance(seconds: 601)
        #expect(await eventually { count(rings, in: harness) == 1 })
        #expect(harness.speaker.spoken.isEmpty && sounds.current == 1)
    }

    @Test("With the voice of the alerts off: the line and the sound, whatever the replies are", arguments: [false, true])
    func voiceOff(_ spokenReplies: Bool) async throws {
        let harness = try make(spokenReplies: spokenReplies, speaksAlerts: false)
        await harness.ask("timer di dieci minuti")
        #expect(await eventually { harness.speaker.spoken.count == (spokenReplies ? 1 : 0) })
        harness.advance(seconds: 601)
        #expect(await eventually { count(rings, in: harness) == 1 && sounds.current == 1 })
        #expect(!harness.speaker.spoken.contains(rings))
    }

    @Test("Nor does it speak over somebody who is speaking")
    func overSomebody() async throws {
        let rig = try await listen(["timer di dieci minuti", "quando vedo Marco glielo dico"], FakePlanner([]))
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        #expect(await rig.sayPartial("quando vedo", segment: 1))
        rig.harness.advance(seconds: 601)
        #expect(await eventually { rig.events.told.last == rings })
        #expect(rig.harness.speaker.spoken.isEmpty)
    }

    @Test("A change of settings: the line goes over too")
    func kept() async throws {
        let old = try make(), new = try make()
        await old.ask("timer di dieci minuti")
        old.advance(seconds: 601)
        #expect(await eventually { count(rings, in: old) == 1 })
        new.session.keep(old.session.handOver(to: .act))
        new.advance(seconds: 1)
        #expect(await eventually { new.events.told.contains(rings) })
    }

    // MARK: - Beside a task

    private func listen(_ texts: [String], _ planner: FakePlanner) async throws -> ListeningRig {
        try await ListeningRig.make(
            texts, mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
    }

    @Test("«Annulla l'avviso» while a task runs: the alert goes, the task goes on", arguments: [
        ("annulla", "annulla l'avviso"), ("ferma", "ferma il timer"), ("cancel", "cancel the timer"),
    ])
    func besideTask(_ first: String, _ whole: String) async throws {
        let entered = Latch(), release = Latch()
        let rig = try await listen(["timer di dieci minuti", whole], FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Ok.")))
        await rig.hear(0)
        #expect(await eventually { rig.session.alerts.count == 1 })
        let session = rig.session
        let turn = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await entered.wait()
        #expect(await rig.sayPartial(first, segment: 1))
        #expect(session.shared.withLock { $0.turn?.isCancelled } == false)
        await rig.hear(1)
        #expect(await eventually { session.alerts.isEmpty })
        #expect(session.shared.withLock { $0.turn?.isCancelled } == false)
        release.signal()
        await turn.value
        #expect(rig.events.records.last?.error == nil)
    }

    @Test("The word alone still stops the task: at the first silence after it; with no alert at once, and «basta» always", arguments: [
        ("annulla", true, true), ("annulla", false, false), ("basta", false, true), ("ferma", false, false),
    ])
    func stillStops(_ word: String, covers: Bool, hasAlert: Bool) async throws {
        let entered = Latch(), release = Latch()
        let rig = try await listen(["timer di dieci minuti", word], FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Ok.")))
        if hasAlert { await rig.hear(0) }
        let session = rig.session
        let turn = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await entered.wait()
        #expect(await rig.sayPartial(word, segment: 1, covers: covers))
        #expect(await eventually { rig.harness.journal.records.contains { $0.error == Messages.stoppedByVoice } })
        release.signal()
        await turn.value
        #expect(session.alerts.count == (hasAlert ? 1 : 0))
    }

    @Test("Said with a pause, its first word has stopped the task: the alert goes all the same")
    func withPause() async throws {
        let entered = Latch(), release = Latch()
        let rig = try await listen(["timer di dieci minuti", "annulla l'avviso"], FakePlanner([.call { entered.signal(); await release.wait() }]))
        await rig.hear(0)
        let session = rig.session
        let turn = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await entered.wait()
        #expect(await rig.sayPartial("annulla", segment: 1, covers: true))
        release.signal()
        await turn.value
        await rig.hear(1)
        #expect(await eventually { session.alerts.isEmpty })
    }
}
