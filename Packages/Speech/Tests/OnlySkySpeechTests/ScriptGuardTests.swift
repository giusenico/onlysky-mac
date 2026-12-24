import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkySpeech

/// Wrong-script transcripts (live bug: «Apri Firefox» decoded as «Апри Файфокс.»). Pure text checks and a
/// fake Parakeet engine: no model, no microphone.
@Suite("Wrong-script transcripts")
struct ScriptGuardTests {
    static let itEn = ["it", "en"]

    func check(_ text: String, _ expected: [String] = Self.itEn) -> CheckedTranscript {
        ScriptGuard.check(Transcript(text: text, language: nil, isFinal: true), expectedLanguages: expected)
    }

    // MARK: - Detection

    @Test("the live case: Italian in Cyrillic is flagged and transliterated, the original kept")
    func liveCase() {
        let checked = check("Апри Файфокс.")
        #expect(checked.scriptMismatch)
        #expect(checked.transcript.text == "Apri Fajfoks.")
        #expect(checked.originalText == "Апри Файфокс.")
        #expect(checked.transcript.isFinal)
    }

    @Test(
        "ordinary Italian and English come back byte for byte",
        arguments: [
            "Perché è già così? Sì, l'ho aperto alle 10:30!",
            "Apri Firefox e cerca «meteo Milano» — poi chiudi la scheda.",
            "Open Safari, then search for 'news' (3 tabs) & résumé tips… ÀÉÎÕÜ ñ ç ß",
            "",
            "   ",
        ])
    func untouched(text: String) {
        let checked = check(text)
        #expect(!checked.scriptMismatch)
        #expect(Array(checked.transcript.text.utf8) == Array(text.utf8))
        #expect(checked.originalText == text)
    }

    @Test("digits, punctuation and symbols are not letters: they never decide")
    func nonLettersIgnored() {
        #expect(!check("123 — 45,6% !? € 2024").scriptMismatch)
        let numbers = check("Файл 2024: 100% — ok?")  // 4 Cyrillic letters vs 2 Latin
        #expect(numbers.scriptMismatch)
        #expect(numbers.transcript.text == "Fajl 2024: 100% — ok?")
    }

    @Test("a single Cyrillic word inside an Italian sentence is not a mismatch")
    func minorityWordKept() {
        let text = "apri il documento Москва per favore"
        let checked = check(text)
        #expect(!checked.scriptMismatch)
        #expect(checked.transcript.text == text)
    }

    @Test("mixed text: more than half of the letters must be foreign")
    func threshold() {
        let majority = check("Апри Firefox сейчас")  // 10 Cyrillic vs 7 Latin letters
        #expect(majority.scriptMismatch)
        #expect(majority.transcript.text == "Apri Firefox sejčas")
        #expect(!check("abcd абвг").scriptMismatch)  // exactly half
    }

    @Test("Greek is handled too")
    func greek() {
        let checked = check("Άνοιξε το Σαφάρι")
        #expect(checked.scriptMismatch)
        #expect(checked.transcript.text == "Anoixe to Safari")
    }

    // MARK: - Expected languages

    @Test("never applied when an expected language uses that script")
    func expectedScriptRespected() {
        let russian = check("Апри Файфокс.", ["it", "ru"])
        #expect(!russian.scriptMismatch)
        #expect(russian.transcript.text == "Апри Файфокс.")
        #expect(!check("Άνοιξε το Σαφάρι", ["el", "en"]).scriptMismatch)
        #expect(!check("Апри", ["sr"]).scriptMismatch)  // Serbian is written in both scripts
        #expect(!check("Apri", ["sr"]).scriptMismatch)
    }

    @Test("Latin output for a Cyrillic-only expectation is flagged but not rewritten (no table to Cyrillic)")
    func noReverseTable() {
        let checked = check("Apri Firefox", ["ru"])
        #expect(checked.scriptMismatch)
        #expect(checked.transcript.text == "Apri Firefox")
    }

    @Test("an expected language with an unknown script disables the guard; codes like it-IT are accepted")
    func unknownOrRegionalCodes() {
        #expect(!check("Апри Файфокс.", ["it", "ja"]).scriptMismatch)
        #expect(check("Апри Файфокс.", ["it-IT", "EN_us"]).scriptMismatch)
    }

    // MARK: - Transliteration table

    @Test("Cyrillic → Latin follows ISO 9 (soft and hard signs dropped)")
    func cyrillicTable() {
        #expect(ScriptGuard.transliterateToLatin("абвгдеёжзийклмнопрстуфхцчшщъыьэюя")
            == "abvgdeëžzijklmnoprstufhcčšŝyèûâ")
        #expect(ScriptGuard.transliterateToLatin("АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ")
            == "ABVGDEËŽZIJKLMNOPRSTUFHCČŠŜYÈÛÂ")
        #expect(ScriptGuard.transliterateToLatin("і ї є ґ ў ђ ћ ј љ њ џ") == "ì ï ê g\u{300} ŭ đ ć ǰ l\u{302} n\u{302} d\u{302}")
    }

    @Test("Greek → Latin follows ELOT 743 letter by letter (ου → ou)")
    func greekTable() {
        #expect(ScriptGuard.transliterateToLatin("αβγδεζηθικλμνξοπρσςτυφχψω") == "avgdezithiklmnxoprsstyfchpso")
        #expect(ScriptGuard.transliterateToLatin("Θέμα ΨΥΧΗ ούζο") == "Thema PSYCHI ouzo")
    }

    @Test("Latin letters, digits and punctuation pass through the transliteration unchanged")
    func passThrough() {
        let text = "Firefox 2.0, «ok»! àèìòù"
        #expect(ScriptGuard.transliterateToLatin(text) == text)
    }

    // MARK: - Decoder hint

    @Test(
        "decoder hint: one script → a FluidAudio language of that script; mixed or unknown → none",
        arguments: [
            (["it", "en"], "it"), (["en"], "en"), (["fr"], "fr"), (["fr", "en"], "en"), (["fr", "cs"], "en"),
            (["ru", "uk"], "ru"), (["el"], "el"), (["it", "ru"], nil), (["it", "ja"], nil), ([], nil),
        ] as [([String], String?)])
    func decoderHint(expected: [String], hint: String?) {
        #expect(ScriptGuard.decoderLanguageHint(for: expected) == hint)
    }

    // MARK: - Through the transcriber

    @Test("ParakeetTranscriber passes the hint and returns Latin text; transcribeChecked keeps the original")
    func throughTranscriber() async throws {
        let engine = FakeRecognitionEngine(text: "Апри Файфокс.")
        let transcriber = ParakeetTranscriber(engine: engine)
        #expect(transcriber.expectedLanguages == ["it", "en"])

        let transcript = try await transcriber.transcribe(samples: silence(seconds: 0.5))
        #expect(transcript == Transcript(text: "Apri Fajfoks.", language: nil, isFinal: true))

        let checked = try await transcriber.transcribeChecked(samples: silence(seconds: 0.5))
        #expect(checked.scriptMismatch)
        #expect(checked.originalText == "Апри Файфокс.")
        #expect(engine.hints == ["it", "it"])
    }

    @Test("expected languages can be overridden: with Russian expected, Cyrillic is left alone and no hint is sent")
    func override() async throws {
        let engine = FakeRecognitionEngine(text: "Апри Файфокс.")
        let transcriber = ParakeetTranscriber(engine: engine, expectedLanguages: ["it", "ru"])
        let checked = try await transcriber.transcribeChecked(samples: silence(seconds: 0.5))
        #expect(!checked.scriptMismatch)
        #expect(checked.transcript.text == "Апри Файфокс.")
        #expect(engine.hints == [nil])
    }

    @Test("ordinary text through the transcriber is untouched")
    func ordinaryThroughTranscriber() async throws {
        let text = "Apri Firefox, per favore — è urgente!"
        let transcript = try await ParakeetTranscriber(engine: FakeRecognitionEngine(text: text))
            .transcribe(samples: silence(seconds: 0.5))
        #expect(Array(transcript.text.utf8) == Array(text.utf8))
    }

    @Test("RollingTranscriber: finish() gives the Latin text, finishChecked() the original and the flag")
    func rollingFinal() async throws {
        let transcriber = ParakeetTranscriber(engine: FakeRecognitionEngine(text: "Апри Файфокс."))
        let rolling = RollingTranscriber(transcriber: transcriber, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.5))
        let checked = try await rolling.finishChecked()
        let final = try await rolling.finish()  // the same single decode
        #expect(final.text == "Apri Fajfoks.")
        #expect(checked.transcript == final)
        #expect(checked.originalText == "Апри Файфокс.")
        #expect(checked.scriptMismatch)

        let plain = RollingTranscriber(transcriber: FlakyTranscriber(failingCalls: []), intervalMs: 250, sleep: nil)
        plain.append(silence(seconds: 0.1))
        let unchecked = try await plain.finishChecked()  // a transcriber without the check
        #expect(unchecked.transcript.text == "ok")
        #expect(!unchecked.scriptMismatch)
    }
}
