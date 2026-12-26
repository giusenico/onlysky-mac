import Testing
@testable import OnlySkyCore

@Suite("«Aprilo» after a background task")
struct TaskResultRequestTests {
    @Test("no task is named: it is about one only right after it ended", arguments: [
        ("aprilo", false), ("Aprilo!", false), ("OnlySky, aprilo", false), ("ok, mostramelo", false), ("puoi aprirlo per favore?", false), ("aprili", false), ("fammelo vedere", false), ("apri il file", false), ("mostrami i file", false),
        ("fammi vedere il risultato", false), ("apri la cartella", true), ("aprilo nel Finder", true), ("mostrami i file nel Finder", true),
        ("open it", false), ("Great, open it", false), ("Sì, aprilo", false), ("Benissimo, mostramelo.", false), ("open it please", false), ("show me", false), ("show it to me", false), ("let me see it", false), ("open the file", false), ("show me the results", false), ("open the folder", true),
        ("show it in the Finder", true),
    ])
    func unnamed(_ said: String, _ wantsFolder: Bool) {
        #expect(TaskResultRequest(said) == TaskResultRequest(wantsFolder: wantsFolder))
    }

    @Test("the last one, or the one its words are about", arguments: [
        ("apri la cartella del compito", TaskResultRequest(task: [], wantsFolder: true)), ("mostrami il risultato del compito", TaskResultRequest(task: [])), ("apri i file del compito in background", TaskResultRequest(task: [])),
        ("apri la cartella dell'ultimo compito", TaskResultRequest(task: [], wantsFolder: true)), ("apri il file del compito delle ricette", TaskResultRequest(task: ["ricette"])),
        ("apri la cartella del compito sulle ricette vegane", TaskResultRequest(task: ["ricette", "vegane"], wantsFolder: true)),
        ("open the task folder", TaskResultRequest(task: [], wantsFolder: true)), ("open the task's folder", TaskResultRequest(task: [], wantsFolder: true)), ("show me the result of the task", TaskResultRequest(task: [])),
        ("open the recipe task's file", TaskResultRequest(task: ["recipe"])), ("open the folder of the task about recipes", TaskResultRequest(task: ["recipes"], wantsFolder: true)),
    ])
    func named(_ said: String, _ request: TaskResultRequest) {
        #expect(TaskResultRequest(said) == request)
    }

    @Test("something else", arguments: [
        "", "apri", "apri Safari", "apri la cartella Download", "apri la cartella delle ricette", "apri il file di Marta", "apri il file e stampalo", "aprilo in Chrome", "aprilo con Anteprima", "aprile", "mostrami i compiti", "apri il compito", "ottimo", "sì",
        "apri il file del compito e mandalo a Marta", "apri il risultato della partita", "chiudilo", "open Safari", "open the Downloads folder", "open the file menu", "open it in Chrome", "show me the news", "open the task manager",
        "show me how to do it", "open the results page",
    ])
    func other(_ said: String) {
        #expect(TaskResultRequest(said) == nil)
    }
}
