// What somebody who uses a Mac by voice alone says in one morning, and what each sentence becomes: done at once, an alert, text, the live board, a
// task out of sight, an answer in words, or a request for the planner. A change of any of them shows here.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("The sentences of a morning")
struct MorningSentencesTests {
    static let italian: [(String, String)] = [
        // Mail
        ("apri la posta", "open Mail"), ("apri Mail", "open Mail"), ("scrivi una mail a Marco", "planner"), ("nuova mail", "planner"), ("leggimi l'ultima mail", "planner"), ("rispondi a questa mail", "planner"),
        ("rispondi che va bene", "planner"), ("inoltra questa mail a Laura", "planner"), ("invia", "planner"), ("archivia questa mail", "planner"), ("elimina questa mail", "planner"), ("mail successiva", "planner"),
        ("c'è posta nuova?", "planner"),
        // Browser
        ("apri Safari", "open Safari"), ("vai su YouTube", "open YouTube"), ("apri una nuova scheda", "cmd+t"), ("chiudi la scheda", "cmd+w"), ("riapri l'ultima scheda chiusa", "cmd+shift+t"), ("vai alla scheda tre", "planner"),
        ("passa alla prossima scheda", "ctrl+tab"), ("torna indietro", "cmd+["), ("ricarica la pagina", "cmd+r"), ("cerca il meteo di domani", "planner"), ("cerca su Google ricetta della carbonara", "web «ricetta della carbonara»"),
        ("cerca pasta in questa pagina", "planner"), ("ingrandisci la pagina", "cmd+="), ("metti la pagina a schermo intero", "planner"), ("scorri giù", "scroll down 3"), ("vai in fondo alla pagina", "cmd+down"),
        ("torna in cima", "cmd+up"), ("clicca sul primo risultato", "planner"), ("clicca accedi", "planner"), ("copia il link", "planner"), ("leggimi questa pagina", "planner"), ("riassumi questo articolo", "planner"),
        ("aggiungi ai preferiti", "planner"), ("metti a schermo intero il video", "planner"), ("salta la pubblicità", "planner"), ("scarica questo file", "planner"),
        // Files
        ("apri la cartella download", "open Finder, alt+cmd+l"), ("apri i documenti", "open Finder, cmd+shift+o"), ("apri l'ultimo file scaricato", "planner"), ("crea una nuova cartella", "planner"), ("rinomina questo file", "planner"),
        ("butta questo file nel cestino", "planner"), ("svuota il cestino", "planner"), ("riordina i download", "planner"), ("trova il contratto", "planner"), ("fai uno screenshot", "cmd+shift+3"), ("stampa", "cmd+p"), ("salva", "cmd+s"),
        ("salva con nome", "cmd+shift+s"), ("mostra la scrivania", "f11"),
        // Music
        ("metti un po' di musica", "planner"), ("metti in pausa", "pausemedia"), ("metti i Coldplay", "planner"), ("prossima canzone", "nexttrack"), ("alza il volume", "volume+12"), ("abbassa un po'", "planner"),
        ("volume al massimo", "volume=100"), ("che canzone è questa?", "planner"), ("ferma la musica", "pausemedia"), ("togli l'audio", "mute"), ("riprendi la musica", "playmedia"), ("più forte", "volume+12"),
        // Windows
        ("chiudi la finestra", "planner"), ("riduci a icona", "cmd+m"), ("riduci tutto a icona", "planner"), ("metti Safari a sinistra e Note a destra", "planner"), ("passa a Safari", "open Safari"), ("torna all'app di prima", "planner"),
        ("chiudi Safari", "planner"), ("esci da Spotify", "planner"), ("schermo intero", "cmd+ctrl+f"), ("mostra tutte le finestre", "ctrl+up"), ("nascondi questa finestra", "cmd+m"), ("sposta la finestra a destra", "ctrl+fn+right"),
        ("finestra successiva", "planner"), ("cambia finestra", "planner"), ("chiudi tutto", "planner"),
        // Text
        ("detta", "planner"), ("scrivi ciao come stai", "type «ciao come stai»"), ("a capo", "shift+return"), ("punto e a capo", "planner"), ("cancella l'ultima parola", "alt+delete"), ("cancella tutto", "cmd+a, delete"),
        ("seleziona tutto", "cmd+a"), ("copia", "cmd+c"), ("incolla", "cmd+v"), ("annulla", "cmd+z"), ("ripeti", "planner"), ("rifai", "cmd+shift+z"), ("metti in grassetto", "cmd+b"), ("correggi l'ultima frase", "planner"), ("traduci in inglese", "selected text"),
        ("sostituisci Marco con Luca", "selected text"), ("vai alla fine della riga", "cmd+right"), ("seleziona l'ultima frase", "planner"), ("premi invio", "return"), ("conferma", "planner"), ("ok", "planner"),
        // Notes, reminders, calendar
        ("apri le note", "open Notes"), ("nuova nota", "planner"), ("aggiungi il latte alla lista della spesa", "planner"), ("prendi nota che domani arriva il tecnico", "planner"),
        ("ricordami di chiamare il dentista alle tre", "alert reminder(\"chiamare il dentista\")"), ("metti un timer di dieci minuti", "alert timer(seconds: 600, label: nil)"), ("svegliami alle sette", "alert wake"),
        ("quanto manca al timer?", "talk"), ("cosa ho oggi in calendario?", "planner"), ("crea un evento domani alle dieci", "planner"), ("quando ho la prossima riunione?", "planner"), ("che ore sono?", "the Mac answers"),
        ("che giorno è oggi?", "the Mac answers"),
        // Calls and messages
        ("chiama Marco", "planner"), ("rispondi alla chiamata", "planner"), ("riaggancia", "planner"), ("disattiva il microfono", "planner"), ("spegni la videocamera", "planner"), ("scrivi a Laura che arrivo tardi", "planner"),
        ("leggimi i messaggi", "planner"), ("apri WhatsApp", "open WhatsApp"),
        // The Mac, and OnlySky
        ("abbassa la luminosità", "f14, f14"), ("attiva la modalità scura", "planner"), ("attiva non disturbare", "planner"), ("collega le cuffie", "planner"), ("apri le impostazioni", "open System Settings"),
        ("quanta batteria ho?", "the Mac answers"), ("metti in stop il Mac", "planner"), ("mostra i numeri", "numbers"), ("clicca il tre", "planner"), ("cosa vedi sullo schermo?", "planner"), ("cosa sai fare?", "list"), ("aspetta", "planner"),
        ("basta", "stop"), ("ancora", "planner"), ("vai più piano", "pace"), ("grazie", "planner"),
        // Said with more words
        ("torna su", "scroll up 3"), ("torna all'inizio", "cmd+up"), ("copia tutto", "cmd+a, cmd+c"), ("scrivi ci vediamo alle nove", "type «ci vediamo alle nove»"), ("scrivi la data di oggi", "planner"),
        ("scrivi un riassunto di questa pagina", "planner"), ("scrivi che arrivo tardi", "planner"), ("cerca un ristorante aperto alle nove", "planner"), ("apri Safari alle nove", "alert act"),
        ("fra dieci minuti ferma la musica", "alert act"), ("metti su la musica", "playmedia"), ("più giù", "scroll down 3"), ("annulla l'ultima modifica", "cmd+z"),
    ]

    static let english: [(String, String)] = [
        // Mail
        ("open my mail", "open Mail"), ("write an email to Mark", "planner"), ("new email", "planner"), ("read me the last email", "planner"), ("reply to this email", "planner"), ("reply that it's fine", "planner"),
        ("forward this to Laura", "planner"), ("send it", "planner"), ("archive this", "planner"), ("delete this email", "planner"), ("next email", "planner"), ("any new mail?", "planner"),
        // Browser
        ("open Safari", "open Safari"), ("go to YouTube", "open YouTube"), ("open a new tab", "cmd+t"), ("close the tab", "cmd+w"), ("reopen the last closed tab", "cmd+shift+t"), ("go to tab three", "planner"), ("next tab", "ctrl+tab"),
        ("go back", "cmd+["), ("refresh the page", "cmd+r"), ("search for the weather tomorrow", "planner"), ("google a carbonara recipe", "web «a carbonara recipe»"), ("find pasta on this page", "planner"), ("zoom in", "cmd+="),
        ("make the page bigger", "cmd+="), ("scroll down", "scroll down 3"), ("go to the bottom of the page", "cmd+down"), ("go back to the top", "cmd+up"), ("click the first result", "planner"), ("click sign in", "planner"),
        ("copy the link", "planner"), ("read this page to me", "planner"), ("summarize this article", "planner"), ("bookmark this page", "planner"), ("make the video full screen", "planner"), ("skip the ad", "planner"),
        ("download this file", "planner"),
        // Files
        ("open the downloads folder", "open Finder, alt+cmd+l"), ("open my documents", "open Finder, cmd+shift+o"), ("open the last file I downloaded", "planner"), ("make a new folder", "planner"), ("rename this file", "planner"),
        ("move this file to the trash", "planner"), ("empty the trash", "planner"), ("tidy up my downloads", "planner"), ("find the contract", "planner"), ("take a screenshot", "cmd+shift+3"), ("print this", "cmd+p"), ("save", "cmd+s"),
        ("save as", "cmd+shift+s"), ("show the desktop", "f11"),
        // Music
        ("play some music", "planner"), ("pause", "pausemedia"), ("play Coldplay", "planner"), ("next song", "nexttrack"), ("turn it up", "volume+12"), ("turn it down a bit", "volume-6"), ("volume to the max", "volume=100"),
        ("what song is this?", "planner"), ("stop the music", "pausemedia"), ("mute", "mute"), ("resume the music", "playmedia"), ("louder", "volume+12"),
        // Windows
        ("close the window", "planner"), ("minimize this", "cmd+m"), ("minimize everything", "planner"), ("put Safari on the left and Notes on the right", "planner"), ("switch to Safari", "open Safari"),
        ("go back to the previous app", "planner"), ("close Safari", "planner"), ("quit Spotify", "planner"), ("full screen", "cmd+ctrl+f"), ("show all windows", "ctrl+up"), ("hide this window", "cmd+m"),
        ("move the window to the right", "ctrl+fn+right"), ("next window", "planner"), ("switch window", "planner"), ("close everything", "planner"),
        // Text
        ("start dictation", "dictation"), ("type hello how are you", "type «hello how are you»"), ("new line", "shift+return"), ("new paragraph", "shift+return, shift+return"), ("delete the last word", "alt+delete"),
        ("delete everything", "cmd+a, delete"), ("select all", "cmd+a"), ("copy", "cmd+c"), ("paste", "cmd+v"), ("undo", "cmd+z"), ("redo", "cmd+shift+z"), ("make it bold", "cmd+b"), ("fix the last sentence", "planner"),
        ("translate this into Italian", "selected text"), ("replace Mark with Luke", "selected text"), ("go to the end of the line", "cmd+right"), ("press enter", "return"), ("confirm", "planner"), ("okay", "planner"),
        // Notes, reminders, calendar
        ("open Notes", "open Notes"), ("new note", "planner"), ("add milk to the shopping list", "planner"), ("make a note that the plumber comes tomorrow", "planner"),
        ("remind me to call the dentist at three", "alert reminder(\"call the dentist\")"), ("set a timer for ten minutes", "alert timer(seconds: 600, label: nil)"), ("wake me up at seven", "alert wake"),
        ("how long is left on the timer?", "talk"), ("what's on my calendar today?", "planner"), ("create an event tomorrow at ten", "planner"), ("when is my next meeting?", "planner"), ("what time is it?", "the Mac answers"),
        ("what day is it?", "the Mac answers"),
        // Calls and messages
        ("call Mark", "planner"), ("answer the call", "planner"), ("hang up", "planner"), ("mute my microphone", "planner"), ("turn off the camera", "planner"), ("tell Laura I'm running late", "planner"), ("read my messages", "planner"),
        ("open WhatsApp", "open WhatsApp"),
        // The Mac, and OnlySky
        ("dim the screen", "f14, f14"), ("turn on dark mode", "planner"), ("turn on do not disturb", "planner"), ("connect my headphones", "planner"), ("open settings", "open System Settings"), ("how much battery do I have?", "the Mac answers"),
        ("put the Mac to sleep", "planner"), ("show numbers", "numbers"), ("click three", "planner"), ("what's on my screen?", "planner"), ("what can you do?", "list"), ("wait", "planner"), ("stop", "stop"), ("again", "planner"),
        ("slow down", "pace"), ("thanks", "planner"),
        // Said with more words
        ("go back up", "scroll up 3"), ("copy everything", "cmd+a, cmd+c"), ("type see you at nine", "type «see you at nine»"), ("type today's date", "planner"), ("write a summary of this page", "planner"),
        ("find a restaurant open at nine", "planner"), ("open Safari at nine", "alert act"), ("in ten minutes stop the music", "alert act"), ("put some music on", "playmedia"), ("a bit further down", "scroll down 3"), ("undo the last change", "cmd+z"),
    ]

    /// Only with something to act on there: a page of a browser in front, or a text around the cursor.
    static let onScreen: [(String, String)] = [
        ("vai alla scheda tre", "cmd+3"), ("clicca sul primo risultato", "click «Primo risultato»"), ("clicca accedi", "click «Accedi»"), ("chiudi Safari", "cmd+q"), ("a capo", "planner"), ("cancella l'ultima parola", "planner"), ("cancella tutto", "planner"),
        ("metti in grassetto", "planner"), ("vai alla fine della riga", "planner"), ("go to tab three", "cmd+3"), ("click sign in", "click «Sign in»"), ("close Safari", "cmd+q"), ("new line", "planner"), ("delete everything", "planner"), ("make it bold", "planner"),
        ("vai in fondo alla pagina", "end"), ("torna in cima", "home"), ("go to the bottom of the page", "end"), ("go back to the top", "home"),
    ]

    /// Certain once the screen is read, whatever is on it.
    static let onAnyScreen = [
        "chiudi la finestra": "closewindow", "close the window": "closewindow", "torna all'app di prima": "open Notes", "go back to the previous app": "open Notes",
        "cerca pasta in questa pagina": "cmd+f, type «pasta»", "find pasta on this page": "cmd+f, type «pasta»",
    ]

    /// Certain in one app, or in a call: in any other they are the planner's.
    static let inTheirApp: [(String, UISnapshot, String)] = {
        let (mail, notes) = (screen("Mail", "com.apple.mail", "AXTable", []), screen("Notes", "com.apple.Notes", "AXTextArea", []))
        let zoom = screen("zoom.us", "us.zoom.xos", "AXGroup", ["Mute my audio", "Start video"], title: "Zoom Meeting")
        let hidden = screen("zoom.us", "us.zoom.xos", "AXGroup", [], title: "Zoom Meeting")
        let meet = screen("Safari", "com.apple.Safari", "AXWebArea", ["Disattiva microfono (⌘ + D)", "Disattiva videocamera (⌘ + E)"], host: "meet.google.com")
        return [
            ("nuova mail", mail, "cmd+n"), ("new email", mail, "cmd+n"), ("nuova nota", notes, "cmd+n"), ("new note", notes, "cmd+n"),
            ("disattiva il microfono", meet, "click «Disattiva microfono (⌘ + D)»"), ("mute my microphone", zoom, "click «Mute my audio»"), ("mute my microphone", hidden, "planner"),
            ("spegni la videocamera", meet, "click «Disattiva videocamera (⌘ + E)»"), ("turn off the camera", zoom, "say"), ("turn off the camera", hidden, "planner"),
        ]
    }()

    private struct NoDrafter: BoardDrafting {
        func lines(for draft: BoardDraft) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream { $0.finish() } }
    }

    private func session() -> Session {
        let planner = FakePlanner([], outcome: .done(summary: "Fatto."))
        return Harness(
            mode: .act, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), responder: FakeResponder([.text("Bene.")]), drafter: NoDrafter(), speakerIdentifier: FakeVoices(),
            wiring: AlertDesk().wiring {
                $0.ownerPreferences = OwnerPreferences()
                $0.helpIsUp = { false }
                $0.macFacts = MacFacts(calendar: { .current }, battery: { MacBattery(percent: 62, isPluggedIn: false, isCharging: false) })
                $0.previousApp = { _ in OpenApp(name: "Notes", bundleID: "com.apple.Notes") }
            }
        ).session
    }

    /// In the order the session looks (`Session.handle`, `TurnRun.route`), with nothing running and an app in front of which nothing is known.
    private func became(_ text: String, _ session: Session, on screen: UISnapshot? = nil) -> String {
        if session.speakerMode(text) != nil { return "who commands" }
        if session.helpCommand(text) != nil { return "list" }
        if !BarPhrases.commands(text).isEmpty { return "bar" }
        if session.paceCommand(text) != nil { return "pace" }
        if session.numbersCommand(text) != nil { return "numbers" }
        if let words = session.alertWords(text) { if case .plain(_, let purpose) = words { return "alert \(purpose)" } else { return "alerts" } }
        if session.preferenceCommand(text) != nil { return "preference" }
        if BackgroundQuestion.isAsked(text) || session.backgroundStop(text) != nil { return "tasks" }
        if session.boardOrder(text) != nil { return "board" }
        if DictationPhrases.opening(text) != nil { return "dictation" }
        // With nothing selected, the planner's.
        if SelectedTextPhrases.order(in: text) != nil { return "selected text" }
        if session.takesTalkRoute(text, whileRunning: false) { return session.macAnswer(text) == nil ? "talk" : "the Mac answers" }
        switch session.route(for: text, snapshot: screen, preferences: [], continues: false, takesUp: false, now: session.timing.now()) {
        case .stop: return "stop"
        case .instant(let actions): return actions.map(Self.brief).joined(separator: ", ")
        case .webSearch(let query): return "web «\(query)»"
        case .background: return "background"
        case .element(let match): return "click «\(match.element.label)»"
        case .executor, .planner: return "planner"
        }
    }

    private static func brief(_ action: Action) -> String {
        switch action {
        case .key(let chord): (chord.modifiers.map(\.rawValue).sorted() + [chord.key]).joined(separator: "+")
        case .open(let app): "open \(app)"
        case .scroll(let direction, let amount, _): "scroll \(direction) \(amount)"
        case .type(_, let text): "type «\(text)»"
        case .say: "say"
        default: "\(action)"
        }
    }

    private static func screen(_ app: String, _ bundleID: String, _ role: String, _ labels: [String], title: String? = nil, host: String? = nil) -> UISnapshot {
        let elements = [("", role)] + labels.map { ($0, "AXButton") }
        return UISnapshot(appName: app, bundleID: bundleID, windowTitle: title, elements: elements.enumerated().map { index, element in
            UIElement(id: index + 1, role: element.1, label: element.0, value: nil, frame: CGRect(x: 0, y: index * 30, width: 100, height: 20), enabled: true, focused: index == 0, secure: false)
        }, takenAt: Date(timeIntervalSince1970: 0), pageHost: host)
    }
    private static let browser = screen("Safari", "com.apple.Safari", "AXWebArea", ["Accedi", "Sign in", "Primo risultato", "Copia link", "Condividi", "Scarica"])
    private static let text = screen("TextEdit", "com.apple.TextEdit", "AXTextArea", ["Stili", "Allinea", "Interlinea", "Elenco", "Colore"])

    @Test("What each becomes", arguments: italian + english)
    func table(_ said: String, _ expected: String) { #expect(became(said, session()) == expected) }

    @Test("With a page in front", arguments: onScreen)
    func page(_ said: String, _ expected: String) { #expect(became(said, session(), on: Self.browser) == expected) }

    @Test("In a text the same words write and correct")
    func text() {
        let session = session()
        // In a document ↩ is the key of a new line.
        for (said, expected) in Self.italian + Self.english {
            #expect(became(said, session, on: Self.text) == Self.onAnyScreen[said] ?? expected.replacingOccurrences(of: "shift+return", with: "return"), "\(said)")
        }
        for (said, expected) in Self.onAnyScreen { #expect(became(said, session, on: Self.browser) == expected, "\(said)") }
    }

    @Test("In the app they are about")
    func inTheirApp() {
        let session = session()
        for (said, screen, expected) in Self.inTheirApp { #expect(became(said, session, on: screen) == expected, "\(said)") }
        for said in Set(Self.inTheirApp.map(\.0)) { #expect(became(said, session, on: Self.browser) == "planner", "\(said)") }
    }

    @Test("In a conversation all of them are heard, but for what only approves, thanks or is one word of any talk")
    func heard() {
        let dropped = (Self.italian + Self.english).map(\.0).filter {
            if case .ignore = OpenMicFilter().judge($0, context: OpenMicContext(inConversation: true)) { true } else { false }
        }
        #expect(dropped == ["detta", "conferma", "ok", "ancora", "grazie", "confirm", "okay", "thanks"])
    }
}
