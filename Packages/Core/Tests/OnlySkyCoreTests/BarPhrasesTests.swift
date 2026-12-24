// Where OnlySky's bar goes and how big its words are, said in the owner's words; a sentence about anything else is never one.
import Testing
@testable import OnlySkyCore

@Suite("Where OnlySky writes, and how big, said by voice")
struct BarPhrasesTests {
    private static let moves: [(String, BarCommand)] = [
        ("Spostati in alto a destra", .move(row: .top, side: .right)), ("mettiti in alto a sinistra per favore", .move(row: .top, side: .left)),
        ("OnlySky, puoi spostarti in basso a destra?", .move(row: .bottom, side: .right)), ("Mettiti sempre in alto", .move(row: .top, side: nil)),
        ("Mettiti in basso al centro", .move(row: .bottom, side: .centre)), ("Spostati un po' a destra", .move(row: nil, side: .right)),
        ("Le risposte mettile in alto a destra", .move(row: .top, side: .right)), ("Voglio le risposte in alto a sinistra", .move(row: .top, side: .left)),
        ("Scrivimi le risposte sempre in basso a sinistra", .move(row: .bottom, side: .left)), ("Sposta la risposta in cima allo schermo", .move(row: .top, side: nil)),
        ("La tua barra mettila in fondo a destra", .move(row: .bottom, side: .right)), ("Preferisco che ti metti nell'angolo in alto a destra", .move(row: .top, side: .right)),
        ("D'ora in poi stai in alto a destra", .move(row: .top, side: .right)), ("Put your replies in the top right corner", .move(row: .top, side: .right)),
        ("Move yourself to the bottom left", .move(row: .bottom, side: .left)), ("Scrivi la tua risposta in alto", .move(row: .top, side: nil)),
        ("Voglio le risposte in alto", .move(row: .top, side: nil)), ("Sposta la risposta in alto", .move(row: .top, side: nil)),
    ]
    private static let others: [(String, [BarCommand])] = [
        ("Spostati", [.aside]), ("OnlySky spostati un attimo", [.aside]), ("Togliti di mezzo", [.aside]), ("Mi copri", [.aside]), ("Mi stai coprendo il testo", [.aside]),
        ("Mi copri quello che sto leggendo", [.aside]), ("Spostati, mi copri la pagina", [.aside]), ("Stai coprendo il pulsante", [.aside]),
        ("Resta lì", [.stay]), ("Rimani dove sei", [.stay]), ("Stai sempre lì", [.stay]),
        ("Torna al tuo posto", [.back]), ("Mettiti dove vuoi", [.automatic]), ("Le risposte mettile dove vuoi tu", [.automatic]), ("Spostati in automatico", [.automatic]),
        ("Scegli tu dove metterti", [.automatic]),
        ("Scrivi le risposte più grandi", [.bigger]), ("Ingrandisci la risposta", [.bigger]), ("Fatti più grande", [.bigger]), ("Voglio le risposte più grandi", [.bigger]),
        ("Rendi le tue scritte più grandi", [.bigger]), ("Non riesco a leggerti", [.bigger]), ("Non riesco a leggere bene le risposte", [.bigger]), ("Non ti leggo bene", [.bigger]),
        ("Ingrandisci il testo delle risposte", [.bigger]), ("Make your replies bigger", [.bigger]),
        ("Le risposte più piccole", [.smaller]), ("Rimpicciolisci le risposte", [.smaller]), ("Fatti un po' più piccolo", [.smaller]), ("Fai le risposte meno grandi", [.smaller]),
        ("Risposte a grandezza normale", [.standardSize]), ("Torna alla tua grandezza normale", [.standardSize]), ("Rimetti le risposte come prima", [.automatic, .standardSize]),
        ("Mettiti in alto a destra e fatti più grande", [.move(row: .top, side: .right), .bigger]),
    ]

    @Test("a place", arguments: moves)
    func place(_ said: String, _ command: BarCommand) { #expect(BarPhrases.commands(said) == [command]) }

    @Test("the rest: out of the way, there, by itself, the size", arguments: others)
    func rest(_ said: String, _ commands: [BarCommand]) { #expect(BarPhrases.commands(said) == commands) }

    @Test("Anything else is not for the bar", arguments: [
        "", "in alto a destra", "vai in alto", "torna in alto", "scorri in basso", "torna su", "sposta la finestra a destra", "metti la finestra in alto a sinistra",
        "spostala in alto a destra", "mettilo al centro", "spostati su Safari", "mettiti al lavoro", "mettiti comodo", "stai zitto", "stai tranquillo", "fatti un caffè",
        "ingrandisci", "ingrandisci la foto", "più grande", "rendi il titolo più grande", "la barra degli strumenti mettila in alto", "sposta la barra in basso",
        "non spostarti", "non metterti in alto", "rispondi a Marta che sono in alto a destra", "scrivi la risposta a Marta", "metti la risposta di Marta in alto",
        "leggi la risposta", "la risposta è in alto a destra", "qual è la risposta più grande", "spostati in alto e in basso", "mettiti a destra e a sinistra",
        "resta", "stai", "torna", "torna indietro", "scegli tu", "dove vuoi", "come prima", "apri Note e mettiti in alto", "voglio la risposta", "scrivi più grande",
        "scrivi la risposta qui sotto", "scrivi la risposta sotto", "scrivi la risposta in alto", "metti la risposta in fondo", "metti il testo della risposta al centro",
        "mostrami le risposte sotto", "mostrami la risposta", "scrivi a Marta: mi copri il turno di domani?", "chiedi a Luca se mi copri sabato", "mi copri le spalle",
        "fatti sentire", "non riesco a leggere", "non riesco a leggere la mail", "alza la voce", "spostati a venerdì", "torna alla grandezza normale", "ingrandisci il testo",
    ])
    func notForTheBar(_ said: String) { #expect(BarPhrases.commands(said) == []) }

    @Test("Certain without its name: its replies are named, or the corner is", arguments: [
        ("Voglio le risposte in alto a sinistra", true), ("Mettiti in alto a destra", true), ("Scrivi le risposte più grandi", true), ("Non riesco a leggere bene le risposte", true),
        ("Spostati", false), ("Spostati a destra", false), ("Mi stai coprendo il testo", false), ("Fatti più grande", false), ("Resta lì", false), ("Apri Note", false),
        ("Voglio le tue risposte in alto", true), ("Metti le risposte in fondo", false), ("Scrivi la risposta più grande", false), ("Scrivi la tua risposta più grande", true),
    ])
    func certain(_ said: String, _ isCertain: Bool) { #expect(BarPhrases.isUnmistakable(said) == isCertain) }
}
