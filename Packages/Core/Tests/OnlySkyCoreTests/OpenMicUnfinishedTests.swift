// Sentences that are plainly not over: after them the silence is waited for longer.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("Plainly not over")
struct OpenMicUnfinishedTests {
    private let filter = OpenMicFilter()
    private let grammar = InstantGrammar()

    @Test("Italian: the last word leans on a next one, or the verb has no object", arguments: [
        "Apri la", "Apri la pagina di", "Apri la pagina di.", "Cercami un volo per", "Cercami un volo per.", "Mi cerchi un volo per?", "Chiudi questa finestra e", "Chiudi questa finestra e.",
        "Apri Safari e poi", "Apri Safari e cerca", "Scrivi a Marco che", "Metti il video che", "Apri il mio", "Apri la cartella con", "Vai sulla", "Clicca su", "OnlySky, clicca sul",
        "Apri", "OnlySky, apri", "Per favore apri", "Puoi aprire", "Scrivi", "Cercami", "Cerca su", "Cerca su YouTube", "Cerca su Wikipedia", "Apri…", "Apri l'", "Vai al", "Passa a", "Metti la musica nel",
        "Vorrei che", "Vorrei che tu mi", "Puoi", "Sposta il file nella", "Apri un", "Chiudi tutte le schede tranne la", "Scrivi ci vediamo domani con", "Quando arriva la mail di",
        "Apri la pagina di ehm", "Cerca", "Cerca…", "OnlySky, cerca", "Apri Safari e cerca",
    ])
    func italian(_ sentence: String) { #expect(filter.isPlainlyUnfinished(sentence)) }

    @Test("English", arguments: [
        "Open the", "Open the.", "Search for flights to", "Search for flights to.", "Close this window and", "Open Safari and then", "Open Safari and search", "Write to Mark and", "Open my",
        "Click on", "Click on the", "Open", "OnlySky, open", "Please open", "Can you open", "Search for", "Search for the", "Type", "Write", "Go to", "Switch to", "Look up", "Show me the page of",
        "Can you", "Could you", "Move the file into", "Find a flight from", "Close all the tabs because", "Send it to my", "Search", "OnlySky, search", "Find", "Type see Mark tomorrow at", "Send it to", "Can you send this to", "Show me how to", "Move the second one to", "Open the page about um",
    ])
    func english(_ sentence: String) { #expect(filter.isPlainlyUnfinished(sentence)) }

    @Test("A number that one more word would change")
    func numbers() {
        #expect(filter.isPlainlyUnfinished("clicca venti"))
        #expect(!filter.isPlainlyUnfinished("clicca ventidue"))
    }

    @Test("It may be the end: nothing is waited for", arguments: [
        "", "Torna su", "Vai giù", "Vai su", "Scorri", "Avanti", "Indietro", "Scroll on", "Log in", "Zoom in", "Sign in", "Turn it on", "Turn the lights on", "Go on", "Keep going", "Read on", "Carry on",
        "Dimmi di che si tratta", "Dimmi dov'è", "Dimmi che cos'è", "Dimmi chi è.", "Clicca là", "Mettilo là", "Fammi vedere come", "Dimmi perché", "Perché?", "Di che?", "E poi?", "Con chi?", "Come?",
        "What is it like?", "What are you looking at?", "What is this for?", "Where are you from?", "Show me what to look for", "Open the file I was talking about", "The music I listen to",
        "Alza il volume", "Tira su", "Wait a while", "Clicca", "Click", "Ma cerca!", "Skip ad", "Metti il volume più su", "Close all", "Select all", "Close them all", "Chiudile tutte", "Chiudi questa", "Apri quella", "Apri il file", "Apri Safari", "Open that",
        "Aprine una", "Ne apro una", "Premi A", "Premi la lettera a", "Guarda la Serie A", "Cerca i voli per LA", "Quello è il mio", "Questo file è il mio", "Chiudi", "Copia", "Incolla", "Salva", "Vai",
        "Apri Safari e torna", "Seleziona tutto e copia", "Select it and copy", "Sì", "No", "OnlySky", "Continua", "Basta", "Ferma", "Stop", "Annulla", "Dodici", "Allora", "Grazie", "Per favore",
        "Scrivi a Marco che arrivo tardi", "Cerca un volo per Roma", "Search for flights to Rome", "Cerca gattini su YouTube", "Search for cats on YouTube",
    ])
    func over(_ sentence: String) { #expect(!filter.isPlainlyUnfinished(sentence)) }

    @Test("«È» is not «e»: it ends a sentence", arguments: ["Dimmi dov'è.", "Dimmi che cos'è?", "Fammi vedere chi è."])
    func accented(_ sentence: String) {
        #expect(filter.looksFinished(sentence))
        #expect(!filter.looksFinished("Apri Safari, però."))
    }

    /// Every sentence written in the tests of this package that one of the grammars takes as a whole command.
    @Test("Nothing that a grammar takes as a whole command is unfinished, whichever test it is in")
    func wholeCommands() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        var said: Set<String> = []
        for file in files {
            for literal in try String(contentsOf: file, encoding: .utf8).matches(of: #/"((?:[^"\\\n]|\\["'])+)"/#) where literal.output.1.count <= 90 {
                said.insert(String(literal.output.1).replacing("\\", with: ""))
            }
        }
        // Whatever leaves out the quicker of the two questions comes first: there are thousands of them.
        let unfinished = said.filter(filter.isPlainlyUnfinished)
        #expect(said.count > 5_000 && unfinished.count > 100)
        // «Cerca» alone opens the find bar, a second later than it could: it is far more often a sentence that goes on.
        let wrong = unfinished.filter { !["cerca", "search", "find"].contains(OnlySkyName.dropped(from: $0).lowercased().filter(\.isLetter)) && isWhole($0) }.sorted()
        #expect(wrong == [])
    }

    private func isWhole(_ sentence: String) -> Bool {
        if grammar.isStop(sentence, whileRunning: true) || NumberPhrases.command(sentence) != nil || !BarPhrases.commands(sentence).isEmpty || PacePhrases.command(sentence) != nil
            || ReadOnPhrases.asks(sentence) || BackgroundStop(sentence) != nil || BackgroundQuestion.isAsked(sentence) || AlertPhrases.command(sentence) != nil
            || PlainAlert(sentence) != nil || SteadyScroll.change(sentence) != nil || RepeatPhrases.times(sentence) != nil || DictationPhrases.ends(sentence)
        { return true }
        if NumberPhrases.order(sentence) != nil { return !NumberPhrases.mayGoOn(sentence) }
        // A text to write may stop anywhere: «scrivi ci vediamo con».
        guard let actions = grammar.match(sentence) else { return false }
        return !actions.contains { if case .type = $0 { true } else { false } }
    }
}
