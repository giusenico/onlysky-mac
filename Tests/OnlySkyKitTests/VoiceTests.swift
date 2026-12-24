// Push-to-talk: voice preparation, listening, and nothing acting before the key is released.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Voice input")
struct VoiceTests {
    @Test("Push-to-talk before prepare() finished: no capture, no transcription, 'voce in preparazione' reported")
    func talkBeforePrepared() async throws {
        let gate = Latch()
        let transcriber = FakeTranscriber(preparation: .held(gate))
        let harness = Harness(mode: .act, transcriber: transcriber)
        try harness.session.start()
        #expect(await eventually { transcriber.prepareCalls == 1 })
        #expect(harness.session.voiceStatus == .preparing)

        harness.input.send(.talkDown)
        #expect(await harness.events.waitUntil { $0.filter { $0 == .voice(.preparing) }.count >= 2 })
        harness.input.send(.talkUp)
        try await Task.sleep(for: .milliseconds(50))

        #expect(harness.audio.startCount == 0)
        #expect(transcriber.transcribeCalls == 0)
        #expect(harness.session.state == .idle)
        #expect(harness.journal.records.isEmpty)
        let line = SessionEventText.line(for: .voice(.preparing), mode: .act)
        #expect(line.lowercased().contains("voce in preparazione"))

        gate.signal()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        // The status flips before the event log's consumer records the event: wait for it (bounded).
        #expect(await harness.events.waitUntil { $0.contains(.voice(.ready)) })
        harness.input.send(.talkDown)
        #expect(await eventually { harness.audio.startCount == 1 })
    }

    @Test("prepare() failure: voice unavailable with a message, handle(utterance:) keeps working")
    func prepareFailure() async throws {
        let transcriber = FakeTranscriber(preparation: .fails(FakeError(message: "download non riuscito")))
        let harness = Harness(mode: .act, transcriber: transcriber)
        try harness.session.start()

        #expect(await eventually {
            if case .unavailable(let message) = harness.session.voiceStatus { return message.contains("download non riuscito") }
            return false
        })
        harness.input.send(.talkDown)
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.audio.startCount == 0)

        await harness.run("scorri giù")
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
    }

    @Test("No action starts before talkUp; after it the final transcript is handled")
    func nothingBeforeTalkUp() async throws {
        let transcriber = FakeTranscriber(text: "scorri giù")
        let harness = Harness(mode: .act, transcriber: transcriber)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })

        harness.input.send(.talkDown)
        #expect(await eventually { harness.audio.startCount == 1 })
        #expect(await eventually { harness.session.state == .listening })
        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        #expect(await harness.events.waitUntil { $0.contains(.partial("scorri giù")) })
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.journal.records.isEmpty)

        harness.input.send(.talkUp)
        #expect(await harness.events.waitForTurns(1))

        #expect(harness.audio.stopCount >= 1)
        #expect(harness.events.all.contains(.heard("scorri giù")))
        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(harness.journal.records.first?.marks["transcript"] != nil)
    }

    @Test("An empty transcript starts no turn")
    func emptyTranscript() async throws {
        let transcriber = FakeTranscriber(text: "")
        let harness = Harness(mode: .act, transcriber: transcriber)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })

        harness.input.send(.talkDown)
        #expect(await eventually { harness.audio.startCount == 1 })
        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        harness.input.send(.talkUp)

        #expect(await harness.events.waitUntil { events in events.contains { if case .skipped = $0 { return true } else { return false } } })
        #expect(await eventually { harness.session.state == .idle })
        #expect(harness.journal.records.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }
}
