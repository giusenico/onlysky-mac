// What is left of Italian in a text that should be in English: common words, accented vowels, « ».
import Foundation

enum ItalianLeft {
    /// Common Italian words that are not English ones too ("per", "come", "due" are).
    private static let words: Set<String> = [
        "il", "lo", "la", "gli", "le", "un", "uno", "una", "di", "da", "del", "dello", "della", "dell", "dei", "degli", "delle", "al", "allo", "alla", "ai",
        "agli", "alle", "dal", "dalla", "nel", "nella", "nello", "sul", "sulla", "sullo", "con", "che", "chi", "cosa", "non", "è", "e", "ed", "o", "ma", "se", "si",
        "sì", "ci", "mi", "ti", "vi", "ho", "hai", "ha", "sono", "sei", "siamo", "era", "questo", "questa", "quello", "quella", "quel", "più", "già", "poi", "prima",
        "dopo", "ora", "adesso", "ancora", "sempre", "nulla", "niente", "nessun", "nessuna", "nessuno", "tutto", "tutti", "azione", "azioni", "schermo", "finestra",
        "app non", "chiave", "permesso", "conferma", "confermi", "riprova", "errore", "risposta", "richiesta", "utente", "voce", "lavagna", "compito", "scorri",
        "apri", "aperta", "aperto", "chiudi", "scrivi", "clicca", "premi", "fermato", "interrotto", "annullato", "riesco", "posso", "puoi", "vuoi", "sto", "sta",
        "costo", "tempo", "testo", "elemento", "pulsante", "campo", "tasto", "righe", "riga", "segno", "segni", "secondi", "minuti", "usa", "uso", "senza", "fatto",
        "aperte", "primo", "piano", "rimosso", "valido", "impostazioni", "microfono", "lingua", "modello", "troppo", "troppe", "manca", "serve", "vedi", "vedo", "detto", "dillo", "parola", "frase",
    ]

    static func found(in text: String) -> [String] {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init).filter(words.contains)
        let signs = text.filter { "«»àèéìòùÈ".contains($0) }.map(String.init)
        return words + signs
    }
}
