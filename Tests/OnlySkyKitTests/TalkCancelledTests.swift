// The talk key held as part of a typed chord (right ⌥ + a key: @, # or [ on the Italian layout): Platform
// reports `talkCancelled` and Kit drops the hold silently.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Talk key used for typing (talkCancelled)")
struct TalkCancelledTests {
    private func readyHarness(_ transcriber: FakeTranscriber = FakeTranscriber(text: "scorri giù"), actor: FakeActor = FakeActor()) async throws -> Harness {
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #3", "press #4"]), transcriber: transcriber)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        return harness
    }

    private func listening(_ harness: Harness, starts: Int = 1) async {
        harness.input.send(.talkDown)
        #expect(await eventually { harness.audio.startCount == starts && harness.session.state == .listening })
    }

    /// Everything a cancelled hold must not produce: a turn, a transcript, a message or a sound.
    private func expectSilent(_ harness: Harness, transcriptions: Int) {
        #expect(harness.journal.records.isEmpty)
        #expect(harness.events.heard.isEmpty)
        #expect(harness.events.failures.isEmpty)
        #expect(!harness.events.all.contains { event in
            switch event {
            case .skipped, .routed, .finished, .partial: return true
            default: return false
            }
        })
        #expect(harness.speaker.spoken.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.transcriber.transcribeCalls == transcriptions)
    }

    @Test("down → cancelled: microphone off, nothing transcribed, no turn, no message, no sound, back to idle")
    func cancelledHoldIsSilent() async throws {
        let harness = try await readyHarness()
        await listening(harness)
        harness.input.send(.talkCancelled)

        #expect(await eventually { harness.session.state == .idle })
        #expect(harness.audio.stopCount == 1)
        try await Task.sleep(for: .milliseconds(100))
        expectSilent(harness, transcriptions: 0)
        #expect(harness.session.voiceStatus == .ready)
        #expect(harness.events.states.suffix(2) == [.listening, .idle])
    }

    @Test("Audio already captured is thrown away without a final decode")
    func capturedAudioNotDecoded() async throws {
        let transcriber = FakeTranscriber(text: "")   // partials stay empty, so none is shown
        let harness = try await readyHarness(transcriber)
        await listening(harness)
        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        #expect(await eventually { transcriber.transcribeCalls >= 1 })   // the rolling partial decode
        try await Task.sleep(for: .milliseconds(50))
        let partialDecodes = transcriber.transcribeCalls

        harness.input.send(.talkCancelled)
        #expect(await eventually { harness.session.state == .idle })
        // Well past the transcriber's 250 ms interval: no final decode, no further partial.
        try await Task.sleep(for: .milliseconds(400))
        expectSilent(harness, transcriptions: partialDecodes)
    }

    @Test("down → cancelled → up: the stray talkUp is ignored")
    func strayTalkUpIgnored() async throws {
        let harness = try await readyHarness()
        await listening(harness)
        harness.input.send(.talkCancelled)
        harness.input.send(.talkUp)

        #expect(await eventually { harness.session.state == .idle })
        try await Task.sleep(for: .milliseconds(150))
        expectSilent(harness, transcriptions: 0)
        #expect(harness.session.state == .idle)
        #expect(!harness.events.states.contains(.thinking))
    }

    @Test("down → cancelled → down → up: the next hold is a normal turn")
    func nextHoldWorks() async throws {
        let harness = try await readyHarness()
        await listening(harness)
        harness.input.send(.talkCancelled)
        #expect(await eventually { harness.session.state == .idle })

        await listening(harness, starts: 2)
        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        harness.input.send(.talkUp)
        #expect(await harness.events.waitForTurns(1))

        #expect(harness.events.heard == ["scorri giù"])
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(harness.journal.records.count == 1)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("A cancelled hold that barged in on a running turn: the interruption stays, nothing else runs")
    func bargeInStays() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = try await readyHarness(actor: actor)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()

        harness.input.send(.talkDown)          // barge-in: the running turn is cancelled now
        await turn.value
        actor.release?.signal()
        #expect(await harness.events.waitForTurns(1))
        #expect(await eventually { harness.session.state == .listening })
        harness.input.send(.talkCancelled)     // ...and the hold was only typing

        #expect(await eventually { harness.session.state == .idle })
        try await Task.sleep(for: .milliseconds(100))
        #expect(actor.performed == [.press(3)])                     // press #4 never ran
        #expect(harness.journal.records.count == 1)                 // only the interrupted turn
        #expect(harness.events.spoken.contains(Messages.bargeIn))     // its interruption, written as a reply
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.heard == [Sample.modelUtterance])    // the typed request only, no voice one
        #expect(harness.transcriber.transcribeCalls == 0)
    }

    /// A sentence judged while its task ended is accepted while the key is already down: no task is left to take it, and the hold keeps the session.
    @Test("An instruction accepted during a hold that comes to nothing runs after it", arguments: [InputEvent.talkCancelled, .talkUp])
    func waitingInstruction(ending: InputEvent) async throws {
        let rig = try await ListeningRig.make(["apri Safari"], mode: .act)
        rig.harness.input.send(.talkDown)
        #expect(await eventually { rig.session.state == .listening })
        #expect(rig.session.queueInstruction("scorri giù"))
        #expect(rig.harness.actor.performed.isEmpty)
        rig.harness.input.send(ending)
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(await eventually { rig.session.state == .idle })
    }

    @Test("Stopped meanwhile, it does not run")
    func stoppedInstruction() async throws {
        let rig = try await ListeningRig.make([], mode: .act)
        rig.harness.input.send(.talkDown)
        #expect(await eventually { rig.session.state == .listening })
        #expect(rig.session.queueInstruction("scorri giù"))
        rig.session.cancel()
        #expect(await eventually { rig.session.state == .idle })
        #expect(rig.session.shared.withLock { !$0.instructions.hasPending && $0.openMic.dispatched == 0 })
        #expect(rig.harness.actor.performed.isEmpty)
    }
}
