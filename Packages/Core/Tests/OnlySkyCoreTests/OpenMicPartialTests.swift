// What a sentence still being said tells: whether it may be over at this pause, and whether it may correct the running task.
import Testing
@testable import OnlySkyCore

@Suite("Open mic: a sentence still being said")
struct OpenMicPartialTests {
    private let filter = OpenMicFilter()

    @Test("At a pause it may be over, with a full stop or without: not after a word that leans on the next one", arguments: [
        ("Perfetto, salva pure il documento allora", true), ("Vedi cosa dice wikipedia.org?", true), ("Comincia a leggere il contratto cosa prevede", true), ("So esci pure da Slack", true),
        ("Mi riesce a fare un disegno e dove mi", false), ("Vieni subito su Internet e", false), ("cercami un volo per", false), ("apri Safari e cerca", false), ("Benissimo,", false),
        ("Allora, vedi quello,", false), ("creami uno schema…", false), ("Apri", false), ("", false),
    ])
    func mayBeOver(sentence: String, isOver: Bool) {
        #expect(filter.mayBeOver(sentence) == isOver)
    }

    @Test("It may correct what is being done: a denial, a way back, a word for what is there now", arguments: [
        "no", "OnlySky, no, clicca", "No, quello sotto", "aspetta un attimo", "anzi", "non quello", "E non salvare", "cambia", "chiudila", "torna indietro", "invece cerca", "Lascia stare, apri Spotify",
        "ho detto l'altro", "fermati", "l'altra chat",
    ])
    func corrects(sentence: String) {
        #expect(filter.mayCorrect(sentence))
    }

    @Test("Another request, a question or a remark corrects nothing", arguments: [
        "E aprimi il", "Cerca un libro per Marta", "Cerca anche i treni", "poi chiudi Safari", "OnlySky, apri le foto", "che ore sono", "Com'è andata?", "Alla destra crea un grafico", "Anche in inglese", "bravo continua così",
    ])
    func adds(sentence: String) {
        #expect(!filter.mayCorrect(sentence))
    }
}
