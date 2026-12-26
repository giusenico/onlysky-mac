// «Quando X fai Y» has in Italian the reach that "when X do Y" has in English: with a comma or without, either way round, for every kind of
// thing the Mac can wait for. And what only sounds like it is left alone.
import Testing
@testable import OnlySkyCore

private let nine = PlainAlert.Wait.at(SpokenClock(hour: 9))

@Suite("«Quando batto le mani gira la pagina»")
struct AlertItalianTests {
    @Test("Set by the Mac, with the order alone to carry out then", arguments: [
        ("quando batto le mani gira la pagina", PlainAlert.Wait.sound(.clap), "gira la pagina"), ("Quando batto le mani, gira la pagina.", .sound(.clap), "gira la pagina"), ("Gira la pagina quando batto le mani", .sound(.clap), "gira la pagina"),
        ("appena batto le mani volta pagina", .sound(.clap), "volta pagina"), ("gira pagina non appena batto le mani", .sound(.clap), "gira pagina"), ("ogni volta che batto le mani, gira la pagina", .sound(.clap), "gira la pagina"),
        ("gira la pagina ogni volta che batto le mani", .sound(.clap), "gira la pagina"), ("quando faccio un applauso salta la canzone", .sound(.clap), "salta la canzone"), ("quando fischio nascondi la finestra", .sound(.whistle), "nascondi la finestra"),
        ("chiudi Safari appena suona il telefono", .sound(.phone), "chiudi safari"),
        ("quando finisce il download riapri Safari", .downloadFinishes, "riapri safari"), ("apri i download quando il download è finito", .downloadFinishes, "apri i download"), ("apri i download appena ha finito di scaricare", .downloadFinishes, "apri i download"),
        ("abbassa il volume quando si apre Zoom", .appOpens("Zoom"), "abbassa il volume"), ("ferma la musica ogni volta che apro Zoom", .appOpens("Zoom"), "ferma la musica"), ("quando si avvia Zoom, ferma la musica", .appOpens("Zoom"), "ferma la musica"),
        ("riprendi la musica appena si chiude Zoom", .appQuits("Zoom"), "riprendi la musica"), ("quando Zoom viene chiuso riprendi la musica", .appQuits("Zoom"), "riprendi la musica"), ("pause the music when Zoom opens", .appOpens("Zoom"), "pause the music"),
        ("alle nove gira la pagina", nine, "gira la pagina"), ("gira la pagina alle nove", nine, "gira la pagina"), ("gira la pagina fra dieci minuti", .after(seconds: 600), "gira la pagina"), ("quando sono le nove apri Spotify", nine, "apri spotify"),
        ("apri Spotify appena sono le nove", nine, "apri spotify"), ("when it's nine open Spotify", nine, "open spotify"),
    ])
    func acts(_ said: String, _ wait: PlainAlert.Wait, _ order: String) {
        #expect(AlertPhrases.isForLater(said))
        #expect(AlertPhrases.order(in: said) == order)
        #expect(PlainAlert(said) == PlainAlert(wait: wait, purpose: .act))
    }

    @Test("What only the planner can watch for is for later too", arguments: [("quando arrivo in fondo gira la pagina", "gira la pagina"), ("quando ho finito di leggere gira la pagina", "gira la pagina"), ("gira la pagina quando dico avanti", "gira la pagina")])
    func planned(_ said: String, _ order: String) { #expect(AlertPhrases.isForLater(said) && AlertPhrases.order(in: said) == order && PlainAlert(said) == nil) }

    @Test("Good manners, questions, facts and what is said to somebody else are not", arguments: [
        "quando sei pronto apri Safari", "quando sei pronto gira la pagina", "gira la pagina quando puoi", "quando vuoi scrivi a Marta", "dimmi quando è nato Dante", "quando finisce il film?", "quando finisce il film", "gira la pagina",
        "quando passa il treno", "quando suona la sveglia mi alzo", "quando gira la ruota", "quando si gira la pagina si sente un rumore", "come si gira la pagina quando batto le mani", "mi gira la testa quando mi alzo",
        "quando arrivi in fondo gira a destra", "gira a destra quando arrivi al semaforo", "quando la canzone salta mi arrabbio", "se sono le nove apri Spotify",
    ])
    func leftAlone(_ said: String) { #expect(!AlertPhrases.isForLater(said) && AlertPhrases.order(in: said) == nil && PlainAlert(said) == nil) }

    @Test("In any doubt the Mac sets nothing alone", arguments: [
        "ogni volta che sono le nove apri Spotify", "quando batto le mani gira la pagina e avvisami", "quando batto le mani non girare la pagina", "apri Safari quando il download finisce e poi chiudi Mail", "gira la pagina quando arrivano le nove",
    ])
    func doubts(_ said: String) { #expect(PlainAlert(said) == nil) }
}
