// «Togli i segni», «cancella i disegni», «pulisci lo schermo»: what OnlySky drew over the apps goes, with no model asked. Anything that
// names one thing among them, or something else, is a request like any other.
import Testing
@testable import OnlySkyCore

@Suite("Taking away what is drawn, said in words")
struct DrawingPhrasesTests {
    @Test("the whole of it", arguments: [
        "Togli i segni", "togli tutti i segni", "Togli i segni dallo schermo, per favore", "OnlySky, puoi togliere i segni?", "cancella i disegni", "Cancella tutti i disegni",
        "Pulisci lo schermo", "ripulisci lo schermo", "ok, ora togli i disegni", "leva i segni", "nascondi i segni", "elimina i tuoi disegni", "togli il segno",
        "via i segni", "toglimi quei segni", "togli i segni che hai fatto", "togli quello che hai disegnato", "cancella tutto quello che hai disegnato",
        "clear the screen", "remove the marks", "Clear all the drawings, please",
    ])
    func clears(_ said: String) { #expect(DrawingPhrases.clears(said)) }

    @Test("anything else", arguments: [
        "", "togli", "i segni", "schermo", "togli lo schermo intero", "togli la freccia", "togli il cerchio rosso", "cancella tutto", "cancella", "pulisci", "pulisci la scrivania",
        "togli la scheda", "chiudi la scheda", "elimina la lista", "cancella i disegni del bambino", "togli i segni e apri Safari", "non togliere i segni", "togli i segni di punteggiatura",
        "cancella il disegno in Excalidraw", "pulisci lo schermo del telefono", "registra lo schermo", "togli il segno più", "cancella quello che hai scritto",
    ])
    func others(_ said: String) { #expect(!DrawingPhrases.clears(said)) }

    @Test("Certain even while the live board draws: the marks or the screen are named, not a drawing", arguments: [
        ("togli i segni", true), ("pulisci lo schermo", true), ("cancella i disegni", false), ("togli quello che hai disegnato", false), ("togli la freccia", false),
    ])
    func certain(_ said: String, _ isCertain: Bool) { #expect(DrawingPhrases.isUnmistakable(said) == isCertain) }
}
