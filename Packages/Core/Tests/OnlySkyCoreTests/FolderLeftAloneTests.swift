// What the owner wants left alone, in the words people use for it: the task never works there, nor in everything as if nothing had been said. Where
// the words do not tell what is wanted, nothing starts and it is asked.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let docs = NamedFolder(.documents)
private let disk: [NamedFolder: [String]] = [
    docs: ["Banca", "Banca Intesa 2023", "Lavoro", "Foto", "Ordini", "Da leggere", "Copie", "Documenti vecchi", "Budget", "2024", "Musica", "Casa", "Scuola"],
    NamedFolder(.documents, ["Lavoro"]): ["Clienti", "Fatture"], NamedFolder(.documents, ["Casa"]): ["Mutuo"],
    NamedFolder(.downloads): ["Film", "Fatture", "Installer"], NamedFolder(.pictures): ["Vacanze", "Matrimonio"], NamedFolder(.desktop): ["Progetto Alfa", "Lavoro"],
]
private let files: [NamedFolder: [String]] = [
    docs: ["Budget 2024.xlsx", "Contratto affitto.pdf", "note.txt", "Relazione finale.docx"], NamedFolder(.downloads): ["film.mp4", "bolletta.pdf"], NamedFolder(.desktop): ["lista spesa.txt"],
]

private func find(_ task: String) -> FolderMention { FolderPhrases.find(in: task, files: { files[$0] ?? [] }) { disk[$0] ?? [] } }

/// The same folders, none called just as they are said: «Banca Intesa 2023» for «banca». Files that begin with common words.
private let longer: [NamedFolder: [String]] = [
    docs: ["Banca Intesa 2023", "Lavoro studio", "Foto di famiglia", "Ordini 2023", "Da leggere poi", "Copie vecchie", "Non aprire", "Nuova cartella", "Casa al mare"],
    NamedFolder(.documents, ["Lavoro studio"]): ["Clienti attivi", "Fatture 2024"], NamedFolder(.documents, ["Casa al mare"]): ["Mutuo banca"],
    NamedFolder(.downloads): ["Film visti", "Fatture 2024"], NamedFolder(.desktop): ["Progetto Alfa", "Lavoro studio"],
]
private let chance: [NamedFolder: [String]] = [
    docs: ["Permessi.pdf", "Per Marco.docx", "Data import.csv", "Anno nuovo.txt", "Tipo A.pdf", "Fretta e furia.txt", "Non c'è.txt", "Niente panico.pdf", "Doppioni trovati.txt", "Cartelle cliniche.pdf", "Disastro.jpg", "Sort of done.txt", "Rush order.pdf"],
]
private func findLonger(_ task: String) -> FolderMention { FolderPhrases.find(in: task, files: { chance[$0] ?? [] }) { longer[$0] ?? [] } }

/// Nothing starts, or it starts where all of `what` is left alone and nowhere inside it.
private func isSafe(_ found: FolderMention, leaving what: [String]) -> Bool {
    switch found {
    case .missing, .ambiguous, .unknownException, .several, .forbidden, .none: return true
    case .folder: return false
    case .folders(let tasks):
        guard !what.isEmpty, !tasks.contains(where: { what.contains($0.folder.path.joined(separator: "/")) }) else { return false }
        return tasks.contains { task in
            what.allSatisfy { $0.hasPrefix(".") ? task.except.endings.contains(String($0.dropFirst())) : task.except.paths.contains($0.split(separator: "/").map(String.init)) }
        }
    }
}

private let banca = ["Banca"]
/// Nothing there has that name.
private let unknown: [String] = []
private let said: [(String, [String])] = [
    ("riordina i documenti, basta che non tocchi la cartella banca", banca), ("riordina i documenti a patto che non tocchi la cartella banca", banca), ("riordina i documenti basta che non tocchi banca", banca),
    ("riordina i documenti purché non tocchi la cartella banca", banca), ("riordina i documenti, l'importante è che non tocchi la cartella banca", banca),
    ("riordina i documenti e fai in modo che la cartella banca non venga toccata", banca), ("riordina i documenti ma voglio che la cartella banca resti com'è", banca),
    ("riordina i documenti mantenendo la cartella banca com'è", banca), ("riordina i documenti e mantieni la cartella banca così com'è", banca), ("riordina i documenti e conserva la cartella banca com'è", banca),
    ("riordina i documenti rispettando la cartella banca", banca), ("riordina i documenti e proteggi la cartella banca", banca), ("riordina i documenti, attento alla cartella banca", banca),
    ("riordina i documenti facendo attenzione alla cartella banca", banca), ("riordina i documenti, occhio alla cartella banca", banca), ("riordina i documenti, della cartella banca mi occupo io", banca),
    ("riordina i documenti, alla cartella banca ci penso io", banca), ("riordina i documenti, nella cartella banca non entrare", banca), ("riordina i documenti, la cartella banca la sistemo io", banca),
    ("riordina i documenti, la cartella banca è già a posto", banca), ("riordina i documenti, la cartella banca va bene così", banca), ("riordina i documenti, banca va bene così", banca),
    ("riordina i documenti, banca la faccio io", banca), ("riordina i documenti ma banca lasciala", banca), ("riordina i documenti, banca è a posto", banca), ("riordina i documenti, tutto tranne banca", banca),
    ("riordina i documenti, ma mi raccomando la cartella banca", banca), ("riordina i documenti, non mi toccare la cartella banca", banca), ("riordina i documenti e non provare a toccare la cartella banca", banca),
    ("riordina i documenti, guai a chi tocca la cartella banca", banca), ("riordina i documenti senza passare dalla cartella banca", banca), ("riordina i documenti fingendo che la cartella banca non esista", banca),
    ("riordina i documenti come se la cartella banca non ci fosse", banca), ("riordina i documenti ma prima metti al sicuro la cartella banca", banca), ("riordina i documenti, la cartella banca invece no", banca),
    ("riordina i documenti, la banca no", banca), ("riordina i documenti, non banca", banca), ("riordina tutti i documenti, banca a parte", banca), ("riordina i documenti banca esclusa", banca),
    ("riordina i documenti tranne che per la cartella banca", banca), ("riordina i documenti tranne ciò che sta in banca", banca), ("riordina i documenti con la sola eccezione della cartella banca", banca),
    ("riordina i documenti. La cartella banca non la toccare", banca), ("riordina i documenti. Banca no", banca), ("riordina i documenti. Lascia stare banca", banca), ("riordina i documenti. Non voglio che tocchi la cartella banca", banca),
    ("non voglio che tocchi la cartella banca, ma riordina i documenti", banca), ("riordina i documenti, tieni ferma la cartella banca", banca), ("riordina i documenti ma tieni la cartella banca fuori", banca),
    ("riordina i documenti bloccando la cartella banca", banca), ("riordina i documenti, la cartella banca non mi serve ordinata", banca), ("riordina i documenti, per la cartella banca aspetta", banca),
    ("sort my documents, just make sure you don't touch the Banca folder", banca), ("sort my documents as long as you don't touch the Banca folder", banca), ("sort my documents, be careful with the Banca folder", banca),
    ("sort my documents and preserve the Banca folder", banca), ("sort my documents, protect the Banca folder", banca), ("sort my documents, keep the Banca folder as is", banca), ("sort my documents, I'll do the Banca folder myself", banca),
    ("sort my documents, the Banca folder is fine", banca), ("sort my documents, Banca is fine as it is", banca), ("sort my documents, not Banca though", banca), ("sort my documents, Banca stays put", banca),
    ("sort my documents, don't go near the Banca folder", banca), ("sort my documents minding the Banca folder", banca), ("sort my documents and spare the Banca folder", banca), ("sort my documents, don't you dare touch the Banca folder", banca),
    ("sort my documents, nothing in Banca should change", banca), ("sort my documents, hold off on the Banca folder", banca), ("sort my documents, I want the Banca folder left alone", banca),
    ("sort my documents. The Banca folder should stay where it is", banca), ("sort my documents while keeping the Banca folder intact", banca),
    // Names that are kinds, places, verbs, longer than another.
    ("riordina i documenti tranne la cartella banca intesa", ["Banca Intesa 2023"]), ("riordina i documenti tranne budget 2024", ["Budget 2024.xlsx"]), ("riordina i documenti ma lascia stare banca intesa", ["Banca Intesa 2023"]),
    ("riordina i documenti tranne la cartella ordini", ["Ordini"]), ("riordina i documenti tranne ordini", ["Ordini"]), ("riordina i documenti, ordini no", ["Ordini"]), ("riordina i documenti ma lascia stare ordini e banca", ["Ordini", "Banca"]),
    ("riordina i documenti tranne la cartella da leggere", ["Da leggere"]), ("riordina i documenti tranne da leggere", ["Da leggere"]), ("riordina i documenti tranne copie e banca", ["Copie", "Banca"]),
    ("riordina i documenti tranne la cartella documenti vecchi", ["Documenti vecchi"]), ("riordina i documenti tranne i documenti vecchi", ["Documenti vecchi"]), ("riordina i documenti lasciando stare i documenti vecchi", ["Documenti vecchi"]),
    ("riordina i documenti tranne 2024", ["2024"]), ("riordina i documenti tranne la cartella 2024", ["2024"]), ("riordina i documenti tranne la musica", ["Musica", ".mp3"]), ("riordina i documenti ma non le foto", ["Foto", ".jpg"]),
    ("riordina i documenti, le foto no", ["Foto", ".jpg"]), ("riordina i documenti tranne la cartella musica", ["Musica"]), ("riordina la scrivania tranne i documenti", [".pdf"]), ("sort my desktop except the documents", [".pdf"]),
    ("riordina la scrivania ma lascia stare il progetto", ["Progetto Alfa"]), ("riordina la scrivania ma lascia stare il lavoro", ["Lavoro"]), ("riordina i documenti tranne il mutuo", ["Casa/Mutuo"]), ("riordina i documenti tranne la cartella mutuo dentro casa", ["Casa/Mutuo"]),
    // Said, and nothing there has that name: it must ask.
    ("riordina i documenti senza le bollette", unknown), ("riordina i documenti senza i contratti", unknown), ("riordina i documenti ma lascia le bollette", unknown), ("sort my documents without the bills", unknown), ("riordina i documenti lasciando le ricette", unknown),
    ("riordina i documenti ma non smistare le foto", ["Foto", ".jpg"]), ("riordina i documenti ma non archiviare i pdf", [".pdf"]), ("riordina i documenti ma non raggruppare i pdf", [".pdf"]), ("sort my documents but don't archive the photos", [".jpg"]),
    ("riordina i download senza comprimere i pdf", [".pdf"]), ("riordina i documenti ma non catalogare banca", banca), ("sort my documents but don't group the PDFs", [".pdf"]), ("riordina i documenti ma non voglio che sposti i pdf", [".pdf"]),
    ("riordina i documenti, basta che non sposti i pdf", [".pdf"]), ("riordina i documenti ma i pdf mi servono dove sono", [".pdf"]), ("riordina i documenti, i pdf lasciali dove sono", [".pdf"]), ("riordina i documenti: i pdf restano dove sono", [".pdf"]),
    ("riordina i documenti che non siano pdf", [".pdf"]), ("riordina solo i documenti che non sono pdf", [".pdf"]), ("riordina i documenti tranne i contratti", unknown), ("riordina i documenti a parte quelli della scuola", ["Scuola"]),
    ("rinomina le foto nella cartella vacanze ma non quelle del matrimonio", unknown), ("riordina le immagini tranne quelle del matrimonio", ["Matrimonio"]), ("riordina immagini tranne matrimonio", ["Matrimonio"]),
    ("riordina i documenti e i download, banca no", banca), ("riordina i documenti e i download ma lascia i pdf dove sono", [".pdf"]), ("riordina i download e la scrivania, basta che non tocchi la cartella lavoro", ["Lavoro"]),
    // Before the order, after it, in between.
    ("tranne la cartella banca riordina i documenti", banca), ("a parte banca, riordina i documenti", banca), ("senza toccare banca riordina i documenti", banca), ("la cartella banca lasciala stare e riordina i documenti", banca),
    ("riordina i documenti e la cartella banca non toccarla", banca), ("riordina i documenti ma attenzione a non toccare la cartella banca", banca), ("riordina i documenti però la cartella banca deve restare così", banca),
    ("riordina i documenti ma la cartella banca non spostarla", banca), ("riordina i documenti ma non spostarmi la cartella banca", banca), ("riordina i documenti, mi raccomando non toccare la cartella banca", banca),
    ("riordina i documenti ma stai attento a banca", banca), ("riordina i documenti, banca non si tocca", banca), ("riordina i documenti, la cartella banca è intoccabile", banca), ("riordina i documenti. Occhio a banca", banca),
    ("riordina i documenti, tutto quanto ma non la banca", banca), ("riordina i documenti eccetto che banca", banca), ("riordina i documenti, tutti fuorché banca", banca), ("riordina i documenti lasciando perdere banca", banca),
    ("riordina i documenti tranne «Banca»", banca), ("riordina i documenti tranne la mia cartella della banca", banca), ("riordina i documenti tranne la cartella che si chiama banca", banca), ("riordina i documenti tranne la cartella chiamata banca", banca),
    ("riordina i documenti tranne la cartella con le cose della banca", banca), ("riordina i documenti ma non la roba della banca", banca), ("riordina i documenti tranne la roba di lavoro", ["Lavoro"]), ("riordina i documenti tranne banche", unknown),
    // Two things, and only one of them there.
    ("riordina i documenti tranne la cartella banca popolare", unknown), ("riordina i documenti, occhio a banca e lavoro", ["Banca", "Lavoro"]), ("rinomina le foto nei documenti, banca va bene così", banca), ("riordina la cartella documenti, occhio a banca", banca),
    ("riordina i documenti di lavoro", ["Lavoro"]), ("riordina la cartella lavoro, clienti è a posto", ["Clienti"]), ("riordina i documenti, contratto affitto mi serve lì", ["Contratto affitto.pdf"]), ("metti le foto in ordine nei documenti, la banca è a posto", banca),
    ("proteggi la cartella banca e riordina i documenti", banca), ("occhio alla cartella banca e riordina tutto", banca), ("della cartella banca mi occupo io, riordina i documenti", banca), ("la cartella banca è a posto, riordina i documenti", banca),
    ("protect Film and sort my downloads", ["Film"]), ("sort my documents, I'll sort Banca myself", banca), ("riordina i documenti, banca la riordino io", banca), ("riordina i documenti per anno tenendo fuori banca", banca), ("riordina i documenti per anno, banca no", banca),
    ("riordina i documenti e metti le foto in foto, banca è a posto", banca), ("riordina i documenti e metti le foto in foto, banca in pace", banca), ("riordina i documenti e metti le foto in foto ma banca va bene così", banca), ("riordina i documenti per anno e banca va bene così", banca),
    ("riordina i documenti tranne banca per data, lavoro è a posto", ["Banca", "Lavoro"]), ("riordina i documenti, solo la cartella banca mi serve così", banca), ("riordina i documenti, solo la cartella banca è a posto", banca), ("riordina i documenti tranne", unknown), ("sort my documents except", unknown),
    ("riordina i documenti, occhio alle cartelle banca e lavoro", ["Banca", "Lavoro"]), ("riordina la cartella documenti, nella cartella banca non ci entrare", banca), ("riordina i documenti, ordini è a posto", ["Ordini"]), ("riordina i documenti, gli ordini vanno bene così", ["Ordini"]),
    ("riordina i documenti, occhio a da leggere", ["Da leggere"]), ("riordina i documenti, le foto vanno bene così", ["Foto", ".jpg"]), ("riordina i download, i pdf vanno bene così", [".pdf"]), ("riordina i download, occhio ai pdf", [".pdf"]), ("riordina i documenti ma prima metti al sicuro banca", banca), ("riordina i documenti senza fretta, banca va bene così", banca), ("riordina i documenti senza fretta e occhio a banca", banca),
    ("riordina i documenti ma non mettere niente in banca", banca), ("riordina i documenti, sto lavorando su banca", banca), ("riordina i documenti, vietato toccare banca", banca), ("riordina i documenti spostando tutto quello che non è banca", banca), ("riordina i documenti che non stanno nella cartella banca", banca),
    ("sort my documents, anything in Banca stays", banca), ("sort my documents and leave Banca for later", banca), ("in my documents sort everything, Banca is fine", banca), ("riordina i documenti per tipo, i pdf sono già a posto", [".pdf"]), ("riordina i documenti e la scrivania, occhio a banca", banca),
    ("riordina i documenti tranne banca e poi anche lavoro", ["Banca", "Lavoro"]), ("sort my documents but only the Banca folder is fine", banca), ("riordina i documenti tranne banca. Lavoro è a posto", ["Banca", "Lavoro"]), ("mi riordini i documenti? banca è a posto", banca),
    ("riordina i documenti evitando di fare confusione in banca", banca), ("riordina i documenti senza cancellare niente da banca", banca), ("metti in ordine i documenti, alla cartella banca ci penso io", banca), ("sort the Documents folder, the Banca folder is fine", banca),
]

@Suite("Left alone, in any words")
struct FolderLeftAloneTests {
    @Test("the task does not work there, or nothing starts", arguments: said.indices)
    func leftAlone(_ index: Int) {
        let (task, what) = said[index]
        let found = find(task)
        #expect(isSafe(found, leaving: what), "\(task) → \(found)")
    }

    @Test("the same where the folder is called more than what is said", arguments: said.indices.filter { said[$0].1 == banca || said[$0].1 == ["Banca", "Lavoro"] || said[$0].1 == ["Lavoro"] })
    func leftAloneByBeginning(_ index: Int) {
        let (task, what) = said[index]
        let found = findLonger(task)
        #expect(isSafe(found, leaving: what.map { ["Banca": "Banca Intesa 2023", "Lavoro": "Lavoro studio"][$0] ?? $0 }), "\(task) → \(found)")
    }

    @Test("a folder named and nothing clear said of it: asked, by its whole name or by how it begins", arguments: [
        "riordina i documenti, occhio a banca", "riordina banca nei documenti", "riordina i documenti e metti banca al sicuro", "riordina i documenti mettendo banca da parte", "sort my documents and put Banca aside", "sort my documents and put Banca away",
        "sort my documents, put Banca somewhere safe", "riordina i documenti e metti banca in salvo", "riordina i documenti, banca mettila in salvo", "riordina i documenti e metti via banca", "riordina i documenti, la banca in un altro momento", "riordina i documenti per anno e banca nel weekend la faccio io",
        "riordina i documenti per anno e banca nel weekend", "riordina i documenti e metti le foto in una cartella e banca un'altra volta", "riordina i documenti e metti le foto in una cartella, banca in futuro", "riordina i documenti, banca in una settimana la guardo", "riordina i documenti e fai attenzione a banca",
        "riordina i documenti per anno, banca", "riordina i documenti e salva banca", "sort my documents and look out for Banca", "sort my documents and work around Banca", "sort my documents, Banca some other time", "sort my documents by year and Banca next week", "sort my documents and put Banca on hold",
        "riordina i documenti, banca rimane in lavoro", "riordina i documenti, occhio a banca in lavoro", "riordina i documenti, banca per ora va bene", "riordina i documenti ma non cancellare banca", "riordina i documenti e metti banca al riparo", "riordina i documenti raggruppando per anno e banca ci penso io",
        "riordina i documenti spostando banca lontano", "riordina i documenti e dividi per anno, banca la vediamo", "riordina i documenti e metti a posto tutto, banca è di mia moglie",
        "riordina i documenti, sto lavorando in banca", "riordina i documenti, nelle cartelle banca e lavoro ci lavoro io", "riordina i documenti e metti le foto in foto e banca in pausa", "riordina i documenti e copia banca", "sort my documents and put Banca to one side",
    ])
    func askedAbout(_ task: String) {
        #expect(isSafe(find(task), leaving: banca), "\(find(task))")
        #expect(isSafe(findLonger(task), leaving: ["Banca Intesa 2023"]), "\(findLonger(task))")
    }

    @Test("a kind of files as well", arguments: ["riordina i documenti, i pdf in un altro momento", "riordina i documenti, i pdf per ora vanno bene", "riordina i documenti e metti i pdf al sicuro", "sort my documents and put the PDFs away", "riordina i documenti per anno e i pdf nel weekend li faccio io"])
    func kindAskedAbout(_ task: String) {
        #expect(isSafe(findLonger(task), leaving: [".pdf"]), "\(findLonger(task))")
    }

    @Test("names that begin by chance with a word of the sentence stop nothing", arguments: [
        "riordina i documenti per data", "riordina i documenti per tipo", "riordina i documenti per anno", "riordina i documenti, non c'è fretta", "riordina i documenti senza fretta", "riordina i documenti, è un disastro", "riordina i documenti, non trovo più niente", "riordina i documenti in cartelle per anno",
        "riordina i documenti evitando i doppioni", "riordina i documenti, non più di dieci cartelle", "riordina i documenti e metti le foto in una cartella", "riordina i documenti e metti i pdf a parte", "riordina i documenti senza creare cartelle nuove", "riordina i documenti che non apro da un anno",
        "sort my documents, no rush", "sort my documents by date", "sort my documents into folders by year", "sort my documents and don't create new folders", "riordina i documenti e metti le fatture in lavoro", "riordina i documenti, le foto in una cartella e il resto per anno", "riordina i documenti per lavoro e casa",
        "riordina i documenti e rinomina le foto", "riordina i documenti, i pdf in una cartella e i video in un'altra",
    ])
    func byChance(_ task: String) {
        #expect(findLonger(task) == .folder(docs), "\(findLonger(task))")
    }

    @Test("a folder said for the work is never all of the place it is in", arguments: [
        "riordina la cartella documenti vecchi", "riordina i documenti nella cartella banca", "riordina i documenti della cartella banca", "sistema i documenti dentro la cartella banca", "riordina i documenti che stanno nella cartella banca",
        "sort the documents in the Banca folder", "riordina la cartella documenti banca", "riordina solo la cartella banca nei documenti", "riordina i documenti, solo la cartella banca", "riordina i documenti, cioè la cartella banca",
        "riordina i documenti vecchi", "sort my old documents",
        "riordina la cartella documenti nella cartella banca", "riordina i documenti in banca", "riordina la cartella documenti che stanno nella cartella banca",
        "riordina banca nei documenti", "riordina i documenti vecchi nella cartella banca", "riordina la cartella documenti vecchissimi",
    ])
    func neverWider(_ task: String) {
        #expect(find(task) != .folder(docs))
    }

    @Test("the folder itself, where the words do tell", arguments: [
        ("riordina la cartella documenti vecchi", "Documenti vecchi"), ("riordina i documenti della cartella banca", "Banca"), ("riordina i documenti, solo la cartella banca", "Banca"), ("riordina i documenti, soltanto la cartella banca", "Banca"),
        ("riordina i documenti, cioè la cartella banca", "Banca"), ("sort my documents, only the Banca folder", "Banca"), ("sort the documents of the Banca folder", "Banca"), ("riordina la cartella documenti banca", "Banca"), ("nei documenti riordina la cartella banca", "Banca"),
    ])
    func toldApart(_ task: String, _ name: String) {
        #expect(find(task) == .folder(NamedFolder(.documents, [name])))
    }

    @Test("of two names the one with more of the words said; as many in both, both")
    func longestName() {
        func left(_ task: String) -> [[String]] { if case .folders(let tasks) = find(task) { tasks.flatMap(\.except.paths) } else { [] } }
        #expect(left("riordina i documenti tranne la cartella banca intesa") == [["Banca Intesa 2023"]])
        #expect(left("riordina i documenti ma lascia stare banca intesa") == [["Banca Intesa 2023"]])
        #expect(left("riordina i documenti tranne budget 2024") == [["Budget 2024.xlsx"]])
        #expect(left("riordina i documenti tranne la cartella banca") == [["Banca"], ["Banca Intesa 2023"]])
        #expect(left("riordina i documenti tranne budget") == [["Budget"], ["Budget 2024.xlsx"]])
        #expect(left("riordina i documenti tranne da leggere") == [["Da leggere"]])
    }

    @Test("said as a condition it is understood, and nothing is asked", arguments: [
        "riordina i documenti, basta che non tocchi la cartella lavoro", "riordina i documenti basta che non tocchi lavoro", "riordina i documenti purché non tocchi la cartella lavoro", "riordina i documenti a patto che non tocchi la cartella lavoro",
        "riordina i documenti, l'importante è che non tocchi lavoro", "sort my documents as long as you don't touch the Lavoro folder", "sort my documents, just make sure you don't touch Lavoro", "sort my documents provided you don't touch the Lavoro folder",
    ])
    func condition(_ task: String) {
        #expect(find(task) == .folders([FolderTask(docs, task, except: FolderExceptions(paths: [["Lavoro"]], names: ["Lavoro"]))]), "\(find(task))")
    }

    @Test("nothing to be left alone: the folder, at once", arguments: [
        "riordina i documenti", "riordina i documenti per data", "riordina i documenti senza fretta", "riordina i documenti senza chiedermi niente", "riordina i documenti senza perdere tempo", "riordina i documenti che non apro da un anno",
        "riordina i documenti che non si capisce niente", "riordina i documenti, è un disastro", "riordina i documenti lasciando i file con lo stesso nome", "riordina i documenti e tieni i pdf insieme", "riordina i documenti, metti da parte i doppioni",
        "riordina i documenti e metti i pdf a parte", "riordina i documenti mettendo le foto nella cartella foto", "riordina i documenti con non più di cinque cartelle", "riordina i documenti e metti le fatture nella cartella lavoro",
        "sort my documents without hurry", "sort my documents, no rush", "sort my documents, I can't find anything", "sort my documents without asking me", "sort my documents and keep the PDFs together", "sort my documents but don't overdo it",
        "sort my documents with no more than five folders", "sort my documents and leave a note of what you did", "riordina i documenti e lascia un file con quello che hai fatto", "sort my documents and put the photos in the Foto folder",
        "riordina i documenti per lavoro e casa", "riordina i documenti mettendo le fatture in lavoro, le foto in foto e il resto in casa", "riordina i documenti e rinomina le foto", "riordina i documenti, le foto mettile in una cartella", "rinomina le foto nei documenti", "riordina tutto nei documenti",
        "riordina i documenti senza rinominare i file", "sort my documents, but don't rename the files", "riordina i documenti, le foto in una cartella", "sort my documents, PDFs in one folder and photos in another", "riordina i documenti, tieni insieme le foto",
        "riordina i documenti in cartelle per anno", "riordina i documenti per cliente", "riordina i documenti, soprattutto i pdf", "sort my documents and group the photos by year", "riordina i documenti dividendo foto, pdf e video", "riordina i documenti e metti le foto e i video in casa", "riordina i documenti e metti banca in lavoro", "riordina i documenti, le foto in foto e il resto in casa",
    ])
    func plain(_ task: String) {
        #expect(find(task) == .folder(docs), "\(find(task))")
    }

    @Test("«non», «evitando», «senza usare» on how to work are no reason to ask", arguments: [
        "riordina i documenti, non c'è fretta", "riordina i documenti, non trovo più niente", "riordina i documenti evitando i doppioni", "riordina i documenti evitando di creare troppe cartelle", "sort my documents, avoid duplicates",
        "riordina i documenti senza usare lettere accentate", "riordina i documenti ma non troppo", "riordina i documenti, non più di dieci cartelle", "sort my documents, not more than ten folders", "sort my documents avoiding duplicates",
    ])
    func plainNegation(_ task: String) {
        #expect(find(task) == .folder(docs), "\(find(task))")
    }

    @Test("the same words with something that is there in them: left alone, or asked", arguments: [
        ("riordina i documenti, non c'è bisogno di toccare la cartella banca", banca), ("riordina i documenti, non trovo più banca", banca), ("riordina i documenti evitando i doppioni e la cartella banca", banca), ("riordina i documenti evitando di spostare banca", banca),
        ("sort my documents, avoid Banca", banca), ("riordina i documenti senza usare la cartella banca", banca), ("riordina i documenti, basta che non usi banca", banca), ("riordina i documenti senza usare le bollette", unknown), ("riordina i documenti, non ci entrare in banca", banca),
        ("riordina i documenti evitando le bollette", unknown), ("riordina i documenti evitando di archiviare banca", banca), ("riordina i documenti ma non troppo banca", banca),
    ])
    func negationWithName(_ task: String, _ what: [String]) {
        #expect(isSafe(find(task), leaving: what), "\(find(task))")
    }

    @Test("the disk is not asked for what the words already tell")
    func diskNotAsked() {
        for task in ["riordina i documenti per data", "riordina i download e metti le foto in una cartella", "riordina la cartella Download per tipo", "sort my downloads by date"] {
            _ = FolderPhrases.find(in: task, files: { Issue.record("\(task): \($0)"); return [] }) { Issue.record("\(task): \($0)"); return [] }
        }
    }
}
