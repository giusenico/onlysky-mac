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

    @Test("voice locale identifiers")
    func voiceLocales() {
        #expect(SpeechLanguage.italian.voiceLocale == "it-IT")
        #expect(SpeechLanguage.english.voiceLocale == "en-US")
    }
}
