// A softer way to give an order, and sentences that sound finished before the silence is long.
import Testing
@testable import OnlySkyCore

@Suite("Sooner")
struct SoftOrderTests {
    private let filter = OpenMicFilter()
    private let talking = OpenMicContext(inConversation: true)
    private let owner = OpenMicContext(inConversation: true, ownerSpeaking: true)

    @Test("«Direi che apri…» is an order like «apri…»", arguments: [
        ("Direi che apri subito una pagina Wikipedia su un animale a tuo piacere", "Apri subito una pagina Wikipedia su un animale a tuo piacere"),
        ("Direi che chiudi la finestra", "Chiudi la finestra"), ("Allora direi che scorri un po' giù", "Scorri un po' giù"),
        ("Facciamo che metti un video divertente", "Metti un video divertente"),
    ])
    func softly(sentence: String, plain: String) {
        #expect(filter.judge(sentence, context: owner) == .command)
        #expect(filter.judge(plain, context: owner) == .command)
        // Nobody asked for it yet: people say it to each other.
        #expect(filter.judge(sentence, context: OpenMicContext()) != .command)
        #expect(filter.judge(sentence, context: talking) != .unsure)
    }

    @Test("…and no order when nothing is ordered", arguments: ["Direi che va bene", "Direi di no", "Direi che apri la porta a tua sorella", "Direi che è tardi", "Facciamo che ci vediamo domani", "Direi che Marco apre la porta"])
    func noOrder(sentence: String) {
        #expect(filter.judge(sentence, context: owner) != .command)
    }

    @Test("Sounds finished", arguments: [
        "Chiudi quella finestra e aprimi un foglio di calcolo.", "Sì, continua tu e vai veloce.", "Mi cerchi un volo per Roma?", "Avvialo pure.", "Scrivi a Marco che arrivo tardi!",
    ])
    func finished(sentence: String) {
        #expect(filter.looksFinished(sentence))
    }

    @Test("Something is still to come", arguments: [
        "", "Apri.", "Chiudi questa finestra e", "Chiudi questa finestra e.", "Apri Safari e poi.", "Cercami un volo per.", "Vorrei che tu mi.", "Apri la pagina di.", "Scrivi che non.",
        "Apri Safari e cerca.", "Aprimi il documento,", "Aprimi il documento…", "Aprimi il documento...", "Aprimi il documento", "Metti un video tipo.", "Fammi vedere come.", "Open the page and.",
    ])
    func unfinished(sentence: String) {
        #expect(!filter.looksFinished(sentence))
    }
}
