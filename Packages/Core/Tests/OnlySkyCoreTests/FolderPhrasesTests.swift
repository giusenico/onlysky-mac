// Which folder a task in the background is about, from the owner's words and the names on the disk, given here by a table.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let disk: [NamedFolder: [String]] = [
    NamedFolder(.documents): ["Vacanze", "Lavoro", "Foto di Roma", "Tax", "Holidays", "OnlySky"],
    NamedFolder(.documents, ["Lavoro"]): ["Fatture", "Clienti", "Bozze"],
    NamedFolder(.documents, ["Vacanze"]): ["2024", "Bozze"],
    NamedFolder(.downloads): ["Fatture 2024", "Fatture 2025", "Foto", "Invoices"],
    NamedFolder(.desktop): ["Progetto Alfa", "Tax"],
    NamedFolder(.pictures): ["Compleanno"],
]

private func find(_ task: String) -> FolderMention { FolderPhrases.find(in: task) { disk[$0] ?? [] } }

@Suite("The folder a task names")
struct FolderPhrasesTests {
    @Test("one of the Mac's own six", arguments: [
        ("riordina la cartella Download", NamedFolder.Place.downloads), ("riordina i download", .downloads), ("Riordina i miei Download per tipo", .downloads), ("trova i duplicati nei download", .downloads),
        ("riassumi i PDF nei download", .downloads), ("riordina i download di questo mese", .downloads),
        ("pulisci la scrivania", .desktop), ("metti in ordine la scrivania", .desktop), ("raggruppa per anno i file sulla scrivania", .desktop), ("riordina il desktop", .desktop),
        ("rinomina le foto in Documenti", .documents), ("elenca i file nei documenti", .documents), ("riordina la cartella dei documenti", .documents), ("cerca la parola affitto nei Documenti", .documents),
        ("puoi riordinare la cartella Immagini", .pictures), ("ordina le immagini per data", .pictures), ("riordina la cartella Filmati", .movies), ("organizza la musica per artista", .music),
        ("riordina la cartella Musica", .music), ("crea la cartella Viaggi nei Documenti", .documents), ("sposta le foto dei Download in una cartella Mare", .downloads),
        ("nei download metti le fatture nella cartella Conti", .downloads), ("riordina ~/Downloads", .downloads),
        ("Sort my Downloads folder", .downloads), ("tidy up my downloads", .downloads), ("clean up the desktop", .desktop), ("group the files on my desktop by year", .desktop),
        ("rename the photos in my Documents", .documents), ("sort the Documents folder", .documents), ("organize my pictures by date", .pictures), ("tidy up my music folder", .music),
        ("riordina i download: le immagini in una cartella, i documenti in un'altra", .downloads), ("riordina i download mettendo le foto in immagini", .downloads),
        ("riordina la cartella download e metti le fatture nella cartella fatture", .downloads), ("crea un file con le ricette nei Documenti", .documents),
        ("cerca nella cartella Documenti il contratto di affitto", .documents), ("riordina la mia cartella dei download", .downloads), ("riordina la cartella Download, OnlySky", .downloads),
        ("sort my downloads into folders by type: pictures, documents and music", .downloads), ("write a summary of the PDFs in my Downloads", .downloads), ("put my downloads in order", .downloads),
        ("Can you sort the movies folder", .movies), ("find the duplicates in my downloads", .downloads),
    ])
    func place(_ task: String, _ place: NamedFolder.Place) {
        #expect(find(task) == .folder(NamedFolder(place)))
    }

    @Test("a folder inside one of them, as it is called on the disk", arguments: [
        ("rinomina le foto in Documenti/Vacanze", NamedFolder(.documents, ["Vacanze"])), ("Rinomina le foto in documenti/vacanze/2024 per data", NamedFolder(.documents, ["Vacanze", "2024"])),
        ("riordina la cartella Vacanze nei Documenti", NamedFolder(.documents, ["Vacanze"])), ("riordina la cartella foto di Roma nei documenti", NamedFolder(.documents, ["Foto di Roma"])),
        ("riordina la cartella Foto di Roma per data", NamedFolder(.documents, ["Foto di Roma"])), ("riordina la cartella delle vacanze", NamedFolder(.documents, ["Vacanze"])),
        ("riordina la cartella Clienti in Documenti", NamedFolder(.documents, ["Lavoro", "Clienti"])), ("riordina la cartella chiamata compleanno", NamedFolder(.pictures, ["Compleanno"])),
        ("riordina la cartella progetto alfa sulla scrivania", NamedFolder(.desktop, ["Progetto Alfa"])), ("rinomina i file in Documenti/Foto di Roma per data", NamedFolder(.documents, ["Foto di Roma"])),
        ("nella cartella Vacanze rinomina le foto per data", NamedFolder(.documents, ["Vacanze"])), ("nei Documenti riordina la cartella Vacanze", NamedFolder(.documents, ["Vacanze"])),
        ("rename the photos in Documents/Holidays", NamedFolder(.documents, ["Holidays"])), ("sort the invoices folder in my Downloads", NamedFolder(.downloads, ["Invoices"])),
        ("sort my holidays folder by year", NamedFolder(.documents, ["Holidays"])), ("sort the tax folder on my desktop", NamedFolder(.desktop, ["Tax"])),
        ("sort the folder called Holidays", NamedFolder(.documents, ["Holidays"])), ("riordina la cartella OnlySky nei Documenti", NamedFolder(.documents, ["OnlySky"])),
        ("riordina la cartella Fatture 2024", NamedFolder(.downloads, ["Fatture 2024"])), ("riordina la cartella progetto", NamedFolder(.desktop, ["Progetto Alfa"])),
    ])
    func inside(_ task: String, _ folder: NamedFolder) {
        #expect(find(task) == .folder(folder))
    }

    @Test("more than one, or none, by that name", arguments: [
        ("riordina la cartella fatture nei download", FolderMention.ambiguous("fatture", [NamedFolder(.downloads, ["Fatture 2024"]), NamedFolder(.downloads, ["Fatture 2025"])])),
        ("riordina la cartella Bozze", .ambiguous("Bozze", [NamedFolder(.documents, ["Lavoro", "Bozze"]), NamedFolder(.documents, ["Vacanze", "Bozze"])])),
        ("sort my tax folder", .ambiguous("tax", [NamedFolder(.desktop, ["Tax"]), NamedFolder(.documents, ["Tax"])])),
        ("riordina la cartella Ricette", .missing("Ricette")), ("riordina la cartella Ricette nei Documenti", .missing("Ricette")), ("rinomina le foto in Documenti/Ricette", .missing("Ricette")),
        ("sort the recipes folder in my Documents", .missing("recipes")), ("rinomina i file in Documenti/Vacanze/2024/Mare", .missing("Vacanze/2024/Mare")),
        ("riordina la cartella", .missing("")), ("sort this folder", .missing("")), ("riordina questa cartella per data", .missing("")),
        ("sposta i PDF dai Download alla Scrivania", .several), ("move the PDFs from my Downloads to my Desktop", .several),
        ("sposta i PDF dai download in documenti", .several), ("sposta i file dalla cartella Download alla cartella Foto", .several),
    ])
    func unclear(_ task: String, _ mention: FolderMention) {
        #expect(find(task) == mention)
    }

    @Test("the same work in several: each with its own words", arguments: [
        ("riordina i download e i documenti", [(NamedFolder(.downloads), "riordina i download"), (NamedFolder(.documents), "riordina i documenti")]),
        ("Riordina i miei Download, la scrivania e la musica per data", [(NamedFolder(.downloads), "Riordina i miei Download per data"), (NamedFolder(.desktop), "Riordina la scrivania per data"), (NamedFolder(.music), "Riordina la musica per data")]),
        ("metti in ordine la scrivania e i download, per favore", [(NamedFolder(.desktop), "metti in ordine la scrivania"), (NamedFolder(.downloads), "metti in ordine i download")]),
        ("riordina la cartella Vacanze e la cartella Lavoro", [(NamedFolder(.documents, ["Vacanze"]), "riordina la cartella Vacanze"), (NamedFolder(.documents, ["Lavoro"]), "riordina la cartella Lavoro")]),
        ("riordina le cartelle Vacanze e Foto di Roma nei Documenti", [(NamedFolder(.documents, ["Vacanze"]), "riordina la cartella Vacanze"), (NamedFolder(.documents, ["Foto di Roma"]), "riordina la cartella Foto di Roma")]),
        ("riordina le cartelle Download e Documenti", [(NamedFolder(.downloads), "riordina la cartella Download"), (NamedFolder(.documents), "riordina la cartella Documenti")]),
        ("riordina la cartella Clienti in Documenti e la scrivania", [(NamedFolder(.documents, ["Lavoro", "Clienti"]), "riordina la cartella Clienti in Documenti"), (NamedFolder(.desktop), "riordina la scrivania")]),
        ("rinomina le foto nei download e sulla scrivania", [(NamedFolder(.downloads), "rinomina le foto nei download"), (NamedFolder(.desktop), "rinomina le foto sulla scrivania")]),
        ("sort my downloads and my documents by date", [(NamedFolder(.downloads), "sort my downloads by date"), (NamedFolder(.documents), "sort my documents by date")]),
        ("tidy up my downloads, documents and desktop", [(NamedFolder(.downloads), "tidy up my downloads"), (NamedFolder(.documents), "tidy up documents"), (NamedFolder(.desktop), "tidy up desktop")]),
        ("sort the holidays and invoices folders", [(NamedFolder(.documents, ["Holidays"]), "sort the holidays folder"), (NamedFolder(.downloads, ["Invoices"]), "sort the invoices folder")]),
        ("rename the photos in my Downloads and on my desktop", [(NamedFolder(.downloads), "rename the photos in my Downloads"), (NamedFolder(.desktop), "rename the photos on my desktop")]),
        ("sort the invoices folder and the holidays folder", [(NamedFolder(.downloads, ["Invoices"]), "sort the invoices folder"), (NamedFolder(.documents, ["Holidays"]), "sort the holidays folder")]),
    ] as [(String, [(NamedFolder, String)])])
    func series(_ task: String, _ tasks: [(NamedFolder, String)]) {
        #expect(find(task) == .folders(tasks.map { FolderTask($0.0, $0.1) }))
    }

    @Test("several, and one of them is not clear: nothing is guessed", arguments: [
        ("riordina i download e la cartella Ricette", FolderMention.missing("Ricette")), ("riordina i download e la cartella Libreria", .forbidden), ("riordina la cartella Bozze e i download", .ambiguous("Bozze", [NamedFolder(.documents, ["Lavoro", "Bozze"]), NamedFolder(.documents, ["Vacanze", "Bozze"])])),
        ("riordina i documenti e la cartella Vacanze nei Documenti", .several), ("riordina i download, la scrivania e le foto delle vacanze", .several), ("sposta i download e la scrivania in Documenti", .several),
        ("trova i duplicati nei download e sulla scrivania", .several), ("sort my downloads into documents and pictures", .several), ("sort the holidays and tax folders", .ambiguous("tax", [NamedFolder(.desktop, ["Tax"]), NamedFolder(.documents, ["Tax"])])),
    ])
    func unclearSeries(_ task: String, _ mention: FolderMention) {
        #expect(find(task) == mention)
    }

    @Test("one folder still, whatever else the sentence lists", arguments: [
        ("riordina i download, le immagini in una cartella e i documenti in un'altra", NamedFolder.Place.downloads), ("riordina i download e metti le fatture in una cartella", .downloads),
        ("riordina i documenti e le foto", .documents), ("sort my downloads and put the invoices in the invoices folder", .downloads), ("riordina i download per tipo: immagini, documenti e musica", .downloads),
        ("dividi i download in immagini e documenti", .downloads),
    ])
    func stillOne(_ task: String, _ place: NamedFolder.Place) {
        #expect(find(task) == .folder(NamedFolder(place)))
    }

    @Test("never the home folder, the Library, hidden folders, iCloud's own, other disks", arguments: [
        "riordina la cartella home", "riordina la mia cartella Inizio", "sort my home folder", "riordina la cartella Libreria", "clean up the Library folder", "clean up ~/Library", "riordina /Users",
        "riordina /Volumes/Backup", "riordina la cartella .ssh", "riordina Documenti/.git", "riordina Documenti/../Library", "riordina la cartella iCloud Drive", "riordina iCloud Drive", "tidy up iCloud Drive",
        "riordina la cartella Applicazioni", "sort the Applications folder", "riordina la cartella Cestino", "riordina la cartella OnlySky", "riordina ~",
    ])
    func forbidden(_ task: String) {
        #expect(find(task) == .forbidden)
    }

    @Test("no folder is named: the words only mean what they say", arguments: [
        "cerca i download più popolari del 2024", "scrivi un articolo sulla musica barocca", "cerca informazioni sui documenti necessari per il passaporto", "fai una ricerca sulla storia della musica",
        "organizza i documenti per il visto", "trova le migliori scrivanie per lo studio", "prepara una presentazione sulle immagini satellitari", "cerca i filmati più visti", "crea una cartella con tre ricette",
        "prepara una nuova cartella Viaggi", "confronta tre desktop per il video", "riassumi la storia di Roma", "make a list of the best movies of 2024", "research music theory", "write about desktop publishing",
        "find the documents needed for a visa", "make a folder with three recipes", "find trends in music", "compare the 24/7 plans", "raggruppa i risultati .pdf",
    ])
    func none(_ task: String) {
        #expect(find(task) == .none)
    }

    @Test("the disk is asked only for a name inside a place")
    func diskAsked() {
        for task in ["riordina la cartella Download", "riordina i download", "riordina la cartella home", "cerca voli per Roma", "sposta i PDF dai Download alla Scrivania"] {
            _ = FolderPhrases.find(in: task) { Issue.record("\(task): \($0)"); return [] }
        }
        var asked: [NamedFolder] = []
        _ = FolderPhrases.find(in: "riordina la cartella Vacanze nei Documenti") { asked.append($0); return disk[$0] ?? [] }
        #expect(asked == [NamedFolder(.documents)])
    }
}
