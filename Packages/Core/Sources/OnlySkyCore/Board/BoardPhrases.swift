// OnlySkyCore — the sentences that open the live board, and the few that command it while it is up.
//
// Opening: a verb of making, then what is to be made («fammi uno schema…», «disegna una mappa mentale…», «apri la lavagna»). What follows says
// whether to draw that at once («…del ciclo dell'acqua») or to listen («…mentre parlo», or nothing). A schema asked for inside an app or a
// file («…in Keynote»), or of something on the screen («…di questa pagina»), is not the board's: the planner does that.
//
// Commands are whole sentences from short lists: while the board draws, anything else that is said is material for it, so «poi il cliente
// annulla l'ordine» must never undo. The ones that could be about something else count only while it draws.

public enum BoardOpening: Equatable, Sendable {
    /// Draw what will be said from now on.
    case listening
    /// The sentence itself says what to draw; then the same.
    case subject
}

public enum BoardCommand: Equatable, Sendable {
    case close, stop, resume, clear, undo, copy
}

public enum BoardPhrases {
    /// What `utterance` asks the board for; nil when it is not a request for a board. `isApp`: whether a normalized word is the name of an app.
    public static func opening(_ utterance: String, isApp: (String) -> Bool = { _ in false }) -> BoardOpening? {
        let all = TextNormalizer.words(utterance)
        if EnglishBoard.opens(all) { return EnglishBoard.opening(all, isApp: isApp) }
        if let english = EnglishBoard.opening(all, isApp: isApp) { return english }
        var words = withoutCourtesy(all)[...]
        if openers.contains(words.first ?? "") {
            words = words.dropFirst()
            words = words.drop { determiners.contains($0) }
            guard words.first == "lavagna" || words.first == "whiteboard" else { return nil }
            let rest = words.dropFirst().joined(separator: " ")
            return rest.isEmpty || isLive(rest) ? .listening : nil
        }
        guard let verb = words.popFirst() else { return nil }
        var rest = words
        if !schematizing.contains(verb) {
            guard makers.contains(verb) else { return nil }
            // «Disegna quello che dico» names no schema at all.
            if drawing.contains(verb), isLive(rest.joined(separator: " ")), noun(in: rest) == nil {
                return leadsToPlace(rest, isApp: isApp) ? nil : .listening
            }
            guard let after = noun(in: rest) else { return nil }
            rest = after
        }
        guard !leadsToPlace(rest, isApp: isApp), !isOnScreen(rest) else { return nil }
        let text = rest.joined(separator: " ")
        return text.isEmpty || isLive(text) ? .listening : .subject
    }

    /// An opening that names the board, or asks to draw what is being said: nobody says that to a person.
    public static func isUnmistakable(_ utterance: String) -> Bool {
        guard opening(utterance) != nil else { return false }
        let words = TextNormalizer.words(utterance)
        return words.contains("lavagna") || isLive(words.joined(separator: " ")) || EnglishBoard.isUnmistakable(words)
    }

    /// The command `utterance` is, whole; nil when it is anything else. `drawing`: the board is listening.
    public static func command(_ utterance: String, drawing: Bool) -> BoardCommand? {
        let all = TextNormalizer.words(utterance)
        if let english = EnglishBoard.command(all, drawing: drawing) { return english }
        let words = withoutCourtesy(all)
        guard let first = words.first, words.count <= 7 else { return nil }
        let text = words.joined(separator: " ")
        // «Chiudi lo schema», «copia la lavagna».
        let object = words.dropFirst().drop { determiners.contains($0) }
        if object.count == 1, let name = object.first, boardNames.contains(name) || (drawing && drawingNames.contains(name)) {
            switch first {
            case "chiudi", "chiudere", "togli", "nascondi", "leva": return .close
            case "copia", "copiami", "copiare": return .copy
            case "cancella", "svuota", "pulisci", "azzera": return .clear
            case "ferma", "blocca", "basta", "finisci": return drawing ? .stop : nil
            case "riprendi", "continua": return drawing ? nil : .resume
            default: break
            }
        }
        if drawing {
            if stops.contains(text) { return .stop }
            if undoes.contains(text) { return .undo }
            if clears.contains(text) { return .clear }
            return nil
        }
        return resumes.contains(text) ? .resume : nil
    }

    /// «Aggiungi un riquadro Marketing», «togli la freccia tra A e B», «cambia il titolo in…»: a change to the diagram, said as such.
    public static func isChange(_ utterance: String) -> Bool {
        let all = TextNormalizer.words(utterance)
        if EnglishBoard.isChange(all) { return true }
        let words = withoutCourtesy(all)
        let isAsked = words.first.map(changing.contains) ?? false
            // «Nello schema aggiungi…»
            || (words.first.map(prepositions.contains) ?? false) && words.dropFirst().prefix(3).contains(where: changing.contains)
        return isAsked && words.contains(where: parts.contains)
    }

    // MARK: - Pieces

    /// Without OnlySky's name and the words of courtesy on both sides, in both languages.
    static func withoutCourtesy(_ words: [String]) -> [String] {
        let rest = withoutWordsOfCourtesy(words)
        let english = EnglishSpeech.withoutCourtesy(rest)
        return english == rest ? rest : withoutCourtesy(english)
    }

    /// `phrases`, and what courtesy leaves of those that begin with "a" ("a bit more").
    static func withoutArticle(_ phrases: Set<String>) -> Set<String> {
        phrases.union(phrases.filter { $0.hasPrefix("a ") }.map { String($0.dropFirst(2)) })
    }

    private static func withoutWordsOfCourtesy(_ words: [String]) -> [String] {
        var rest = words[...]
        while let first = rest.first {
            if first == "only" || first == "open", rest.dropFirst().first == "sky" { rest = rest.dropFirst(2) }
            else if first == "per", rest.dropFirst().first == "favore" { rest = rest.dropFirst(2) }
            else if courtesy.contains(first) { rest = rest.dropFirst() }
            else { break }
        }
        while let last = rest.last {
            if last == "favore", rest.dropLast().last == "per" { rest = rest.dropLast(2) }
            // «Fra un'ora», «mezz'ora», «un quarto d'ora»: no courtesy, it is how long.
            else if last == "ora", ["un", "mezz", "d"].contains(rest.dropLast().last) { break }
            else if closingCourtesy.contains(last), rest.count > 1 { rest = rest.dropLast() }
            else { break }
        }
        return Array(rest)
    }

    /// What follows the thing to be made; nil when `words` do not begin with one.
    private static func noun(in words: ArraySlice<String>) -> ArraySlice<String>? {
        let rest = words.drop { determiners.contains($0) || adjectives.contains($0) }
        guard words.count - rest.count <= 3, let first = rest.first else { return nil }
        let next = rest.dropFirst()
        if nouns.contains(first) {
            // «Diagramma di flusso», «schema a blocchi».
            for kind in kinds where next.starts(with: kind) { return next.dropFirst(kind.count) }
            return next
        }
        // «Mappa» alone may be the one of a city.
        if first == "mappa" || first == "mind", let word = next.first, mapKinds.contains(word) { return next.dropFirst() }
        return nil
    }

    private static func isLive(_ text: String) -> Bool {
        live.contains { " \(text) ".contains(" \($0) ") }
    }

    /// «In Keynote», «su un foglio», «nel documento».
    private static func leadsToPlace(_ words: ArraySlice<String>, isApp: (String) -> Bool) -> Bool {
        for index in words.indices where prepositions.contains(words[index]) {
            let after = words[words.index(after: index)...].drop { determiners.contains($0) }
            if let place = after.first, places.contains(place) || isApp(place) { return true }
        }
        return false
    }

    /// «Di questa pagina», «di quello che vedi», «di questo».
    private static func isOnScreen(_ words: ArraySlice<String>) -> Bool {
        if words.contains(where: onScreen.contains) { return true }
        for index in words.indices where pointing.contains(words[index]) {
            guard let next = words[words.index(after: index)...].first else { return true }
            if documents.contains(next) { return true }
        }
        return false
    }

    // MARK: - Words

    private static let courtesy: Set<String> = [
        "onlysky", "ehi", "hey", "ok", "okay", "allora", "dai", "senti", "adesso", "ora", "puoi", "potresti", "riesci", "a", "vorrei", "voglio", "che", "tu",
        "mi", "bene", "perfetto", "e", "poi", "intanto", "please", "can", "could", "you",
    ]
    private static let closingCourtesy: Set<String> = ["grazie", "pure", "adesso", "ora", "dai", "please", "thanks"]
    private static let openers: Set<String> = ["apri", "aprimi", "accendi", "mostra", "mostrami", "avvia", "usa", "riapri"]
    private static let drawing: Set<String> = ["disegna", "disegnami", "disegni", "disegnare", "disegnarmi"]
    private static let makers: Set<String> = drawing.union([
        "fai", "fammi", "fare", "farmi", "faccia", "facciamo", "facciamoci", "crea", "creami", "crei", "creare", "crearmi", "prepara", "preparami", "prepari",
        "genera", "generami", "costruisci", "costruiscimi",
    ])
    private static let schematizing: Set<String> = ["schematizza", "schematizzami", "schematizzare", "schematizzi"]
    private static let nouns: Set<String> = ["schema", "schemino", "schemi", "diagramma", "diagrammi", "flowchart", "diagram", "lavagna"]
    private static let kinds: [[String]] = [["di", "flusso"], ["a", "blocchi"], ["ad", "albero"], ["delle", "idee"]]
    private static let mapKinds: Set<String> = ["mentale", "concettuale", "map"]
    private static let determiners: Set<String> = [
        "un", "uno", "una", "il", "lo", "la", "l", "i", "gli", "le", "dei", "degli", "delle", "questo", "questa", "me", "a", "the", "this",
    ]
    private static let adjectives: Set<String> = [
        "bel", "bello", "bella", "nuovo", "nuova", "altro", "altra", "piccolo", "piccola", "semplice", "rapido", "veloce", "grande", "new", "simple",
    ]
    private static let live = [
        "mentre parlo", "mentre parliamo", "mentre ti parlo", "mentre spiego", "mentre ti spiego", "mentre racconto", "mentre ti racconto", "mentre ascolti", "mentre dico", "mentre ti dico",
        "intanto che parlo", "intanto che ti parlo", "intanto che ti dico", "nel frattempo che parlo", "nel frattempo che ti parlo", "nel frattempo che ti dico",
        "quello che dico", "quello che diciamo", "quello che ti dico", "quello che sto dicendo", "quello che stiamo dicendo", "cio che dico", "cio che diciamo", "in tempo reale",
        "dal vivo", "man mano", "mano a mano",
    ]
    private static let prepositions: Set<String> = ["su", "in", "nel", "nella", "nello", "nell", "sul", "sulla", "sullo", "sull", "con", "dentro", "on", "using"]
    private static let places: Set<String> = [
        "word", "excel", "powerpoint", "keynote", "pages", "numbers", "note", "miro", "figma", "figjam", "canva", "freeform", "notion", "visio", "lucidchart", "excalidraw",
        "obsidian", "photoshop", "illustrator", "safari", "chrome", "google", "internet", "terminale", "documento", "file", "foglio", "cartella", "scrivania", "python", "html",
        "codice", "textedit",
    ]
    private static let onScreen: Set<String> = ["schermo", "schermata", "vedi", "selezionato", "selezione", "pdf", "allegato", "screen"]
    private static let pointing: Set<String> = ["questo", "questa", "quello", "quella", "this"]
    private static let documents: Set<String> = [
        "pagina", "documento", "file", "testo", "articolo", "sito", "foglio", "tabella", "mail", "email", "chat", "finestra", "video", "nota", "page",
    ]
    private static let changing: Set<String> = [
        "aggiungi", "aggiungere", "metti", "inserisci", "togli", "leva", "elimina", "rimuovi", "cancella", "sposta", "collega", "scollega", "unisci", "dividi", "separa",
        "rinomina", "chiama", "cambia", "correggi", "sostituisci", "modifica",
    ]
    private static let parts: Set<String> = [
        "riquadro", "riquadri", "casella", "caselle", "freccia", "frecce", "nodo", "nodi", "ramo", "rami", "collegamento", "collegamenti", "titolo", "schema", "lavagna", "diagramma",
        "box", "arrow", "diagram",
    ]
    private static let boardNames: Set<String> = ["lavagna", "schema", "diagramma", "board", "diagram"]
    /// Once the board no longer listens these may be another app's.
    private static let drawingNames: Set<String> = ["mappa", "disegno"]
    private static let stops: Set<String> = [
        "ho finito", "abbiamo finito", "ho finito di parlare", "ho finito lo schema", "ho finito con lo schema", "abbiamo finito lo schema", "lo schema e finito", "basta cosi",
        "basta disegnare", "basta con lo schema", "basta con la lavagna", "smetti di disegnare", "smettila di disegnare", "non disegnare piu", "metti in pausa la lavagna", 
    ]
    private static let undoes: Set<String> = [
        "annulla", "annulla l ultima", "annulla l ultima cosa", "annulla l ultima modifica", "annulla l ultimo", "torna indietro", "togli l ultima cosa", "togli l ultimo",
        "togli l ultimo riquadro", "cancella l ultima cosa", "cancella l ultimo", "cancella l ultimo riquadro",
    ]
    private static let clears: Set<String> = [
        "cancella tutto", "ricomincia da capo", "ricominciamo da capo", "ricomincia da zero", "ricominciamo da zero", "ripartiamo da zero", "riparti da zero", "nuovo schema",
    ]
    private static let resumes: Set<String> = [
        "riprendi a disegnare", "ricomincia a disegnare", "continua a disegnare", "torna a disegnare", "disegna ancora",
    ]
}
