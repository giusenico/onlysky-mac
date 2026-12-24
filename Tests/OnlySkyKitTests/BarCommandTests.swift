// Where OnlySky's bar goes, asked for in words. Said or typed, it is no turn and costs nothing; a task goes on.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let topRight = [BarCommand.move(row: .top, side: .right)]

private extension EventLog {
    var barCommands: [[BarCommand]] { all.compactMap { if case .bar(let commands) = $0 { commands } else { nil } } }
}

private func make(_ texts: [String], _ verdicts: [AddresseeVerdict] = [], planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco.")),
                  pushToTalkText: String = "scorri giù") async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge(verdicts)
    let mac = AppsOnScreen()
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: pushToTalkText,
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: FakeResponder([.text("Bene.")])
    )
    return (rig, judge)
}

private func settled(_ rig: ListeningRig) async -> Bool { await eventually { rig.session.shared.withLock { !$0.openMic.processing } } }

@Suite("Where OnlySky writes, asked for in words")
struct BarCommandTests {
    @Test("Typed: done, with no turn")
    func typed() async throws {
        let (rig, judge) = try await make([])
        await rig.session.handle(utterance: "mettiti in alto a destra")
        #expect(await eventually { rig.events.barCommands == [topRight] })
        #expect(rig.harness.journal.records.isEmpty && judge.calls.isEmpty && rig.events.heard.isEmpty)
    }

    @Test("Said: at once when its name, its replies or a corner say it is for OnlySky", arguments: [
        ("Mettiti in alto a destra.", topRight), ("OnlySky, spostati.", [.aside]), ("Scrivi le risposte più grandi.", [.bigger]),
    ])
    func said(_ sentence: String, _ commands: [BarCommand]) async throws {
        let (rig, judge) = try await make([sentence])
        rig.listener.hear(0)
        #expect(await eventually { rig.events.barCommands == [commands] })
        #expect(await settled(rig))
        #expect(rig.harness.journal.records.isEmpty && judge.calls.isEmpty && rig.events.ignoredSpeech.isEmpty)
    }

    @Test("«Spostati» alone may be for a person: the judge says", arguments: [AddresseeVerdict.forAssistant, .notForAssistant, .unknown])
    func judged(_ verdict: AddresseeVerdict) async throws {
        let (rig, judge) = try await make(["Spostati."], [verdict])
        rig.listener.hear(0)
        #expect(await eventually { !judge.calls.isEmpty })
        #expect(await settled(rig))
        #expect(await eventually { rig.events.barCommands.count + rig.events.ignoredSpeech.count == 1 })
        #expect(rig.events.barCommands == (verdict == .forAssistant ? [[.aside]] : []))
        #expect(rig.harness.journal.records.isEmpty)
    }

    @Test("While a task runs it goes on, and is told nothing")
    func whileRunning() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let (rig, _) = try await make(["Mettiti in alto a destra."], planner: planner)
        let session = rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        rig.listener.hear(0)
        #expect(await eventually { rig.events.barCommands == [topRight] })
        #expect(await settled(rig))
        go.signal()
        await task.value
        #expect(rig.harness.journal.records.count == 1)
        #expect(!rig.events.all.contains { if case .instructionQueued = $0 { true } else { false } })
    }

    @Test("Anything else is a request like any other")
    func others() async throws {
        let (rig, _) = try await make([])
        await rig.session.handle(utterance: "sposta la finestra a destra")
        #expect(rig.events.barCommands.isEmpty && rig.harness.journal.records.count == 1)
    }
}
