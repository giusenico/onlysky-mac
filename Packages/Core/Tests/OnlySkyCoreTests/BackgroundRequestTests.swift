// «… in background» at the end of a sentence: a long task when it asks for work that Claude Code can do on its own, never for what plays,
// what is on the screen or what a picture shows.
import Testing
@testable import OnlySkyCore

@Suite("«In background» at the end of the sentence")
struct BackgroundRequestTests {
    @Test("a long task, without the marker", arguments: [
        ("riordina i download in background", "riordina i download"), ("Riordina i Download, in background.", "Riordina i Download"),
        ("Puoi riordinare i download in background, per favore?", "Puoi riordinare i download"), ("Mi riassumi i PDF nei download in background", "Mi riassumi i PDF nei download"),
        ("cerca i migliori hotel di Roma in background, grazie", "cerca i migliori hotel di Roma"), ("metti in ordine la scrivania in background", "metti in ordine la scrivania"),
        ("Rinomina le foto in Documenti/Vacanze in sottofondo", "Rinomina le foto in Documenti/Vacanze"), ("riordina la cartella Musica in background", "riordina la cartella Musica"),
        ("Sort my Downloads folder in the background", "Sort my Downloads folder"), ("Can you research the best e-bikes in the background, please?", "Can you research the best e-bikes"),
        ("Rename the photos in Documents/Holidays in the background", "Rename the photos in Documents/Holidays"), ("Tidy up my music folder in the background", "Tidy up my music folder"),
    ])
    func task(_ utterance: String, _ task: String) {
        #expect(Router().route(utterance, snapshot: nil) == .background(task))
    }

    @Test("an ordinary request", arguments: [
        "metti la musica in background", "fai partire una playlist in background", "crea una playlist rilassante in background", "cerca un video in background", "apri una nuova scheda in background",
        "crea una nuova finestra in background", "sposta la finestra in background", "lascia Spotify in background", "apri Safari in background", "c'è un rumore in background",
        "crea una slide con una foto in background", "cos'è quella cosa in background", "metti la musica in sottofondo", "cerca la musica in sottofondo", "riordina in background", "in background",
        "Play music in the background", "Open a new tab in the background", "Move this window to the background", "Remove the person in the background", "Find a song in the background",
        "Create a slide with a photo in the background", "What is that in the background", "Keep Spotify in the background", "There is a dog in the background", "Sort in the background",
    ])
    func ordinary(_ utterance: String) {
        if case .background(let task) = Router().route(utterance, snapshot: nil) { Issue.record("\(utterance) → \(task)") }
    }
}
