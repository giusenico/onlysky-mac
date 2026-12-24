// «Vai più veloce», «vai più piano»: OnlySky's own pace. Said or typed, it is no turn; the speed of what a task plays stays that task's.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private extension EventLog {
    var paces: [PaceCommand] { all.compactMap { if case .pace(let command) = $0 { command } else { nil } } }
}

private func make(_ texts: [String] = [], _ verdicts: [AddresseeVerdict] = [], planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco.")))
    async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge(verdicts)
    let mac = AppsOnScreen()
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: FakeResponder([.text("Bene.")]),
        wiring: { $0.ownerPreferences = OwnerPreferences() }
    )
    return (rig, judge)
}

private func settled(_ rig: ListeningRig) async -> Bool { await eventually { rig.session.shared.withLock { !$0.openMic.processing } } }

@Suite("How fast OnlySky moves, asked for in words")
struct PaceCommandTests {
    @Test("Typed: done, with no turn; for good is no preference", arguments: [("vai più veloce", PaceCommand.faster), ("d'ora in poi vai più piano", .slower)])
    func typed(_ text: String, _ command: PaceCommand) async throws {
        let (rig, judge) = try await make()
        await rig.session.handle(utterance: text)
        #expect(await eventually { rig.events.paces == [command] })
        #expect(rig.harness.journal.records.isEmpty && judge.calls.isEmpty && rig.events.heard.isEmpty && rig.session.preferences.isEmpty)
    }

    @Test("Said with its name at once; without, it may be for a person: the judge says", arguments: [AddresseeVerdict.forAssistant, .notForAssistant])
    func said(_ verdict: AddresseeVerdict) async throws {
        let (named, noJudge) = try await make(["OnlySky, vai più veloce."])
        named.listener.hear(0)
        #expect(await eventually { named.events.paces == [.faster] })
        #expect(await settled(named))
        #expect(noJudge.calls.isEmpty && named.harness.journal.records.isEmpty)

        let (rig, judge) = try await make(["Vai più veloce."], [verdict])
        rig.listener.hear(0)
        #expect(await eventually { !judge.calls.isEmpty })
        #expect(await settled(rig))
        #expect(await eventually { rig.events.paces.count + rig.events.ignoredSpeech.count == 1 })
        #expect(rig.events.paces == (verdict == .forAssistant ? [.faster] : []) && rig.harness.journal.records.isEmpty)
    }

    /// Types `text` while the task `goal` runs.
    private func whileRunning(_ goal: String, _ text: String) async throws -> ListeningRig {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let (rig, _) = try await make(planner: planner)
        let session = rig.session
        let task = Task { await session.handle(utterance: goal) }
        await started.wait()
        let typed = Task { await session.handle(utterance: text) }
        #expect(await finishes(typed))
        go.signal()
        await task.value
        return rig
    }

    @Test("While a task runs it goes on and is told nothing")
    func running() async throws {
        let rig = try await whileRunning(Sample.modelUtterance, "vai più veloce")
        #expect(rig.events.paces == [.faster] && rig.events.queued.isEmpty && rig.harness.journal.records.count == 1)
    }

    @Test("During a game or a video «vai più veloce» is for the task; «muoviti più veloce» is still about OnlySky")
    func playing() async throws {
        let rig = try await whileRunning("gioca a dama contro il computer su quel sito", "vai più veloce")
        #expect(rig.events.paces.isEmpty && rig.events.queued == ["vai più veloce"])
        let itself = try await whileRunning("gioca a dama contro il computer su quel sito", "muoviti più veloce")
        #expect(itself.events.paces == [.faster] && itself.events.queued.isEmpty)
    }

    @Test("Right after a video, too, it is a request")
    func afterVideo() async throws {
        let (rig, _) = try await make()
        await rig.session.handle(utterance: "cerca un video di gatti e fallo partire")
        await rig.session.handle(utterance: "vai più piano")
        #expect(rig.events.paces.isEmpty && rig.harness.journal.records.count == 2)
    }

    @Test("The actor asks for the motion at each action: no session is rebuilt")
    func actor() {
        let motion = LockedState(PointerMotion.glide)
        let actor = LiveComposition.makeActor(policy: .default, pointerMotion: { motion.withLock { $0 } })
        #expect(actor.pointerMotion == .glide)
        motion.withLock { $0 = .calm }
        #expect(actor.pointerMotion == .calm)
    }
}
