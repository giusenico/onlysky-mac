import OnlySkyContract
import Testing
@testable import OnlySkySpeech

@Suite("SpeechLanguage.detect")
struct SpeechLanguageTests {
    @Test(
        "Italian sentences are Italian",
        arguments: [
            "Ho aperto Safari e ho creato una nuova scheda per te.",
            "Il file è stato salvato sulla scrivania.",
            "Non trovo il pulsante Invia in questa finestra, vuoi che riprovi?",
            "Fatto, ho scritto ciao a tutti nel campo di ricerca.",
        ])
    func italian(_ text: String) {
        #expect(SpeechLanguage.detect(text) == .italian)
    }

    @Test(
        "English sentences are English",
        arguments: [
            "I opened Safari and created a new tab for you.",
            "The file has been saved to your desktop.",
            "I can't find the Send button in this window, should I try again?",
            "Done, I typed hello everyone into the search field.",
        ])
    func english(_ text: String) {
        #expect(SpeechLanguage.detect(text) == .english)
    }

    @Test("very short strings default to Italian", arguments: ["", "   ", "ok", "Done", "Safari", "Saved it", "OK!"])
    func shortDefaultsToItalian(_ text: String) {
        #expect(SpeechLanguage.detect(text) == .italian)
    }

    @Test(
        "With OnlySky in English, a text too short to tell is English",
        arguments: ["", "ok", "Done", "Done.", "Safari", "Paused", "Saved it", "On it", "Cancelled", "Muted"])
    func shortInEnglish(_ text: String) {
        AppLanguage.$forced.withValue(.english) {
            #expect(SpeechLanguage.detect(text) == .english)
        }
    }

    @Test("A text long enough is read in its own language, whichever is in force", arguments: AppLanguage.allCases)
    func longWhateverTheLanguage(inForce: AppLanguage) {
        AppLanguage.$forced.withValue(inForce) {
            #expect(SpeechLanguage.detect("Il file è stato salvato sulla scrivania.") == .italian)
            #expect(SpeechLanguage.detect("The file has been saved to your desktop.") == .english)
        }
    }

    @Test("voice locale identifiers")
    func voiceLocales() {
        #expect(SpeechLanguage.italian.voiceLocale == "it-IT")
        #expect(SpeechLanguage.english.voiceLocale == "en-US")
    }
}

@Suite("SystemSpeaker: which voice")
struct SystemVoiceTests {
    private func voice(_ identifier: String, _ language: String, quality: Int = 1, isOrdinary: Bool = true) -> SystemSpeaker.InstalledVoice {
        SystemSpeaker.InstalledVoice(identifier: identifier, language: language, quality: quality, isOrdinary: isOrdinary)
    }

    @Test("The best voice the user installed for the language; without one, the system's own")
    func best() {
        let voices = [
            voice("alice", "it-IT"), voice("alice+", "it-IT", quality: 2), voice("alice++", "it-IT", quality: 3), voice("samantha", "en-US"),
            voice("daniel+", "en-GB", quality: 2), voice("mine", "en-US", quality: 3, isOrdinary: false),
        ]
        #expect(SystemSpeaker.bestVoice(for: .italian, among: voices, usual: "alice") == "alice++")
        #expect(SystemSpeaker.bestVoice(for: .english, among: voices, usual: "samantha") == "samantha")
        #expect(SystemSpeaker.bestVoice(for: .english, among: voices, usual: nil) == "samantha")
    }

    @Test("A Mac with no voice for the exact locale uses one of the same language from elsewhere; with none, the system decides")
    func missing() {
        let voices = [voice("daniel", "en-GB"), voice("karen+", "en-AU", quality: 2), voice("joke", "it-IT", isOrdinary: false)]
        #expect(SystemSpeaker.bestVoice(for: .english, among: voices, usual: nil) == "karen+")
        #expect(SystemSpeaker.bestVoice(for: .italian, among: voices, usual: nil) == nil)
        #expect(SystemSpeaker.bestVoice(for: .italian, among: voices + [voice("ticino", "it-CH")], usual: nil) == "ticino")
    }
}
