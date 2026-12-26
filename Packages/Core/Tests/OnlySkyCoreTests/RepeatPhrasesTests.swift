// «Ancora», «altre due volte», "again", "a bit more": what they do again, and what they never do.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let scroll = Action.scroll(.down, amount: 3)
private let down = Action.key(chord([], "down"))

@Suite("The last step once more")
struct RepeatPhrasesTests {
    @Test("once more, as it was", arguments: [
        "Ancora", "Ancora!", "ancora una volta", "Un'altra volta", "Di nuovo", "Ancora un po'", "Un altro po'", "Di più", "Un po' di più", "Ancora di più", "Rifallo", "Fallo di nuovo", "Ancora, per favore", "Dai, ancora",
        "Again", "Once more", "One more time", "More", "A bit more", "A little more", "Do it again", "Do that again", "Again, please", "Some more please",
    ])
    func once(_ utterance: String) {
        #expect(RepeatPhrases.actions(utterance, after: [scroll]) == [scroll])
        #expect(RepeatPhrases.actions(utterance, after: [down, down, down]) == [down, down, down])
    }

    @Test("a number counts the single step", arguments: [
        ("Altre due volte", 2), ("Ancora due volte", 2), ("Ancora tre", 3), ("Fallo altre quattro volte", 4), ("Ancora altre due volte", 2), ("Fallo cinque volte", 5), ("Altre 3 volte", 3), ("Altre cinquanta volte", 20),
        ("Two more times", 2), ("Three more", 3), ("Again three times", 3), ("Do it four more times", 4), ("Twice more", 2), ("Do that 5 times", 5), ("Five times more", 5),
    ])
    func counted(_ utterance: String, _ count: Int) {
        #expect(RepeatPhrases.actions(utterance, after: [scroll]) == Array(repeating: scroll, count: count))
        #expect(RepeatPhrases.actions(utterance, after: [down, down, down]) == Array(repeating: down, count: count))
    }

    @Test("something else", arguments: [
        "Ancora tu", "Ancora non lo so", "Non ancora", "Due volte", "Tre", "Più tardi", "Altre due birre", "Le altre volte", "Ancora scale", "Continua", "Di più non posso", "Basta", "Ripeti con me", "Ancora zero volte",
        "Not again", "Never again", "More coffee", "No more", "Two times", "Three", "More or less", "Again and again he said", "One more thing", "Repeat after me", "Do it", "Fallo", "",
    ])
    func other(_ utterance: String) {
        #expect(RepeatPhrases.actions(utterance, after: [scroll]) == nil)
    }

    @Test("never what sends, closes, opens, presses or pastes", arguments: [
        Action.key(chord([], "return")), .key(chord([.cmd], "return")), .key(chord([.cmd], "w")), .key(chord([.cmd], "q")), .key(chord([.cmd], "v")), .key(chord([.cmd], "delete")), .key(chord([.cmd], "x")), .key(chord([.cmd], "n")),
        .key(chord([], "space")), .key(chord([], "escape")), .key(chord([], "a")), .key(chord([.cmd], "left")), .key(chord([.cmd, .shift], "3")), .open(app: "Safari"), .press(3), .type(element: nil, text: "ciao"), .scroll(.up, amount: 2, modifiers: [.cmd]),
    ])
    func harmful(_ action: Action) {
        #expect(!RepeatPhrases.isHarmless(action))
        #expect(RepeatPhrases.actions("ancora", after: [action]) == nil)
        #expect(RepeatPhrases.actions("ancora", after: [scroll, action]) == nil)
        #expect(RepeatPhrases.actions("ancora", after: []) == nil)
    }

    @Test("what the grammar does step by step can be done again", arguments: [
        "scorri giù", "scroll up", "premi giù tre volte", "premi pagina giù", "premi tab", "annulla", "undo", "rifai", "ingrandisci", "zoom out", "torna indietro", "scheda successiva", "prossima scheda", "alza la luminosità", "brightness down",
        "cancella l'ultima parola", "prossima scrivania", "next desktop",
    ])
    func steps(_ utterance: String) throws {
        let steps = try #require(InstantGrammar().match(utterance))
        #expect(RepeatPhrases.actions("ancora", after: steps) == steps)
    }
}
