import Testing
@testable import OnlySkyModels

@Suite("Escalation phrases")
struct EscalationPhrasesTests {
    @Test("asks for deep thinking (IT/EN, any case, punctuation, diacritics)", arguments: [
        "pensa bene",
        "Pensa bene!",
        "PENSA BENE: apri le impostazioni del Wi-Fi",
        "apri il terminale, pensa bene.",
        "pensaci bene e poi apri la cartella",
        "Pensa attentamente a come farlo",
        "pensaci attentamente",
        "pensa con attenzione",
        "ragiona bene",
        "rifletti bene prima di agire",
        "pensa a fondo",
        "pènsa béne",
        "pensa   bene",
        "think hard",
        "Think hard.",
        "THINK HARD about the layout",
        "think harder",
        "please think carefully",
        "think it through",
        "think deeply about it",
        "think really hard",
        "Think long and hard!",
        "think hard—then open Mail",
    ])
    func positive(utterance: String) {
        #expect(EscalationPhrases.requestsDeepThinking(utterance))
    }

    @Test("ordinary requests do not escalate", arguments: [
        "",
        "pensa",
        "bene",
        "apri Safari",
        "pensavo bene di aprire Mail",
        "pensa benissimo",
        "non ci pensare",
        "think",
        "I think hardware is the issue",
        "hard drive",
        "think tank hard copy",
        "va bene, apri le note",
        "scorri giù",
    ])
    func negative(utterance: String) {
        #expect(!EscalationPhrases.requestsDeepThinking(utterance))
    }
}
