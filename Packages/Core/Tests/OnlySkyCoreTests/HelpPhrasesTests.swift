// «Cosa posso dire?», and the words for the pages of the list while it is up.
import Testing
@testable import OnlySkyCore

@Suite("What can be said, asked by voice")
struct HelpPhrasesTests {
    @Test("Asked for", arguments: [
        "Cosa posso dire?", "cosa posso dire", "OnlySky, cosa posso dire?", "Che cosa posso dire?", "Cosa posso dirti?", "Cosa posso chiederti?", "Cosa puoi fare?", "Che cosa puoi fare?",
        "Cosa sai fare?", "cosa sai fare, OnlySky?", "Ehi, cosa sai fare?", "Quali comandi ci sono?", "Che comandi ci sono?", "Quali sono i comandi?", "Mostra i comandi", "mostrami i comandi, per favore",
        "Fammi vedere i comandi", "Dimmi cosa posso dire", "Aiuto", "aiuto!", "OnlySky, aiuto",
        "What can I say?", "What can you do?", "OnlySky, what can you do?", "What can I ask you?", "What commands are there?", "Show the commands", "show me the commands please", "Show commands",
        "Tell me what I can say", "Help", "help!", "Only Sky, help",
    ])
    func opens(_ said: String) {
        for isUp in [false, true] { #expect(HelpPhrases.command(said, isUp: isUp) == .open) }
    }

    @Test("Anything else is a question or a request like any other", arguments: [
        "", "OnlySky", "Come faccio a unire due PDF?", "come faccio a mostrare i comandi", "Cosa posso dire a Marta?", "cosa posso dire alla riunione di domani", "Cosa puoi fare con questo file?",
        "cosa sai fare in Excel", "Cosa sai di Roma?", "che comandi ci sono nel menu File", "mostra i comandi del terminale", "Aiutami", "aiuto Marta con i compiti", "chiedi aiuto", "scrivi aiuto",
        "apri l'aiuto di Pages", "How do I merge two PDFs?", "what can I say to Marta", "what can you do about this error", "what can you tell me about Rome", "help me", "help me write this", "help menu",
        "show the commands of the terminal", "I need help",
    ])
    func isNotIt(_ said: String) {
        for isUp in [false, true] { #expect(HelpPhrases.command(said, isUp: isUp) == nil) }
    }

    @Test("The next page and the end, only while the list is up", arguments: [
        ("Avanti", HelpCommand.turn), ("ancora", .turn), ("Continua a leggere", .turn), ("mostrami il resto", .turn), ("Altri comandi", .turn), ("prossima pagina", .turn), ("OnlySky, avanti", .turn),
        ("Next", .turn), ("more", .turn), ("Keep reading", .turn), ("more commands", .turn), ("next page", .turn),
        ("Chiudi", .close), ("chiudi.", .close), ("Nascondi i comandi", .close), ("chiudi l'elenco", .close), ("Ok, chiudi", .close),
        ("Close", .close), ("hide the commands", .close), ("close it", .close),
    ])
    func whileUp(_ said: String, _ command: HelpCommand) {
        #expect(HelpPhrases.command(said, isUp: true) == command)
        #expect(HelpPhrases.command(said, isUp: false) == nil)
    }

    @Test("A command is never a page's", arguments: [
        "vai avanti", "torna indietro", "pagina giù", "chiudi la scheda", "chiudi Safari", "chiudi la finestra", "continua", "scorri ancora", "apri Note", "mostra i numeri", "nascondi i numeri", "basta",
        "go forward", "go back", "close the tab", "close Safari", "continue", "scroll more", "stop",
    ])
    func commandsStay(_ said: String) { #expect(HelpPhrases.command(said, isUp: true) == nil) }

    @Test("What a person shouts is told from the questions")
    func cries() {
        for said in ["Aiuto!", "aiuto", "Help!", "OnlySky, aiuto"] { #expect(HelpPhrases.isCry(said)) }
        for said in ["Cosa posso dire?", "Show the commands", "aiutami", ""] { #expect(!HelpPhrases.isCry(said)) }
    }
}
