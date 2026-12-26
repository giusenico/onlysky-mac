// OnlySkyCore — what is asked of people in the room and in a call as much as of a Mac. «Puoi chiudere la finestra?», «puoi attivare il microfono?»,
// "can you go back?" to who shares their screen: a polite sentence says nothing of whom it is for, and here it would be missed if it was not
// for OnlySky. The judge is asked; with OnlySky's name in the sentence nobody is.
import OnlySkyContract

extension OpenMicFilter {
    /// The window, the call and what it hears and sees: asked of people while they talk with OnlySky too. `order`: with no good manners before it.
    static func isAskedOfPeople(_ order: ArraySlice<String>) -> Bool {
        guard let verb = order.first else { return false }
        let things = order.dropFirst()
        // «La finestra di Safari» is no window of a room.
        let isOfApp = things.contains(where: GrammarTables.softwareNames.contains)
        if !isOfApp, things.last.map(OpenMicTables.roomWindows.contains) == true, !things.contains("nuova"), !things.contains("new"), ["apri", "aprire", "aprirmi", "open", "opening"].contains(verb) { return true }
        if closes(verb), things.contains(where: { !isOfApp && OpenMicTables.roomWindows.contains($0) || OpenMicTables.calls.contains($0) }) { return true }
        if ["leave", "leaving", "end", "ending", "termina", "terminare", "abbandona", "abbandonare"].contains(verb), things.contains(where: OpenMicTables.calls.contains) { return true }
        return OpenMicTables.switchingStems.contains(where: verb.hasPrefix) && things.contains(where: OpenMicTables.callDevices.contains)
    }

    /// To show the screen, a window or a tab to the others: «condividi lo schermo», "can you share?", never «mostrami cosa c'è sullo schermo».
    static func sharesScreen(_ order: ArraySlice<String>) -> Bool {
        guard let verb = order.first else { return false }
        let things = order.dropFirst()
        let shares = OpenMicTables.sharingStems.contains(where: verb.hasPrefix)
        guard shares || ["mostra", "mostrare", "show", "showing"].contains(verb) else { return false }
        if shares, things.allSatisfy(OpenMicTables.sharingNow.contains) { return true }
        guard let thing = things.firstIndex(where: shares ? OpenMicTables.sharedThings.contains : { $0 == "schermo" || $0 == "screen" }) else { return false }
        // «Mostra a schermo intero» makes a window bigger.
        return things[..<thing].allSatisfy { OpenMicTables.sharingArticles.contains($0) && (shares || $0 != "a") }
    }

    /// In a polite sentence, wherever it is said: «puoi avviare la condivisione?», «puoi condividere un attimo lo schermo?», "can you share the slides?",
    /// "can you show us your screen?". Not «puoi condividere il documento?».
    static func speaksOfSharing(_ order: ArraySlice<String>) -> Bool {
        if order.contains(where: { ["sharing", "presenting"].contains($0) || $0.hasPrefix("condivision") }) { return true }
        if order.contains(where: { OpenMicTables.sharingWords.contains($0) || $0.hasPrefix("condivid") }),
           order.contains(where: { OpenMicTables.sharedThings.contains($0) || OpenMicTables.shownThings.contains($0) }) { return true }
        let showsUs = order.first.map { ["mostraci", "mostrarci"].contains($0) } == true || order.starts(with: ["show", "us"])
        return showsUs && order.contains { $0 == "schermo" || $0 == "screen" }
    }

    /// «Puoi disattivare l'audio?» in a call is about somebody's microphone; the plain order is the Mac's own sound.
    static func asksForSilence(_ order: ArraySlice<String>) -> Bool {
        guard let verb = order.first, (OpenMicTables.switchingStems + ["togli"]).contains(where: verb.hasPrefix), !["apr", "riapr", "open", "start"].contains(where: verb.hasPrefix) else { return false }
        return order.dropFirst().contains("audio")
    }

    /// `transcript` is one of these, with nobody named: neither a label of the screen nor the grammar takes it before the judge has said.
    public func isAskedOfPeople(_ transcript: String) -> Bool { analyse(transcript, words: TextNormalizer.words(transcript)).askedOfPeople || CallPhrases.isOrder(transcript) }

    /// Done at once, and gone: something closed, a page left with what was written in it, a form or a message sent, a text cut.
    static func wouldBeMissed(_ order: ArraySlice<String>) -> Bool {
        guard let verb = order.first else { return false }
        if closes(verb) || OpenMicTables.leavingStems.contains(where: verb.hasPrefix) || OpenMicTables.leaving.contains(where: { order.starts(with: $0) }) { return true }
        return OpenMicTables.pressingVerbs.contains(verb) && order.dropFirst().contains(where: ["invio", "enter", "return"].contains)
    }

    private static func closes(_ verb: String) -> Bool { ["chiud", "clos", "shut"].contains(where: verb.hasPrefix) }
}

extension OpenMicTables {
    static let sharingStems = ["condivid", "presenta", "share", "sharing", "present"]
    static let sharingWords: Set<String> = ["share", "present", "presenta", "presentare"], shownThings: Set<String> = ["slide", "slides", "presentazione", "presentation", "deck"]
    static let sharedThings: Set<String> = ["schermo", "screen", "desktop", "finestra", "window", "scheda", "tab"]
    static let sharingArticles: Set<String> = ["lo", "il", "la", "una", "un", "mio", "tuo", "mia", "tua", "questo", "questa", "tutto", "the", "a", "my", "your", "this", "whole", "entire"]
    static let sharingNow: Set<String> = ["ora", "adesso", "tu", "di", "nuovo", "now", "again"]
    static let roomWindows: Set<String> = ["finestra", "finestre", "window", "windows"]
    static let calls: Set<String> = ["chiamata", "videochiamata", "telefonata", "riunione", "call", "meeting"]
    static let callDevices: Set<String> = ["microfono", "microfoni", "videocamera", "telecamera", "fotocamera", "webcam", "camera", "mic", "microphone"]
    static let switchingStems = ["attiv", "riattiv", "disattiv", "accend", "riaccend", "spegn", "chiud", "apr", "riapr", "silenzi", "mut", "unmut", "turn", "switch", "enabl", "disabl", "start", "stop", "clos", "open"]
    /// A page goes with what was typed in it, a text with ⌘X.
    static let leavingStems = ["ricaric", "reload", "refresh", "tagli", "cut"]
    static let leaving: [[String]] = ["torna indietro", "tornare indietro", "torni indietro", "vai indietro", "andare indietro", "vada indietro", "torna alla pagina", "tornare alla pagina", "aggiorna la pagina", "aggiornare la pagina", "go back", "going back", "take me back"].map(words)
    static let pressingVerbs: Set<String> = ["premi", "premere", "premimi", "schiaccia", "schiacciare", "dai", "dare", "batti", "battere", "press", "pressing", "hit", "hitting"]
}
