// The voice turn lifecycle: whether an utterance counts as "while running", and the window between the
// talk key's release and the turn's registration.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Voice turn lifecycle")
struct VoiceLifecycleTests {
    private let undo = Action.key(KeyChord(modifiers: [.cmd], key: "z"))

    /// Act mode, voice ready, a turn whose first `perform` blocks until released or cancelled.
    private func runningTurn(transcript: String) async throws -> (Harness, FakeActor, Task<Void, Never>) {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(
            mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #3", "press #4"]),
            transcriber: FakeTranscriber(text: transcript)
        )
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        return (harness, actor, turn)
    }

    // MARK: - "annulla" during a run is a stop, never Undo

    @Test("Barge-in with «annulla»: the utterance started while running → routed(.stop), no cmd+z")
    func bargeInAnnullaStops() async throws {
        let (harness, actor, turn) = try await runningTurn(transcript: "annulla")

        harness.input.send(.talkDown)
        await turn.value
        _ = await harness.events.waitForTurns(1)
        actor.release?.signal()
        #expect(await eventually { harness.session.state == .listening })
        // A long utterance: the interrupted turn ended well over 2 s before the release.
        harness.advance(seconds: 10)
        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        harness.input.send(.talkUp)
        #expect(await harness.events.waitForTurns(2))

        #expect(harness.events.routes.last == .stop)
        #expect(!actor.performed.contains(undo))
        #expect(actor.performed == [.press(3)])
    }

    @Test("A turn suspended by user activity, then «annulla» typed within 2 s → stop, not Undo")
    func annullaRightAfterSuspensionStops() async throws {
        let (harness, actor, turn) = try await runningTurn(transcript: "annulla")

        harness.input.send(.userActivity)
        await turn.value
        _ = await harness.events.waitForTurns(1)
        actor.release?.signal()
        harness.advance(seconds: 1.5)
        await harness.run("annulla", advancingAfter: 0)

        #expect(harness.events.routes.last == .stop)
        #expect(!actor.performed.contains(undo))

        // The window was used by that stop: a second «annulla» 0.5 s later is Undo.
        harness.advance(seconds: 0.5)
        await harness.run("annulla", advancingAfter: 0)
        #expect(harness.events.routes.last == .instant([undo]))
        #expect(actor.performed.last == undo)
    }

    @Test("«annulla» 0.5 s after a command that completed normally → Undo")
    func annullaAfterNormalCompletionIsUndo() async {
        let harness = Harness(mode: .act)
        await harness.run("scorri giù", advancingAfter: 0.5)
        await harness.run("annulla", advancingAfter: 0.5)
        #expect(harness.events.routes.last == .instant([undo]))

        // And again right after: each «annulla» is its own Undo, none is swallowed.
        await harness.run("annulla", advancingAfter: 0)
        #expect(harness.events.routes.last == .instant([undo]))
        #expect(harness.actor.performed == [.scroll(.down, amount: 3), undo, undo])
    }

    @Test("A replaced turn opens no window: «annulla» 0.5 s after the replacing command completed → Undo")
    func replacementOpensNoWindow() async throws {
        let (harness, actor, turn) = try await runningTurn(transcript: "annulla")
        let replacement = Task { await harness.session.handle(utterance: "lascia stare, scorri giù") }
        await turn.value
        actor.release?.signal()
        await replacement.value
        _ = await harness.events.waitForTurns(2)

        harness.advance(seconds: 0.5)
        await harness.run("annulla", advancingAfter: 0)
        #expect(harness.events.routes.last == .instant([undo]))
        #expect(actor.performed.last == undo)
    }

    @Test("«annulla» more than 2 s after an interrupted turn, with nothing running → Undo as before")
    func idleAnnullaAfterWindowIsUndo() async throws {
        let (harness, actor, turn) = try await runningTurn(transcript: "annulla")
        harness.input.send(.userActivity)
        await turn.value
        _ = await harness.events.waitForTurns(1)
        actor.release?.signal()

        harness.advance(seconds: 2.5)
        await harness.run("annulla")

        #expect(harness.events.routes.last == .instant([undo]))
        #expect(actor.performed == [.press(3), undo])
    }

    // MARK: - Between talkUp and the turn's registration

    @Test("talkUp → doubleEscape while transcribing → no turn, no perform")
    func escapeWhileTranscribingDropsUtterance() async throws {
        let hold = Latch()
        let transcriber = FakeTranscriber(text: "scorri giù", holdTranscription: hold)
        let harness = Harness(mode: .act, transcriber: transcriber)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })

        await harness.speak()
        #expect(await eventually { harness.session.state == .thinking })
        harness.input.send(.doubleEscape)
        #expect(await eventually { harness.session.state == .idle })
        hold.signal()
        #expect(await eventually { transcriber.transcribeCalls >= 1 })
        try await Task.sleep(for: .milliseconds(150))

        #expect(harness.events.heard.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.journal.records.isEmpty)
        #expect(harness.session.state == .idle)
    }

    @Test("cancel() while transcribing → no turn, no perform")
    func cancelWhileTranscribingDropsUtterance() async throws {
        let hold = Latch()
        let harness = Harness(mode: .act, transcriber: FakeTranscriber(text: "scorri giù", holdTranscription: hold))
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })

        await harness.speak()
        #expect(await eventually { harness.session.state == .thinking })
        harness.session.cancel()
        hold.signal()
        try await Task.sleep(for: .milliseconds(150))

        #expect(harness.events.heard.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("talkUp → talkDown while transcribing: utterance 1 never acts; utterance 2 is handled")
    func newTalkWhileTranscribingDropsFirstUtterance() async throws {
        let hold = Latch()
        let transcriber = FakeTranscriber(text: "scorri giù", holdTranscription: hold)
        let harness = Harness(mode: .act, transcriber: transcriber)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })

        await harness.speak()
        #expect(await eventually { harness.session.state == .thinking })
        harness.input.send(.talkDown)
        #expect(await eventually { harness.session.state == .listening })
        hold.signal()
        try await Task.sleep(for: .milliseconds(150))
        #expect(harness.events.heard.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.session.state == .listening)
        // The second capture's microphone was not stopped by the first utterance's transcription.
        #expect(harness.audio.stopCount == 1)

        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        harness.input.send(.talkUp)
        #expect(await harness.events.waitForTurns(1))
        #expect(harness.events.heard == ["scorri giù"])
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
    }
}
