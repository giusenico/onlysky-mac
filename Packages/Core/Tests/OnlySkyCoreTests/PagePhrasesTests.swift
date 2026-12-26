// «Torna su», «vai in fondo alla pagina», «stampa questa pagina», «chiudi Safari» with Safari in front: no model is needed.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private let router = Router()
private func key(_ modifiers: Set<Modifier>, _ key: String) -> Action { .key(KeyChord(modifiers: modifiers, key: key)) }

@Suite("Moving in the page, printing, copying all, closing the app in front")
struct PagePhrasesTests {
    private static let up: [Action] = [.scroll(.up, amount: 3)], down: [Action] = [.scroll(.down, amount: 3)]
    private static let top = [key([.cmd], "up")], bottom = [key([.cmd], "down")]
    private static let nextTab = [key([.ctrl], "tab")], previousTab = [key([.ctrl, .shift], "tab")]
    private static let larger = [key([.cmd], "=")], smaller = [key([.cmd], "-")], printing = [key([.cmd], "p")]
    private static let copyAll = [key([.cmd], "a"), key([.cmd], "c")]

    static let phrases: [(String, [Action])] = [
        ("Torna su.", up), ("torna un po' su", up), ("Risali", up), ("sali ancora", up), ("puoi tornare su?", up),
        ("torna giù", down), ("Scendi ancora un po'", down), ("scorri ancora", down), ("vai più giù", down),
        ("Torna all'inizio", top), ("vai in cima alla pagina", top), ("scorri fino all'inizio", top), ("Puoi tornare all'inizio?", top),
        ("Vai in fondo alla pagina", bottom), ("scorri fino in fondo", bottom), ("vai alla fine del documento", bottom), ("puoi andare in fondo alla pagina", bottom),
        ("passa alla prossima scheda", nextTab), ("Vai alla scheda successiva", nextTab), ("torna alla scheda precedente", previousTab),
        ("ingrandisci la pagina", larger), ("rimpicciolisci la pagina", smaller),
        ("Stampa", printing), ("stampa questa pagina", printing), ("puoi stampare questo documento?", printing), ("Print this page", printing), ("could you print it?", printing),
        ("copia tutto", copyAll), ("Copy everything", copyAll),
        ("Più giù", down), ("un po' più su", up), ("a bit further down", down), ("annulla l'ultima modifica", [key([.cmd], "z")]),
    ]

    @Test("What they do", arguments: phrases)
    func does(_ said: String, _ actions: [Action]) {
        #expect(grammar.match(said) == actions)
        #expect(!grammar.isPlainCommand(said))
    }

    @Test("More than that, or something else", arguments: [
        "torna su in camera", "torna all'inizio della fila", "vai in fondo alla strada", "stampa quella foto", "stampa due copie", "print twenty copies", "copia tutto dal quaderno", "passa alla prossima", "vai alla scheda di Gmail", "torna alla scheda di prima",
        "apri tutto", "apri Safari a schermo intero", "apri Safari a sinistra", "apri Note accanto a Safari",
    ])
    func others(_ said: String) { #expect(grammar.match(said) == nil) }

    @Test("«Scorri ancora» goes on the way it was going")
    func scrollsOn() {
        #expect(RepeatPhrases.actions("Scorri ancora.", after: [.scroll(.up, amount: 5)]) == [.scroll(.up, amount: 5)])
        #expect(RepeatPhrases.actions("scroll some more", after: [.scroll(.left, amount: 3)]) == [.scroll(.left, amount: 3)])
        #expect(RepeatPhrases.actions("scorri ancora", after: [key([.cmd], "z")]) == nil)
    }

    private func screen(_ bundleID: String, app: String = "Safari", focused: Bool = false) -> UISnapshot {
        snapshot([element(1, "", role: "AXTextArea", value: "", focused: focused)], appName: app, bundleID: bundleID)
    }

    @Test("«Stampa» is ⌘P where that opens a panel: not in Finder, nor in an editor")
    func prints() {
        #expect(router.route("stampa", snapshot: screen("com.apple.Safari")) == .instant([key([.cmd], "p")]))
        for bundle in ["com.apple.finder", "com.microsoft.VSCode"] { #expect(router.route("stampa", snapshot: screen(bundle)) == .planner) }
    }

    @Test("«Cancella tutto» is for the text around the cursor, and only there", arguments: ["Cancella tutto.", "cancella tutto quello che ho scritto", "puoi cancellare tutto?", "Delete everything", "erase all the text"])
    func deletesAll(_ said: String) async {
        let text = screen("com.apple.TextEdit", app: "TextEdit", focused: true)
        let steps = [key([.cmd], "a"), key([], "delete")]
        #expect(router.route(said, snapshot: text) == .instant(steps))
        #expect(router.route(said, snapshot: screen("com.apple.finder", app: "Finder")) == .planner)
        let context = GateContext(utterance: said, appName: "TextEdit", bundleID: "com.apple.TextEdit", selectsAll: true)
        #expect(await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(steps[1], target: text.elements[0], context: context) == .allow)
        #expect(await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(steps[1], target: nil, context: context) != .allow)
    }

    @Test("The app in front, closed by name", arguments: ["Chiudi Safari.", "chiudi Safari per favore", "Ok, esci da Safari", "chiudi questa app", "puoi chiudere Safari?", "Quit Safari", "close this app"])
    func quits(_ said: String) { #expect(router.route(said, snapshot: screen("com.apple.Safari")) == .instant([key([.cmd], "q")])) }

    @Test("Another app, a part of it, more than that, or in any doubt: not here", arguments: [
        "chiudi Mail", "chiudi la finestra di Safari", "chiudi Safari e apri Mail", "chiudi Safari, Note e Musica", "chiudi Safari. Apri Note", "non chiudere Safari", "chiudi Safari alle nove", "ho chiuso Safari", "chiudi tutto", "chiudi Safari?", "close Mail",
    ])
    func doesNotQuit(_ said: String) {
        #expect(router.route(said, snapshot: screen("com.apple.Safari")) == .planner)
    }

    @Test("Finder does not close")
    func finder() { #expect(router.route("chiudi Finder", snapshot: screen("com.apple.finder", app: "Finder")) == .planner) }
}
