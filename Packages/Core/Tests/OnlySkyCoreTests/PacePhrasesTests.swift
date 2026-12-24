// How fast OnlySky moves, said in the owner's words; the speed of anything else (a video, a game, a voice) is never one.
import Testing
@testable import OnlySkyCore

@Suite("How fast OnlySky moves, said by voice")
struct PacePhrasesTests {
    private static let said: [(String, PaceCommand)] = [
        ("Vai più veloce", .faster), ("OnlySky, vai più veloce per favore", .faster), ("Puoi andare un po' più veloce?", .faster), ("Muoviti più in fretta", .faster),
        ("Lavora più velocemente", .faster), ("D'ora in poi vai più veloce", .faster), ("Vai meno piano", .faster), ("Vai troppo piano", .faster),
        ("Muovi il puntatore più veloce", .faster), ("Aumenta la tua velocità", .faster), ("Go faster", .faster),
        ("Vai più piano", .slower), ("Muoviti più lentamente", .slower), ("Vai un po' più lento", .slower), ("Vai meno veloce", .slower), ("Vai troppo veloce", .slower),
        ("Muovi il puntatore più piano", .slower), ("Con più calma, vai più piano", .slower), ("Go slower", .slower), ("Rallenta il puntatore", .slower), ("Velocizza il cursore", .faster),
        ("Aumenta la velocità del puntatore", .faster), ("Abbassa la tua velocità", .slower),
        ("Torna alla tua velocità normale", .standard), ("Vai a velocità normale", .standard), ("Muoviti a velocità normale", .standard),
    ]

    @Test("faster, slower, as before", arguments: said)
    func pace(_ said: String, _ command: PaceCommand) { #expect(PacePhrases.command(said) == command) }

    @Test("Anything else is not about it", arguments: [
        "", "più veloce", "più piano", "veloce", "accelera", "rallenta", "velocità normale", "prosegui e più veloce", "metti il video più veloce", "manda il video più veloce",
        "vai più veloce con il video", "fai andare più veloce la canzone", "parla più piano", "parla più veloce", "abbassa la voce", "leggi più piano", "scorri più piano",
        "scorri più veloce", "vai piano", "vai avanti", "vai su Safari", "vai alla pagina più veloce", "lancia lo speed test", "è una buona velocità", "aumenta la velocità",
        "rendi il puntatore del mouse più veloce", "aumenta la velocità del mouse", "non andare più veloce", "vai più veloce e poi più piano", "vai più veloce di Marta",
        "scrivi a Marta di andare più piano", "gioca più veloce", "perché vai più piano", "quanto vai veloce", "vai a 2x",
        "abbassa il cursore", "alza il puntatore", "abbassa un po' il puntatore", "aumenta il puntatore", "riduci il cursore",
    ])
    func other(_ said: String) { #expect(PacePhrases.command(said) == nil) }

    @Test("Of OnlySky alone, or perhaps of what is playing", arguments: [
        ("Muoviti più in fretta", true), ("Lavora più velocemente", true), ("Torna alla tua velocità normale", true), ("Muovi il puntatore più piano", true),
        ("Vai più veloce", false), ("OnlySky, vai più piano", false), ("Go faster", false), ("Vai a velocità normale", false),
    ])
    func itself(_ said: String, _ isItself: Bool) { #expect(PacePhrases.namesItself(said) == isItself) }

    @Test("A task about something with a speed of its own", arguments: [
        ("Metti il video di Marta", true), ("gioca a dama", true), ("cerca ventuno grammi il film", true), ("fai partire un podcast", true), ("apri YouTube", true),
        ("apri Note e scrivi ciao", false), ("prenota un tavolo", false),
    ])
    func plays(_ task: String, _ plays: Bool) { #expect(PacePhrases.isAboutSomethingThatPlays(task) == plays) }
}
