// «Mostra i numeri», and what a number means while they are over the controls.
import Testing
@testable import OnlySkyCore

@Suite("Numbers over the controls, said by voice")
struct NumberPhrasesTests {
    @Test("Shown, kept, hidden", arguments: [
        ("Mostra i numeri", NumbersCommand.show), ("mostrami i numeri", .show), ("OnlySky, mostra i numeri per favore", .show), ("Fammi vedere i numeri.", .show),
        ("Puoi mostrarmi i numeri?", .show), ("Metti i numeri sui pulsanti", .show), ("mostra i numeri sullo schermo", .show), ("mostra di nuovo i numeri", .show),
        ("Show numbers", .show), ("show me the numbers", .show), ("Can you show the numbers, please?", .show), ("show numbers on the screen", .show),
        ("Tieni i numeri", .keep), ("lascia i numeri", .keep), ("tieni su i numeri", .keep), ("mostra sempre i numeri", .keep), ("Keep the numbers", .keep), ("keep numbers on", .keep),
        ("leave the numbers on", .keep), ("always show numbers", .keep),
        ("Nascondi i numeri", .hide), ("togli i numeri", .hide), ("via i numeri", .hide), ("basta numeri", .hide), ("leva i numeri dallo schermo", .hide),
        ("Hide numbers", .hide), ("hide the numbers", .hide), ("take the numbers away", .hide), ("remove the numbers", .hide),
        ("Altri numeri", .more), ("mostrami gli altri numeri", .more), ("i numeri successivi", .more), ("OnlySky, altri numeri per favore", .more), ("More numbers", .more), ("show me the next numbers", .more),
        ("I numeri di prima", .previous), ("torna ai numeri di prima", .previous), ("numeri precedenti", .previous), ("The previous numbers", .previous), ("go back to the previous numbers", .previous),
    ])
    func command(_ said: String, _ command: NumbersCommand) { #expect(NumberPhrases.command(said) == command) }

    @Test("Other numbers are a request like any other", arguments: [
        "", "i numeri", "numbers", "mostra i numeri di telefono", "mostra i numeri delle vendite", "mostrami i numeri di Marta", "show me the numbers for March", "apri Numbers",
        "togli i numeri dalla tabella", "remove the numbers from the list", "tieni i numeri e cancella il resto", "non mostrare i numeri", "don't show numbers", "somma i numeri",
        "nascondi i numeri di riga", "perché mostra i numeri", "scrivi mostra i numeri", "lascia i numeri a Marta", "mostra il numero", "show line numbers",
        "altri numeri di telefono", "servono altri numeri", "i numeri di prima erano sbagliati", "gli altri", "more numbers for March", "we need more numbers",
    ])
    func otherCommand(_ said: String) { #expect(NumberPhrases.command(said) == nil) }

    @Test("A number presses, in digits or in words", arguments: [
        ("12", 12), ("12.", 12), ("Dodici", 12), ("dodici!", 12), ("il dodici", 12), ("L'otto", 8), ("l'undici.", 11), ("il numero 12", 12), ("numero dodici", 12), ("sul 7", 7),
        ("uno", 1), ("sei", 6), ("ventuno", 21), ("ventidue", 22), ("venti due", 22), ("ventotto", 28), ("trentatré", 33), ("trentotto", 38), ("quarantuno", 41), ("settantanove", 79), ("80", 80),
        ("novantanove", 99), ("diciassette", 17), ("dodici, per favore", 12), ("ok, dodici", 12), ("OnlySky, dodici", 12),
        ("Twelve", 12), ("number twelve", 12), ("the twelve", 12), ("twenty-one", 21), ("twenty one", 21), ("seventy nine", 79), ("one", 1), ("twelve please", 12), ("forty", 40), ("fourteen", 14),
        ("Clicca 12", 12), ("clicca sul dodici", 12), ("premi il dodici", 12), ("Puoi cliccare il dodici?", 12), ("seleziona il numero tre", 3), ("apri il 5", 5), ("tocca il 9", 9), ("vai sul 4", 4), ("vai al 4", 4),
        ("click twelve", 12), ("click on number twelve", 12), ("press 12", 12), ("can you tap the twelve?", 12), ("open three", 3),
    ])
    func press(_ said: String, _ number: Int) { #expect(NumberPhrases.order(said) == .press(number)) }

    @Test("Double click, right click, drag", arguments: [
        ("Doppio clic sul dodici", NumberOrder.doubleClick(12)), ("fai doppio click sul 12", .doubleClick(12)), ("doppio clic 12", .doubleClick(12)), ("clicca due volte sul dodici", .doubleClick(12)),
        ("clicca il dodici due volte", .doubleClick(12)), ("double click twelve", .doubleClick(12)), ("double-click on 12", .doubleClick(12)), ("click twelve twice", .doubleClick(12)),
        ("clic destro sul dodici", .rightClick(12)), ("clicca col destro sul 12", .rightClick(12)), ("clicca con il tasto destro sul dodici", .rightClick(12)), ("tasto destro sul 12", .rightClick(12)),
        ("clicca il 12 col tasto destro", .rightClick(12)), ("right click twelve", .rightClick(12)), ("right-click on the 12", .rightClick(12)),
        ("Trascina il tre sul nove", .drag(3, onto: 9)), ("trascina 3 su 9", .drag(3, onto: 9)), ("sposta il tre nel ventidue", .drag(3, onto: 22)), ("porta il 3 sopra il 9", .drag(3, onto: 9)),
        ("drag three onto nine", .drag(3, onto: 9)), ("drag 3 to 9", .drag(3, onto: 9)), ("move number three to number nine", .drag(3, onto: 9)), ("trascina il venti due sul trenta uno", .drag(22, onto: 31)),
    ])
    func gestures(_ said: String, _ order: NumberOrder) { #expect(NumberPhrases.order(said) == order) }

    @Test("Anything around the number and it is not an order", arguments: [
        "", "zero", "0", "007", "1000", "un", "una", "dodici?", "12?", "twelve?", "dodici euro", "sono le dodici", "alle dodici", "al dodici", "nel dodici", "tra dodici minuti", "12:30", "12,5", "3 9", "dodici tredici", "dieci due",
        "clicca", "clicca Invia", "premi invio", "clicca il terzo", "pagina 12", "riga dodici", "scorri giù di 5", "abbiamo dodici ospiti", "sei pronto", "sei tu", "ne voglio due", "one more",
        "one of them", "to twelve", "for", "twelve o'clock", "non cliccare il dodici", "don't click twelve", "scrivi dodici", "type twelve", "trascina il tre", "trascina il tre sul Cestino",
        "drag three", "trascina il tre sul nove e poi clicca", "clicca il dodici e il tredici", "volume 20", "due volte", "vai", "nove su dieci", "apri due schede", "clicca due volte", "clicca tre volte sul 5",
    ])
    func otherOrder(_ said: String) { #expect(NumberPhrases.order(said) == nil) }

    @Test("What was heard so far may only be the first half of a longer number", arguments: [
        ("venti", true), ("20", true), ("twenty", true), ("clicca il trenta", true), ("drag three onto twenty", true),
        ("dodici", false), ("12", false), ("1", false), ("ventidue", false), ("22", false), ("nineteen", false), ("tre", false), ("clicca il dodici", false), ("clicca", false),
    ])
    func unfinished(_ said: String, _ mayGoOn: Bool) { #expect(NumberPhrases.mayGoOn(said) == mayGoOn) }
}
