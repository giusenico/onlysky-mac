// «Continua a leggere» is for the bar only while a reply is cut there; otherwise it is a request like any other, and «continua» always takes up a task.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private func make(_ texts: [String], cut: Bool, planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco."))) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge([])
    let mac = AppsOnScreen()
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: FakeResponder([.text("Bene.")]),
        wiring: { $0.replyIsCut = { cut } }
    )
    return (rig, judge)
}

private func readsOn(_ rig: ListeningRig) -> Int { rig.events.all.count { $0 == .readOn } }

@Suite("The rest of a reply cut on the bar")
struct ReadOnTests {
    @Test("Typed: the next lines, with no turn", arguments: ["continua a leggere", "Keep reading"])
    func typed(_ text: String) async throws {
        let (rig, _) = try await make([], cut: true)
        await rig.session.handle(utterance: text)
        #expect(await eventually { readsOn(rig) == 1 })
        #expect(rig.harness.journal.records.isEmpty && rig.events.heard.isEmpty)
    }

    @Test("Nothing cut: a request like any other. «Continua» alone: never for the bar", arguments: [("continua a leggere", false), ("continua", true)])
    func others(_ text: String, _ cut: Bool) async throws {
        let (rig, _) = try await make([], cut: cut)
        await rig.session.handle(utterance: text)
        #expect(await eventually { !rig.harness.journal.records.isEmpty })
        #expect(readsOn(rig) == 0)
    }

    @Test("Said: at once, with no judge")
    func said() async throws {
        let (rig, judge) = try await make(["Continua a leggere."], cut: true)
        rig.listener.hear(0)
        #expect(await eventually { readsOn(rig) == 1 })
        #expect(judge.calls.isEmpty && rig.harness.journal.records.isEmpty && rig.events.ignoredSpeech.isEmpty)
    }

    @Test("While a task runs it goes on, and is told nothing")
    func whileRunning() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let (rig, _) = try await make(["Continua a leggere."], cut: true, planner: planner)
        let session = rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        rig.listener.hear(0)
        #expect(await eventually { readsOn(rig) == 1 })
        go.signal()
        await task.value
        #expect(rig.harness.journal.records.count == 1)
        #expect(!rig.events.all.contains { if case .instructionQueued = $0 { true } else { false } })
    }
}
