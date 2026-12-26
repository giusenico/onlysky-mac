// OnlySkyKit — what is said of the background tasks: how they end, with a few words of what was asked, and what was done in a folder.
import Foundation
import OnlySkyContract
import OnlySkyPlatform

extension Messages {
    static var backgroundBusy: String {
        tr("Ho già \(Session.maxBackgroundTasks) compiti in corso: aspetta che ne finisca uno, o fermane uno, per esempio «ferma il compito delle ricette».",
           "I already have \(Session.maxBackgroundTasks) tasks running: wait for one to finish, or stop one, for example “stop the recipe task”.")
    }

    /// Claude Code's result: its first ~200 characters, on one line; then the files it wrote.
    static func backgroundFinished(_ task: String, _ result: String, files: [String] = []) -> String {
        let written = switch files.count {
        case 0: ""
        case 1: tr("C'è il file «\(fileName(files[0]))»: di' «aprilo» per vederlo.", "There’s the file “\(fileName(files[0]))”: say “open it” to see it.")
        default: tr("Ci sono \(files.count) file, tra cui «\(fileName(files[0]))»: di' «aprili» per vederli.", "There are \(files.count) files, “\(fileName(files[0]))” among them: say “open them” to see them.")
        }
        return joined(tr("Finito: \(brief(task))", "Done: \(brief(task))"), scrub(result), written)
    }

    static func taskFileOpened(_ name: String) -> String { tr("Ecco «\(fileName(name))».", "Here’s “\(fileName(name))”.") }

    /// `name`: the file selected there, that does not open by itself; nil: the folder was asked for, or there are several.
    static func taskFolderShown(_ name: String?) -> String {
        name.map { tr("Ti mostro «\(fileName($0))» nel Finder.", "Here’s “\(fileName($0))” in the Finder.") } ?? tr("Ecco la cartella, nel Finder.", "Here’s the folder, in the Finder.")
    }

    static var taskFilesGone: String { tr("Non riesco ad aprirlo: forse non c'è più.", "I can’t open it: it may be gone.") }

    /// Without the folders it is in.
    private static func fileName(_ path: String) -> String { scrub(path.split(separator: "/").last.map(String.init) ?? path, maxLength: 60) }

    static func backgroundFailed(_ task: String, _ message: String) -> String {
        joined(tr("Non riuscito: \(brief(task))", "Failed: \(brief(task))"), scrub(message))
    }

    static func backgroundsCancelled(_ count: Int) -> String {
        tr("Ho fermato i \(count) compiti in background.", "I stopped the \(count) background tasks.")
    }

    static var backgroundsContinue: String {
        tr("I compiti in background continuano: per fermarli di' ancora «ferma».", "The background tasks are still running: to stop them say “stop” again.")
    }

    /// The answer to «che compiti hai in corso?». `minutes`: how long each has been running, when that is worth a word.
    static func backgroundTasks(_ tasks: [String], minutes: [Int] = []) -> String {
        let list = tasks.enumerated().map { index, task in
            let running = index < minutes.count ? minutes[index] : 0
            return brief(task) + (running == 0 ? "" : running == 1 ? tr(" (da un minuto)", " (for a minute)") : tr(" (da \(running) minuti)", " (for \(running) minutes)"))
        }.joined(separator: "; ")
        let end = list.hasSuffix("…") ? "" : "."
        switch tasks.count {
        case 0: return tr("Non ho compiti in corso.", "I have no tasks running.")
        case 1: return tr("Ho un compito in corso: \(list)\(end)", "I have one task running: \(list)\(end)")
        default: return tr("Ho \(tasks.count) compiti in corso: \(list)\(end)", "I have \(tasks.count) tasks running: \(list)\(end)")
        }
    }

    static func backgroundStopped(_ task: String) -> String { tr("Ho fermato il compito: \(brief(task))", "I stopped the task: \(brief(task))") }

    /// «Ferma il compito» of several, or of one that is not there: `tasks` are those running.
    static func backgroundWhich(_ tasks: [String]) -> String {
        joined(tr("Dimmi quale, per esempio «ferma il compito delle ricette».", "Tell me which one, for example “stop the recipe task”."), backgroundTasks(tasks))
    }

    // MARK: - In a folder

    static func folderMissing(_ name: String) -> String {
        name.isEmpty ? tr("Non ho capito quale cartella o cosa lasciare stare: ridimmelo con i nomi, per esempio «riordina i download tranne Fatture».",
                          "I’m not sure which folder, or what to leave alone: say it again with the names, for example “tidy my downloads except Invoices”.")
            : tr("Non trovo la cartella «\(scrub(name))»: non ho avviato nulla.", "I can’t find the “\(scrub(name))” folder: I started nothing.")
    }

    static func folderAmbiguous(_ name: String, _ candidates: [String]) -> String {
        let list = scrub(candidates.prefix(4).joined(separator: ", "))
        return tr("Ho più cartelle «\(scrub(name))»: \(list). Ridimmelo dicendo dove sta.", "There’s more than one “\(scrub(name))” folder: \(list). Say it again with where it is.")
    }

    /// Something is to be left alone and nothing there has that name: better to ask than to touch it.
    static func folderExceptionMissing(_ name: String) -> String {
        tr("Lì dentro non trovo «\(scrub(name))», che vuoi lasciare com'è: non ho avviato nulla. Ridimmelo con il suo nome.",
           "I can’t find “\(scrub(name))” in there, which you want left alone: I started nothing. Say it again with its name.")
    }

    /// The words name several, and it is not sure that the same is wanted in each.
    static var folderSeveral: String { tr("Una cartella per volta: scegline una e ridimmelo.", "One folder at a time: pick one and ask me again.") }

    /// `room`: how many tasks may still start.
    static func folderTooMany(room: Int) -> String {
        guard room < Session.maxBackgroundTasks else {
            return tr("Al massimo \(room) cartelle per volta: scegline \(room) e ridimmelo.", "\(room) folders at a time at most: pick \(room) and ask me again.")
        }
        return room == 1 ? tr("Con i compiti già in corso c'è posto per una cartella sola: scegline una e ridimmelo.", "With the tasks already running there’s room for one folder only: pick one and ask me again.")
            : tr("Con il compito già in corso c'è posto per \(room) cartelle: scegline \(room) e ridimmelo.", "With the task already running there’s room for \(room) folders: pick \(room) and ask me again.")
    }

    static var folderForbidden: String {
        tr("Lì non lavoro: solo in Download, Scrivania, Documenti, Immagini, Filmati e Musica, o in una cartella lì dentro.",
           "I don’t work there: only in Downloads, Desktop, Documents, Pictures, Movies and Music, or a folder inside them.")
    }

    static func folderAtWork(_ name: String) -> String {
        tr("Ho già un compito in corso nella cartella \(scrub(name)): aspetta che finisca o di' «ferma il compito».", "I already have a task running in the \(scrub(name)) folder: wait for it to finish, or say “stop the task”.")
    }

    /// The end of a task in a folder: what was really done there, then Claude Code's own words, and how to have it all back.
    /// `undo`: whether «annulla» puts it back, now or once the request being carried out has ended.
    static func folderFinished(_ task: String, _ outcome: FolderOutcome, summary: String, undo: FolderUndoOffer = .now) -> String {
        // Nothing but these: the summary tells of moves that were not made.
        let isAllLeft = outcome.record.isEmpty && !outcome.left.isEmpty
        let done = outcome.problem == nil && outcome.record.isEmpty && summary.isEmpty && !isAllLeft ? tr("Non c'era niente da spostare.", "There was nothing to move.") : folderDone(outcome)
        let back = switch outcome.record.isEmpty ? .no : undo {
        case .no: ""
        case .now: tr("Di' «annulla» per rimettere tutto com'era.", "Say “undo” to put it all back.")
        case .afterTurn: tr("Quando ho finito quello che sto facendo, di' «annulla» per rimettere tutto com'era.", "Once I’m done with what I’m doing, say “undo” to put it all back.")
        }
        switch outcome.problem {
        case nil: return joined(tr("Finito: \(brief(task))", "Done: \(brief(task))"), done, isAllLeft ? "" : scrub(summary), folderLeft(outcome.left), back)
        case .refused(let why):
            return joined(tr("Non riuscito: \(brief(task))", "Failed: \(brief(task))"), tr("Non ho toccato nulla: \(why).", "I touched nothing: \(why)."))
        case .failed(let name):
            let stopped = tr("Mi sono fermato a «\(scrub(name))».", "I stopped at “\(scrub(name))”.")
            return joined(tr("Non riuscito: \(brief(task))", "Failed: \(brief(task))"), stopped, done, back)
        case .cancelled: return joined(tr("Fermato: \(brief(task))", "Stopped: \(brief(task))"), done, back)
        }
    }

    /// What the plan was about and stays where it is (`LeftAlone`).
    private static func folderLeft(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: tr("Ho lasciato dov'è «\(fileName(names[0]))»: è un download in corso, o appartiene a un'app.", "I left “\(fileName(names[0]))” where it is: it’s still downloading, or it belongs to an app.")
        default: tr("Ho lasciato dove sono \(names.count) elementi, tra cui «\(fileName(names[0]))»: sono download in corso, o appartengono ad app.",
                    "I left \(names.count) items where they are, “\(fileName(names[0]))” among them: they’re still downloading, or they belong to apps.")
        }
    }

    static func folderUndone(_ undo: FolderUndo) -> String {
        if undo.left == 0 { return tr("Fatto: ho rimesso tutto com'era.", "Done: I put everything back.") }
        let left = undo.left == 1 ? tr("Un elemento è cambiato nel frattempo: l'ho lasciato dov'è.", "One item has changed since: I left it where it is.")
            : tr("\(undo.left) elementi sono cambiati nel frattempo: li ho lasciati dove sono.", "\(undo.left) items have changed since: I left them where they are.")
        return undo.restored == 0 ? left : joined(tr("Ho rimesso a posto il resto", "I put the rest back"), left)
    }

    /// The owner stopped it: what it did so far stays.
    static func folderUndoStopped(_ undo: FolderUndo) -> String {
        joined(
            tr("Mi sono fermato", "I stopped"),
            undo.restored == 1 ? tr("Un elemento è tornato al suo posto", "One item is back in its place") : tr("\(undo.restored) elementi sono tornati al loro posto", "\(undo.restored) items are back in their place"),
            tr("Di' «annulla» per il resto.", "Say “undo” for the rest.")
        )
    }

    /// «Ho spostato o rinominato 12 elementi e creato 3 cartelle.» Empty when nothing was done.
    private static func folderDone(_ outcome: FolderOutcome) -> String {
        var made: [String] = []
        if outcome.newFolders > 0 {
            made.append(outcome.newFolders == 1 ? tr("una cartella", "one folder") : tr("\(outcome.newFolders) cartelle", "\(outcome.newFolders) folders"))
        }
        if outcome.newFiles > 0 { made.append(outcome.newFiles == 1 ? TaskFiles(outcome.record).names.first.map { tr("il file «\(fileName($0))»", "the file “\(fileName($0))”") } ?? tr("un file", "one file") : tr("\(outcome.newFiles) file", "\(outcome.newFiles) files")) }
        var done: [String] = []
        if outcome.moved > 0 {
            done.append(outcome.moved == 1 ? tr("spostato o rinominato un elemento", "moved or renamed one item")
                : tr("spostato o rinominato \(outcome.moved) elementi", "moved or renamed \(outcome.moved) items"))
        }
        let and = tr(" e ", " and ")
        if !made.isEmpty { done.append(tr("creato ", "created ") + made.joined(separator: and)) }
        return done.isEmpty ? "" : tr("Ho ", "I ") + done.joined(separator: and) + "."
    }

    // MARK: - Helpers

    /// A few words of what was asked, without its full stop.
    static func brief(_ task: String) -> String {
        let text = scrub(task)
        guard text.count > 40 else { return text.trimmingCharacters(in: CharacterSet(charactersIn: ".…!?; ")) }
        let cut = text.prefix(40)
        return cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)] + "…"
    }

    /// Each a sentence; the empty ones are left out.
    private static func joined(_ sentences: String...) -> String {
        sentences.filter { !$0.isEmpty }.reduce("") { text, next in
            text.isEmpty ? next : text + (text.last.map { ".…!?:;".contains($0) } == true ? " " : ". ") + next
        }
    }
}
