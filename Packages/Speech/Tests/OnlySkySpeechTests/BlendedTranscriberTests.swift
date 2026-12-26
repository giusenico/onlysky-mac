import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

/// 1 s of audio: long enough for both engines.
private let audio = [Float](repeating: 0.1, count: 16_000)

func checked(_ text: String, sure confidence: Double? = nil) -> CheckedTranscript {
    CheckedTranscript(
        transcript: Transcript(text: text, language: nil, isFinal: true), originalText: text, scriptMismatch: false,
        confidence: confidence)
}

extension BlendedTranscriber {
    /// Italian alone, with one list of names: how the class is born, and all that this file is about.
    convenience init(
        parakeet: any Engine, apple: any Engine, knownNames: @escaping @Sendable () -> [String],
        sleep: @escaping Sleeper = { try await Task.sleep(for: $0) }
    ) {
        self.init(parakeet: parakeet, apple: [.italian: apple], knownNames: { _ in knownNames() }, sleep: sleep)
    }
}

@Suite("BlendedTranscriber: which text is kept")
struct BlendedChoiceTests {
    private let names = ["Firefox", "Visual Studio Code", "Spotify", "WhatsApp", "Perplexity", "Caffè", "VLC", "Mail", "Note"]

    private func choose(parakeet: String, apple: String) -> String {
        BlendedTranscriber.choose(parakeet: checked(parakeet), apple: checked(apple), knownNames: names).transcript.text
    }

    // Pairs of the kind the two of them give.
    @Test("Apple's text by default", arguments: [
        ("No, you did pour a map.", "No, chiudi pure la mappa su Safari."),
        ("Scoring you.", "Scorri giù"),
        ("Our sorrow.", "Alzalo"),
        ("Meno notifishe.", "Meno notifiche"),
        ("Va benne, lanchia Spotify.", "Va bene, lancia Spotify"),
        ("Aprile.", "Apri iCloud"),
    ])
    func appleByDefault(parakeet: String, apple: String) {
        #expect(choose(parakeet: parakeet, apple: apple) == apple)
    }

    @Test("Parakeet's text when only it holds a known name", arguments: [
        ("Mi mostri il sito con Firefox.", "Mi mostri il sito con Fire Fog"),
        ("Metti il disco di prima su Spotify.", "Metti il disco di prima su Spot if I."),
        ("Apri Visual Studio Code.", "Apri Visual Studio Cod"),
        ("Apri caffe.", "Apri café"),  // case and accents aside
        ("apri FIREFOX", "apri file"),
        ("Apri WhatsApp e Firefox.", "Apri WhatsApp e fai"),  // Apple's names are all there, and one more
    ])
    func parakeetForItsName(parakeet: String, apple: String) {
        #expect(choose(parakeet: parakeet, apple: apple) == parakeet)
    }

    @Test("a name counts only as whole words, with 4 letters or more, and not when each text has its own", arguments: [
        ("Apri Firefoxes.", "Apri le volpi"),
        ("Visual Studio.", "Visual studi"),  // not the whole name
        ("Apri VLC.", "Apri vi elle ci"),  // 3 letters
        ("Apri le note.", "Apri Spotify"),
        ("Apri Firefox", "Apri firefox"),
    ])
    func notAKnownName(parakeet: String, apple: String) {
        #expect(choose(parakeet: parakeet, apple: apple) == apple)
    }

    @Test("Apple heard nothing: Parakeet's text, for the noise rules downstream to judge as they do today")
    func appleEmpty() {
        #expect(choose(parakeet: "Yeah.", apple: "") == "Yeah.")
        #expect(choose(parakeet: "", apple: "you") == "you")
        #expect(choose(parakeet: "", apple: "") == "")
    }

    @Test("Parakeet's question mark is added to Apple's text when that ends with no terminal punctuation", arguments: [
        ("Che cosa vedi sullo schermo?", "Che cosa vedi sullo schermo", "Che cosa vedi sullo schermo?"),
        ("Come va?", "Come va,", "Come va?"),
        ("Come va? ", "Come va", "Come va?"),
        ("Allegati quanti sono?", "Allegati quanti sono.", "Allegati quanti sono."),
        ("Che ora è?", "Che ora è?", "Che ora è?"),
        ("Come va? Bene.", "Come va bene", "Come va bene"),
        ("Avvialo.", "Avvialo", "Avvialo"),
    ])
    func questionMark(parakeet: String, apple: String, expected: String) {
        #expect(choose(parakeet: parakeet, apple: apple) == expected)
    }

    @Test("the original text stays as Apple wrote it; Parakeet's script check is kept when its text is")
    func originals() {
        let asked = BlendedTranscriber.choose(parakeet: checked("Come va?"), apple: checked("Come va"), knownNames: [])
        #expect(asked.originalText == "Come va")

        let cyrillic = ScriptGuard.check(
            Transcript(text: "Апри Файфокс.", language: nil, isFinal: true), expectedLanguages: ["it", "en"])
        #expect(BlendedTranscriber.choose(parakeet: cyrillic, apple: checked(""), knownNames: []) == cyrillic)
        #expect(BlendedTranscriber.choose(parakeet: cyrillic, apple: checked("Apri file"), knownNames: []).scriptMismatch == false)
    }
}

@Suite("BlendedTranscriber: two engines at once")
struct BlendedTranscriberTests {
    private func blend(
        _ parakeet: ScriptedTranscriber, _ apple: ScriptedTranscriber, names: [String] = [], sleeper: ManualSleeper = ManualSleeper()
    ) -> BlendedTranscriber {
        BlendedTranscriber(
            parakeet: parakeet, apple: apple, knownNames: { names }, sleep: { try await sleeper.sleep($0) })
    }

    // MARK: Preparation

    @Test("prepare() prepares both; isPrepared follows Parakeet")
    func prepares() async throws {
        let parakeet = ScriptedTranscriber("p", prepared: false), apple = ScriptedTranscriber("a", prepared: false)
        let transcriber = blend(parakeet, apple)
        #expect(!transcriber.isPrepared)
        try await transcriber.prepare()
        #expect(transcriber.isPrepared)
        #expect(await eventually { apple.isPrepared })
        #expect(transcriber.expectedLanguages == parakeet.expectedLanguages)
    }

    @Test("Apple failing to prepare is not a failure: Parakeet works alone, with no deadline")
    func appleNotPrepared() async throws {
        let parakeet = ScriptedTranscriber("Apri Safari.", prepared: false)
        let apple = ScriptedTranscriber("a", prepared: false, prepareFailure: LoadFailure())
        let sleeper = ManualSleeper()
        let transcriber = blend(parakeet, apple, sleeper: sleeper)
        try await transcriber.prepare()
        #expect(await eventually { apple.prepareCount == 1 })

        #expect(try await transcriber.transcribe(samples: audio).text == "Apri Safari.")
        #expect(try await transcriber.transcribePartialChecked(samples: audio).transcript.text == "Apri Safari.")
        #expect((parakeet.finals, parakeet.partials) == (1, 1))
        #expect(apple.finals + apple.partials == 0)
        #expect(sleeper.requested.isEmpty)
    }

    @Test("Apple hanging in prepare() does not hold prepare() back")
    func appleHangsPreparing() async throws {
        let apple = ScriptedTranscriber("a", prepared: false, prepareHangs: true)
        let transcriber = blend(ScriptedTranscriber("p", prepared: false), apple)
        try await transcriber.prepare()
        #expect(transcriber.isPrepared)
        #expect(try await transcriber.transcribe(samples: audio).text == "p")
        apple.release()
    }

    @Test("Parakeet failing to prepare is the failure, whatever Apple does; transcribing then throws notPrepared")
    func parakeetNotPrepared() async throws {
        let transcriber = blend(
            ScriptedTranscriber("p", prepared: false, prepareFailure: LoadFailure()), ScriptedTranscriber("a"))
        await #expect(throws: LoadFailure.self) { try await transcriber.prepare() }
        #expect(!transcriber.isPrepared)
        await #expect(throws: SpeechModelError.notPrepared) { try await transcriber.transcribe(samples: audio) }
    }

    // MARK: Both answer

    @Test("both engines run at the same time, in the lane asked for, and the choice uses both texts")
    func bothRun() async throws {
        let parakeet = ScriptedTranscriber("Apri Firefox?", held: true), apple = ScriptedTranscriber("Apri P Fox", held: true)
        let transcriber = blend(parakeet, apple, names: ["Firefox"])

        let final = Task { try await transcriber.transcribeChecked(samples: audio) }
        #expect(await eventually { parakeet.finals == 1 && apple.finals == 1 })  // neither waits for the other
        parakeet.release()
        apple.release()
        #expect(try await final.value.transcript.text == "Apri Firefox?")

        _ = try await transcriber.transcribePartialChecked(samples: audio)
        #expect((parakeet.finals, parakeet.partials) == (1, 1))
        #expect((apple.finals, apple.partials) == (1, 1))
    }

    @Test("input shorter than 0.3 s is Parakeet's business alone: an empty transcript")
    func shortInput() async throws {
        let apple = ScriptedTranscriber("you")
        let transcriber = BlendedTranscriber(
            parakeet: ParakeetTranscriber(engine: FakeRecognitionEngine()), apple: apple, knownNames: { [] }, sleep: { _ in })
        #expect(try await transcriber.transcribe(samples: [0.1]) == Transcript(text: "", language: nil, isFinal: true))
        #expect(apple.finals == 0)
    }

    // MARK: Deadlines

    @Test("Apple answered: Parakeet gets 60 ms more, then Apple alone and Parakeet's decode is cancelled")
    func parakeetLate() async throws {
        let parakeet = ScriptedTranscriber("p", held: true), apple = ScriptedTranscriber("Avvialo"), sleeper = ManualSleeper()
        let transcriber = blend(parakeet, apple, sleeper: sleeper)

        let ended = Mutex(false)
        let final = Task {
            defer { ended.withLock { $0 = true } }
            return try await transcriber.transcribe(samples: audio)
        }
        #expect(await eventually { sleeper.requested == [.milliseconds(60)] })
        #expect(!ended.withLock { $0 })  // still waiting for Parakeet
        sleeper.gate.open()
        #expect(try await final.value.text == "Avvialo")
        #expect(await eventually { parakeet.cancelled == 1 })
    }

    @Test("Parakeet answered: Apple gets 150 ms more, then Parakeet alone and Apple's decode is cancelled")
    func appleLate() async throws {
        let parakeet = ScriptedTranscriber("Avvialo."), apple = ScriptedTranscriber("a", held: true), sleeper = ManualSleeper()
        let transcriber = blend(parakeet, apple, sleeper: sleeper)

        let final = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { sleeper.requested == [.milliseconds(150)] })
        sleeper.gate.open()
        #expect(try await final.value.text == "Avvialo.")
        #expect(await eventually { apple.cancelled == 1 })
    }

    @Test("an answer within the deadline is used", arguments: [true, false])
    func withinDeadline(appleFirst: Bool) async throws {
        let parakeet = ScriptedTranscriber("Come va?", held: appleFirst), apple = ScriptedTranscriber("Come va", held: !appleFirst)
        let sleeper = ManualSleeper()
        let transcriber = blend(parakeet, apple, sleeper: sleeper)
        let final = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { sleeper.requested.count == 1 })
        parakeet.release()
        apple.release()
        #expect(try await final.value.text == "Come va?")
        #expect(parakeet.cancelled + apple.cancelled == 0)
        sleeper.gate.open()
    }

    @Test("an engine that hangs, deaf to its cancellation, costs one deadline: the next decodes do not wait for it",
        arguments: [true, false])
    func hangingEngine(appleHangs: Bool) async throws {
        let healthy = ScriptedTranscriber("Avvialo"), stuck = ScriptedTranscriber("late", held: true, ignoresCancellation: true)
        let sleeper = ManualSleeper()
        let transcriber = appleHangs ? blend(healthy, stuck, sleeper: sleeper) : blend(stuck, healthy, sleeper: sleeper)

        let first = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { sleeper.requested.count == 1 })
        sleeper.gate.open()
        #expect(try await first.value.text == "Avvialo")

        for _ in 0..<3 { #expect(try await transcriber.transcribe(samples: audio).text == "Avvialo") }
        #expect(sleeper.requested.count == 1)  // no further deadline was even started

        stuck.release()  // it comes back: from now on it is heard again
        #expect(await eventually { transcriber.decodesLeftBehind == 0 })
        _ = try await transcriber.transcribe(samples: audio)
        #expect(stuck.finals >= 5)
    }

    // MARK: Failures

    @Test("one engine failing leaves the other, for as long as it needs", arguments: [true, false])
    func oneFails(appleFails: Bool) async throws {
        let failing = ScriptedTranscriber("x", failure: LoadFailure()), other = ScriptedTranscriber("Avvialo", held: true)
        let sleeper = ManualSleeper()
        sleeper.gate.open()  // any deadline would expire at once
        let transcriber = appleFails ? blend(other, failing, sleeper: sleeper) : blend(failing, other, sleeper: sleeper)
        let final = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { failing.finals == 1 && other.finals == 1 })
        try? await Task.sleep(for: .milliseconds(10))
        other.release()
        #expect(try await final.value.text == "Avvialo")
        #expect(sleeper.requested.isEmpty)
    }

    @Test("both failing: Parakeet's error, as today")
    func bothFail() async throws {
        let transcriber = blend(
            ScriptedTranscriber("p", failure: LoadFailure()), ScriptedTranscriber("a", failure: SpeechModelError.notPrepared))
        await #expect(throws: LoadFailure.self) { try await transcriber.transcribe(samples: audio) }
    }

    @Test("Parakeet failing while Apple is stuck throws at once instead of waiting for it")
    func failureWithAStuckEngine() async throws {
        let parakeet = ScriptedTranscriber("Avvialo"), apple = ScriptedTranscriber("a", held: true, ignoresCancellation: true)
        let sleeper = ManualSleeper()
        sleeper.gate.open()
        let transcriber = blend(parakeet, apple, sleeper: sleeper)
        _ = try await transcriber.transcribe(samples: audio)
        parakeet.fail(with: LoadFailure())
        await #expect(throws: LoadFailure.self) { try await transcriber.transcribe(samples: audio) }
        apple.release()
    }

    // MARK: Cancellation and lanes

    @Test("cancelling the caller cancels both and returns at once, even if an engine is deaf to it")
    func callerCancelled() async throws {
        let parakeet = ScriptedTranscriber("p", held: true), apple = ScriptedTranscriber("a", held: true, ignoresCancellation: true)
        let transcriber = blend(parakeet, apple)
        let final = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { parakeet.finals == 1 && apple.finals == 1 })
        final.cancel()
        await #expect(throws: CancellationError.self) { try await final.value }
        #expect(await eventually { parakeet.cancelled == 1 && apple.cancelled == 1 })
        apple.release()
    }

    @Test("a decode merely cancelled does not silence its engine: the next one waits for it, one deadline at most")
    func cancelledIsNotLate() async throws {
        let parakeet = ScriptedTranscriber("Avvialo."), apple = ScriptedTranscriber("a", held: true, ignoresCancellation: true)
        let sleeper = ManualSleeper()
        let transcriber = blend(parakeet, apple, sleeper: sleeper)
        let partial = Task { try await transcriber.transcribePartialChecked(samples: audio) }
        #expect(await eventually { sleeper.requested.count == 1 })
        partial.cancel()
        await #expect(throws: CancellationError.self) { try await partial.value }
        #expect(transcriber.decodesLeftBehind == 1)

        let final = Task { try await transcriber.transcribe(samples: audio) }
        #expect(await eventually { sleeper.requested.count == 2 })  // waited for, although the partial is not back
        sleeper.gate.open()
        #expect(try await final.value.text == "Avvialo.")
        #expect(try await transcriber.transcribe(samples: audio).text == "Avvialo.")
        #expect(sleeper.requested.count == 2)  // now it is known to be late
        apple.release()
        #expect(await eventually { transcriber.decodesLeftBehind == 0 })
    }

    @Test("a final goes before the partials in both engines and cancels the partial running")
    func finalBeforePartials() async throws {
        let parakeetGate = Gate(), appleGate = Gate()
        let parakeetEngine = FakeRecognitionEngine(text: "apri safari", gate: parakeetGate)
        let appleEngine = FakeAppleSpeechEngine(text: "Apri Safari")
        let parakeet = ParakeetTranscriber(engine: parakeetEngine), apple = AppleTranscriber(engine: appleEngine)
        try await parakeet.prepare()
        try await apple.prepare()
        appleEngine.reset(gate: appleGate)
        let transcriber = BlendedTranscriber(parakeet: parakeet, apple: apple, knownNames: { [] })
        func seconds(_ seconds: Double) -> [Float] { [Float](repeating: 0.1, count: Int(seconds * 16_000)) }

        let running = Task { try await transcriber.transcribePartialChecked(samples: seconds(1.0)) }
        #expect(await eventually { parakeetEngine.calls.count == 1 && appleEngine.calls.count == 1 })
        let waiting = Task { try await transcriber.transcribePartialChecked(samples: seconds(1.1)) }
        try? await Task.sleep(for: .milliseconds(10))
        let final = Task { try await transcriber.transcribe(samples: seconds(1.2)) }
        try? await Task.sleep(for: .milliseconds(10))
        parakeetGate.open()
        appleGate.open()

        await #expect(throws: CancellationError.self) { try await running.value }
        #expect(try await final.value.text == "Apri Safari")
        #expect(try await waiting.value.transcript.text == "Apri Safari")
        #expect(parakeetEngine.calls.map(\.count) == [16_000, 19_200, 17_600])
        #expect(appleEngine.calls.map(\.samples.count) == [16_000, 19_200, 17_600])
    }

    // MARK: A partial in place of a final

    @Test("a partial stands for the final when both engines gave it, or when there is only one")
    func partialMatchesFinal() async throws {
        let both = blend(ScriptedTranscriber("Come va?"), ScriptedTranscriber("Come va"))
        let partial = try await both.transcribePartial(samples: audio)
        #expect(partial.matchesFinal)
        #expect(partial.checked == (try await both.transcribeChecked(samples: audio)))

        let alone = blend(ScriptedTranscriber("Avvialo."), ScriptedTranscriber("a", prepared: false))
        #expect(try await alone.transcribePartial(samples: audio) == PartialTranscript(checked: checked("Avvialo.")))
    }

    @Test("a partial one engine gave because the other was late, stuck or failed does not: the final may hear both",
        arguments: [true, false])
    func partialOfOneEngine(appleIsMissing: Bool) async throws {
        let sleeper = ManualSleeper()
        sleeper.gate.open()
        let stuck = ScriptedTranscriber("late", held: true, ignoresCancellation: true)
        let failing = ScriptedTranscriber("x", failure: LoadFailure())
        for missing in [stuck, failing] {
            let heard = ScriptedTranscriber("Avvialo")
            let transcriber = appleIsMissing ? blend(heard, missing, sleeper: sleeper) : blend(missing, heard, sleeper: sleeper)
            for _ in 0..<2 {  // the second time the stuck engine is not even waited for
                let partial = try await transcriber.transcribePartial(samples: audio)
                #expect(partial == PartialTranscript(
                    checked: checked("Avvialo"), doubt: "late or failed: " + (appleIsMissing ? "apple it" : "parakeet")))
            }
        }
        stuck.release()
    }

    @Test("the listener and push-to-talk see the same protocols as with Parakeet")
    func protocols() {
        let transcriber: any SpeechTranscribing = blend(ScriptedTranscriber("p"), ScriptedTranscriber("a"))
        #expect(transcriber is any PartialTranscribing)
        #expect(transcriber is any ScriptCheckedTranscribing)
        #expect(transcriber is any SpeechPreparing)
    }
}

/// A whole transcriber under the test's control. `held`: every decode waits for `release()` (or for its own
/// cancellation, unless `ignoresCancellation`), then answers with `text` or throws.
final class ScriptedTranscriber: PartialTranscribing, SpeechPreparing, SpeechRestarting, Sendable {
    private struct State {
        var answer: CheckedTranscript
        var prepared: Bool
        var held: Bool
        var failure: (any Error)?
        var waiting: [OneShotSignal] = []
        var prepareCount = 0
        var finals = 0
        var partials = 0
        var cancelled = 0
    }

    let expectedLanguages = ["it", "en"]
    private let state: Mutex<State>
    private let ignoresCancellation: Bool
    private let prepareFailure: (any Error)?
    private let prepareHangs: Bool

    init(
        _ text: String, sure confidence: Double? = nil, held: Bool = false, ignoresCancellation: Bool = false, failure: (any Error)? = nil,
        prepared: Bool = true, prepareFailure: (any Error)? = nil, prepareHangs: Bool = false
    ) {
        self.ignoresCancellation = ignoresCancellation
        self.prepareFailure = prepareFailure
        self.prepareHangs = prepareHangs
        state = Mutex(State(answer: checked(text, sure: confidence), prepared: prepared, held: held, failure: failure))
    }

    var isPrepared: Bool { state.withLock { $0.prepared } }
    var prepareCount: Int { state.withLock { $0.prepareCount } }
    var finals: Int { state.withLock { $0.finals } }
    var partials: Int { state.withLock { $0.partials } }
    /// Decodes whose task was cancelled, whether or not they listened.
    var cancelled: Int { state.withLock { $0.cancelled } }

    func fail(with error: any Error) { state.withLock { $0.failure = error } }
    func hear(_ text: String, sure confidence: Double) { state.withLock { $0.answer = checked(text, sure: confidence) } }

    /// Lets every decode waiting go on, and the later ones through.
    func release() {
        let waiting = state.withLock { state -> [OneShotSignal] in
            state.held = false
            defer { state.waiting = [] }
            return state.waiting
        }
        for signal in waiting { signal.fire() }
    }

    func prepare() async throws {
        state.withLock { $0.prepareCount += 1 }
        if prepareHangs {
            let signal = OneShotSignal()
            state.withLock { $0.waiting.append(signal) }
            await signal.wait()
        }
        if let prepareFailure { throw prepareFailure }
        state.withLock { $0.prepared = true }
    }

    func restart() async throws {}

    func transcribe(samples: [Float]) async throws -> Transcript { try await transcribeChecked(samples: samples).transcript }

    func transcribeChecked(samples: [Float]) async throws -> CheckedTranscript {
        state.withLock { $0.finals += 1 }
        return try await answer()
    }

    func transcribePartialChecked(samples: [Float]) async throws -> CheckedTranscript {
        state.withLock { $0.partials += 1 }
        return try await answer()
    }

    private func answer() async throws -> CheckedTranscript {
        guard isPrepared else { throw SpeechModelError.notPrepared }
        let signal = OneShotSignal()
        let held = state.withLock { state -> Bool in
            if state.held { state.waiting.append(signal) }
            return state.held
        }
        await withTaskCancellationHandler {
            if held { await signal.wait() }
        } onCancel: {
            state.withLock { $0.cancelled += 1 }
            if !ignoresCancellation { signal.fire() }
        }
        if !ignoresCancellation { try Task.checkCancellation() }
        if let failure = state.withLock({ $0.failure }) { throw failure }
        return state.withLock { $0.answer }
    }
}
