// What is typed while a task runs follows the rule of what is said: an instruction for it, words beside it, a stop, a pause,
// or, only when it says so, another request in its place.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Typed while a task runs")
struct TypedFollowUpTests {
    private static let more = "cerca anche i voli di ritorno"

    /// A turn whose planner stands still until `go`, then takes the words that wait.
    private struct Rig {
        let harness: Harness
        let planner: FakePlanner
        let turn: Task<Void, Never>
        let go: Latch
        var session: Session { harness.session }

        /// Typed, and taken at once: it waits for no task.
        func type(_ text: String) async {
            let session = harness.session
            #expect(await finishes(Task { await session.handle(utterance: text) }))
        }

        func finish() async -> Bool {
            go.signal()
            return await finishes(turn)
        }
    }

    private func start(
        _ steps: [FakePlanner.Step] = [.instructions], confirm: Bool = false, responder: FakeResponder? = nil
    ) async throws -> Rig {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.capture, .call { started.signal(); await go.wait() }] + steps, outcome: .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: confirm,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { $0.conversationResponder = responder }
        )
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        return Rig(harness: harness, planner: planner, turn: turn, go: go)
    }

    @Test("It is an instruction for the task, which goes on", arguments: [more, "scorri giù", "no, quello sotto"])
    func instruction(text: String) async throws {
        let rig = try await start()
        await rig.type(text)
        #expect(rig.harness.events.all.contains(.instructionQueued(text)))
        #expect(await rig.finish())
        #expect(rig.planner.instructionBatches == [[text]] && rig.planner.runs.count == 1)
        #expect(rig.harness.events.spoken.last == "Fatto.")
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance] && rig.harness.journal.records.first?.error == nil)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.planner])
    }

    @Test("A question is answered beside it")
    func question() async throws {
        let rig = try await start(responder: FakeResponder([.text("Roma.")]))
        await rig.type("qual è la capitale d'Italia?")
        #expect(rig.harness.events.all.contains(.aside("Roma.", done: true)))
        #expect(await rig.finish())
        #expect(rig.planner.instructionBatches == [[]] && rig.harness.events.spoken.last == "Fatto.")
    }

    @Test("Stop words stop it, its name in front or not", arguments: ["ferma", "annulla", "OnlySky, fermati"])
    func stop(word: String) async throws {
        let rig = try await start()
        await rig.type(word)
        #expect(await finishes(rig.turn))
        rig.go.signal()
        #expect(rig.harness.journal.records.map(\.route) == ["planner", "stop"])
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(!rig.harness.session.continuesLastTurn("continua", now: rig.harness.clock.current))
    }

    @Test("«Aspetta» pauses it, and «continua» takes it up again")
    func pause() async throws {
        let rig = try await start()
        await rig.type("aspetta")
        #expect(await finishes(rig.turn))
        rig.go.signal()
        #expect(rig.harness.events.spoken.last == Messages.pausedByVoice)
        #expect(rig.harness.session.continuesLastTurn("continua", now: rig.harness.clock.current))
    }

    @Test("Only what drops it takes its place")
    func replacement() async throws {
        let rig = try await start()
        await rig.type("lascia stare, scorri giù")
        #expect(await finishes(rig.turn))
        rig.go.signal()
        #expect(await rig.harness.events.waitForTurns(2))
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, "scorri giù"])
        #expect(rig.harness.journal.details.first??.ended == "changed")
        #expect(rig.harness.actor.performed == [.scroll(.down, amount: 3)])
    }

    @Test("A sixth one waiting is refused, and said so")
    func full() async throws {
        let rig = try await start()
        for number in 1...InstructionQueue.maxPending { await rig.type("cerca il volo \(number)") }
        await rig.type(Self.more)
        #expect(rig.harness.events.all.contains(.voiceNotice(Messages.typedNotTaken(Messages.ignoredQueueFull))))
        #expect(await rig.finish())
        #expect(rig.planner.instructionBatches.first?.count == InstructionQueue.maxPending)
    }

    @Test("After a stop, while the task is still ending, it is a request of its own")
    func afterAStop() async throws {
        let rig = try await start()
        rig.session.cancel()
        await rig.type("scorri giù")
        rig.go.signal()
        #expect(await finishes(rig.turn))
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, "scorri giù"])
        #expect(rig.harness.actor.performed == [.scroll(.down, amount: 3)])
    }
}

@Suite("Typed while an approval panel is up")
struct TypedDuringConfirmationTests {
    /// A turn whose planner's panel is up.
    private func start(_ after: [FakePlanner.Step]) async throws -> (harness: Harness, planner: FakePlanner, turn: Task<Void, Never>) {
        let planner = FakePlanner([.capture, .confirmAt("Elimino il file", CGPoint(x: 130, y: 115))] + after, outcome: .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), holdConfirmation: true
        )
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await harness.confirmer.entered.wait()
        return (harness, planner, turn)
    }

    @Test("Nothing typed answers it: «sì» and «aspetta» leave it where it is", arguments: ["sì", "conferma", "aspetta"])
    func approvesNothing(text: String) async throws {
        let (harness, planner, turn) = try await start([])
        let session = harness.session
        #expect(await finishes(Task { await session.handle(utterance: text) }))
        #expect(planner.confirmations.isEmpty && harness.session.isConfirmationPending)
        harness.confirmer.release?.signal()
        #expect(await finishes(turn))
        #expect(harness.confirmer.asked.count == 1)
    }
}
