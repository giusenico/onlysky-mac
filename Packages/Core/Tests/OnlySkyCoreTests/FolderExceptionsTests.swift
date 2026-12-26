// «Riordina i documenti ma lascia stare la cartella banca»: what the owner wants left alone is never where the task works.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let banca = NamedFolder(.documents, ["Banca"])
private let disk: [NamedFolder: [String]] = [
    NamedFolder(.documents): ["Banca", "Lavoro", "Foto"], NamedFolder(.documents, ["Lavoro"]): ["Clienti", "Fatture"], NamedFolder(.downloads): ["Film", "Fatture"],
]

/// Files that are not folders.
private let files: [NamedFolder: [String]] = [NamedFolder(.documents): ["Budget 2024.xlsx", "note.txt"], banca: ["conto.pdf"], NamedFolder(.downloads): ["film.mp4"]]

private func find(_ task: String) -> FolderMention { FolderPhrases.find(in: task, files: { files[$0] ?? [] }) { disk[$0] ?? [] } }

/// What is left alone in the only folder of `task`; nil when it is not one with something to leave.
private func left(_ task: String, in folder: NamedFolder = NamedFolder(.documents)) -> FolderExceptions? {
    guard case .folders(let tasks) = find(task), tasks.count == 1, tasks[0].folder == folder, tasks[0].task == task else { return nil }
    return tasks[0].except
}

@Suite("What a task is to leave alone")
struct FolderExceptionsTests {
    @Test("the folder is worked in without it, however it is said", arguments: [
        "riordina i documenti ma lascia stare la cartella banca", "riordina i documenti lasciando fuori la cartella banca", "riordina i documenti tranne la cartella banca",
        "riordina i documenti eccetto la cartella banca", "riordina i documenti salvo la cartella banca", "riordina i documenti senza la cartella banca", "riordina i documenti senza toccare la cartella banca",
        "riordina i documenti a parte la cartella banca", "riordina i documenti ma escludi la cartella banca", "riordina i documenti ma non la cartella banca", "riordina i documenti e non toccare la cartella banca",
        "tranne la cartella banca, riordina i documenti", "riordina i documenti, la cartella banca lasciala stare", "riordina i documenti, la cartella banca no", "non toccare la cartella banca ma riordina i documenti",
        "sort my documents but leave the Banca folder alone", "sort my documents except the Banca folder", "sort my documents but not the Banca folder", "sort my documents apart from the Banca folder",
        "sort my documents and don't touch the Banca folder", "sort my documents, skip the Banca folder", "sort my documents without touching the Banca folder",
        "riordina i documenti tranne banca", "riordina i documenti, tranne Banca", "riordina i documenti tranne Documenti/Banca", "riordina i documenti fuorché la cartella Banca", "riordina i documenti ad eccezione della cartella banca",
        "riordina i documenti evitando di toccare la cartella banca", "riordina i documenti ma la cartella banca non toccarla", "riordina i documenti ma la cartella banca, non la toccare", "riordina i documenti e ignora la cartella banca",
        "riordina i documenti ma lascia la cartella banca com'è", "riordina i documenti ma lascia la cartella Banca dov'è", "riordina i documenti lasciando in pace la cartella banca", "riordina i documenti senza aprire quello che c'è nella cartella banca",
        "riordina i documenti per data tranne la cartella banca", "riordina i documenti tranne la cartella banca per data", "riordina tutto nei Documenti tranne la cartella banca", "riordina tutto tranne la cartella banca nei Documenti",
        "sort my documents but leave alone the Banca folder", "sort my documents leaving out the Banca folder", "sort my documents, but the Banca folder, don't touch it", "sort my documents and leave Banca as it is", "sort my documents except for Banca",
        "sort my documents but don't move anything in the Banca folder", "sort everything in my Documents except the Banca folder", "sort my documents ignoring the Banca folder", "riordina i documenti ma non spostare la cartella banca",
        "senza toccare la cartella banca riordina i documenti", "lascia stare la cartella banca e riordina i documenti", "leave the Banca folder alone and sort my documents", "riordina i documenti ma la cartella banca resta fuori",
        "riordina i documenti, la cartella banca esclusa", "riordina i documenti, banca esclusa", "riordina i documenti ma la cartella banca non va toccata", "riordina i documenti, la cartella banca non si tocca", "riordina i documenti, la cartella banca deve restare com'è",
        "riordina i documenti meno la cartella banca", "riordina i documenti e stai lontano dalla cartella banca", "sort my documents, the Banca folder must not be touched", "sort my documents, the Banca folder is off limits", "sort my documents but the Banca folder stays as it is",
        "sort my documents and stay out of the Banca folder", "sort my documents, Banca excluded", "sort my documents but don't read the Banca folder", "riordina i documenti ma non quella banca",
    ])
    func leftAlone(_ task: String) {
        #expect(left(task) == FolderExceptions(paths: [["Banca"]], names: ["Banca"]), "\(find(task))")
    }

    @Test("with no other place nothing starts, and which one is asked", arguments: [
        "riordina tutto tranne la cartella banca", "non riordinare la cartella banca", "sort everything except the Banca folder", "don't sort the Banca folder", "riordina la cartella banca, anzi non toccarla",
        "riordina la cartella banca nei documenti ma lascia stare la cartella banca", "riordina i download ma non i download", "non toccare la cartella banca",
    ])
    func nowhere(_ task: String) {
        #expect(find(task) == .missing(""))
    }

    @Test("a folder said apart, in words that do not tell why, is not worked in: which one is asked", arguments: [
        "sort my documents but the Banca folder", "riordina i documenti ma la cartella banca mi serve così", "riordina i documenti la cartella banca mi serve così", "riordina i documenti, la cartella banca è sacra", "riordina i download, la cartella banca mi serve così", "riordina i documenti, però la cartella banca mi serve così", "sort my documents, the Banca folder is not yours",
    ])
    func apart(_ task: String) {
        #expect([.missing(""), .several].contains(find(task)), "\(find(task))")
    }

    @Test("a folder said in its place is", arguments: ["riordina i documenti, solo la cartella banca", "sort my documents but only the Banca folder", "riordina la cartella banca nei documenti", "riordina, per favore, la cartella banca"])
    func inside(_ task: String) {
        #expect(find(task) == .folder(banca))
    }

    @Test("a name that nothing there has is asked about", arguments: [
        ("riordina i documenti tranne la cartella Bianca", "Bianca"), ("riordina i documenti ma lascia stare la cartella delle tasse", "tasse"), ("sort my documents except the taxes folder", "taxes"),
        ("riordina i download tranne la cartella banca", "banca"), ("riordina i documenti tranne quelli di oggi", "oggi"), ("riordina i documenti senza la cartella Bianca", "Bianca"),
    ])
    func unknown(_ task: String, _ name: String) {
        #expect(find(task) == .unknownException(name))
    }

    @Test("several, a file, a name that begins so, one inside another folder, all the folders")
    func others() {
        #expect(left("riordina i documenti tranne la cartella banca e la cartella lavoro")?.paths == [["Banca"], ["Lavoro"]])
        #expect(left("riordina i documenti tranne banca, foto e lavoro")?.paths == [["Banca"], ["Foto"], ["Lavoro"]])
        #expect(left("riordina i documenti tranne le cartelle banca e lavoro per data")?.paths == [["Banca"], ["Lavoro"]])
        #expect(left("riordina i documenti ma non toccare il file budget")?.paths == [["Budget 2024.xlsx"]])
        #expect(left("riordina i documenti ma non la cartella clienti")?.paths == [["Lavoro", "Clienti"]])
        #expect(left("riordina i documenti tranne Lavoro/Fatture")?.paths == [["Lavoro", "Fatture"]])
        #expect(left("riordina i documenti lasciando stare le cartelle")?.paths == [["Banca"], ["Lavoro"], ["Foto"]])
        #expect(left("riordina la cartella lavoro ma non la cartella fatture", in: NamedFolder(.documents, ["Lavoro"]))?.paths == [["Fatture"]])
        #expect(left("riordina i documenti senza toccare la cartella banca e senza toccare le foto")?.paths == [["Banca"], ["Foto"]])
    }

    @Test("a kind of files, by how their names end")
    func kinds() {
        #expect(left("riordina i download tranne i pdf", in: NamedFolder(.downloads)) == FolderExceptions(endings: ["pdf"], names: ["pdf"]))
        #expect(left("sort my downloads but leave the PDFs alone", in: NamedFolder(.downloads))?.endings == ["pdf"])
        #expect(left("riordina tutto tranne i pdf nei Download", in: NamedFolder(.downloads))?.endings == ["pdf"])
        #expect(left("riordina i download senza toccare le immagini", in: NamedFolder(.downloads))?.endings.isSuperset(of: ["jpg", "heic", "png"]) == true)
        #expect(left("riordina i documenti tranne le foto").map { $0.paths == [["Foto"]] && $0.endings.contains("jpg") } == true)
    }

    @Test("how to work is not something to leave alone", arguments: [
        "riordina i documenti senza creare cartelle nuove", "riordina i documenti senza cambiare i nomi", "riordina i documenti ma non cancellare niente", "sort my documents without renaming anything", "sort my documents but don't delete anything",
        "riordina i documenti lasciando i nomi originali", "sort my documents and don't create new folders", "riordina i documenti senza fare confusione", "riordina i documenti che non uso",
    ])
    func howToWork(_ task: String) {
        #expect(find(task) == .folder(NamedFolder(.documents)))
    }

    @Test("a request with no folder in it stays so", arguments: ["cerca ricette senza glutine", "cerca un volo per Roma ma non di notte", "find recipes without nuts", "scrivi un riassunto che non sia lungo"])
    func noFolder(_ task: String) {
        #expect(find(task) == .none)
    }

    @Test("in several folders it is left alone where it is, and one of them can be left out")
    func series() {
        let leaving = FolderExceptions(paths: [["Banca"]], names: ["Banca"])
        #expect(find("riordina i download e i documenti tranne la cartella banca") == .folders([
            FolderTask(NamedFolder(.downloads), "riordina i download, tranne la cartella banca"), FolderTask(NamedFolder(.documents), "riordina i documenti, tranne la cartella banca", except: leaving),
        ]))
        #expect(find("riordina i download e i documenti ma lascia stare la cartella fatture") == .folders([
            FolderTask(NamedFolder(.downloads), "riordina i download, ma lascia stare la cartella fatture", except: FolderExceptions(paths: [["Fatture"]], names: ["Fatture"])),
            FolderTask(NamedFolder(.documents), "riordina i documenti, ma lascia stare la cartella fatture", except: FolderExceptions(paths: [["Lavoro", "Fatture"]], names: ["Lavoro/Fatture"])),
        ]))
        #expect(find("riordina i download e i documenti ma non i documenti") == .folder(NamedFolder(.downloads)))
        #expect(find("riordina i download e i documenti tranne la cartella Bianca") == .unknownException("Bianca"))
        // Another place, or the documents that are there: left alone, and said in the question.
        guard case .folders(let tasks) = find("riordina i download e la scrivania ma non i documenti") else { Issue.record("no folders"); return }
        #expect(tasks.map(\.task) == ["riordina i download, ma non i documenti", "riordina la scrivania, ma non i documenti"])
        #expect(tasks.allSatisfy { $0.except.names == ["documenti"] && $0.except.endings.contains("pdf") })
    }

    @Test("a library or a hidden folder said there is still refused")
    func forbidden() {
        #expect(find("riordina i documenti tranne ~/.ssh") == .forbidden)
    }
}
