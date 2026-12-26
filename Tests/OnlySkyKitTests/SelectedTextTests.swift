// What is asked of the selected text: rewritten by the small model or by the Mac, typed over it with nobody asked, given back by «annulla»; read
// aloud with the microphone listening in between; and that none of it is kept.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// An app with a text in front, some of it selected; ⌘Z takes back one thing typed, or a part of it.
private final class Page: UIReading, FocusedFieldReading, @unchecked Sendable {
    struct Screen {
        var app = "TextEdit"
        var bundleID = "com.apple.TextEdit"
        var role = "AXTextArea"
        var label = "Testo"
        /// What stands before and after what is selected, or the cursor.
        var head = ""
        var selected = ""
        var tail = ""
        var isEditable = true
        var secure = false
        /// How long a piece one ⌘Z takes back; 0: all of what was typed.
        var undoLength = 0
        var past: [(head: String, selected: String, tail: String)] = []

        var text: String { head + selected + tail }

        mutating func select(_ part: String) {
            guard !part.isEmpty, let range = text.range(of: part) else { return }
            (head, selected, tail) = (String(text[..<range.lowerBound]), part, String(text[range.upperBound...]))
        }

        mutating func put(_ new: String) {
            let steps = undoLength == 0 ? [new] : stride(from: 0, to: new.count, by: undoLength).map { String(new.dropFirst($0).prefix(undoLength)) }
            for step in steps {
                past.append((head, selected, tail))
                head += step
                selected = ""
            }
        }
    }

    let screen: Locked<Screen>
    let actor: FakeActor
    /// How many times the field, with what is selected, was read.
    let reads = Locked(0)

    init(_ screen: Screen) {
        let screen = Locked(screen)
        self.screen = screen
        actor = FakeActor { action, _ in
            screen.withLock { screen in
                switch action {
                case .type(_, let text): screen.put(text)
                case .key(let chord) where chord.key == "a" && chord.modifiers == [.cmd]: screen.select(screen.text)
                case .key(let chord) where chord.key == "z": if let last = screen.past.popLast() { (screen.head, screen.selected, screen.tail) = last }
                case .key(let chord) where chord.key == "return": screen.put("\n")
                default: break
                }
            }
            return .ok
        }
    }

    var text: String { screen.current.text }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        let now = screen.current
        return Sample.snapshot(app: now.app, bundleID: now.bundleID, elements: [
            element(1, "AXButton", "Invia", x: 700, y: 10, width: 80, height: 30),
            element(2, now.role, now.label, x: 10, y: 100, width: 300, height: 24, value: now.secure ? nil : now.text, focused: true, secure: now.secure),
        ])
    }

    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        reads.withLock { $0 += 1 }
        let now = screen.current
        guard now.bundleID == bundleID else { return .unknown }
        guard !now.secure else { return .field(FocusedField(role: now.role, isSecure: true, isEditable: false)) }
        guard now.selected.count <= maxCharacters else { return .selectionTooLong }
        return .field(FocusedField(role: now.role, isEditable: now.isEditable, selection: now.selected, text: now.isEditable ? now.text : nil, before: now.head))
    }
}

private final class FakeEditor: TextEditing, @unchecked Sendable {
    let asked = Locked<[(text: String, task: TextTask)]>([])
    private let pieces: [String]
    private let error: (any Error)?
    let onEdit: @Sendable () -> Void

    init(_ pieces: [String], failing error: (any Error)? = nil, onEdit: @escaping @Sendable () -> Void = {}) {
        (self.pieces, self.error, self.onEdit) = (pieces, error, onEdit)
    }

    func edit(_ text: String, _ task: TextTask) -> AsyncThrowingStream<String, Error> {
        asked.withLock { $0.append((text, task)) }
        onEdit()
        return AsyncThrowingStream { continuation in
            for piece in pieces { continuation.yield(piece) }
            continuation.finish(throwing: error)
        }
    }
}

private struct Desk {
    let harness: Harness
    let page: Page
    let editor: FakeEditor
    let planner: FakeEscalation

    init(_ screen: Page.Screen, editor: FakeEditor = FakeEditor([]), mode: ExecutionMode = .act, spokenReplies: Bool = false, soundIsOff: Bool = false,
         secureInput: @escaping @Sendable (Page) -> Bool = { _ in false }) {
        let page = Page(screen)
        let planner = FakeEscalation(performing: [])
        (self.page, self.editor, self.planner) = (page, editor, planner)
        harness = Harness(
            mode: mode, actor: page.actor, escalation: planner, secureInput: SecureInputProbe { secureInput(page) }, spokenReplies: spokenReplies, wiring: {
                $0.ui = page
                $0.textEditor = editor
                $0.soundIsOff = { soundIsOff }
            }
        )
    }

    var replyPartials: [String] { harness.events.all.compactMap { if case .replyPartial(let text) = $0 { text } else { nil } } }
    var typed: [String] { page.actor.performed.compactMap { if case .type(_, let text) = $0 { text } else { nil } } }
}

private func screen(_ text: String, selected: String = "") -> Page.Screen {
    var screen = Page.Screen()
    screen.head = text
    screen.select(selected)
    return screen
}

@Suite("Selected text — rewritten in its place")
struct SelectedTextTests {
    @Test("«Traduci questo in inglese»: streamed, typed over the selection, nobody asked, nothing kept")
    func translates() async throws {
        let desk = Desk(screen("Nota: ci vediamo domani. Fine", selected: "ci vediamo domani."), editor: FakeEditor(["See you ", "tomorrow."]))
        await desk.harness.run("Traduci questo in inglese")
        #expect(desk.page.text == "Nota: See you tomorrow. Fine")
        #expect(desk.editor.asked.current.map(\.text) == ["ci vediamo domani."] && desk.editor.asked.current.first?.task == .translation(into: "English"))
        #expect(desk.replyPartials.contains("See you tomorrow.") && desk.harness.confirmer.asked.isEmpty && desk.planner.received.isEmpty)
        let record = try #require(desk.harness.journal.records.last)
        #expect(record.route == TurnRun.selectionRouteName && record.actions == ["type <redacted>"] && record.outcomes == ["ok"])
        #expect(desk.harness.session.shared.withLock { $0.memory.notes.isEmpty })
    }

    @Test("«Annulla» gives the old text back, however little one ⌘Z takes", arguments: [0, 4])
    func undo(length: Int) async {
        var screen = screen("Uno. Ciao a tutti quanti. Due.", selected: "Ciao a tutti quanti.")
        screen.undoLength = length
        let desk = Desk(screen, editor: FakeEditor(["Ciao a tutti."]))
        await desk.harness.run("accorcialo")
        #expect(desk.page.text == "Uno. Ciao a tutti. Due.")
        await desk.harness.run("annulla")
        #expect(desk.page.text == "Uno. Ciao a tutti quanti. Due.")
        // The next one is an Undo like any other.
        let done = desk.page.actor.performed.count
        await desk.harness.run("annulla")
        #expect(desk.page.actor.performed.count == done + 1)
    }

    @Test("What the Mac can do by itself needs no model", arguments: [
        ("sostituisci casa con cosa", "La cosa, Cosa mia"), ("tutto maiuscolo", "LA CASA, CASA MIA"), ("con le iniziali maiuscole", "La Casa, Casa Mia"),
    ])
    func byItself(sentence: String, expected: String) async {
        let desk = Desk(screen("La casa, Casa mia", selected: "La casa, Casa mia"))
        await desk.harness.run(sentence)
        #expect(desk.page.text == expected && desk.editor.asked.current.isEmpty && desk.planner.received.isEmpty)
    }

    @Test("Nothing selected: all of a short field")
    func wholeField() async {
        var chat = screen("ciao marco come stai")
        (chat.app, chat.bundleID) = ("Messaggi", "com.apple.MobileSMS")
        let desk = Desk(chat, editor: FakeEditor(["Ciao Marco, come stai?"]))
        await desk.harness.run("correggi gli errori")
        #expect(desk.page.text == "Ciao Marco, come stai?" && desk.typed == ["Ciao Marco, come stai?"])
    }

    @Test("A long field with nothing selected, a word that is not there, an app that says nothing: the planner's, as before")
    func leftToPlanner() async {
        let long = Desk(screen(String(repeating: "parola ", count: 400)))
        await long.harness.run("accorcialo")
        #expect(long.planner.received.count == 1 && long.editor.asked.current.isEmpty)
        let absent = Desk(screen("La casa", selected: "La casa"))
        await absent.harness.run("sostituisci il logo con la foto")
        #expect(absent.planner.received.count == 1 && absent.typed.isEmpty)
        let silent = Harness(mode: .act, escalation: long.planner, wiring: { $0.textEditor = long.editor })
        await silent.run("traduci questo in inglese")
        #expect(long.planner.received.count == 2)
    }

    @Test("In a page nothing can be typed: the answer is shown")
    func readOnly() async {
        var screen = screen("Ciao", selected: "Ciao")
        (screen.isEditable, screen.role) = (false, "AXWebArea")
        let desk = Desk(screen, editor: FakeEditor(["Hello"]))
        await desk.harness.run("traduci questo in inglese")
        #expect(desk.harness.events.spoken == ["Hello"] && desk.page.actor.performed.isEmpty)
    }

    @Test("Summary and count answer and change nothing; the summary is not journaled")
    func answers() async {
        let desk = Desk(screen("Uno due tre", selected: "Uno due"), editor: FakeEditor(["Si conta."]))
        await desk.harness.run("riassumilo")
        await desk.harness.run("quante parole sono?")
        #expect(desk.harness.events.spoken == ["Si conta.", Messages.counted(.words, 2)] && desk.page.actor.performed.isEmpty)
        #expect(desk.harness.journal.details.allSatisfy { $0?.reply == nil })
    }

    @Test("The selection changed while the text was being written: shown, not typed")
    func changedMeanwhile() async {
        let box = Locked<Page?>(nil)
        let desk = Desk(screen("Uno due", selected: "Uno"), editor: FakeEditor(["One"], onEdit: { box.current?.screen.withLock { $0.select("due") } }))
        box.withLock { $0 = desk.page }
        await desk.harness.run("traduci questo in inglese")
        #expect(desk.page.text == "Uno due" && desk.harness.events.spoken == ["One"] && desk.harness.events.voiceNotices == [Messages.selectionChanged])
    }

    @Test("Half a text is not typed")
    func cutShort() async {
        let desk = Desk(screen("Uno due", selected: "Uno due"), editor: FakeEditor(["One"], failing: TextEditError.cutShort))
        await desk.harness.run("traduci questo in inglese")
        #expect(desk.page.text == "Uno due" && desk.harness.events.failures == [TextEditError.cutShort.message])
    }

    @Test("In a terminal the usual rules ask; a password is never read")
    func usualRules() async {
        var shell = screen("lista", selected: "lista")
        (shell.app, shell.bundleID) = ("Terminale", "com.apple.Terminal")
        let terminal = Desk(shell, editor: FakeEditor(["list"]))
        await terminal.harness.run("traduci questo in inglese")
        #expect(terminal.harness.confirmer.asked.count == 1 && terminal.typed.isEmpty)
        let denied = Desk(shell, editor: FakeEditor(["rm -rf ~/Documents"]))
        await denied.harness.run("traduci questo in inglese")
        #expect(denied.harness.confirmer.asked.isEmpty && denied.typed.isEmpty)
        var secret = screen("segreto")
        secret.secure = true
        let password = Desk(secret)
        await password.harness.run("tutto maiuscolo")
        #expect(password.typed.isEmpty && password.editor.asked.current.isEmpty)
    }

    @Test("With secure keyboard input on it is not even read; if that comes on meanwhile, what was read goes nowhere: neither to a model nor aloud", arguments: [
        "riassumilo", "traduci questo in inglese", "tutto maiuscolo", "leggimelo ad alta voce", "quante parole sono?",
    ], [false, true])
    func secureInput(_ order: String, comesMeanwhile: Bool) async {
        let desk = Desk(screen("il codice del caveau", selected: "il codice del caveau"), editor: FakeEditor(["x"]), secureInput: { !comesMeanwhile || $0.reads.current > 0 })
        await desk.harness.run(order)
        #expect(desk.page.reads.current == (comesMeanwhile ? 1 : 0))
        #expect(desk.editor.asked.current.isEmpty && desk.typed.isEmpty && desk.harness.speaker.spoken.isEmpty)
        #expect(desk.harness.events.spoken == [Messages.secureInputOn] && desk.planner.received.isEmpty)
    }

    @Test("In a chat a line is broken without sending")
    func chatLines() async {
        var chat = screen("Ciao\nCome stai", selected: "Ciao\nCome stai")
        (chat.app, chat.bundleID) = ("Messaggi", "com.apple.MobileSMS")
        let desk = Desk(chat, editor: FakeEditor(["Hi\nHow are you"]))
        await desk.harness.run("traduci questo in inglese")
        #expect(desk.page.actor.performed == [.type(element: nil, text: "Hi"), .key(KeyChord(modifiers: [.alt], key: "return")), .type(element: nil, text: "How are you")])
        #expect(desk.page.text == "Hi\nHow are you" && desk.harness.confirmer.asked.isEmpty)
    }
}

@Suite("Selected text — read aloud")
struct ReadAloudTests {
    @Test("With replies that are only written too")
    func reads() async {
        let desk = Desk(screen("Ciao a tutti.", selected: "Ciao a tutti."))
        await desk.harness.run("leggimelo ad alta voce")
        #expect(await eventually { desk.harness.speaker.spoken == ["Ciao a tutti."] })
        #expect(desk.harness.events.spoken == [Messages.readingAloud])
    }

    @Test("With the sound off it is said, not read")
    func noSound() async {
        let desk = Desk(screen("Ciao a tutti.", selected: "Ciao a tutti."), soundIsOff: true)
        await desk.harness.run("leggimelo ad alta voce")
        #expect(desk.harness.events.spoken == [Messages.readingWithNoSound] && desk.harness.speaker.spoken.isEmpty)
    }

    @Test("Passages of whole sentences, a long one cut between two words")
    func passages() {
        let sentence = "Questa è una frase di prova che si ripete. "
        let passages = ReadingPassages.split(String(repeating: sentence, count: 20))
        #expect(passages.count > 2 && passages.allSatisfy { $0.count <= ReadingPassages.length && $0.hasSuffix(".") })
        #expect(passages.joined(separator: " ") + " " == String(repeating: sentence, count: 20))
        let long = ReadingPassages.split(String(repeating: "parola ", count: 100))
        #expect(long.allSatisfy { $0.count <= ReadingPassages.length } && long.joined(separator: " ").split(separator: " ").count == 100)
        #expect(ReadingPassages.split(" \n— ").isEmpty)
    }

    @Test("Between two passages it listens: «basta» ends it, and listening goes on")
    func stops() async throws {
        let text = String(repeating: "Questa è una frase di prova che si ripete. ", count: 40)
        let page = Page(screen(text, selected: text))
        let pause = Latch()
        let rig = try await ListeningRig.make(
            ["Leggimelo ad alta voce", "Basta"], mode: .act, actor: page.actor, spokenReplies: false, wiring: { $0.ui = page },
            onSleep: { if $0 == 701 { await pause.wait() } }, tuning: { $0.readingPauseMs = 701 }
        )
        #expect(await rig.hearTurn(0))
        #expect(await eventually { rig.harness.speaker.spoken.count == 1 })
        await rig.hear(1)
        #expect(await eventually { rig.session.shared.withLock { $0.reading == nil } })
        pause.signal()
        #expect(await eventually { rig.harness.speaker.stopCount >= 1 })
        #expect(rig.harness.speaker.spoken.count == 1 && rig.session.isContinuousListening)
    }
}
