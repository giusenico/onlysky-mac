// The recogniser fails or hangs while the microphone works: the owner is told once, it is restarted, and a sentence it never finishes
// does not hold the ones after it.
import Foundation
import OnlySkyContract
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("The recogniser fails or hangs")
struct RecogniserRecoveryTests {
    struct Broken: Error {}

    private func hear(_ index: Int, _ rig: ListeningRig) async {
        let before = rig.harness.transcriber.transcribeCalls
        rig.listener.hear(index)
        #expect(await eventually { rig.harness.transcriber.transcribeCalls == before + 1 })
        #expect(await eventually { rig.session.shared.withLock { !$0.openMic.processing } })
    }

    @Test("Two sentences in a row that fail: said once, restarted, and the next one is heard")
    func failing() async throws {
        let rig = try await ListeningRig.make(["", "", "apri Safari"], mode: .act)
        let transcriber = rig.harness.transcriber
        transcriber.error.withLock { $0 = Broken() }
        await hear(0, rig)
        #expect(rig.events.voiceNotices.isEmpty && transcriber.restarts == 0)
        transcriber.onRestart.withLock { $0 = { transcriber.error.withLock { $0 = nil } } }
        await hear(1, rig)
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.recogniserFailing] })
        #expect(await eventually { transcriber.restarts == 1 })
        #expect(await rig.hearTurn(2))
        #expect(rig.events.voiceNotices == [Messages.recogniserFailing])
    }

    @Test("Still failing after the restart: tried again, not said again until it has worked")
    func keepsFailing() async throws {
        let rig = try await ListeningRig.make([], mode: .act)
        let transcriber = rig.harness.transcriber
        transcriber.error.withLock { $0 = Broken() }
        for index in 0..<6 { await hear(index, rig) }
        #expect(await eventually { transcriber.restarts == 3 })
        #expect(rig.events.voiceNotices == [Messages.recogniserFailing])
        transcriber.error.withLock { $0 = nil }
        await hear(6, rig)
        transcriber.error.withLock { $0 = Broken() }
        await hear(7, rig)
        #expect(rig.events.voiceNotices.count == 1)
        await hear(8, rig)
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices.count == 2 })
    }

    @Test("A decode cancelled is no failure; neither is one now and then")
    func notFailures() async throws {
        let rig = try await ListeningRig.make([], mode: .act)
        let transcriber = rig.harness.transcriber
        transcriber.error.withLock { $0 = CancellationError() }
        for index in 0..<4 { await hear(index, rig) }
        for index in 0..<4 {
            transcriber.error.withLock { $0 = index.isMultiple(of: 2) ? Broken() : nil }
            await hear(index, rig)
        }
        #expect(transcriber.restarts == 0 && rig.events.voiceNotices.isEmpty)
    }

    @Test("Cut by a restart: read again by the new one, once")
    func cutByARestart() async throws {
        let rig = try await ListeningRig.make(["apri Safari"], mode: .act)
        let transcriber = rig.harness.transcriber
        transcriber.error.withLock { $0 = SpeechModelError.replaced }
        rig.listener.hear(0)
        #expect(await eventually { transcriber.transcribeCalls == 2 && rig.session.shared.withLock { !$0.openMic.processing } })
        #expect(transcriber.restarts == 0 && rig.script.order.isEmpty)
        transcriber.onTranscribe.withLock { $0 = { transcriber.error.withLock { $0 = transcriber.transcribeCalls == 3 ? SpeechModelError.replaced : nil } } }
        #expect(await rig.hearTurn(0))
        #expect(transcriber.transcribeCalls == 4)
    }

    @Test("A decode that never comes back: given up after its audio and six seconds, and «fermati» right behind it stops the turn")
    func hung() async throws {
        let never = Latch()
        defer { never.signal() }
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let rig = try await ListeningRig.make(
            ["chi ha vinto la partita di ieri?", "fermati"], holds: [0: never], mode: .act,
            executor: HangingExecutor(clock: clock, advancing: 0), clock: clock)
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.session.shared.withLock { Session.turnRunning($0) } })
        rig.listener.hear(0)
        #expect(await eventually { rig.script.order == [0] })
        rig.listener.hear(1)
        rig.harness.advance(seconds: 5)
        await rig.session.listenerCalls.enqueue {}.value
        #expect(rig.script.order == [0] && rig.harness.transcriber.restarts == 0)
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.script.order == [0, 1] })
        #expect(rig.harness.transcriber.restarts == 1)
        #expect(await eventually { rig.session.shared.withLock { !Session.turnRunning($0) } })
        _ = await turn.value
    }

    @Test("A restart that never ends holds the next sentence a few seconds, not for ever")
    func hungRestart() async throws {
        let (never, restart) = (Latch(), Latch())
        defer {
            never.signal()
            restart.signal()
        }
        let rig = try await ListeningRig.make(["ciao", "apri Safari"], holds: [0: never], mode: .act)
        rig.harness.transcriber.restartHold.withLock { $0 = restart }
        rig.listener.hear(0)
        #expect(await eventually { rig.script.order == [0] })
        rig.listener.hear(1)
        rig.harness.advance(seconds: 7)
        #expect(await eventually { rig.harness.transcriber.restarts == 1 })
        #expect(rig.script.order == [0])
        rig.harness.advance(seconds: 9)
        #expect(await eventually { rig.script.order == [0, 1] })
    }

    @Test("With the talk key too: given up after its audio and six seconds, said, and the next words are heard")
    func hungTalkKey() async throws {
        let never = Latch()
        defer { never.signal() }
        let transcriber = FakeTranscriber(script: { samples in
            guard samples.count > 1 else { return "scorri giù" }
            await never.wait()
            return "tardi"
        })
        let listener = FakeListener()
        let harness = Harness(mode: .act, transcriber: transcriber, continuousListener: listener)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        try await harness.session.setContinuousListening(true)
        await harness.speak()
        #expect(await eventually { transcriber.transcribeCalls > 0 && harness.session.shared.withLock { $0.pending != nil } })
        harness.advance(seconds: 5)
        await harness.session.listenerCalls.enqueue {}.value
        #expect(transcriber.restarts == 0 && harness.session.state == .thinking)
        harness.advance(seconds: 3)
        #expect(await eventually { transcriber.restarts == 1 && harness.session.state == .idle })
        #expect(harness.events.failures == [Messages.recogniserFailing])
        listener.hear(0)
        #expect(await harness.events.waitForTurns(1))
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)] && harness.events.heard == ["scorri giù"])
    }
}
