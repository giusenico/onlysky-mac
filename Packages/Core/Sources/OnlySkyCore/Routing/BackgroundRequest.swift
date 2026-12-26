// OnlySkyCore — «riordina i download in background»: the marker at the end of the sentence.
//
// There it may also say how something plays or looks («metti la musica in background», "remove the person in the background"), so it counts only
// after an order for work that Claude Code can do on its own, and not about sounds, pictures or windows. «In sottofondo» at the end is about
// music, unless a folder is named.
import Foundation

extension Router {
    private static let trailingPattern = #"[\s,;:.\-–—]+(in background|in the background|in sottofondo)(\W+(grazie|per favore|per piacere|please|thanks|thank you|onlysky))*\W*$"#

    /// The task of a sentence that ends with the marker, as spoken; nil when it is about something else.
    static func trailingBackgroundTask(_ utterance: String) -> String? {
        guard let marker = utterance.range(of: trailingPattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let task = utterance[..<marker.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(task))
        let verb = BackgroundVerbs.working(words[...])
        guard verb > 0, words.count > verb else { return nil }
        if FolderPhrases.namesOne(task) { return task }
        let isLow = utterance[marker].range(of: "sottofondo", options: .caseInsensitive) != nil
        return isLow || !Set(words).isDisjoint(with: BackgroundVerbs.shownOrPlayed) ? nil : task
    }
}

/// The orders for work done on files or on paper, in both languages.
enum BackgroundVerbs {
    /// How many words of `words`, from the first, order files tidied: «riordina», «metti in ordine»; 0 when they do not.
    static func tidying(_ words: ArraySlice<String>) -> Int {
        guard let first = words.first else { return 0 }
        if tidy.contains(first) { return words.dropFirst().first == "up" ? 2 : 1 }
        let rest = Array(words.dropFirst())
        if putting.contains(first) {
            if rest.starts(with: ["in", "ordine"]) || rest.starts(with: ["a", "posto"]) { return 3 }
            if first == "put", rest.suffix(2) == ["in", "order"] { return 1 }
        }
        return 0
    }

    /// The same for any work: «cerca», «riassumi», «fammi una lista».
    static func working(_ words: ArraySlice<String>) -> Int {
        let tidying = tidying(words)
        guard tidying == 0, let first = words.first else { return tidying }
        if work.contains(first) { return 1 }
        return makers.contains(first) && !Set(words.dropFirst().prefix(5)).isDisjoint(with: papers) ? 1 : 0
    }

    static func starts(with word: String) -> Bool { tidy.contains(word) || work.contains(word) || putting.contains(word) }

    /// «Riordina», «riordinami», «riordini», «riordinare», «riordinarmi».
    private static func are(_ stems: String...) -> Set<String> {
        Set(stems.flatMap { stem in [stem + "a", stem + "ami", stem.hasSuffix("i") ? stem : stem + "i", stem + "are", stem + "armi"] })
    }

    private static let tidy: Set<String> = are("riordin", "ordin", "organizz", "sistem", "rinomin", "raggrupp", "spost", "smist", "archivi", "catalog", "classific", "separ").union([
        "pulisci", "puliscimi", "pulisca", "pulire", "pulirmi", "dividi", "dividimi", "dividere", "divida",
        "sort", "tidy", "clean", "organize", "organise", "rename", "group", "move", "archive", "classify", "split", "declutter", "arrange",
    ])
    private static let putting: Set<String> = ["metti", "mettimi", "mettere", "mettermi", "metta", "put"]
    private static let work: Set<String> = are("cerc", "trov", "confront", "paragon", "analizz", "studi", "prepar", "elenc", "calcol", "verific").union([
        "riassumi", "riassumimi", "riassumere", "riassuma", "traduci", "traducimi", "tradurre", "traduca", "raccogli", "raccoglimi", "raccogliere", "ricerca", "correggi", "correggere",
        "search", "look", "find", "research", "compare", "analyze", "analyse", "study", "summarize", "summarise", "translate", "draft", "prepare", "collect", "gather", "list", "calculate", "proofread",
    ])
    /// They make a paper, or anything else: «fammi una lista», «fai partire la radio».
    private static let makers: Set<String> = ["fai", "fammi", "fare", "farmi", "scrivi", "scrivimi", "scrivere", "crea", "creami", "creare", "genera", "make", "do", "give", "write", "create", "generate"]
    private static let papers: Set<String> = [
        "riassunto", "riassunti", "ricerca", "ricerche", "lista", "elenco", "confronto", "tabella", "piano", "analisi", "report", "relazione", "bozza", "traduzione", "sintesi", "schema", "itinerario", "articolo", "guida", "copia",
        "list", "summary", "summaries", "research", "comparison", "table", "plan", "analysis", "draft", "translation", "outline", "itinerary", "article", "essay", "guide", "copy",
    ]
    /// What has a background of its own.
    static let shownOrPlayed: Set<String> = [
        "musica", "canzone", "canzoni", "brano", "brani", "playlist", "radio", "podcast", "audio", "suono", "suoni", "rumore", "video", "film", "music", "song", "songs", "track", "tracks", "sound", "sounds", "noise", "movie",
        "finestra", "finestre", "scheda", "schede", "app", "applicazione", "applicazioni", "programma", "window", "windows", "tab", "tabs", "application", "applications",
        "foto", "fotografia", "immagine", "slide", "disegno", "sfondo", "persona", "persone", "photo", "picture", "image", "drawing", "wallpaper", "person", "people",
    ]
}
