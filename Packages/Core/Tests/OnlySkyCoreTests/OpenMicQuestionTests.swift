// `OpenMicFilter.isQuestion`: for a sentence the session already knows is addressed to OnlySky, whether it asks to
// be answered (a question, a screen question, an opinion ask) rather than for an action. Kit routes such sentences
// to the planner, which answers in writing, instead of the element matcher or the executor.
import Testing
@testable import OnlySkyCore

private let filter = OpenMicFilter()

@Suite("Open microphone — questions to answer")
struct OpenMicQuestionTests {
    static let questions: [String] = [
        "Che ore sono?", "Cosa c'è in questa pagina?", "cosa c'è scritto qui", "Cosa vedi?", "Quanto costa quello a destra?",
        "Perché non funziona?", "Come si cambia la password?", "Qual è il prezzo?", "Questo è quello giusto?",
        "Secondo te quale conviene?", "Secondo te è caro", "Tu che ne pensi?", "Il file è stato salvato?", "Dove sei?",
        "Domani c'è la riunione?", "OnlySky, che ore sono?", "Ciao, come stai?", "Ehi OnlySky, cosa vedi?",
        "Per favore, che giorno è oggi?", "What time is it?", "What do you think?", "Is this the right one?",
    ]
    static let notQuestions: [String] = [
        "Puoi aprire la mail?", "Mi cerchi il numero?", "Apri la mail", "Scorri giù", "Scorri giù?", "Cerca scarpe su Amazon",
        "Mi spieghi questo errore?", "Riassumimelo", "Can you open the mail?", "Compila il modulo con i miei dati", "Sì",
        "Ok?", "Grazie", "", "   ", "OnlySky", "Clicca su Salva", "Ieri ho visto un sito",
    ]

    @Test("questions, screen questions and opinion asks are questions", arguments: questions)
    func isQuestion(_ transcript: String) {
        #expect(filter.isQuestion(transcript), "\(transcript)")
    }

    @Test("requests (also phrased as questions), grammar commands, answers and statements are not", arguments: notQuestions)
    func isNotQuestion(_ transcript: String) {
        #expect(!filter.isQuestion(transcript), "\(transcript)")
    }

    @Test("the verdicts of judge are unchanged: isQuestion is a separate predicate")
    func judgeUnchanged() {
        #expect(filter.judge("Il file è stato salvato?", context: OpenMicContext()) != .likelyCommand)
        #expect(filter.judge("Che ore sono?", context: OpenMicContext()) == .likelyCommand)
    }
}
