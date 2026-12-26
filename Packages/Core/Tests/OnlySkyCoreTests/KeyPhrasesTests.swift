// Keys by name, and writing without the keyboard: in both languages, what each presses, whom it may be said to, what on the screen comes
// before it, and what the gate still asks about.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private let filter = OpenMicFilter()
private func key(_ modifiers: Set<Modifier>, _ key: String, times: Int = 1) -> [Action] { Array(repeating: .key(chord(modifiers, key)), count: times) }
private let lineBreak = key([.shift], "return"), bold = key([.cmd], "b"), deleteWord = key([.alt], "delete"), backspace = key([], "delete")
private let deleteLine = key([.cmd], "right") + key([.cmd, .shift], "left") + backspace

@Suite("Keys by their names")
struct KeyPhrasesTests {
    static let certain: [(String, [Action])] = [
        ("Premi comando C", key([.cmd], "c")), ("premi command c", key([.cmd], "c")), ("Premi comando più C", key([.cmd], "c")), ("Comando C", key([.cmd], "c")), ("Premi comando ci", key([.cmd], "c")), ("Cmd+V", key([.cmd], "v")),
        ("Comando shift T", key([.cmd, .shift], "t")), ("Premi controllo e freccia destra", key([.ctrl], "right")), ("Premi opzione comando esc", key([.alt, .cmd], "escape")), ("Premi comando 2", key([.cmd], "2")),
        ("Premi comando più", key([.cmd], "+")), ("Premi comando meno", key([.cmd], "-")), ("Premi comando virgola", key([.cmd], ",")), ("Premi shift tab", key([.shift], "tab")), ("Premi maiuscolo tab due volte", key([.shift], "tab", times: 2)),
        ("Premi canc", backspace), ("Premi backspace tre volte", key([], "delete", times: 3)), ("Premi invio due volte", key([], "return", times: 2)), ("Premi tab 4 volte", key([], "tab", times: 4)), ("Premi freccia giù", key([], "down")),
        ("Premi la freccia su cinque volte", key([], "up", times: 5)), ("Premi tre volte il tasto tab", key([], "tab", times: 3)), ("Premi il tasto fine", key([], "end")), ("Premi il tasto cancella", backspace), ("Premi F5", key([], "f5")),
        ("Premi effe cinque", key([], "f5")), ("Premi pagina giù", key([], "pagedown")), ("Premi la lettera A", key([], "a")), ("Premi la barra spaziatrice", key([], "space")), ("Premi freccia destra trenta volte", key([], "right", times: 20)),
        ("Press command C", key([.cmd], "c")), ("Command shift T", key([.cmd, .shift], "t")), ("Hit control A", key([.ctrl], "a")), ("Press command plus", key([.cmd], "+")), ("Press the down arrow", key([], "down")),
        ("Press the up arrow twice", key([], "up", times: 2)), ("Hit backspace five times", key([], "delete", times: 5)), ("Press enter three times", key([], "return", times: 3)), ("Press delete", backspace), ("Press the A key", key([], "a")),
        ("Press option left arrow", key([.alt], "left")), ("Press shift tab please", key([.shift], "tab")), ("Press F 11", key([], "f11")), ("Press page down", key([], "pagedown")),
    ]
    static let everyday: [(String, [Action])] = [
        ("Premi giù", key([], "down")), ("Premi giù tre volte", key([], "down", times: 3)), ("Premi su due volte", key([], "up", times: 2)), ("Premi destra", key([], "right")), ("Puoi premere giù tre volte?", key([], "down", times: 3)),
        ("Puoi premere comando C?", key([.cmd], "c")), ("Mi premi invio?", key([], "return")), ("Adesso premi comando S", key([.cmd], "s")),
        ("Press down three times", key([], "down", times: 3)), ("Press left", key([], "left")), ("Can you press down twice?", key([], "down", times: 2)), ("Now press command S", key([.cmd], "s")),
    ]

    @Test("certain for whoever hears them", arguments: certain)
    func certain(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(grammar.isPlainCommand(utterance))
    }

    @Test("understood; whom they are for is still to be checked", arguments: everyday)
    func everyday(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(!grammar.isPlainCommand(utterance))
        #expect([.command, .likelyCommand].contains(filter.judge(utterance, context: OpenMicContext(inConversation: true))))
    }

    @Test("no key, or said to somebody", arguments: [
        "Premi", "Premi su", "Premi su Accedi", "Premi qui", "Premi forte", "Premi A", "Premi due", "Premi fine", "Premi il pulsante rosso", "Premi zero volte tab", "Adesso premi invio", "Premi subito invio", "Batti cinque", "Opzione uno", "Opzione A",
        "Comando generale", "Il comando è C", "Controllo passaporti", "Alt", "Shift", "Premi Nobel", "Premi giù e poi invio", "Premi tab tre", "Premi comando", "Premi il freno tre volte",
        "Press", "Press on", "Press here", "Press two", "Press release", "Press conference", "Option B", "Command and conquer", "Control yourself", "Hit the road", "Push the door", "Hit me twice", "Press the red button", "Now press enter", "Tap the glass three times",
    ])
    func refused(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }

    @Test("a control on the screen with that very name comes before the key", arguments: [("Premi spazio", "Spazio"), ("Premi invio", "Invio"), ("Premi giù", "Giù"), ("Press delete", "Delete…"), ("Hit enter", "Enter"), ("Premi il tasto fine", "Fine")])
    func control(_ utterance: String, _ label: String) {
        let router = Router()
        let button = element(7, label)
        guard case .element(let match) = router.route(utterance, snapshot: snapshot(fillerButtons(8) + [button])) else { Issue.record("not the control"); return }
        #expect(match.element == button)
        // Not one that only contains it, one that is off, or a text on the page.
        for other in [element(7, "\(label) tutto il resto"), element(7, label, enabled: false), element(7, label, role: "AXStaticText")] {
            guard case .instant = router.route(utterance, snapshot: snapshot(fillerButtons(8) + [other])) else { Issue.record("\(other.label) \(other.role)"); return }
        }
        #expect(router.route("premi comando spazio", snapshot: snapshot([button])) == .instant(key([.cmd], "space")))
    }

    // MARK: Writing

    static let writing: [(String, [Action])] = [
        ("Cancella l'ultima parola", deleteWord), ("Cancella le ultime tre parole", key([.alt], "delete", times: 3)), ("Elimina due parole", key([.alt], "delete", times: 2)), ("Cancella l'ultima lettera", backspace),
        ("Cancella 5 caratteri", key([], "delete", times: 5)), ("Cancella l'ultima parola che ho scritto", deleteWord), ("Puoi cancellare l'ultima parola?", deleteWord), ("Cancella la riga", deleteLine), ("Vai a capo", lineBreak), ("A capo", lineBreak),
        ("Nuova riga", lineBreak), ("Nuovo paragrafo", lineBreak + lineBreak), ("Grassetto", bold), ("Metti in grassetto", bold), ("Mettilo in corsivo", key([.cmd], "i")), ("Fine riga", key([.cmd], "right")), ("Vai all'inizio della riga", key([.cmd], "left")),
        ("Seleziona l'ultima parola", key([.alt, .shift], "left")), ("Seleziona la riga", key([.cmd], "left") + key([.cmd, .shift], "right")),
        ("Delete the last word", deleteWord), ("Delete the last three words", key([.alt], "delete", times: 3)), ("Can you delete that word?", deleteWord), ("Erase five characters", key([], "delete", times: 5)), ("Delete this line", deleteLine),
        ("New line", lineBreak), ("Start a new paragraph", lineBreak + lineBreak), ("Bold", bold), ("Make this bold", bold), ("Go to the end of the line", key([.cmd], "right")), ("Select the last word", key([.alt, .shift], "left")),
    ]

    @Test("with the cursor in a text; anywhere else a model looks first", arguments: writing)
    func writing(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(!grammar.isPlainCommand(utterance))
        #expect([.command, .likelyCommand].contains(filter.judge(utterance, context: OpenMicContext(inConversation: true))))
        let router = Router()
        let text = element(1, "Testo", role: "AXTextArea", focused: true), list = element(1, "Messaggi", role: "AXTable", focused: true), password = element(1, "Password", role: "AXTextField", focused: true, secure: true)
        // In a document ↩ is the key of a new line.
        #expect(router.route(utterance, snapshot: snapshot([text], appName: "TextEdit", bundleID: "com.apple.TextEdit")) == .instant(expected.map { $0 == lineBreak[0] ? key([], "return")[0] : $0 }))
        for elsewhere in [[list], [password], [], [element(1, "Testo", role: "AXTextArea")]] {
            #expect(router.route(utterance, snapshot: snapshot(elsewhere + fillerButtons(8))) == .executor)
        }
    }

    @Test("a new line in a chat never is the key that sends")
    func chats() {
        let text = element(1, "Messaggio", role: "AXTextArea", focused: true)
        let router = Router()
        #expect(router.route("vai a capo", snapshot: snapshot([text], appName: "WhatsApp", bundleID: "net.whatsapp.WhatsApp")) == .instant(key([.alt], "return")))
        #expect(router.route("vai a capo", snapshot: snapshot([text], appName: "Discord", bundleID: "com.hnc.Discord")) == .instant(lineBreak))
    }

    @Test("nor the one that runs a cell, sends a form or closes a cell of a sheet", arguments: [
        ("com.apple.Safari", "colab.research.google.com", "AXTextArea", key([], "return")), ("com.apple.Safari", "example.com", "AXTextField", nil), ("com.apple.Safari", "example.com", "AXTextArea", lineBreak), ("com.microsoft.Excel", nil, "AXTextArea", nil),
    ] as [(String, String?, String, [Action]?)])
    func cells(_ bundleID: String, _ host: String?, _ role: String, _ expected: [Action]?) {
        let field = element(1, "Testo", role: role, focused: true)
        let screen = UISnapshot(appName: "App", bundleID: bundleID, windowTitle: "Uno", elements: [field] + fillerButtons(8), takenAt: Date(timeIntervalSince1970: 0), pageHost: host)
        #expect(Router().route("vai a capo", snapshot: screen) == expected.map(Route.instant) ?? .executor)
    }

    @Test("a key that was spelled out is pressed wherever the focus is")
    func spelled() {
        #expect(Router().route("premi opzione canc", snapshot: snapshot(fillerButtons(8))) == .instant(deleteWord))
    }

    @Test("said to a pupil, or about something else", arguments: [
        "Cancella la lavagna", "Cancella la parola d'ordine", "Cancella", "Hai cancellato l'ultima parola", "L'ultima parola è mia", "Non andare a capo", "Un capo", "Da capo", "La riga è storta", "In fila", "Seleziona la frutta",
        "Cancella la mail", "Cancella tre righe", "Elimina due file", "Togli le scarpe", "Delete the email", "Delete two files", "The last word", "Hold the line", "Be bold", "Remove the shoes", "Go to the end of the street", "Next word please Tom",
    ])
    func roomSpeech(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }

    // MARK: The gate

    private func decide(_ action: Action, _ app: String, focus: UIElement?, draft: Bool = false, host: String? = nil) async -> GateDecision {
        await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(action, target: focus, context: GateContext(utterance: "premi canc", appName: "App", bundleID: app, holdsDraft: draft, pageHost: host))
    }

    @Test("⌫ on files, mails, events, photos asks; in a text it does not", arguments: ["com.apple.finder", "com.apple.mail", "com.microsoft.Outlook", "com.apple.Photos", "com.apple.iCal", "com.apple.reminders", "com.apple.Notes"])
    func deletes(_ app: String) async {
        let list = element(1, "Elenco", role: "AXTable", focused: true), text = element(1, "Testo", role: "AXTextArea", focused: true)
        for key in ["delete", "forwarddelete", "backspace"] {
            #expect(await decide(.key(chord([], key)), app, focus: list).code == .deleteAll)
            #expect(await decide(.key(chord([], key)), app, focus: nil).code == .deleteAll)
            #expect(await decide(.key(chord([], key)), app, focus: text) == .allow)
            #expect(await decide(.key(chord([.alt], key)), app, focus: text) == .allow)
        }
        #expect(await decide(.key(chord([.cmd], "delete")), app, focus: list) != .allow)
    }

    @Test("a mail on the web too; a drawing, a text being written and a page do not ask")
    func elsewhere() async {
        let page = element(1, "", role: "AXWebArea", focused: true), canvas = element(1, "", role: "AXLayoutArea", focused: true)
        #expect(await decide(.key(chord([], "delete")), "com.apple.Safari", focus: page, host: "mail.google.com").code == .deleteAll)
        #expect(await decide(.key(chord([], "delete")), "com.apple.Safari", focus: page, host: "example.com") == .allow)
        #expect(await decide(.key(chord([], "delete")), "com.apple.mail", focus: page, draft: true) == .allow)
        #expect(await decide(.key(chord([], "delete")), "com.apple.iWork.Keynote", focus: canvas) == .allow)
    }

    @Test("what sends, closes or deletes asks as it did, however it was said")
    func still() async {
        #expect(await decide(.key(chord([.cmd], "q")), "com.apple.TextEdit", focus: nil).code == .shortcut)
        #expect(await decide(.key(chord([], "return")), "net.whatsapp.WhatsApp", focus: element(1, "Messaggio", role: "AXTextArea", focused: true)).code == .messageSend)
        #expect(await decide(lineBreak[0], "com.hnc.Discord", focus: element(1, "Messaggio", role: "AXTextArea", focused: true)).code == .messageSend)
        #expect(await decide(deleteWord[0], "com.apple.Terminal", focus: element(1, "", role: "AXTextArea", focused: true)) != .allow)
    }
}
