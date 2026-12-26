// «Continua a leggere»: only that, in both languages.
import Testing
@testable import OnlySkyCore

@Suite("The rest of a long reply, asked for by voice")
struct ReadOnPhrasesTests {
    @Test("asked for", arguments: [
        "Continua a leggere", "continua a leggere.", "OnlySky, continua a leggere", "Continua a leggere, per favore", "Mostrami il resto", "Fammi leggere il resto",
        "Mostrami il resto della risposta", "Keep reading", "OnlySky, keep reading please", "Can you keep reading?", "Continue reading", "Show me the rest", "Read on",
    ])
    func asked(_ said: String) { #expect(ReadOnPhrases.asks(said)) }

    @Test("anything else is not it", arguments: [
        "", "continua", "vai avanti", "continue", "go on", "leggi", "leggi la risposta", "continua a leggere la mail", "continua a leggere a voce alta", "mostrami il resto della pagina",
        "non continuare a leggere", "il resto", "devo continuare a leggere il libro", "keep going", "keep reading the page", "I keep reading that", "don't keep reading", "read",
        "I want to keep reading",
    ])
    func notAsked(_ said: String) { #expect(!ReadOnPhrases.asks(said)) }
}
