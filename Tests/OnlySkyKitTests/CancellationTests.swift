// Interruptions: user activity, double Escape, cancel(), barge-in, stop words while running.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Cancellation and barge-in")
struct CancellationTests {
    private let threeActions = ["press #3", "press #4", "press #8"]

    /// A session in act mode whose first `perform` blocks until released (or cancelled).
    private func runningTurn() async throws -> (Harness, FakeActor, Task<Void, Never>) {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: threeActions))
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        return (harness, actor, turn)
    }

    @Test("userActivity in the middle of three actions → the remaining ones never start")
    func userActivitySuspends() async throws {
        let (harness, actor, turn) = try await runningTurn()
        #expect(harness.session.state == .acting)

        harness.input.send(.userActivity)
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(actor.performed == [.press(3)])
        #expect(harness.events.spoken.contains { $0.contains("mouse o tastiera") })   // a reply, not an error
        #expect(harness.journal.records.count == 1)
        #expect(harness.session.state == .idle)
    }

    @Test("doubleEscape stops the stream and the actions at once")
    func doubleEscapeStops() async throws {
        let (harness, actor, turn) = try await runningTurn()

        harness.input.send(.doubleEscape)
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(actor.performed == [.press(3)])
        #expect(harness.events.spoken.contains { $0.contains("Interrotto") })   // a reply, not an error
        #expect(harness.speaker.stopCount >= 1)
    }

    @Test("cancel() stops the running turn")
    func cancelStops() async throws {
        let (harness, actor, turn) = try await runningTurn()

        harness.session.cancel()
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(actor.performed == [.press(3)])
        #expect(harness.journal.records.first?.error != nil)
    }

    @Test("Barge-in: talkDown while acting cancels the remaining actions, stops the speaker and starts listening")
    func bargeIn() async throws {
        let (harness, actor, turn) = try await runningTurn()
        let stopsBefore = harness.speaker.stopCount

        harness.input.send(.talkDown)
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(actor.performed == [.press(3)])
        #expect(harness.speaker.stopCount > stopsBefore)
        #expect(await eventually { harness.audio.startCount == 1 })
        #expect(await eventually { harness.session.state == .listening })
    }

    @Test("'annulla' during a run stops it (whileRunning) instead of being Undo")
    func annullaWhileRunningStops() async throws {
        let (harness, actor, turn) = try await runningTurn()

        await harness.session.handle(utterance: "annulla")
        await turn.value
        _ = await harness.events.waitForTurns(1)
        _ = await harness.events.waitForTurns(2)

        #expect(actor.performed == [.press(3)])
        #expect(!actor.performed.contains(.key(KeyChord(modifiers: [.cmd], key: "z"))))
        #expect(harness.events.all.contains(.routed(.stop)))
        #expect(harness.journal.records.map(\.route).sorted() == ["executor", "stop"])
    }

    @Test("stop(): stops the input monitor, cancels the turn, ends the event stream after its last event")
    func stopEndsSession() async throws {
        let (harness, actor, turn) = try await runningTurn()

        harness.session.stop()
        await turn.value
        _ = await harness.events.waitForTurns(1)
        await harness.events.ended.wait()

        #expect(harness.input.stopCount == 1)
        #expect(actor.performed == [.press(3)])
        if case .finished = harness.events.all.last {} else { Issue.record("the stream must end with the turn's finished event") }

        await harness.session.handle(utterance: "scorri giù")
        #expect(harness.journal.records.count == 1)
        #expect(actor.performed == [.press(3)])
    }

    @Test("A new command that drops the running one replaces it")
    func newCommandReplaces() async throws {
        let (harness, actor, turn) = try await runningTurn()

        let replacement = Task { await harness.session.handle(utterance: "lascia stare, scorri giù") }
        await turn.value
        _ = await harness.events.waitForTurns(1)
        #expect(await eventually { actor.performed.count == 2 })
        actor.release?.signal()
        await replacement.value
        _ = await harness.events.waitForTurns(2)

        #expect(actor.performed == [.press(3), .scroll(.down, amount: 3)])
        #expect(harness.journal.records.count == 2)
    }
}
