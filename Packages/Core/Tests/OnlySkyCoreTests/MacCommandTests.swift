// What is asked of the Mac itself: where the window goes, spaces, the light of the screen, a picture of it, the usual folders. In both
// languages, what each does, whom it may be said to, and what people say to each other that must start nothing.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private let filter = OpenMicFilter()
private let talking = OpenMicContext(inConversation: true)
private func key(_ modifiers: Set<Modifier>, _ key: String, times: Int = 1) -> [Action] { Array(repeating: .key(chord(modifiers, key)), count: times) }
private func folder(_ modifiers: Set<Modifier>, _ letter: String) -> [Action] { [.open(app: "Finder"), .key(chord(modifiers, letter))] }

private let left = key([.fn, .ctrl], "left"), right = key([.fn, .ctrl], "right"), upper = key([.fn, .ctrl], "up"), lower = key([.fn, .ctrl], "down")
private let fill = key([.fn, .ctrl], "f"), center = key([.fn, .ctrl], "c"), restore = key([.fn, .ctrl], "r"), sideBySide = key([.fn, .ctrl, .shift], "left")
private let minimize = key([.cmd], "m"), hide = key([.cmd], "h"), hideOthers = key([.cmd, .alt], "h")
private let nextSpace = key([.ctrl], "right"), previousSpace = key([.ctrl], "left"), allWindows = key([.ctrl], "up"), appWindows = key([.ctrl], "down"), desktop = key([], "f11")
private let brighter = key([], "f15", times: 2), dimmer = key([], "f14", times: 2)
private let screenshot = key([.cmd, .shift], "3"), copiedScreenshot = key([.ctrl, .cmd, .shift], "3")
private let downloads = folder([.cmd, .alt], "l"), documents = folder([.cmd, .shift], "o"), desktopFolder = folder([.cmd, .shift], "d")
private let applications = folder([.cmd, .shift], "a"), home = folder([.cmd, .shift], "h"), recents = folder([.cmd, .shift], "f")

@Suite("The Mac itself — windows, spaces, brightness, screenshots, folders")
struct MacCommandTests {
    /// Only a computer can be meant.
    static let certain: [(String, [Action])] = [
        ("Riduci a icona", minimize), ("riduci la finestra a icona", minimize), ("Minimizza la finestra", minimize), ("Affianca le finestre", sideBySide), ("Affianca le due finestre, grazie", sideBySide),
        ("Metti le finestre affiancate", sideBySide), ("Dividi lo schermo in due", sideBySide), ("Massimizza la finestra", fill), ("Prossima scrivania", nextSpace), ("Scrivania successiva", nextSpace),
        ("Vai alla scrivania successiva", nextSpace), ("Prossimo spazio", nextSpace), ("Spazio precedente", previousSpace), ("Torna alla scrivania precedente", previousSpace), ("Mission Control", allWindows),
        ("Mostra tutte le finestre", allWindows), ("Mostra la scrivania", desktop), ("Mostra il desktop", desktop), ("Apri i download", downloads), ("Apri la cartella Download", downloads), ("Apri download", downloads),
        ("Apri la cartella dei documenti", documents), ("Apri la cartella Applicazioni", applications), ("Apri la cartella Scrivania", desktopFolder), ("Apri la cartella Inizio", home), ("Apri i file recenti", recents),
        ("Nascondi l'app", hide), ("Nascondi le altre app", hideOthers),
        ("Minimize", minimize), ("Minimise this window", minimize), ("Maximize the window", fill), ("Tile the windows", sideBySide), ("Put the windows side by side", sideBySide), ("Split the screen", sideBySide),
        ("Snap the window to the left", left), ("Next desktop", nextSpace), ("Go to the next desktop", nextSpace), ("Go back to the previous desktop", previousSpace), ("Mission Control", allWindows),
        ("Show all my windows", allWindows), ("Show the desktop", desktop), ("Open my downloads", downloads), ("Open the downloads folder", downloads), ("Go to the Downloads folder", downloads),
        ("Open the Documents folder", documents), ("Open the Applications folder", applications), ("Open my home folder", home), ("Open recent files", recents), ("Hide this app", hide), ("Hide the other apps", hideOthers),
    ]

    /// Said to somebody else as well: understood, and whom it is for is still to be checked.
    static let everyday: [(String, [Action])] = [
        ("Finestra a sinistra", left), ("Sposta la finestra a sinistra", left), ("Metti questa finestra a destra", right), ("Sposta la finestra nella metà sinistra", left), ("Mi sposti la finestra a destra?", right),
        ("Puoi mettere la finestra a sinistra?", left), ("Sposta pure la finestra a destra", right), ("Metti la finestra in alto", upper), ("Sposta la finestra nella metà di sotto", lower),
        ("Ingrandisci la finestra", fill), ("Centra la finestra", center), ("Metti la finestra al centro", center), ("Rimetti la finestra com'era", restore), ("Puoi affiancare le finestre?", sideBySide),
        ("Mostrami la scrivania", desktop), ("Fammi vedere la scrivania", desktop), ("Mostrami tutte le finestre", allWindows), ("Mostra le finestre di questa app", appWindows),
        ("Più luminoso", brighter), ("Alza la luminosità", brighter), ("Aumenta un po' la luminosità", key([], "f15")), ("Alza la luminosità di un po'", key([], "f15")), ("Puoi aumentare la luminosità?", brighter),
        ("Alza di molto la luminosità", key([], "f15", times: 5)), ("Abbassa la luminosità dello schermo", dimmer), ("Meno luminoso", dimmer), ("Rendi lo schermo più scuro", dimmer),
        ("Fai uno screenshot", screenshot), ("Mi fai uno screenshot?", screenshot), ("Puoi fare uno screenshot?", screenshot), ("Fammi una schermata", screenshot), ("Screenshot", screenshot), ("Cattura lo schermo", screenshot),
        ("Fai uno screenshot negli appunti", copiedScreenshot), ("Copia uno screenshot", copiedScreenshot), ("Apri i documenti", documents), ("Mostrami i download", downloads), ("Puoi aprirmi i download?", downloads),
        ("Move the window to the left", left), ("Put this window on the right", right), ("Can you move this window to the right half?", right), ("Window on the left", left), ("Move the window to the top half", upper),
        ("Center the window", center), ("Centre this window", center), ("Put the window back where it was", restore), ("Can you minimize this window?", minimize), ("Show me the windows of this app", appWindows),
        ("Turn up the brightness", brighter), ("Turn the brightness down", dimmer), ("Make the screen brighter", brighter), ("Dim the screen a bit", key([], "f14")), ("Turn the brightness up a lot", key([], "f15", times: 5)),
        ("Brighter", brighter), ("Take a screenshot", screenshot), ("Could you take a screenshot of the screen?", screenshot), ("Screenshot this", screenshot), ("Take a screenshot to the clipboard", copiedScreenshot),
        ("Open my documents", documents), ("Next space", nextSpace),
    ]

    @Test("certain for whoever hears them", arguments: certain)
    func certain(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(grammar.isPlainCommand(utterance))
        #expect(filter.judge(utterance, context: OpenMicContext()) == .command)
    }

    @Test("understood; never certain alone, never dropped in a conversation", arguments: everyday)
    func everyday(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(!grammar.isPlainCommand(utterance))
        #expect([.likelyCommand, .command].contains(filter.judge(utterance, context: talking)))
        if case .ignore(let reason) = filter.judge(utterance, context: OpenMicContext()) { Issue.record("dropped: \(reason)") }
    }

    @Test("said to each other, or more than one of these: nothing starts", arguments: [
        "Apri la finestra", "Chiudi la finestra", "Abbassa la finestra", "La finestra a sinistra è rotta", "Metti il divano a sinistra", "Sposta la sedia a destra", "Metti la tenda alla finestra", "Sposta la scrivania a sinistra",
        "La scrivania è in disordine", "Metti in ordine la scrivania", "Apri i documenti che ti ho dato", "Più luce", "Alza la luce", "Abbassa la luce", "Che luminoso", "Più luminoso di prima", "Vai alla scrivania di Marco",
        "Fai uno screenshot e mandamelo", "Dividi la torta in due", "Dividi lo schermo in quattro", "Nascondi i regali", "Nascondi il telefono", "Centra il quadro", "Prossimo", "Il prossimo spazio libero", "Prossimo schermo",
        "Lasciami un po' di spazio", "Riduci il volume a icona", "Massimizza i profitti", "Scarica i download", "Svuota i download", "Affianca le sedie", "Fai una schermata blu", "Copia i documenti", "Apri la cartella di Marco",
        "Open the window", "Close the windows", "This window is dirty", "The window on the left is broken", "Move the couch to the left", "Show me your desk", "Clean the desk", "Next space please, this one is taken", "A bit brighter in here",
        "Open the documents I gave you", "Hide the presents", "Center the picture", "Split the bill", "Split the screen in four", "Take a picture", "Take a screenshot and send it to me", "Turn up the heat", "Dim the lights",
        "Minimize the risk", "Next", "Move to the left", "Move the window to the other screen", "Side by side", "Show the windows to the client",
    ])
    func roomSpeech(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
        #expect(!grammar.isPlainCommand(utterance))
    }

    @Test("the zoom and full screen are what they were", arguments: [
        ("Ingrandisci", key([.cmd], "=")), ("Rimpicciolisci", key([.cmd], "-")), ("A schermo intero", key([.ctrl, .cmd], "f")), ("Make the page bigger", key([.cmd], "=")), ("Make the window full screen", key([.ctrl, .cmd], "f")),
    ])
    func unchanged(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
    }

    @Test("none of these keys asks for a click, in the app in front or in Finder")
    func gate() async {
        let gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
        for (utterance, actions) in Self.certain + Self.everyday {
            for action in actions {
                guard case .key = action else { continue }
                let app = actions.count > 1 && actions[0] == .open(app: "Finder") ? "com.apple.finder" : "com.apple.TextEdit"
                let decision = await gate.decide(action, target: nil, context: GateContext(utterance: utterance, appName: "App", bundleID: app))
                #expect(decision == .allow, "\(utterance): \(ActionParser.render(action))")
            }
        }
    }
}
