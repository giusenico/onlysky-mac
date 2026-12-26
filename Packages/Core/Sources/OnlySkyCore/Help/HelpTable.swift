// OnlySkyCore — what the list of «cosa posso dire?» shows: sentences that work as they are written, few and good, under a few headings.
//
// This is the only place where they are. Each row says what the sentence is understood as, and `HelpTableTests` runs every one, in both
// languages, through the functions that hear it: a phrase that changes breaks the build, not the help. To add a command, add its row.
import OnlySkyContract

/// When a heading is worth showing.
public enum HelpMoment: Equatable, Sendable {
    case always
    /// A browser is in front; Finder is.
    case browser, finder
    /// The cursor is in a field.
    case writing
    /// Some text is selected, or the cursor is in a field.
    case selection
    /// There are things to press.
    case controls
}

/// What is in front when the list is asked for.
public struct HelpScene: Equatable, Sendable {
    public enum App: Equatable, Sendable { case browser, finder, other }
    public var app: App
    public var isWriting: Bool
    public var hasSelection: Bool
    public var hasControls: Bool

    public init(app: App = .other, isWriting: Bool = false, hasSelection: Bool = false, hasControls: Bool = false) {
        self.app = app
        self.isWriting = isWriting
        self.hasSelection = hasSelection
        self.hasControls = hasControls
    }

    func fits(_ moment: HelpMoment) -> Bool {
        switch moment {
        case .always: true
        case .browser: app == .browser
        case .finder: app == .finder
        case .writing: isWriting
        case .selection: isWriting || hasSelection
        case .controls: hasControls
        }
    }
}

/// What a sentence of the list is understood as, by the Mac alone unless it says otherwise.
enum HelpMeaning: Equatable, Sendable {
    case does([Action])
    case scrollsOn(SteadyScroll)
    case search
    case number(NumberOrder), numbers(NumbersCommand)
    /// Set at once; about those there are.
    case alert(PlainAlert), alerts(AlertCommand)
    case snooze(seconds: Int)
    case startsDictation, endsDictation
    case selection(SelectedTextOrder)
    case inBackground, askBackground, stopBackground
    case board(BoardOpening)
    case bar([BarCommand]), pace(PaceCommand), speakers(SpeakerMode), remember
    case stop, stopListening
    /// It drops what is being done for what follows.
    case instead
    /// A model reads it; the words alone already say that it is for later.
    case plannedAlert
    /// A model reads it: nothing here may take it for something else.
    case planned

    static func keys(_ modifiers: Set<Modifier>, _ key: String) -> HelpMeaning { .does([.key(KeyChord(modifiers: modifiers, key: key))]) }
    static func folder(_ modifiers: Set<Modifier>, _ key: String) -> HelpMeaning {
        .does([.open(app: "Finder"), .key(KeyChord(modifiers: modifiers, key: key))])
    }
}

public struct HelpWords: Equatable, Sendable {
    public let italian, english: String
    /// In the interface's language.
    public var text: String { tr(italian, english) }
}

public struct HelpSection: Equatable, Sendable {
    public let heading: HelpWords
    public let sentences: [HelpWords]
    let moment: HelpMoment
    let meanings: [HelpMeaning]

    fileprivate init(_ moment: HelpMoment, _ italian: String, _ english: String, _ rows: [(String, String, HelpMeaning)]) {
        self.moment = moment
        heading = HelpWords(italian: italian, english: english)
        sentences = rows.map { HelpWords(italian: $0.0, english: $0.1) }
        meanings = rows.map(\.2)
    }
}

public enum HelpTable {
    /// First what fits `scene`, before all what is selected, then the rest that is worth showing there.
    public static func sections(for scene: HelpScene) -> [HelpSection] {
        let shown = all.filter { scene.fits($0.moment) }
        return scene.hasSelection ? shown.filter { $0.moment == .selection } + shown.filter { $0.moment != .selection } : shown
    }

    /// In this order: two short ones, one after the other, make a page.
    static let all: [HelpSection] = [
        HelpSection(.browser, "Nel browser", "In the browser", [
            ("Nuova scheda", "New tab", .keys([.cmd], "t")),
            ("Vai alla terza scheda", "Go to the third tab", .keys([.cmd], "3")),
            ("Riapri l'ultima scheda", "Reopen the last tab", .keys([.cmd, .shift], "t")),
            ("Trova nella pagina", "Find in the page", .keys([.cmd], "f")),
            ("Riassumi questa pagina", "Sum up this page", .planned),
        ]),
        HelpSection(.finder, "Nel Finder", "In the Finder", [
            ("Apri i download", "Open my downloads", .folder([.cmd, .alt], "l")),
            ("Apri la cartella documenti", "Open the documents folder", .folder([.cmd, .shift], "o")),
            ("Mostra i file recenti", "Show my recent files", .folder([.cmd, .shift], "f")),
            ("In background metti in ordine i download", "In the background tidy up my downloads", .inBackground),
        ]),
        HelpSection(.controls, "Per premere qualcosa", "To press something", [
            ("Mostra i numeri", "Show the numbers", .numbers(.show)),
            ("Dodici", "Twelve", .number(.press(12))),
            ("Scorri piano", "Scroll slowly", .scrollsOn(SteadyScroll(.down, pace: SteadyScroll.slow))),
        ]),
        HelpSection(.writing, "Per dettare", "To dictate", [
            ("Inizia a dettare", "Start dictating", .startsDictation),
            ("Vai a capo", "New line", .keys([], "return")),
            ("Cancella l'ultima parola", "Delete the last word", .keys([.alt], "delete")),
            ("Fine dettatura", "Stop dictating", .endsDictation),
        ]),
        HelpSection(.selection, "Sul testo selezionato", "On the selected text", [
            ("Traduci questo in inglese", "Translate this into English", .selection(.translate(into: "English"))),
            ("Accorcialo", "Shorten it", .selection(.shorten)),
            ("Correggi gli errori", "Fix the mistakes", .selection(.correct)),
            ("Leggimelo", "Read it to me", .selection(.readAloud)),
            ("Seleziona tutto", "Select all", .keys([.cmd], "a")),
        ]),
        HelpSection(.always, "App e ricerche", "Apps and searches", [
            ("Apri Safari", "Open Safari", .does([.open(app: "Safari")])),
            ("Vai su YouTube", "Go to YouTube", .does([.open(app: "YouTube")])),
            ("Cerca su Google il meteo", "Search Google for the weather", .search),
            ("Rispondi a questa mail che va bene", "Reply to this email that it’s fine", .planned),
        ]),
        HelpSection(.always, "Musica", "Music", [
            ("Abbassa il volume", "Turn the volume down", .does([SoundKey.changeVolume(-12).action])),
            ("Metti in pausa la musica", "Pause the music", .does([SoundKey.pause.action])),
            ("Prossima canzone", "Next song", .does([SoundKey.nextTrack.action])),
        ]),
        HelpSection(.always, "Finestre e scrivanie", "Windows and desktops", [
            ("Metti la finestra a sinistra", "Move the window to the left", .keys([.fn, .ctrl], "left")),
            ("Affianca le finestre", "Put the windows side by side", .keys([.fn, .ctrl, .shift], "left")),
            ("Prossima scrivania", "Next desktop", .keys([.ctrl], "right")),
            ("Fai uno screenshot", "Take a screenshot", .keys([.cmd, .shift], "3")),
        ]),
        HelpSection(.always, "Avvisi", "Alerts", [
            ("Avvisami tra dieci minuti", "Let me know in ten minutes", .alert(PlainAlert(wait: .after(seconds: 600), purpose: .tell))),
            ("Rimanda di cinque minuti", "Snooze for five minutes", .snooze(seconds: 300)),
            ("Avvisami ogni volta che scrive Marco", "Tell me every time Marco writes", .plannedAlert),
            ("Quando batto le mani metti in pausa la musica", "When I clap, pause the music", .alert(PlainAlert(wait: .sound(.clap), purpose: .act))),
            ("Che avvisi ho?", "What alerts do I have?", .alerts(.list)),
        ]),
        HelpSection(.always, "In background", "In the background", [
            ("In background cerca un volo per Lisbona", "In the background find a flight to Lisbon", .inBackground),
            ("Cosa stai facendo in background?", "What are you doing in the background?", .askBackground),
            ("Ferma i compiti", "Stop the tasks", .stopBackground),
        ]),
        HelpSection(.always, "Per fermarmi", "To stop me", [
            ("Basta", "Stop", .stop),
            ("Lascia stare, apri Note", "Never mind, open Notes", .instead),
            ("Annulla", "Undo", .keys([.cmd], "z")),
            ("Smetti di ascoltare", "Stop listening", .stopListening),
        ]),
        HelpSection(.always, "Per capire", "To understand", [
            ("Spiegami quello che vedo", "Explain what I’m looking at", .planned),
            ("Mostrami dove cliccare", "Show me where to click", .planned),
            ("Disegna uno schema mentre parlo", "Draw a diagram while I talk", .board(.listening)),
        ]),
        HelpSection(.always, "Come mi vuoi", "Your way", [
            ("Le tue risposte più grandi", "Make your replies bigger", .bar([.bigger])),
            ("Ascolta solo me", "Listen only to me", .speakers(.onlyOwner)),
            ("Ricorda che uso Outlook", "Remember that I use Outlook", .remember),
        ]),
    ]
}
