import OnlySkyContract
import Testing
@testable import OnlySkySpeech

/// KokoroSpeaker against a fake Kokoro engine, a fake audio output and a fake system voice: no audio plays.
@Suite("KokoroSpeaker (fakes)")
struct KokoroSpeakerTests {
    private let italian = "Ho aperto Safari e ho creato una nuova scheda per te."
    private let english = "I opened Safari and created a new tab for you."

    @Test("Italian text goes to the system voice; Kokoro is not used")
    func italianUsesSystemVoice() async {
        let engine = FakeKokoroEngine()
        let player = FakePlayer(autoComplete: true)
        let system = FakeSpeaker()
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: system)

        await speaker.speak(italian)

        #expect(system.texts == [italian])
        #expect(engine.texts.isEmpty)
        #expect(player.scheduled.isEmpty)
    }

    @Test("English text is synthesized by Kokoro and every chunk is played")
    func englishUsesKokoro() async {
        let engine = FakeKokoroEngine(chunks: [[0.1, 0.2], [0.3]])
        let player = FakePlayer(autoComplete: true)
        let system = FakeSpeaker()
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: system)

        await speaker.speak(english)

        #expect(engine.texts == [english])
        #expect(player.scheduled == [[0.1, 0.2], [0.3]])
        #expect(system.texts.isEmpty)
    }

    @Test("With OnlySky in English, a one-word reply is spoken in English")
    func shortEnglish() async {
        let engine = FakeKokoroEngine()
        let system = FakeSpeaker()
        let speaker = KokoroSpeaker(engine: engine, player: FakePlayer(autoComplete: true), fallback: system)
        await AppLanguage.$forced.withValue(.english) { await speaker.speak("Done.") }
        #expect(engine.texts == ["Done."])
        await AppLanguage.$forced.withValue(.italian) { await speaker.speak("Fatto.") }
        #expect(system.texts == ["Fatto."])
    }

    @Test("before prepare(), English text uses the system voice instead of loading models")
    func unpreparedUsesSystemVoice() async throws {
        let engine = FakeKokoroEngine(prepared: false)
        let player = FakePlayer(autoComplete: true)
        let system = FakeSpeaker()
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: system)

        #expect(!speaker.isPrepared)
        await speaker.speak(english)
        #expect(system.texts == [english])
        #expect(engine.texts.isEmpty)

        try await speaker.prepare()
        #expect(speaker.isPrepared)
        await speaker.speak(english)
        #expect(engine.texts == [english])
    }

    @Test("if Kokoro fails before producing audio, the system voice says the text")
    func kokoroFailureFallsBack() async {
        let engine = FakeKokoroEngine(fails: true)
        let player = FakePlayer(autoComplete: true)
        let system = FakeSpeaker()
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: system)

        await speaker.speak(english)

        #expect(system.texts == [english])
        #expect(player.scheduled.isEmpty)
    }

    @Test("stop() interrupts Kokoro playback and speak returns")
    func stopInterruptsKokoro() async {
        let engine = FakeKokoroEngine(chunks: [[0.1], [0.2], [0.3]])
        let player = FakePlayer(autoComplete: false)  // buffers "play" until stopped
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: FakeSpeaker())

        let speaking = Task { await speaker.speak(english) }
        #expect(await eventually { player.scheduled.count == 3 })
        #expect(!(await finishes(speaking, within: .milliseconds(100))))  // still playing

        speaker.stop()
        #expect(await finishes(speaking))
        #expect(player.stopCount >= 1)
    }

    @Test("stop() interrupts the system voice and speak returns")
    func stopInterruptsSystemVoice() async {
        let system = FakeSpeaker(blocksUntilStopped: true)
        let speaker = KokoroSpeaker(engine: FakeKokoroEngine(), player: FakePlayer(autoComplete: true), fallback: system)

        let speaking = Task { await speaker.speak(italian) }
        #expect(await eventually { system.isSpeaking })

        speaker.stop()
        #expect(await finishes(speaking))
        #expect(system.stopCount >= 1)
    }

    @Test("stop() while idle is harmless and empty text says nothing")
    func stopWhileIdle() async {
        let system = FakeSpeaker(blocksUntilStopped: true)
        let speaker = KokoroSpeaker(engine: FakeKokoroEngine(), player: FakePlayer(autoComplete: true), fallback: system)
        speaker.stop()  // idle: harmless
        await speaker.speak("")  // empty: nothing to say
        #expect(system.texts.isEmpty)
    }

    @Test("a new speak interrupts the one in progress, which returns before the new one starts")
    func newSpeakInterruptsPrevious() async {
        let engine = FakeKokoroEngine(chunks: [[0.1], [0.2]])
        let player = FakePlayer(autoComplete: false)
        let system = FakeSpeaker()
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: system)

        let first = Task { await speaker.speak(english) }
        #expect(await eventually { player.scheduled.count == 2 })

        let second = Task { await speaker.speak(italian) }
        #expect(await finishes(first))
        #expect(await finishes(second))
        #expect(player.stopCount >= 1)
        #expect(system.texts == [italian])
    }

    @Test("if playback callbacks never arrive, speak returns after the audio's duration plus a margin")
    func playbackWaitIsBounded() async {
        // 1.5 s of audio at 24 kHz whose "played" callbacks never come (e.g. the output device changed).
        let engine = FakeKokoroEngine(chunks: [[Float](repeating: 0, count: 24_000), [Float](repeating: 0, count: 12_000)])
        let player = FakePlayer(autoComplete: false)
        let system = FakeSpeaker()
        let sleeper = ManualSleeper()
        let speaker = KokoroSpeaker(engine: engine, player: player, fallback: system, sleep: { try await sleeper.sleep($0) })

        let speaking = Task { await speaker.speak(english) }
        #expect(await eventually { !sleeper.requested.isEmpty })
        #expect(sleeper.requested == [.milliseconds(1_500) + KokoroSpeaker.playbackMargin])
        #expect(!(await finishes(speaking, within: .milliseconds(100))))

        sleeper.gate.open()  // the deadline passes
        #expect(await finishes(speaking))
        #expect(player.stopCount >= 1)  // pending buffers flushed
        #expect(system.texts.isEmpty)  // audio was produced, so no fallback
    }

    @Test("a deadline that passes after normal playback stops nothing")
    func lateDeadlineIsHarmless() async {
        let player = FakePlayer(autoComplete: true)
        let sleeper = ManualSleeper()
        let speaker = KokoroSpeaker(engine: FakeKokoroEngine(), player: player, fallback: FakeSpeaker(), sleep: { try await sleeper.sleep($0) })

        await speaker.speak(english)
        sleeper.gate.open()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(player.stopCount == 0)
    }

    @Test("SpeakerFactory.makeDefault returns a Kokoro speaker that has loaded nothing")
    func factoryDefault() {
        let speaker = SpeakerFactory.makeDefault()
        let kokoro = speaker as? KokoroSpeaker
        #expect(kokoro != nil)
        #expect(kokoro?.isPrepared == false)
    }
}
