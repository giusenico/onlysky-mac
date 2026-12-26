import Testing
@testable import OnlySkyCore

@Suite("«Che compiti hai in corso?»")
struct BackgroundQuestionTests {
    @Test("asked", arguments: [
        "Che compiti hai in corso?", "OnlySky, che compiti hai in corso", "quali compiti hai in corso", "quanti compiti hai in corso adesso?", "che compiti stai facendo", "cosa stai facendo in background?",
        "che cosa stai facendo in sottofondo", "hai compiti in corso?", "ci sono compiti in background?", "a che punto sono i compiti in background", "dimmi i compiti in corso", "elenca i compiti in background",
        "che attività hai in corso", "cosa hai in background", "a che punto sono i compiti?", "OnlySky, a che punto sei con i compiti", "a che punto è il compito?",
        "What tasks are running?", "which tasks do you have running", "What are you doing in the background?", "what's running in the background", "any tasks running?", "are there any background tasks",
        "how many tasks are running right now", "list the running tasks", "show me your background tasks", "OnlySky, what tasks are running?", "what are you working on in the background",
        "how are the tasks going?", "how far along are the tasks", "what's the status of the tasks",
    ])
    func asked(_ said: String) { #expect(BackgroundQuestion.isAsked(said)) }

    @Test("Anything else is a request like any other", arguments: [
        "", "che compiti ho per domani", "che compiti ha Marta", "i compiti di matematica", "a che punto sono i compiti di matematica", "a che punto siamo", "cosa stai facendo", "cosa c'è in background", "ferma i compiti in background", "in background elenca i compiti",
        "fai i compiti in background", "aggiungi un compito", "apri le attività in corso", "riordina i download in background",
        "what's in the background", "what apps are running in the background", "what are you doing", "stop the running tasks", "add a task", "open my tasks", "tasks", "run the task in the background",
    ])
    func other(_ said: String) { #expect(!BackgroundQuestion.isAsked(said)) }

    @Test("«Ferma i compiti»: all of them, or the one that is named", arguments: [
        ("ferma i compiti", BackgroundStop.all), ("Ferma tutti i compiti!", .all), ("OnlySky, ferma i compiti in background per favore", .all), ("interrompi i compiti in corso", .all), ("ferma tutti e due i compiti", .all),
        ("annulla i compiti in sottofondo", .all), ("ferma il compito", .one([])), ("ferma il compito in background", .one([])), ("ferma il compito delle ricette", .one(["ricette"])),
        ("Ferma il compito sulle ricette vegane.", .one(["ricette", "vegane"])), ("ferma quel compito dei download", .one(["download"])), ("puoi fermare il compito del viaggio?", .one(["viaggio"])),
        ("stop the background tasks", .all), ("stop all the tasks", .all), ("cancel all of the running tasks", .all), ("stop the tasks you're running", .all), ("stop the recipe task", .one(["recipe"])),
        ("Can you stop the task about recipes?", .one(["recipes"])), ("cancel the background task", .one([])), ("please stop the download task now", .one(["download"])),
    ] as [(String, BackgroundStop?)])
    func stops(_ said: String, _ stop: BackgroundStop?) { #expect(BackgroundStop(said) == stop) }

    @Test("Not a stop of the background tasks", arguments: [
        "", "ferma", "ferma tutto", "compiti", "fai i compiti", "ferma i compiti di matematica", "ferma il compito delle ricette e apri Safari", "ferma il compito quando finisci", "ferma la musica", "stop", "stop task",
        "stop the music", "stop the recipe task and open Safari", "stop the task in ten minutes and tell me", "close the task manager", "apri il compito di Marta", "ferma il compito Marta",
    ])
    func noStop(_ said: String) { #expect(BackgroundStop(said) == nil) }

    @Test("Which one: a word of what was asked, singular or plural", arguments: [
        (["ricette"], "cerca tre ricette vegane", true), (["ricetta"], "cerca tre ricette vegane", true), (["recipe"], "find three vegan recipes", true), (["foto"], "riordina le fotografie", true),
        (["viaggio", "roma"], "organizza un viaggio a Roma", true), (["viaggio", "parigi"], "organizza un viaggio a Roma", false), (["cane"], "scrivi una canzone", false), (["due"], "confronta i duelli", false), (["ricette"], "", false),
    ])
    func isAbout(_ words: [String], _ task: String, _ same: Bool) { #expect(BackgroundStop.isAbout(words, task: task) == same) }

    @Test("«Ferma tutto» stops what goes on in the background too; the other stops, what runs in front")
    func stopsEverything() {
        let grammar = InstantGrammar()
        for stop in ["ferma tutto", "Ferma tutto!", "ok ferma tutto", "stop everything", "stop everything now", "cancel everything"] { #expect(grammar.stopsEverything(stop), "\(stop)") }
        for other in ["ferma", "stop", "basta", "stop it", "all right, stop", "seleziona tutto", "copia tutto", "ferma tutto il traffico in centro", "is everything ok"] { #expect(!grammar.stopsEverything(other), "\(other)") }
    }
}
