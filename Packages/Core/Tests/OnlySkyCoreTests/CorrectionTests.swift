// What withdraws an open confirmation: a real correction, and nothing else.
import Testing
@testable import OnlySkyCore

@Suite("Correction of what is waiting for a confirmation")
struct CorrectionTests {
    @Test("Corrections", arguments: [
        "No, scrivi va bene domani e basta.", "Anzi metti lunedì", "Cambia domani con lunedì", "Non a lui, a Marta", "No, a Marta",
        "Aspetta, togli l'ultima frase", "Sì, ma togli il punto esclamativo", "Correggi il nome, è Marta", "Aggiungi che arrivo tardi",
        "No, mandalo a Marta", "Non domani ma lunedì", "Invece di domani metti lunedì", "Anzi lunedì", "No, alle dieci", "Fallo più corto",
        "Più formale", "Puoi cambiare oggi con domani?", "Riscrivilo", "Scrivi che arrivo alle otto", "Digli che arrivo tardi",
        "Cancella l'ultima parola", "No quella parola toglila", "No, write see you tomorrow",
    ])
    func corrects(_ said: String) {
        #expect(Correction.isMeant(said), "\(said)")
    }

    @Test("A yes, a bare no, a question, a remark, another order", arguments: [
        "Sì, invia pure", "Sì", "Ok manda", "Va bene, invia", "Conferma", "Invia", "Clicca invia", "Perfetto", "No", "No no", "Aspetta",
        "Aspetta un attimo", "Aspetta che controllo", "No, va bene così", "No, per me è ok", "No, invialo pure", "Fallo pure",
        "A chi lo stai mandando?", "Che ore sono?", "No, che ore sono?", "Metti la musica", "Cambia canzone", "Togli il volume",
        "Aggiungi un promemoria per domani", "Scrivi a Luca che arrivo", "Apri Spotify", "Scusa, stavo parlando con lui",
        "L'ho già cambiato io", "No, a lui non l'ho detto", "Cambiato", "Non lo so", "Togli", "", "...",
    ])
    func leaves(_ said: String) {
        #expect(!Correction.isMeant(said), "\(said)")
    }
}
