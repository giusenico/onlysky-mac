// A command at the end of a longer sentence, and "l'app X".
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private func chord(_ modifiers: Set<Modifier>, _ key: String) -> Action { .key(KeyChord(modifiers: modifiers, key: key)) }

@Suite("A command at the end of a sentence — trailingCommand(_:)")
struct TrailingCommandTests {
    private static let sentences: [(String, [Action])] = [
        // Talk first, the order at the end.
        ("C'è un attrezzo che gira da solo e fa tutto. Ah no, quello l'ho già pagato io. Tipo, tutto bene? Non dovrebbe fare rumore adesso, perché devo consegnarlo, però aprimi una nuova finestra su Firefox.",
         [Action.open(app: "Firefox"), chord([.cmd], "n")]),
        ("Ok, perché devo consegnarlo? Mi apri l'app meteo?", [.open(app: "Weather")]),
        ("Devo uscire tra un'ora, però aprimi Safari", [.open(app: "Safari")]),
        ("Sono stanco, ma apri Spotify", [.open(app: "Spotify")]),
        ("Non so se piove, però apri il meteo", [.open(app: "Weather")]),
        ("È arrivata la posta. Però aprimi un attimo la mail. Grazie!", [.open(app: "Mail")]),
        ("Bello questo sito. Nuova scheda in Safari", [.open(app: "Safari"), chord([.cmd], "t")]),
        ("I'm tired, but open Safari", [.open(app: "Safari")]),
        ("It is late, so open Spotify, please", [.open(app: "Spotify")]),
        ("Mi piace Blender. Apri Blender", [.open(app: "Blender")]),
    ]

    @Test("the last clause opens something and what comes before asks for nothing", arguments: sentences)
    func found(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == nil)
        #expect(grammar.trailingCommand(utterance) == expected)
    }

    @Test("nil: the whole is a command, or there is no last clause that is one", arguments: [
        "Apri Safari", "Perfetto. Nuova scheda in Safari", "Ok, apri Safari per favore.", "Ma apri Safari", "Allora, apri Safari", "Apri Safari. Grazie.", "Ciao.", "", "...", "Sono stanco.",
        "Apri Safari, però domani", "Devo uscire. Apri la porta.", "Devo uscire, quindi apri tu", "Sono qui. Apri Marco", "Sono stanco, apri Safari",
        "Sono stanco e apri Safari", "Il sito è google.com", "Ho visto un bel film. Era lungo.", "Sono stanco. Basta.", "Sono stanco. Marco, apri Safari",
        "Devo uscire. Cerca voli per Roma su internet", "Devo uscire. Apri Safari e cerca il meteo", "In background, però apri Safari", "Tutto fermo, ma stop",
    ])
    func noLastCommand(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("nil: something before is a request, an order, a negated order or a verb of action", arguments: [
        "Scrivi a Marco che arrivo, però apri Safari", "Scrivi ciao. Apri Safari", "Chiudi tutto. Apri Safari", "Chiudi la scheda, quindi apri Safari",
        "Non aprire Chrome, ma apri Safari", "Non chiudere niente. Apri Safari", "Non installare niente, però apri Safari", "Non lo eseguire, ma apri Safari",
        "Puoi leggermi la mail? Apri Safari", "Puoi farlo dopo, però apri Safari", "Mi cerchi un volo, però apri Safari", "Vorrei un volo per Roma. Apri Safari",
        "Voglio della musica, quindi apri Spotify", "Fammi un riassunto. Apri Note", "Ho bisogno di una mano, quindi apri Safari", "Mi serve il numero, quindi apri Contatti",
        "Prenota un tavolo, però apri Safari", "Chiama Marco. Apri Safari", "Compralo, però apri Safari", "Dammi un'idea. Apri Safari", "Ricordami la riunione. Apri Safari",
        "Devo rispondere a Marco, quindi apri Mail", "Vai. Apri Safari", "Conferma. Apri Safari", "Procedi, quindi apri Safari", "Fallo, però apri Safari",
        "Un caffè, per favore. Apri Safari", "Lascia stare. Apri Safari", "Basta. Apri Safari", "Fermati, ma apri Safari", "Aspetta. Apri Safari",
        "Nuova scheda. Apri Safari", "Indietro, quindi apri Safari", "Cerca voli su internet. Apri Safari", "Esegui lo script. Apri Safari", "Guarda la mail. Apri Safari",
        "Ok, metti la musica, abbassa il volume, però apri Safari", "Raccontami una barzelletta. Apri Safari", "Smetti di ascoltare. Apri Safari",
        "Una musica rilassante, quindi apri Spotify", "Un promemoria per domani. Apri Promemoria", "Niente musica. Apri Safari", "Un attimo. Apri Safari",
        "Can you read this, but open Safari", "Don't touch it, but open Safari", "Do not answer. Open Safari", "Send it to Bob. Open Safari", "I need a flight, so open Safari",
    ])
    func somethingAsked(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("nil: a question before wants an answer", arguments: [
        "Che ore sono? Apri Safari", "Quanto costa? Apri Safari", "Cosa c'è scritto qui. Apri Safari", "Secondo te conviene, però apri Safari", "Hai finito? Apri Safari",
        "Perché non funziona? Apri Safari", "What time is it? Open Safari", "Sai chi ha vinto, però apri Safari",
    ])
    func question(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("nil: only on a condition, or later", arguments: [
        "Se piove, allora apri il meteo", "Quando ho finito, allora apri Safari", "Appena arrivo. Apri Safari", "Ok, quando torno. Ok. Apri Safari", "Dopo che ho mangiato, quindi apri Safari",
        "Domani se piove, allora apri il meteo", "Prima finisco, quindi apri Safari", "Non adesso, prima, però apri Safari", "Te lo dico io quando. Apri Safari",
        "Tra dieci minuti. Apri Safari", "Sono a casa, se mi va, ma apri Safari", "If it rains, so open Safari", "When I am back. Open Safari", "Non appena finisce, allora apri Safari",
        "Dopo, però apri Safari", "Non ora, ma apri Safari", "Lo faccio dopo. Apri Safari", "Not now, but open Safari",
    ])
    func condition(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("nil: somebody else's words, or a contrast", arguments: [
        "Mi ha detto: apri Safari", "Mi ha detto: sono stanco. Apri Safari", "Mi ha detto. Apri Safari", "Ha detto «sono qui. Apri Safari»", "Il titolo è. «Apri Safari»",
        "C'era scritto \"non ora. Apri Safari\"", "He said, so open Safari", "Non è avanti, ma indietro", "Non la scheda precedente, ma scheda successiva",
    ])
    func quoted(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("neither the filter, nor isPlainCommand, nor the Router looks at the end of a sentence", arguments: [
        "Devo uscire tra un'ora, però aprimi Safari", "Sono stanco, ma apri Spotify", "Ok, perché devo consegnarlo? Mi apri l'app meteo?",
    ])
    func onlyMeaning(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) != nil)
        #expect(!grammar.isPlainCommand(utterance))
        #expect(Router().route(utterance, snapshot: nil) == .planner)
        #expect(OpenMicFilter().judge(utterance, context: .init()) != .command)
    }
}

@Suite("«L'app X» after an opening verb")
struct NamedAsAppTests {
    private static let names: [(String, String)] = [
        ("Apri l'app meteo, grazie", "Weather"), ("apri l'app Note", "Notes"), ("Apri l'applicazione Calcolatrice", "Calculator"), ("Avvia l’app Spotify", "Spotify"),
        ("Aprimi un attimo l'app meteo", "Weather"), ("Mi apri l'app Foto?", "Photos"), ("Puoi aprire l'applicazione posta?", "Mail"), ("apri l'app Blender", "Blender"),
        ("open the weather app", "Weather"), ("Open the Blender app, please", "Blender"), ("Can you open the notes app?", "Notes"), ("apri l'app Visual Studio Code", "Visual Studio Code"),
        ("apri l'app meteo subito", "Weather"),
    ]

    @Test("is X", arguments: names)
    func named(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == [.open(app: app)])
    }

    @Test("not without a name, nor with something else", arguments: [
        "Apri l'app", "Apri l'applicazione", "Open the app", "Mi apri l'app?", "Apri l'app giusta", "Apri l'app della banca", "apri l'app che ti ho detto", "Apri l'app, Marco",
        "Apri l'app Marco", "Apri l'app meteo e dimmi se piove", "apri l'app a destra", "open the banking app", "Apri l'app Safari e cerca voli", "Mi apri l'app della banca?",
        "Apri l'app nuova", "Apri l'app meteo, poi Note",
    ])
    func refused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }
}
