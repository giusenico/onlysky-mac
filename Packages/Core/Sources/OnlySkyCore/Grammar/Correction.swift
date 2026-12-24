// OnlySkyCore — words that change what a confirmation is about to do («no, scrivi domani», «cambia oggi con lunedì», «non a lui, a Marta»).
//
// They withdraw the open confirmation, so that OnlySky asks again with the corrected text; they never approve one. A yes, a bare «no» or
// «aspetta», a question, a remark and an order about something else leave the confirmation as it is: only the owner's hand answers it.
import Foundation

public enum Correction {
    public static func isMeant(_ utterance: String) -> Bool {
        isMeantInItalian(utterance) || EnglishCorrection.isMeant(utterance)
    }

    private static func isMeantInItalian(_ utterance: String) -> Bool {
        var rest = TextNormalizer.words(utterance)[...]
        // «Sì, ma togli il punto»: only what follows the «ma» counts; a yes alone is no correction.
        if let first = rest.first, yes.contains(first) || rest.starts(with: ["va", "bene"]) {
            guard let but = rest.firstIndex(where: { $0 == "ma" || $0 == "pero" || $0 == "but" }) else { return false }
            rest = rest[(but + 1)...]
        }
        var isRefused = false
        while let first = rest.first, leads.contains(first) || refusals.contains(first) {
            isRefused = isRefused || refusals.contains(first)
            rest = rest.dropFirst()
        }
        let words = OpenMicFilter.stripRequestPrefixes(rest, OpenMicTables.easedPrefixes).rest
        guard let verb = words.first else { return false }
        if elsewhere.isDisjoint(with: words), changes(verb, words.dropFirst(), isRefused: isRefused) { return true }
        guard !questions.contains(verb), !utterance.contains("?"), remarks.isDisjoint(with: words) else { return false }
        if insteadOf.contains(where: { TextNormalizer.words(utterance).joined(separator: " ").contains($0) }) { return true }
        // «Non a lui, a Marta», «non domani ma lunedì».
        if verb == "non", let what = words.dropFirst().first, points(what) {
            return words.contains("ma") || words.contains("bensi") || utterance.contains(",") && words.count > 3
        }
        guard isRefused, elsewhere.isDisjoint(with: words) else { return false }
        // «No, a Marta», «anzi lunedì», «no, quella parola toglila».
        return points(verb) || words.dropFirst().contains { word in changing.contains(where: word.hasPrefix) && !isDone(word) }
    }

    private static func changes(_ verb: String, _ after: ArraySlice<String>, isRefused: Bool) -> Bool {
        if verb == "piu" || verb == "meno" { return (1...4).contains(after.count) }
        if remaking.contains(verb) { return after.contains { ["piu", "meno", "senza", "con", "shorter", "longer"].contains($0) } }
        if changing.contains(where: verb.hasPrefix), !isDone(verb) { return !after.isEmpty || verb.hasSuffix("lo") || verb.hasSuffix("la") }
        if deleting.contains(verb) { return isRefused && !after.isEmpty || !textParts.isDisjoint(with: after) }
        if sending.contains(verb) { return isRefused && after.contains(where: toPerson.contains) }
        guard writing.contains(verb), !after.isEmpty else { return false }
        // «Scrivi a Luca che …» without a «no» before it is another message.
        return isRefused || !named.contains(verb) || !Dictation.writesToSomeone(([verb] + after).joined(separator: " "))
    }

    /// A person, a time, a place: what a correction puts in the place of something.
    private static func points(_ word: String) -> Bool {
        toPerson.contains(word) || times.contains(word) || word.allSatisfy(\.isNumber)
            || ["per", "con", "da", "dal", "dalle", "in", "entro", "for", "at", "on"].contains(word)
    }

    /// «Cambiato», «aggiunta»: told, not asked.
    private static func isDone(_ word: String) -> Bool {
        ["ato", "ata", "ati", "ate", "ito", "ita", "tto", "tta", "nto", "nta", "ed"].contains { word.hasSuffix($0) }
    }

    private static let yes: Set<String> = ["si", "ok", "okay", "certo", "perfetto", "giusto", "yes", "yeah"]
    private static let refusals: Set<String> = ["no", "anzi", "nope", "actually"]
    private static let leads: Set<String> = [
        "aspetta", "aspetti", "aspe", "scusa", "scusami", "ma", "pero", "allora", "ehm", "eh", "ah", "oh", "un", "attimo", "momento", "secondo",
        "po", "invece", "wait", "sorry", "but",
    ]
    private static let changing = [
        "cambia", "corregg", "togli", "levalo", "levala", "aggiung", "sostitui", "modific", "riscriv", "accorci", "allung", "traduc",
    ]
    private static let remaking: Set<String> = ["fallo", "falla", "falli", "falle", "rendilo", "rendila", "make"]
    private static let deleting: Set<String> = ["cancella", "cancellare", "elimina", "eliminare", "rimuovi", "leva", "levare"]
    private static let sending: Set<String> = ["mandalo", "mandala", "invialo", "inviala", "scrivilo", "scrivila"]
    private static let named: Set<String> = ["scrivi", "scrivere", "rispondi", "write", "reply"]
    private static let writing: Set<String> = named.union([
        "scrivici", "scrivigli", "scrivile", "metti", "mettici", "mettigli", "mettere", "digli", "dille", "usa", "usare", "put", "say",
    ])
    private static let textParts: Set<String> = [
        "frase", "frasi", "parola", "parole", "riga", "righe", "punto", "virgola", "nome", "emoji", "faccina", "saluto", "saluti", "firma",
        "parte", "testo", "inizio", "fine", "oggetto", "word", "line", "sentence",
    ]
    private static let toPerson: Set<String> = ["a", "ad", "al", "allo", "alla", "ai", "agli", "alle", "all", "to"]
    private static let times: Set<String> = [
        "oggi", "domani", "dopodomani", "stasera", "stamattina", "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica",
        "today", "tomorrow", "tonight", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    private static let insteadOf = ["invece di ", "invece che ", "al posto di ", "al posto del ", "al posto della ", "instead of "]
    /// Things that are not the text waiting: «metti la musica», «cambia scheda».
    private static let elsewhere: Set<String> = [
        "musica", "canzone", "canzoni", "brano", "playlist", "video", "film", "pausa", "play", "volume", "luminosita", "app", "applicazione",
        "finestra", "finestre", "scheda", "schede", "pagina", "sito", "promemoria", "evento", "calendario", "timer", "sveglia", "schermo",
        "schermata", "spotify", "youtube", "music", "song", "window", "tab", "reminder",
    ]
    private static let questions: Set<String> = ["come", "cosa", "che", "perche", "quando", "chi", "quanto", "quanti", "dove", "quale", "what", "why", "when", "who"]
    /// Said about it, or to somebody else.
    static let remarks: Set<String> = [
        "ok", "okay", "bene", "giusto", "giusta", "perfetto", "perfetta", "niente", "nulla", "tranquillo", "tranquilla", "calma", "grazie",
        "ho", "hai", "ha", "abbiamo", "sono", "sei", "era", "stavo", "dicevo", "parlavo", "credo", "penso", "so", "fa", "va",
    ]
}
