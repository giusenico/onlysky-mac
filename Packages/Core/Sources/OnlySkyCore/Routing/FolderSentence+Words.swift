// OnlySkyCore — the words `FolderSentence` knows, in both languages at once.
import OnlySkyContract

extension FolderSentence {
    static let places: [String: NamedFolder.Place] = [
        "download": .downloads, "downloads": .downloads, "scrivania": .desktop, "desktop": .desktop, "documenti": .documents, "documents": .documents,
        "immagini": .pictures, "pictures": .pictures, "filmati": .movies, "movies": .movies, "musica": .music, "music": .music,
    ]
    static let englishFolder: Set<String> = ["folder", "subfolder", "directory"]
    static let folder: Set<String> = englishFolder.union(["cartella", "sottocartella"])
    /// After «cartella», where OnlySky never works.
    static let elsewhere: [[String]] = [
        ["home"], ["inizio"], ["utente"], ["user"], ["libreria"], ["library"], ["applicazioni"], ["applications"], ["icloud"], ["sistema"], ["system"], ["volumi"], ["volumes"], ["cestino"], ["trash"],
        ["onlysky"], ["only", "sky"],
    ]

    static let articles: Set<String> = ["i", "il", "la", "le", "lo", "gli", "l", "un", "una", "uno", "the", "a", "an"]
    static let mine: Set<String> = ["mio", "mia", "miei", "mie", "my", "our", "nostra", "nostri"]
    static let possessives: Set<String> = mine.union(["all", "of"])
    static let determiners: Set<String> = mine.union(["the", "this", "that", "in", "of", "from", "to", "on", "into", "inside", "called", "named", "sort", "tidy", "up", "clean", "organize", "organise"])
    static let indefinite: Set<String> = ["una", "un", "a", "an", "one", "new", "nuova", "ogni", "each", "every", "another", "altra"]
    static let making: Set<String> = ["crea", "creami", "creare", "crei", "fai", "fammi", "fare", "create", "make", "prepara", "prepare"]

    static let moving: Set<String> = ["sposta", "spostami", "spostare", "sposti", "move"]

    /// Prepositions that put something in a place.
    static let locating: Set<String> = [
        "in", "nel", "nei", "nella", "nelle", "negli", "dentro", "dal", "dai", "dalla", "dalle", "al", "ai", "alla", "alle", "from", "to", "inside", "into", "within",
    ]
    static let on: Set<String> = ["su", "sul", "sulla", "on"]
    static let of: Set<String> = ["di", "del", "dei", "della", "delle"]
    static let containing: Set<String> = on.union(of).union(["in", "nel", "nei", "nella", "nelle", "negli", "dentro", "inside", "within", "from"])
    /// «Nella cartella Foto»: where things are to go, or are.
    static let into: Set<String> = ["nella", "alla", "into"]
    static let towards: Set<String> = ["alla", "to"]
    /// They say what goes there.
    static let putting: Set<String> = [
        "metti", "mettimi", "mettere", "mettendo", "mettendoli", "mettendole", "mettili", "mettile", "mettilo", "mettila", "metta", "sposta", "spostami", "spostare", "spostando", "spostandoli", "spostandole", "spostali", "spostale", "sposti",
        "raccogli", "raccogliendo", "raggruppa", "raggruppando", "salva", "salvando", "copia", "copiando", "put", "putting", "move", "moving", "collect", "collecting", "group", "grouping", "save", "saving", "copy", "copying", "place", "placing",
    ]
    /// Before a folder said after a place: that one, and not the place.
    static let only: Set<String> = ["solo", "soltanto", "solamente", "unicamente", "esclusivamente", "cioe", "ossia", "ovvero", "only", "just", "namely"]
    /// Before the folder to work in, with the order after it: «apri la cartella Vacanze e riordina le foto».
    static let opening: Set<String> = ["apri", "prendi", "vai", "entra", "guarda", "open", "take", "go", "look"]
    /// They are part of no name: «riordina la cartella documenti stasera».
    static let passing: Set<String> = ["stasera", "subito", "oggi", "domani", "adesso", "ora", "grazie", "prego", "please", "thanks", "today", "tonight", "tomorrow", "again", "ancora", "bene", "come"]

    /// Between «cartella» and its name.
    static let connectors: Set<String> = of.union(["chiamata", "denominata", "nome", "called", "named", "i", "gli", "le", "la", "il", "degli", "the"])
    /// Before the object of the order: «metti in ordine tutta la mia scrivania».
    static let beforeObject: Set<String> = articles.union(mine).union(["all", "tutti", "tutta", "tutte", "tutto", "of", "up"]).subtracting(["un", "una", "uno", "a", "an"])
    /// Where a name ends and the sentence goes on, when no folder on the disk has a longer one.
    static let goingOn: Set<String> = breaking.union(locating).union(on).union(opposing).union(["ora", "adesso", "now", "tutti", "tutte", "all", "every", "ogni", "chiamate", "called", "where", "which", "dove", "di", "then", "poi"])
    static let opposing: Set<String> = ["ma", "pero", "but", "mentre", "while"]
    /// Where a place said later no longer belongs to the name.
    static let breaking: Set<String> = ["e", "ed", "and", "che", "that", "per", "by", "con", "with", "so", "secondo", "mettendo", "dividendo", "raggruppando", "putting", "grouping", "metti", "put"]

    /// Words for what is in a folder.
    static let files: Set<String> = [
        "file", "files", "foto", "fotografie", "photo", "photos", "pdf", "screenshot", "screenshots", "duplicati", "duplicates", "cartelle", "folders", "folder", "cartella", "fatture", "invoices",
        "ricevute", "receipts", "scansioni", "scans",
    ]
}
