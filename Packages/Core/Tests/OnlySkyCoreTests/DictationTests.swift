// What the owner dictates is written as they said it, in any app. The names are invented.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("Dictated words")
struct DictationTests {
    @Test("A message for a person, in any app", arguments: [
        "Rispondi a Luca dicendo riportalo domani", "Rispondigli che arrivo", "Va bene, rispondile, grazie.", "Scrivi a Marta che faccio tardi",
        "Ehi OnlySky, puoi scrivere alla mamma che sto arrivando?", "Manda un messaggio su Teams a Paolo", "Digli che va bene",
        "Apri Keynote e rispondi a Carla", "Invia una mail al commercialista con i documenti", "Scrivile buon compleanno",
        "Send a message to Anna", "Reply to Tom saying I agree",
    ])
    func toSomeone(sentence: String) {
        #expect(Dictation.writesToSomeone(sentence))
    }

    @Test("Text for a page, a place on it, or no text at all is not", arguments: [
        "Scrivi ciao come stai", "Scrivi il titolo al centro", "Scrivi a capo", "Scrivi una ricetta", "Apri WhatsApp", "Manda avanti il video",
        "Cerca Paolo", "Invia", "Manda a schermo intero", "Vai a capo", "Che cosa mi ha scritto Luca?",
    ])
    func notToSomeone(sentence: String) {
        #expect(!Dictation.writesToSomeone(sentence))
    }

    @Test("The words are taken as they were said", arguments: [
        ("Rispondi a Luca dicendo riportalo domani", "riportalo domani"),
        ("No, scrivi riportalo domani e basta.", "riportalo domani"),
        ("Crea una nota con scritto Comprare il latte, per favore", "Comprare il latte"),
        ("Scrivi esattamente ci vediamo alle 8", "ci vediamo alle 8"),
        ("Reply to Tom saying I agree with you", "I agree with you"),
        ("Scrivigli testualmente: «Va bene, a dopo!»", "Va bene, a dopo!"),
    ] as [(String, String)])
    func said(sentence: String, words: String) {
        #expect(Dictation.words(in: sentence) == words)
    }

    @Test("A text asked for, or reported, is not dictated", arguments: [
        "Scrivi una mail a Luca", "Rispondi tu qualcosa di gentile", "Rispondi a Luca dicendo che arrivo tardi", "Digli che va bene",
        "Scrivi una ricetta e basta", "Cosa sta dicendo?", "Apri Safari",
    ])
    func notSaid(sentence: String) {
        #expect(Dictation.words(in: sentence) == nil)
    }

    @Test("Another text or a longer one is reworded; capitals, punctuation and a word put right are not", arguments: [
        ("Ciao Luca, te lo rendo presto!", true), ("Ciao Luca, riportalo domani!", true), ("Ciao, riportalo domani", true),
        ("Riportalo domani.", false), ("riportalo domani", false), ("Riportala domani", false),
        ("Luca", false), ("web.whatsapp.com", false),
    ] as [(String, Bool)])
    func reworded(typed: String, expected: Bool) {
        let said = "Rispondi a Luca dicendo riportalo domani"
        #expect(Dictation.isReworded(typed, from: "riportalo domani", said: said) == expected)
    }

    @Test("A name of two words looked for on the way is not; nor is a first part of a long dictation")
    func onTheWay() {
        let said = "Rispondi a Luca Verdi dicendo arrivo tra dieci minuti e poi metti la musica"
        let words = Dictation.words(in: said) ?? ""
        #expect(!Dictation.isReworded("Luca Verdi", from: words, said: said))
        #expect(!Dictation.isReworded("Arrivo tra dieci minuti", from: words, said: said))
        #expect(!Dictation.isReworded("Arrivo tra 10 minuti.", from: words, said: said))
        #expect(Dictation.isReworded("Sto per arrivare, a tra poco!", from: words, said: said))
    }

    @Test("«Tutto bene, mi apri Keynote»: an answer in front does not make the order slow", arguments: [
        "Tutto bene, mi apri Keynote", "Bene grazie, aprimi Keynote", "Sto bene, apri Keynote", "Tutto ok, mi apri Keynote?", "Tutto a posto, apri Keynote",
    ])
    func answerInFront(sentence: String) {
        #expect(InstantGrammar().match(sentence) == [.open(app: "Keynote")])
    }
}
