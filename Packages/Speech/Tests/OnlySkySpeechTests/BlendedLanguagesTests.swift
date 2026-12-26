import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

/// 1 s of one voice: `voice` tells two sentences apart, as the noise of a microphone does.
private func audio(_ seconds: Double = 1, voice: Float = 0.1) -> [Float] {
    [Float](repeating: voice, count: Int(seconds * 16_000))
}

/// What the three engines heard of one sentence, and how sure each was.
private struct Heard: Sendable, CustomTestStringConvertible {
    var parakeet: (String, Double)
    var italian: (String, Double)
    var english: (String, Double)
    var kept: String

    init(_ parakeet: (String, Double), _ italian: (String, Double), _ english: (String, Double), kept: String) {
        (self.parakeet, self.italian, self.english, self.kept) = (parakeet, italian, english, kept)
    }

    var testDescription: String { kept }

    var hearing: Hearing {
        Hearing(
            parakeet: checked(parakeet.0, sure: parakeet.1),
            apple: [.italian: checked(italian.0, sure: italian.1), .english: checked(english.0, sure: english.1)])
    }
}

// The texts and numbers in this file are what the engines gave on synthetic voices.

@Suite("English: which text is kept")
struct EnglishChoiceTests {
    private func choose(_ parakeet: (String, Double), _ apple: (String, Double), names: [String] = []) -> String {
        Hearing(parakeet: checked(parakeet.0, sure: parakeet.1), apple: [.english: checked(apple.0, sure: apple.1)])
            .text(in: .english, knownNames: names)?.transcript.text ?? ""
    }

    @Test("The engine that is surer of what it wrote")
    func surer() {
        #expect(choose(("Undo.", 0.77), ("And do.", 0.55)) == "Undo.")
        #expect(choose(("Open a new window in Firefox.", 0.95), ("Open the new window and Firebox.", 0.80)) == "Open a new window in Firefox.")
        #expect(choose(("Said that.", 0.75), ("Send it.", 0.96)) == "Send it.")
        #expect(choose(("Previously.", 0.80), ("Previous.", 0.88)) == "Previous.")
    }

    @Test("A known name only one of the two wrote comes first, whichever it is")
    func names() {
        #expect(choose(("Go to Gmail.", 0.63), ("Go to the mail.", 0.75), names: ["Gmail"]) == "Go to Gmail.")
        #expect(choose(("Open spot if I.", 0.80), ("Open Spotify.", 0.70), names: ["Spotify"]) == "Open Spotify.")
        #expect(choose(("Open Slack.", 0.60), ("Open Spotify.", 0.70), names: ["Spotify", "Slack"]) == "Open Spotify.")
    }

    @Test("An empty text never wins; Parakeet's where neither says how sure it is")
    func empty() {
        #expect(choose(("", 0.1), ("Mute.", 0.05)) == "Mute.")
        #expect(choose(("Paste.", 0.05), ("", 0.9)) == "Paste.")
        let silent = Hearing(parakeet: checked("Go back."), apple: [.english: checked("Good back.")])
        #expect(silent.text(in: .english, knownNames: [])?.transcript.text == "Go back.")
    }

    @Test("The question mark one engine heard is added to the other's text when that has no ending")
    func question() {
        #expect(choose(("What's this?", 0.70), ("What's this", 0.90)) == "What's this?")
        #expect(choose(("What's this?", 0.70), ("What's this.", 0.90)) == "What's this.")
    }
}

@Suite("Both languages: which one was spoken")
struct SpokenLanguageTests {
    private static let english = [
        Heard(("Close the window.", 0.97), ("Close the window", 0.92), ("Close the window.", 0.96), kept: "Close the window."),
        Heard(("Go back.", 0.89), ("Good back", 0.58), ("Go back.", 0.96), kept: "Go back."),
        Heard(("Undo.", 0.77), ("On", 0.30), ("And do.", 0.55), kept: "Undo."),
        Heard(("Select all.", 0.87), ("", 0), ("So we're cool.", 0.43), kept: "Select all."),
        Heard(("Lock the screen.", 0.96), ("Lockless green", 0.77), ("Lockless green.", 0.78), kept: "Lock the screen."),
        Heard(("Click the blue button.", 0.96), ("Click a Blue Botton", 0.61), ("Click the blue button.", 0.83), kept: "Click the blue button."),
        Heard(
            ("When the download is finished move the file into the documents folder.", 0.99),
            ("When the download is finished move the file into the documents folder.", 0.93),
            ("When the download is finished, move the file into the documents folder.", 0.86),
            kept: "When the download is finished move the file into the documents folder."),
    ]
    private static let italian = [
        Heard(("April T.", 0.36), ("Apri WhatsApp", 0.91), ("Happy WhatsApp.", 0.59), kept: "Apri WhatsApp"),
        Heard(("Scourys on.", 0.48), ("Scorri su", 0.72), ("Scory soon.", 0.39), kept: "Scorri su"),
        Heard(("You should pause all.", 0.44), ("Il secondo", 0.88), ("Beautiful.", 0.62), kept: "Il secondo"),
        Heard(("MVP.", 0.49), ("Invia", 0.86), ("Give me, yeah.", 0.36), kept: "Invia"),
        Heard(("Envía.", 0.75), ("Invia", 0.98), ("India.", 0.86), kept: "Invia"),
        Heard(("Stay near Wi-Fi.", 0.73), ("Spegni il VP", 0.74), ("Stay in with me.", 0.68), kept: "Spegni il VP"),
        Heard(
            ("Trova il treno più economico per Bologna.", 0.95), ("Trova il treno più economico per Bologna", 0.95),
            ("Throw by your train, will be economic.", 0.16), kept: "Trova il treno più economico per Bologna"),
    ]

    private func choose(_ heard: Hearing, first: AppLanguage) -> LanguageChoice {
        heard.choice(among: first == .italian ? [.italian, .english] : [.english, .italian], knownNames: { _ in [] })
    }

    @Test("English is heard as English, whichever language comes first", arguments: english, AppLanguage.allCases)
    private func englishSentences(heard: Heard, first: AppLanguage) {
        let choice = choose(heard.hearing, first: first)
        #expect(choice.language == .english)
        #expect(choice.checked?.transcript.text == heard.kept)
        #expect(choice.checked?.transcript.language == "en")
    }

    @Test("Italian is heard as Italian, whichever language comes first", arguments: italian, AppLanguage.allCases)
    private func italianSentences(heard: Heard, first: AppLanguage) {
        let choice = choose(heard.hearing, first: first)
        #expect(choice.language == .italian)
        #expect(choice.checked?.transcript.text == heard.kept)
        #expect(choice.checked?.transcript.language == "it")
    }

    @Test("Nothing tells the languages apart: the one that comes first")
    func tie() {
        let same = Heard(("Safari", 0.8), ("Safari", 0.8), ("Safari", 0.8), kept: "Safari").hearing
        #expect(choose(same, first: .italian).language == .italian)
        #expect(choose(same, first: .english).language == .english)
    }

    @Test("Without Apple's English recogniser Parakeet speaks for English")
    func noEnglishRecogniser() {
        for heard in Self.english.prefix(5) {
            var hearing = heard.hearing
            hearing.apple[.english] = nil
            #expect(choose(hearing, first: .italian).checked?.transcript.text == heard.parakeet.0)
        }
        for heard in Self.italian where heard.kept != "Invia" {
            var hearing = heard.hearing
            hearing.apple[.english] = nil
            #expect(choose(hearing, first: .italian).checked?.transcript.text == heard.kept)
        }
    }

    @Test("Without Apple's Italian recogniser Parakeet speaks for Italian")
    func noItalianRecogniser() {
        let hearing = Hearing(
            parakeet: checked("Metti una playlist rilassante.", sure: 0.94), apple: [.english: checked("Make you an apply.", sure: 0.23)])
        #expect(choose(hearing, first: .english).checked?.transcript.text == "Metti una playlist rilassante.")
        #expect(choose(hearing, first: .english).language == .italian)
    }

    @Test("One engine alone is believed, and nothing heard is nothing")
    func alone() {
        let one = Hearing(parakeet: nil, apple: [.english: checked("Go back.", sure: 0.9)])
        #expect(choose(one, first: .italian).checked?.transcript.text == "Go back.")
        #expect(choose(Hearing(), first: .italian).checked == nil)
        let silence = Heard(("", 0.1), ("", 0), ("", 0), kept: "").hearing
        #expect(choose(silence, first: .italian).checked?.transcript.text == "")
    }
}

@Suite("BlendedTranscriber: the languages it listens for")
struct ListeningLanguagesTests {
    private func blend(
        _ parakeet: ScriptedTranscriber, italian: ScriptedTranscriber, english: ScriptedTranscriber,
        names: @escaping @Sendable (AppLanguage) -> [String] = { _ in [] }, sleeper: ManualSleeper = ManualSleeper()
    ) -> BlendedTranscriber {
        BlendedTranscriber(
            parakeet: parakeet, apple: [.italian: italian, .english: english], knownNames: names,
            sleep: { try await sleeper.sleep($0) })
    }

    @Test("Only the recognisers of the languages in force are prepared and asked")
    func onlyThoseInForce() async throws {
        let (parakeet, italian, english) = (
            ScriptedTranscriber("p", prepared: false), ScriptedTranscriber("it", prepared: false), ScriptedTranscriber("en", prepared: false))
        let transcriber = blend(parakeet, italian: italian, english: english)
        transcriber.listen(for: [.english])
        #expect(english.prepareCount == 0)  // choosing loads nothing: `prepare()` is still to come
        try await transcriber.prepare()
        #expect(await eventually { english.isPrepared })
        _ = try await transcriber.transcribe(samples: audio())
        #expect(english.finals == 1)
        #expect((italian.prepareCount, italian.finals) == (0, 0))
    }

    @Test("A language chosen later is prepared in the background, and heard from the next sentence")
    func chosenLater() async throws {
        let (italian, english) = (ScriptedTranscriber("Oppone", sure: 0.4), ScriptedTranscriber("Open it.", sure: 0.9, prepared: false))
        let transcriber = blend(ScriptedTranscriber("Open a.", sure: 0.6), italian: italian, english: english)
        try await transcriber.prepare()
        #expect(try await transcriber.transcribe(samples: audio()).text == "Oppone")

        transcriber.listen(for: [.english])
        #expect(await eventually { english.isPrepared })
        #expect(try await transcriber.transcribe(samples: audio()).text == "Open it.")
        #expect(italian.finals == 1)

        transcriber.listen(for: [.italian])
        #expect(try await transcriber.transcribe(samples: audio()).text == "Oppone")
        #expect(english.finals == 1)
        #expect(english.prepareCount == 1)
    }

    @Test("A sentence under way when the choice changes ends as it began")
    func changedWhileDecoding() async throws {
        let (italian, english) = (ScriptedTranscriber("Chiudi", held: true), ScriptedTranscriber("Cue the", sure: 0.9))
        let transcriber = blend(ScriptedTranscriber("Kudos.", sure: 0.5), italian: italian, english: english)
        let running = Task { try await transcriber.transcribe(samples: audio()) }
        #expect(await eventually { italian.finals == 1 })
        transcriber.listen(for: [.english])
        italian.release()
        #expect(try await running.value.text == "Chiudi")
        #expect(english.finals == 0)
    }

    @Test("A recogniser macOS has not installed is simply absent, and asked for again when its language is chosen again")
    func notInstalled() async throws {
        let engine = FakeAppleSpeechEngine(text: "Open it", installed: false)
        let english = AppleTranscriber(locale: AppLanguage.english.locale, engine: engine)
        let transcriber = BlendedTranscriber(
            parakeet: ScriptedTranscriber("Open a."), apple: [.english: english], knownNames: { _ in [] },
            sleep: { _ in Issue.record("nobody to wait for") })
        transcriber.listen(for: [.english])
        try await transcriber.prepare()
        let partial = try await transcriber.transcribePartial(samples: audio())
        #expect(partial == PartialTranscript(checked: checked("Open a.")))
        #expect(engine.calls.isEmpty)

        engine.setInstalled(true)
        transcriber.listen(for: [.english])
        #expect(await eventually { english.isPrepared })
        #expect(engine.calls.first?.locale == "en-US")
    }

    @Test("No language at all is no choice; the same one twice is one")
    func oddChoices() async throws {
        let (italian, english) = (ScriptedTranscriber("Chiudi"), ScriptedTranscriber("Cue the"))
        let transcriber = blend(ScriptedTranscriber("p"), italian: italian, english: english)
        transcriber.listen(for: [])
        #expect(try await transcriber.transcribe(samples: audio()).text == "Chiudi")
        transcriber.listen(for: [.italian, .italian])
        #expect(try await transcriber.transcribe(samples: audio()).text == "Chiudi")
        #expect((italian.finals, english.finals) == (2, 0))
    }

    @Test("With both, one sentence can be English and the next Italian")
    func fromOneSentenceToTheNext() async throws {
        let (parakeet, italian, english) = (
            ScriptedTranscriber("Go back.", sure: 0.89), ScriptedTranscriber("Good back", sure: 0.58), ScriptedTranscriber("Go back.", sure: 0.96))
        let transcriber = blend(parakeet, italian: italian, english: english)
        transcriber.listen(for: [.italian, .english])
        #expect(try await transcriber.transcribe(samples: audio()) == Transcript(text: "Go back.", language: "en", isFinal: true))
        parakeet.hear("Scourys on.", sure: 0.48)
        italian.hear("Scorri su", sure: 0.72)
        english.hear("Scory soon.", sure: 0.39)
        #expect(try await transcriber.transcribe(samples: audio()) == Transcript(text: "Scorri su", language: "it", isFinal: true))
    }

    @Test("Each language has its own names")
    func namesByLanguage() async throws {
        let transcriber = blend(
            ScriptedTranscriber("Go to Gmail.", sure: 0.63), italian: ScriptedTranscriber("Go tu", sure: 0.2),
            english: ScriptedTranscriber("Go to the mail.", sure: 0.75), names: { $0 == .english ? ["Gmail"] : [] })
        transcriber.listen(for: [.english])
        #expect(try await transcriber.transcribe(samples: audio()).text == "Go to Gmail.")
        transcriber.listen(for: [.english, .italian])
        #expect(try await transcriber.transcribe(samples: audio()).text == "Go to Gmail.")
    }

    // MARK: Deadlines with three engines

    @Test("Each engine still missing gets its own deadline, from the first answer on")
    func deadlines() async throws {
        let sleeper = ManualSleeper()
        let (italian, english) = (
            ScriptedTranscriber("Scorri su", sure: 0.7, held: true), ScriptedTranscriber("Scory soon.", sure: 0.4, held: true))
        let transcriber = blend(ScriptedTranscriber("Scourys on.", sure: 0.5), italian: italian, english: english, sleeper: sleeper)
        transcriber.listen(for: [.italian, .english])
        let final = Task { try await transcriber.transcribe(samples: audio()) }
        #expect(await eventually { sleeper.requested == [.milliseconds(150), .milliseconds(150)] })
        italian.release()
        try? await Task.sleep(for: .milliseconds(10))
        #expect(sleeper.requested.count == 2)  // the second answer gives nobody more time
        sleeper.gate.open()
        #expect(try await final.value.text == "Scorri su")
        #expect(await eventually { english.cancelled == 1 && transcriber.decodesLeftBehind == 0 })
        #expect(italian.cancelled == 0)
    }

    @Test("A recogniser that hangs costs one deadline: the next sentences do not wait for it, but still for the other")
    func hangingRecogniser() async throws {
        let sleeper = ManualSleeper()
        let (italian, english) = (
            ScriptedTranscriber("Scorri su", sure: 0.7), ScriptedTranscriber("late", held: true, ignoresCancellation: true))
        let transcriber = blend(ScriptedTranscriber("Scourys on.", sure: 0.5), italian: italian, english: english, sleeper: sleeper)
        transcriber.listen(for: [.italian, .english])
        let first = Task { try await transcriber.transcribePartial(samples: audio()) }
        #expect(await eventually { !sleeper.requested.isEmpty })
        sleeper.gate.open()
        let partial = try await first.value
        #expect(partial.checked.transcript.text == "Scorri su")
        #expect(partial.doubt == "late or failed: apple en")  // a final may hear the third
        for _ in 0..<3 { #expect(try await transcriber.transcribe(samples: audio()).text == "Scorri su") }
        #expect(italian.finals == 3)
        english.release()
        #expect(await eventually { transcriber.decodesLeftBehind == 0 })
    }

    @Test("A recogniser that fails leaves the other two; all failing is Parakeet's failure")
    func failures() async throws {
        let (parakeet, italian, english) = (
            ScriptedTranscriber("Go back.", sure: 0.89), ScriptedTranscriber("x", failure: LoadFailure()), ScriptedTranscriber("Go back.", sure: 0.96))
        let transcriber = blend(parakeet, italian: italian, english: english)
        transcriber.listen(for: [.italian, .english])
        let partial = try await transcriber.transcribePartial(samples: audio())
        #expect(partial.checked.transcript.text == "Go back.")
        #expect(!partial.matchesFinal)
        parakeet.fail(with: SpeechModelError.replaced)
        #expect(try await transcriber.transcribe(samples: audio()).text == "Go back.")
        english.fail(with: LoadFailure())
        await #expect(throws: SpeechModelError.replaced) { try await transcriber.transcribe(samples: audio()) }
    }

    // MARK: Partials

    @Test("The partials of a sentence stay in the language they began in unless the evidence is clear; the final is decided on its own")
    func partialsDoNotFlicker() async throws {
        let (parakeet, italian, english) = (
            ScriptedTranscriber("Open the.", sure: 0.8), ScriptedTranscriber("Open", sure: 0.5), ScriptedTranscriber("Open the.", sure: 0.8))
        let transcriber = blend(parakeet, italian: italian, english: english)
        transcriber.listen(for: [.italian, .english])
        func partial(_ seconds: Double, voice: Float = 0.1) async throws -> PartialTranscript {
            try await transcriber.transcribePartial(samples: audio(seconds, voice: voice))
        }
        let first = try await partial(0.6)
        #expect(first.checked.transcript == Transcript(text: "Open the.", language: "en", isFinal: true))
        #expect(first.matchesFinal)

        // A little more Italian than English: not enough to change what is on screen.
        parakeet.hear("", sure: 0)
        italian.hear("", sure: 0)
        english.hear("Ah.", sure: 0.05)
        let kept = try await partial(0.9)
        #expect(kept.checked.transcript.language == "en")
        #expect(kept.doubt == "language kept")
        #expect(try await transcriber.transcribe(samples: audio(0.9)).language == "it")

        // The same in another sentence, which owes nothing to this one.
        let other = try await partial(0.6, voice: 0.2)
        #expect(other.checked.transcript.language == "it")
        #expect(other.matchesFinal)

        // Clear evidence changes it.
        parakeet.hear("Open the last email.", sure: 0.95)
        italian.hear("Open la stima", sure: 0.2)
        english.hear("Open the last email.", sure: 0.9)
        #expect(try await partial(0.9, voice: 0.2).checked.transcript == Transcript(text: "Open the last email.", language: "en", isFinal: true))
    }
}
