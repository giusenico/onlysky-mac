// What people say to each other with the words of windows, keys, sites, volume and scrolling: near an open microphone none of it is an order.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("Talk at home with the words of the instant commands")
struct HomeTalkTests {
    @Test("Italian", arguments: [
        // Windows, spaces, light, folders.
        "Chiudi la finestra che fa freddo", "Metti la sedia a sinistra", "Sposta la macchina a destra", "Apri i documenti che ti ho dato", "Alza la luce in salotto", "La scrivania è piena di roba", "Vai alla prossima fermata", "Fai una foto allo schermo della tv",
        // Sites.
        "Hai visto quel video su YouTube?", "L'ho comprato su Amazon", "Guarda su Google Maps quanto ci vuole", "Mi ha scritto su WhatsApp", "Il sito di Trenitalia non va", "Vai su da tua madre", "Apri Netflix sulla tv?", "Ho aperto Gmail stamattina",
        // Keys and corrections.
        "Premi il campanello", "Premi più forte", "Schiaccia l'aglio", "Il comando ce l'ha tuo padre", "Cancella tutto dalla lavagna", "Togli i piatti", "Hai cancellato l'ultima parola che hai detto?", "Il grassetto non mi piace", "Spazio, ultima frontiera",
        "Scegli l'opzione due", "Invio tutto domani", "Cancella Marco dalla lista", "Vai a capo tavola",
        // Again, more.
        "Ancora un po' di pasta?", "Ancora tu?", "Di più non posso fare", "Ne voglio altre due", "Un'altra volta ti racconto", "Ripeti quello che hai detto", "Fallo smettere",
        // Volume and music.
        "Abbassa la voce", "Abbassa la televisione", "Più piano con quella radio", "La prossima canzone è bellissima", "Facciamo una pausa", "Pausa pranzo alle due", "Metti in pausa la lavatrice", "È muto come un pesce", "Che bella musica", "Alza il volume della tv in cucina",
        // Scrolling.
        "Continua a mangiare", "Vai piano con la macchina", "Parla più piano", "Il tempo scorre lentamente", "Torna su in camera", "Cammina più veloce", "Lascia scorrere l'acqua",
        // The page, writing, closing.
        "Torna su a prendere le chiavi", "Più forte!", "Torna all'inizio", "Risali in macchina", "Scendi ancora un gradino", "Stampa quella foto per la nonna", "Copia tutto dal quaderno", "Cancella tutto", "Vai in fondo alla strada", "Passa alla prossima domanda", "Ho chiuso Safari", "Riaggancia, ci sentiamo dopo", "Ripeti, non ho sentito",
    ])
    func italian(_ sentence: String) { check(sentence) }

    @Test("English", arguments: [
        "Close the window, it's freezing", "Move the chair to the left", "Put the car on the right", "Turn up the lights in the kitchen", "The desk is full of stuff", "Take a picture of the tv screen",
        "Did you see that video on YouTube?", "I bought it on Amazon", "She wrote to me on WhatsApp", "Netflix is down again", "Go to your mother",
        "Press the doorbell", "Hit the brakes", "Push harder", "He's in command", "Delete my number", "I need some space", "Option two is better", "Remove the last two plates", "Bold choice",
        "Some more pasta?", "Not again", "One more thing", "I want two more", "Repeat what you said", "More or less",
        "Lower your voice", "Turn down the tv in the kitchen", "The next song is my favourite", "Let's take a pause", "What a nice song", "Skip lunch today", "He went quiet",
        "Keep walking", "Drive slowly", "Speak slower please, Tom", "Time goes slowly", "Go up to your room", "Run faster",
        "Print it for me at work", "Copy everything from the board", "Delete everything", "He's back up on the roof", "Louder, I can't hear you",
    ])
    func english(_ sentence: String) { check(sentence) }

    private func check(_ sentence: String) {
        #expect(OpenMicFilter().judge(sentence, context: OpenMicContext()) != .command)
        #expect(!InstantGrammar().isPlainCommand(sentence))
        #expect(RepeatPhrases.actions(sentence, after: [.scroll(.down, amount: 3)]) == nil)
        #expect(SteadyScroll.change(sentence) == nil && SteadyScroll.start(sentence) == nil)
    }
}
