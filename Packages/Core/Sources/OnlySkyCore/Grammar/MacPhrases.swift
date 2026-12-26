// OnlySkyCore — what is asked of the Mac itself rather than of the app in front: where the window goes, spaces, the light of the screen,
// a picture of it, the usual folders.
//
// Each is one of the shortcuts that macOS and Finder come with. They may have been changed or turned off in System Settings: then the
// key does nothing, and nobody can tell why. Quarters of the screen, another display and Do Not Disturb have none: the planner does those.
import OnlySkyContract

enum MacPhrases {
    /// The phrases of one language, all in `TextNormalizer.normalize` form.
    struct Phrases {
        /// Only a computer can be meant.
        var certain: [String: [Action]] = [:]
        /// Said to people as well, or on the phone about another screen: whom it is for is still to be checked.
        var everyday: [String: [Action]] = [:]
        /// Only after «puoi»: the verb is an infinitive.
        var asked: [String: [Action]] = [:]
    }

    private enum Command {
        case left, right, upper, lower, fill, center, restore, sideBySide, minimize, hide, hideOthers
        case nextSpace, previousSpace, allWindows, appWindows, desktop
        case brighter(Int), dimmer(Int), screenshot, copiedScreenshot
        case downloads, documents, desktopFolder, applications, home, recents

        var actions: [Action] {
            switch self {
            case .left: key([.fn, .ctrl], "left")
            case .right: key([.fn, .ctrl], "right")
            case .upper: key([.fn, .ctrl], "up")
            case .lower: key([.fn, .ctrl], "down")
            case .fill: key([.fn, .ctrl], "f")
            case .center: key([.fn, .ctrl], "c")
            case .restore: key([.fn, .ctrl], "r")
            case .sideBySide: key([.fn, .ctrl, .shift], "left")
            case .minimize: key([.cmd], "m")
            case .hide: key([.cmd], "h")
            case .hideOthers: key([.cmd, .alt], "h")
            case .nextSpace: key([.ctrl], "right")
            case .previousSpace: key([.ctrl], "left")
            case .allWindows: key([.ctrl], "up")
            case .appWindows: key([.ctrl], "down")
            case .desktop: key([], "f11")
            case .brighter(let steps): Array(repeating: key([], "f15"), count: steps).flatMap { $0 }
            case .dimmer(let steps): Array(repeating: key([], "f14"), count: steps).flatMap { $0 }
            case .screenshot: key([.cmd, .shift], "3")
            case .copiedScreenshot: key([.ctrl, .cmd, .shift], "3")
            case .downloads: folder([.cmd, .alt], "l")
            case .documents: folder([.cmd, .shift], "o")
            case .desktopFolder: folder([.cmd, .shift], "d")
            case .applications: folder([.cmd, .shift], "a")
            case .home: folder([.cmd, .shift], "h")
            case .recents: folder([.cmd, .shift], "f")
            }
        }

        private func key(_ modifiers: Set<Modifier>, _ key: String) -> [Action] { [.key(KeyChord(modifiers: modifiers, key: key))] }
        private func folder(_ modifiers: Set<Modifier>, _ letter: String) -> [Action] { [.open(app: "Finder")] + key(modifiers, letter) }
    }

    private static func table(_ entries: [([String], Command)]) -> [String: [Action]] {
        var table: [String: [Action]] = [:]
        for (phrases, command) in entries {
            for phrase in phrases {
                precondition(table[phrase] == nil || table[phrase] == command.actions, "two meanings for: \(phrase)")
                table[phrase] = command.actions
            }
        }
        return table
    }

    private static func each(_ lists: [String]...) -> [String] {
        lists.dropFirst().reduce(lists.first ?? []) { EnglishSpeech.each($0, $1) }
    }

    /// How much brighter: a sixteenth of the light is hardly seen, so two unless a little is asked for.
    private static let (little, usual, much) = (1, 2, 5)

    // MARK: Italian

    /// A verb as it is ordered or asked with "mi", and after «puoi».
    private struct Verbs {
        let said: [String]
        let asked: [String]
    }

    private static let move = Verbs(said: ["sposta", "metti", "manda", "porta", "spostami", "mettimi", "sposti", "mandi", "porti"], asked: ["spostare", "mettere", "mandare", "portare", "spostarmi", "mettermi"])
    private static let open = Verbs(said: ["apri", "aprimi", "mostra", "mostrami", "fammi vedere"], asked: ["aprire", "aprirmi", "mostrare", "mostrarmi", "farmi vedere"])
    private static let show = Verbs(said: ["mostrami", "fammi vedere", "mostri", "fai vedere"], asked: ["mostrare", "mostrarmi", "farmi vedere", "far vedere"])
    private static let raise = Verbs(said: ["alza", "aumenta", "alzami", "aumentami", "alzi", "aumenti"], asked: ["alzare", "aumentare", "alzarmi", "aumentarmi"])
    private static let reduce = Verbs(
        said: ["abbassa", "riduci", "diminuisci", "abbassami", "abbassi"], asked: ["abbassare", "ridurre", "diminuire", "abbassarmi"]
    )
    private static let capture = Verbs(said: ["fai", "fammi", "scatta", "cattura"], asked: ["fare", "farmi", "scattare", "catturare"])

    private static let window = ["la finestra", "questa finestra", "la finestra attiva"]
    private static let windows = ["le finestre", "le due finestre", "queste finestre", "queste due finestre"]
    private static func side(_ name: String) -> [String] {
        ["a \(name)", "sulla \(name)", "verso \(name)", "nella meta \(name)", "nella meta di \(name)", "sulla meta \(name)", "a meta schermo a \(name)", "a \(name) dello schermo", "nella parte \(name)"]
    }
    private static let above = ["in alto", "sopra", "nella meta superiore", "nella meta di sopra", "nella meta in alto", "a meta schermo in alto", "nella parte alta"]
    private static let below = ["in basso", "sotto", "nella meta inferiore", "nella meta di sotto", "nella meta in basso", "a meta schermo in basso", "nella parte bassa"]
    private static let middle = ["al centro", "in centro", "in mezzo", "al centro dello schermo"]
    private static let light = ["la luminosita", "la luminosita dello schermo", "la luminosita del mac"]
    private static let aBit = ["un po", "un poco", "un pochino", "di poco", "di un po", "leggermente"]
    private static let aLot = ["molto", "di molto", "tanto", "di tanto", "parecchio"]
    private static let picture = ["uno screenshot", "un altro screenshot", "lo screenshot", "una schermata", "un istantanea dello schermo", "una foto dello schermo", "una foto allo schermo"]
    private static let copied = ["negli appunti", "e copialo", "e copiala"]

    private static func folder(_ names: [String]) -> [String] { each(["apri la cartella", "apri cartella", "mostra la cartella", "vai alla cartella"], names) }

    private static func lights(_ verbs: [String], _ command: (Int) -> Command) -> [([String], Command)] {
        [
            (each(verbs, light + ["ancora la luminosita"]), command(usual)),
            (each(verbs, aBit, light) + each(verbs, light, aBit), command(little)),
            (each(verbs, aLot, light) + each(verbs, light, aLot), command(much)),
        ]
    }

    /// What `verb` picks from both forms of each verb: the phrases with an order, then those with an infinitive.
    private static func moves(_ verb: (Verbs) -> [String]) -> [([String], Command)] {
        [
            (each(verb(move), window, side("sinistra")), .left), (each(verb(move), window, side("destra")), .right),
            (each(verb(move), window, above), .upper), (each(verb(move), window, below), .lower), (each(verb(move), window, middle), .center),
            (each(verb(show), ["la scrivania", "il desktop"]), .desktop),
            (each(verb(show), ["tutte le finestre", "le finestre aperte", "tutte le finestre aperte"]), .allWindows),
            (each(verb(show), ["le finestre di questa app", "tutte le finestre di questa app"]), .appWindows),
            (each(verb(open), ["i download", "i miei download", "la cartella download", "la cartella dei download"]), .downloads),
            (each(verb(open), ["i documenti", "i miei documenti", "la cartella documenti", "la cartella dei documenti"]), .documents),
            (each(verb(open), ["la cartella applicazioni", "la cartella delle applicazioni"]), .applications),
            (each(verb(open), ["i file recenti", "i recenti"]), .recents),
            (each(verb(capture), picture, ["", "della finestra", "di questa finestra", "dello schermo"]), .screenshot),
            (each(verb(capture), picture, copied), .copiedScreenshot),
        ] + lights(verb(raise)) { .brighter($0) } + lights(verb(reduce)) { .dimmer($0) }
    }

    static let italian: Phrases = {
        var phrases = Phrases()
        phrases.certain = table([
            (["riduci a icona", "minimizza"] + each(["riduci"], window, ["a icona"]) + each(["minimizza"], window), .minimize),
            (each(["affianca"], windows + ["finestre"]) + each(["metti"], windows, ["affiancate", "fianco a fianco", "una accanto all altra", "una di fianco all altra", "una vicino all altra"])
                + ["finestre affiancate", "finestre fianco a fianco", "dividi lo schermo", "dividi lo schermo in due", "dividi lo schermo a meta"], .sideBySide),
            (["massimizza"] + each(["massimizza"], window) + ["riempi lo schermo con la finestra", "riempi lo schermo con questa finestra"], .fill),
            (each(["", "vai alla", "passa alla"], ["prossima scrivania", "scrivania successiva", "scrivania dopo"]) + each(["", "vai allo", "passa allo"], ["prossimo spazio", "spazio successivo"])
                + ["vai al prossimo spazio", "passa al prossimo spazio", "scrivania a destra", "vai alla scrivania a destra"], .nextSpace),
            (each(["", "vai alla", "torna alla", "passa alla"], ["scrivania precedente", "scrivania di prima"]) + each(["", "vai allo", "torna allo", "passa allo"], ["spazio precedente", "spazio di prima"])
                + ["scrivania a sinistra", "vai alla scrivania a sinistra"], .previousSpace),
            (["mission control", "apri mission control", "mostra tutte le finestre", "mostra le finestre aperte", "mostra tutte le finestre aperte"], .allWindows),
            (["mostra la scrivania", "mostra il desktop", "mostra scrivania", "mostra desktop", "vai al desktop"], .desktop),
            (["apri i download", "apri download", "apri i miei download", "vai ai download"] + folder(["download", "dei download"]), .downloads),
            (folder(["documenti", "dei documenti"]), .documents), (folder(["scrivania", "desktop"]), .desktopFolder),
            (folder(["applicazioni", "delle applicazioni"]), .applications), (folder(["inizio", "home"]), .home),
            (["apri i file recenti", "mostra i file recenti"], .recents),
            (["nascondi l app", "nascondi questa app", "nascondi l applicazione"], .hide),
            (["nascondi le altre app", "nascondi le altre applicazioni", "nascondi le altre finestre", "nascondi tutte le altre app", "nascondi tutte le altre finestre"], .hideOthers),
        ])
        phrases.everyday = table(moves(\.said) + [
            (each(["", "metti"], ["finestra"], side("sinistra")), .left), (each(["", "metti"], ["finestra"], side("destra")), .right),
            (each(["finestra"], above), .upper), (each(["finestra"], below), .lower),
            (each(["finestra"], middle) + each(["centra", "centrami"], window), .center),
            (each(["ingrandisci", "allarga"], window) + each(["ingrandisci", "allarga"], window, ["al massimo", "a tutto lo schermo"]), .fill),
            (each(["ripristina"], window) + each(["rimetti", "riporta"], window, ["com era", "com era prima", "come prima", "come era", "come era prima"]), .restore),
            (each(["affiancami", "affianchi"], windows), .sideBySide),
            (each(["minimizzi", "minimizzami", "nascondi"], window) + ["minimizzala", "riducila a icona"], .minimize),
            (["mostra le finestre di questa app", "mostra tutte le finestre di questa app"], .appWindows),
            (["piu luminoso", "piu luminosita", "schermo piu luminoso", "rendi lo schermo piu luminoso", "fai lo schermo piu luminoso"], .brighter(usual)),
            (["un po piu luminoso", "schermo un po piu luminoso", "rendi lo schermo un po piu luminoso"], .brighter(little)),
            (["meno luminoso", "meno luminosita", "schermo meno luminoso", "schermo piu scuro", "rendi lo schermo meno luminoso", "rendi lo schermo piu scuro", "fai lo schermo piu scuro"], .dimmer(usual)),
            (["un po meno luminoso", "schermo un po meno luminoso", "schermo un po piu scuro", "rendi lo schermo un po piu scuro"], .dimmer(little)),
            (["screenshot", "cattura lo schermo", "cattura la schermata", "cattura schermo"], .screenshot),
            (["copia uno screenshot", "copia lo screenshot", "copia la schermata"], .copiedScreenshot),
        ])
        phrases.asked = table(moves(\.asked) + [
            (each(["affiancare", "affiancarmi"], windows), .sideBySide), (each(["minimizzare", "nascondere"], window) + each(["ridurre"], window, ["a icona"]), .minimize),
            (each(["massimizzare", "ingrandire", "allargare"], window), .fill), (each(["centrare"], window), .center), (each(["ripristinare"], window), .restore),
            (["catturare lo schermo", "catturare la schermata"], .screenshot), (["copiare uno screenshot"], .copiedScreenshot),
        ])
        return phrases
    }()

    // MARK: English

    private static let theWindow = ["the window", "this window", "my window", "the current window"]
    private static let theWindows = ["the windows", "my windows", "these windows", "the two windows", "these two windows", "both windows"]
    private static func half(_ name: String) -> [String] {
        [name, "to the \(name)", "on the \(name)", "to the \(name) side", "on the \(name) side", "to the \(name) half", "on the \(name) half", "in the \(name) half", "to the \(name) half of the screen", "on the \(name) half of the screen",
         "to the \(name) of the screen", "on the \(name) side of the screen", "to the \(name) side of the screen"]
    }
    private static let brightness = ["the brightness", "brightness", "the screen brightness", "the display brightness", "the brightness of the screen"]
    private static let slightly = ["a bit", "a little", "a little bit", "slightly", "a touch", "a notch"]
    private static let lots = ["a lot", "way", "a whole lot"]
    private static let next = ["the next", "next"]
    private static let previous = ["the previous", "previous"]
    private static let go = ["go to", "move to", "switch to", "jump to", "go over to"]
    private static let goBack = go + ["go back to", "switch back to", "move back to", "return to"]
    private static let openFolder = ["open", "open up", "go to", "show", "show me", "take me to"]
    private static let own = ["", "the", "my"]
    private static let shot = ["a screenshot", "a screen shot", "another screenshot", "a new screenshot"]

    /// "Turn up the brightness", "turn the brightness up", with how much.
    private static func turned(_ verbs: [String], _ way: String, _ command: (Int) -> Command) -> [([String], Command)] {
        let orders = each(verbs, brightness) + each(["turn", "bring"], brightness, [way]) + ["brightness \(way)"]
        return [(orders, command(usual)), (each(orders, slightly), command(little)), (each(orders, lots.filter { $0 != "way" }), command(much))]
    }

    private static func shades(_ words: [String], _ command: (Int) -> Command) -> [([String], Command)] {
        let screen = ["the screen", "my screen", "the display"]
        return [(each(["make"], screen, words), command(usual)), (each(["make"], screen, slightly, words), command(little)), (each(["make"], screen, lots, words), command(much))]
    }

    static let english: Phrases = {
        var phrases = Phrases()
        phrases.certain = table([
            (["minimize", "minimise"] + each(["minimize", "minimise"], theWindow), .minimize),
            (["maximize", "maximise"] + each(["maximize", "maximise"], theWindow) + each(["make"], theWindow, ["fill the screen", "as big as possible"]), .fill),
            (each(["snap", "tile"], theWindow, half("left")), .left), (each(["snap", "tile"], theWindow, half("right")), .right),
            (each(["tile"], theWindows) + each(["put", "arrange", "show", "place"], theWindows, ["side by side", "next to each other"]) + ["windows side by side", "split screen", "split the screen", "split the screen in two", "split the screen in half"], .sideBySide),
            (each([""] + go, next, ["desktop"]) + each(go, ["the desktop on the right", "the desktop to the right"]), .nextSpace),
            (each([""] + goBack, previous, ["desktop"]) + each(goBack, ["the desktop on the left", "the desktop to the left"]), .previousSpace),
            (["mission control", "open mission control", "show mission control"] + each(["show", "show me"], ["all windows", "all my windows", "all the windows", "all open windows", "all the open windows", "all my open windows"]), .allWindows),
            (["show desktop", "show the desktop", "show me the desktop", "show my desktop", "reveal the desktop", "go to the desktop", "go to my desktop"], .desktop),
            (each(openFolder, own, ["downloads", "downloads folder", "download folder"]), .downloads),
            (each(openFolder, own, ["documents folder"]), .documents), (each(openFolder, own, ["desktop folder"]), .desktopFolder),
            (each(openFolder, own, ["applications folder"]), .applications), (each(openFolder, own, ["home folder"]), .home),
            (each(["open", "show", "show me"], own, ["recent files", "recents"]), .recents),
            (["hide the app", "hide this app", "hide this application"], .hide),
            (["hide the other apps", "hide all the other apps", "hide all other apps", "hide other apps", "hide the other windows", "hide all the other windows", "hide all other windows"], .hideOthers),
        ])
        let put = ["move", "put", "send", "push", "place"]
        phrases.everyday = table([
            (each(put, theWindow, half("left")) + each(["window"], half("left")), .left), (each(put, theWindow, half("right")) + each(["window"], half("right")), .right),
            (each(put, theWindow, half("top")) + each(["window"], half("top")), .upper), (each(put, theWindow, half("bottom")) + each(["window"], half("bottom")), .lower),
            (each(["center", "centre"], theWindow) + each(put, theWindow, ["in the center", "in the centre", "in the middle", "to the center", "to the centre", "in the middle of the screen", "in the center of the screen"]), .center),
            (each(["restore"], theWindow) + each(["put"], theWindow, ["back", "back where it was", "back how it was", "back the way it was"]) + each(["return"], theWindow, ["to its previous size"]), .restore),
            (each(["hide"], theWindow) + each(["minimize", "minimise"], ["this", "it"]), .minimize),
            (each(["show", "show me"], ["the windows of this app", "all windows of this app", "all the windows of this app", "this app s windows", "all of this app s windows"]), .appWindows),
            (each([""] + go, next, ["space"]) + each(go, ["the space on the right", "the space to the right"]), .nextSpace),
            (each([""] + goBack, previous, ["space"]) + each(goBack, ["the space on the left", "the space to the left"]), .previousSpace),
            (["brighter", "brighter screen", "more brightness"], .brighter(usual)), (["dimmer", "dim the screen", "dim the display", "less brightness"], .dimmer(usual)), (each(["dim the screen"], slightly), .dimmer(little)),
            (each(["take", "grab", "get", "make", "do"], shot, ["", "of this", "of the screen", "of my screen", "of this screen", "of this window", "of this page"]) + ["screenshot", "screenshot this", "screenshot the screen", "capture the screen", "screen capture"], .screenshot),
            (each(["take", "copy", "grab", "get"], shot, ["to the clipboard", "to my clipboard"]) + ["copy a screenshot", "screenshot to clipboard", "screenshot to the clipboard"], .copiedScreenshot),
            (each(openFolder, ["my documents"]), .documents),
        ] + turned(["turn up", "increase", "raise", "bring up"], "up") { .brighter($0) } + turned(["turn down", "decrease", "lower", "reduce", "bring down"], "down") { .dimmer($0) }
            + shades(["brighter"]) { .brighter($0) } + shades(["darker", "dimmer", "less bright"]) { .dimmer($0) })
        return phrases
    }()
}
