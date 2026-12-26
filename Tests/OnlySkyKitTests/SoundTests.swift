// The Mac's sound by voice: a turn like others when nothing runs, done beside a running task, and nothing to do with the app in front.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("The Mac's sound, by voice or typed")
struct SoundTests {
    @Test("At once, with no look at the screen after it", arguments: [("alza il volume", SoundKey.changeVolume(12)), ("Volume al 30", .setVolume(30)), ("Metti in pausa la musica", .pause), ("next song", .nextTrack), ("togli il muto", .unmute)])
    func turn(_ utterance: String, _ key: SoundKey) async {
        let harness = Harness(mode: .act)
        await harness.run(utterance)
        #expect(harness.actor.performed == [key.action])
        #expect(harness.settler.waits == 0)
        #expect(harness.events.failures.isEmpty && harness.confirmer.asked.isEmpty)
    }

    @Test("With a password field in use, a terminal or an excluded app in front")
    func anywhere() async {
        let secure = Harness(mode: .act, secureInput: SecureInputProbe { true })
        await secure.run("abbassa il volume")
        #expect(secure.actor.performed == [SoundKey.changeVolume(-12).action])
        for bundleID in ["com.apple.Terminal", "com.example.vault"] {
            let harness = Harness(mode: .act, reader: FakeReader(Sample.snapshot(app: "App", bundleID: bundleID)), gate: SafetyGate(policy: SafetyPolicy(excludedBundleIDs: ["com.example.vault"], profile: .relaxed)))
            await harness.run("abbassa il volume")
            #expect(harness.actor.performed == [SoundKey.changeVolume(-12).action])
            #expect(harness.events.failures.isEmpty && harness.confirmer.asked.isEmpty)
        }
    }

    @Test("During a task: done beside it, which goes on and is told nothing; «pausa» alone is for the task", arguments: ["metti in pausa la musica", "pause the music", "abbassa il volume", "ferma la musica", "ferma il video", "stop the music", "stop the video"])
    func beside(_ utterance: String) async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.capture, .call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let harness = Harness(mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), capturer: FakeCapturer(frame: PlannerSample.frame))
        let session = harness.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        try #require(await eventually { started.isOpen })
        await session.handle(utterance: utterance)
        #expect(await eventually { harness.actor.performed.count == 1 })
        #expect(SoundKey(harness.actor.performed.first) != nil)
        #expect(await eventually { harness.journal.records.count == 1 })
        #expect(harness.events.queued.isEmpty && harness.events.records.isEmpty)
        go.signal()
        #expect(await finishes(task))
        // The events come by their own way: maybe after the task has ended.
        #expect(await eventually { harness.events.records.count == 1 })
        #expect(harness.events.failures.isEmpty)
    }

    private func held(_ texts: [String], _ entered: Latch, _ release: Latch, judge: FakeJudge = FakeJudge([.forAssistant])) async throws -> ListeningRig {
        let planner = FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Fatto."))
        return try await ListeningRig.make(
            texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
    }

    @Test("Said during a task, whole: it is for the sound, and the task goes on", arguments: [["Ferma la", "Ferma la musica."], ["Ferma il video"], ["Stop the", "Stop the music."], ["Stop the video."]])
    func stopsTheMusicOnly(_ partials: [String]) async throws {
        let (entered, release) = (Latch(), Latch())
        defer { release.signal() }
        let whole = try #require(partials.last)
        let rig = try await held([whole], entered, release)
        let session = rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        try #require(await eventually { entered.isOpen })
        for partial in partials { #expect(await rig.sayPartial(partial, segment: 0, covers: partial == whole)) }
        await rig.hear(0)
        #expect(await eventually { rig.harness.actor.performed == [SoundKey.pause.action] })
        #expect(session.shared.withLock { $0.turn?.cancelReason } == nil && rig.events.queued.isEmpty)
        release.signal()
        #expect(await finishes(task))
        #expect(rig.harness.journal.records.last?.error == nil)
    }

    @Test("Its first word read alone stops the task at once, as ever; the music stops too", arguments: [("Ferma", "Ferma la musica."), ("Stop.", "Stop the music.")])
    func stopWins(_ word: String, _ whole: String) async throws {
        let (entered, release) = (Latch(), Latch())
        defer { release.signal() }
        let judge = FakeJudge([.notForAssistant])
        let rig = try await held([whole], entered, release, judge: judge)
        let session = rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        try #require(await eventually { entered.isOpen })
        let turn = try #require(session.shared.withLock { $0.turn })
        #expect(await rig.sayPartial(word, segment: 0))
        #expect(await eventually { turn.cancelReason == Messages.stoppedByVoice })
        release.signal()
        #expect(await finishes(task))
        #expect(rig.harness.actor.performed.isEmpty)
        rig.listener.hear(0)
        #expect(await eventually { rig.harness.actor.performed == [SoundKey.pause.action] })
        #expect(judge.calls.isEmpty)
    }

    @Test("In Guide, beside a task: only said, in the words the bar has with none")
    func guide() async throws {
        let (started, go) = (Latch(), Latch())
        defer { go.signal() }
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Fatto."))
        let harness = Harness(mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), capturer: FakeCapturer(frame: PlannerSample.frame))
        let task = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        try #require(await eventually { started.isOpen })
        await harness.session.handle(utterance: "alza il volume")
        #expect(await eventually { harness.events.asides.last?.text == "Farei: alzare il volume" })
        #expect(harness.actor.performed.isEmpty)
        go.signal()
        #expect(await finishes(task))
    }

    @Test("What it says it does")
    func words() {
        let action = SoundKey.setVolume(30).action
        #expect(ActionWords.sentence(action, target: nil) == "Metto il volume al 30%")
        #expect(ActionSummary.entry(for: action, target: nil)?.line == "fatto: mettere il volume al 30%")
    }
}
