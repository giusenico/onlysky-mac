// What a stop ends: whatever goes on, by whichever way it was stopped (`Session+Stopping`).
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

extension Session {
    /// As many tasks in the background, that never end by themselves.
    func work(on count: Int) {
        for index in 0..<count {
            let job = BackgroundJob(BackgroundWork(task: "compito \(index)"), of: self)
            shared.withLock { $0.background.append(job) }
        }
    }

    func draw() {
        shared.withLock { state in
            var board = BoardState(now: Date(timeIntervalSince1970: 1_000_000))
            board.status.phase = .drawing
            state.board = board
        }
    }

    var isDrawing: Bool { shared.withLock { $0.board?.isDrawing == true } }
}

@Suite("Stopping — everything that goes on")
struct StoppingTests {
    /// «Ciao Marco.» is written; then `texts`, from the third on.
    private func dictating(_ texts: [String] = ["Ci vediamo domani."], escalation: (any SessionEscalationHandling)? = nil, talkKeySays: String = "ferma") async throws -> DictationRig {
        let dictation = try await DictationRig.make(["Inizia a dettare.", "Ciao Marco."] + texts, escalation: escalation, talkKeySays: talkKeySays)
        await dictation.begin()
        await dictation.hear(1)
        return dictation
    }

    @Test("The menu's «Ferma tutto», and a stop typed or said with the talk key, end a dictation: nothing said after it is typed", arguments: [
        "menu", "ferma", "ferma tutto", "stop everything", "talk key",
    ])
    func dictationEnds(_ way: String) async throws {
        let dictation = try await dictating()
        switch way {
        case "menu": dictation.session.cancel()
        case "talk key":
            let turns = dictation.rig.events.records.count
            await dictation.rig.harness.speak()
            #expect(await dictation.rig.events.waitForTurns(turns + 1))
        default: await dictation.session.handle(utterance: way)
        }
        #expect(!dictation.isOn)
        await dictation.rig.hear(2)
        #expect(await dictation.written())
        #expect(dictation.writer.text == "Ciao Marco.")
        #expect(dictation.session.isContinuousListening)
    }

    @Test("A microphone that the dictation had switched on is given back", arguments: [true, false])
    func givesMicrophoneBack(_ byMenu: Bool) async throws {
        let dictation = try await DictationRig.make([], switchOn: false)
        await dictation.session.handle(utterance: "inizia a dettare")
        #expect(await eventually { dictation.isOn && dictation.session.isContinuousListening })
        if byMenu { dictation.session.cancel() } else { await dictation.session.handle(utterance: "ferma") }
        #expect(await eventually { !dictation.isOn && !dictation.session.isContinuousListening })
    }

    @Test("«Ferma tutto» said in a dictation: what was said before is written, and the background tasks end too", arguments: ["Ferma tutto.", "OnlySky, ferma tutto.", "Stop everything."])
    func everythingInDictation(_ stop: String) async throws {
        let dictation = try await dictating([stop])
        dictation.session.work(on: 2)
        await dictation.rig.hear(2)
        #expect(await eventually { !dictation.isOn && dictation.session.backgroundTaskCount == 0 })
        #expect(await dictation.rig.events.waitUntil { _ in dictation.rig.events.spoken.contains(Messages.backgroundsCancelled(2)) })
        #expect(dictation.writer.text == "Ciao Marco." && dictation.rig.events.spoken.filter { $0 == Messages.backgroundsCancelled(2) }.count == 1)
    }

    @Test("«Ferma» ends the dictation only, and says that the tasks go on: heard or typed", arguments: [true, false])
    func tasksGoOn(_ typed: Bool) async throws {
        let dictation = try await dictating(["Ferma."])
        dictation.session.work(on: 2)
        if typed { await dictation.session.handle(utterance: "ferma") } else { await dictation.rig.hear(2) }
        #expect(await eventually { !dictation.isOn && dictation.rig.events.spoken.last == Messages.backgroundsContinue })
        #expect(dictation.session.backgroundTaskCount == 2)
        dictation.session.cancel()
    }

    @Test("With a task in front «ferma» is for the task, and the dictation goes on; «ferma tutto» ends both. Neither is typed", arguments: ["ferma", "ferma tutto"], ["typed", "heard", "heard, its first word before"])
    func taskInFront(_ stop: String, _ way: String) async throws {
        let (started, hold) = (Latch(), Latch())
        defer { hold.signal() }
        let planner = FakePlanner([.call { started.signal(); await hold.wait() }], outcome: .done(summary: "Ecco."))
        let dictation = try await dictating(
            ["OnlySky, organizza i file sulla scrivania per tipo.", stop], escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        )
        let session = dictation.session
        func isStopped() async -> Bool { await eventually { !session.shared.withLock { Session.turnRunning($0) } } }
        dictation.rig.listener.hear(2)
        try #require(await eventually { started.isOpen })
        if way == "typed" { await session.handle(utterance: stop) } else {
            if way != "heard" {
                dictation.rig.listener.sayPartial("Ferma", segment: 4)
                #expect(await isStopped())
            }
            await dictation.rig.hear(3)
        }
        #expect(await isStopped())
        #expect(await eventually { dictation.isOn == (stop == "ferma") })
        #expect(await dictation.written())
        #expect(dictation.writer.text == "Ciao Marco.")
    }

    @Test("A drawing ends in the same ways, and the board stays", arguments: ["menu", "esc", "typed", "heard"])
    func drawing(_ way: String) async throws {
        let rig = try await ListeningRig.make(["Ferma tutto."], mode: .act)
        rig.session.draw()
        rig.session.work(on: 1)
        switch way {
        case "menu": rig.session.cancel()
        case "esc": rig.harness.input.send(.doubleEscape)
        case "typed": await rig.session.handle(utterance: "ferma tutto")
        default: await rig.hear(0)
        }
        #expect(await eventually { !rig.session.isDrawing && rig.session.backgroundTaskCount == 0 })
        #expect(rig.session.shared.withLock { $0.board != nil })
    }

    @Test("«Ferma» while it draws is for the drawing: the tasks go on, and that is said")
    func drawingInFront() async throws {
        let rig = try await ListeningRig.make(["Ferma."], mode: .act)
        rig.session.draw()
        rig.session.work(on: 1)
        await rig.hear(0)
        #expect(await rig.events.waitUntil { _ in rig.events.spoken == [Messages.backgroundContinues] })
        #expect(!rig.session.isDrawing && rig.session.backgroundTaskCount == 1)
        rig.session.cancel()
    }
}
