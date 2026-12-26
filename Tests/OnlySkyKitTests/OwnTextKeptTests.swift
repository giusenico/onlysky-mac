// Nothing the owner wrote may be lost when their text is rewritten: every way out after ⌘A, the fields where all of the text is never typed again,
// a replacement stopped halfway, an app that changes what is typed, and «annulla» after each.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// An app with a text in front, and what apps do to a text while it is typed; ⌘Z takes back one thing typed, or a part of it.
final class TextPage: UIReading, FocusedFieldReading, @unchecked Sendable {
    struct Screen {
        var app = "Messaggi", bundleID = "com.apple.MobileSMS", role = "AXTextArea", label = "Messaggio"
        var host: String?
        /// The field stands in a cell of a table.
        var isInCell = false
        var head = "", selected = "", tail = ""
        var undoLength = 0
        var canUndo = true
        /// Which field has the focus.
        var identity = 0
        var past: [(head: String, selected: String, tail: String)] = []
        /// What Accessibility gives of the selection.
        var seen: @Sendable (String) -> String = { $0 }
        /// A document: it does not give all of its text.
        var isLong = false
        /// What the app makes of what is typed.
        var corrects: [String: String] = [:]
        /// What comes back with ⌘Z has this at the end.
        var addsOnUndo = ""
        /// Links or pictures among its words.
        var holdsElements = false
        /// The action that fails, from 1.
        var failsAt = 0
        var actions = 0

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
            for (wrong, right) in corrects { head = head.replacingOccurrences(of: wrong, with: right) }
        }

        mutating func undo() {
            guard canUndo, let last = past.popLast() else { return }
            (head, selected, tail) = last
            if !selected.isEmpty { tail += addsOnUndo }
        }
    }

    let screen: Locked<Screen>
    let actor: FakeActor
    /// After an action, and after a reading of the field (from 1).
    let onAction = Locked<(@Sendable (Action) -> Void)?>(nil)
    let onRead = Locked<(@Sendable (Int) -> Void)?>(nil)
    private let reads = Locked(0)

    init(_ screen: Screen) {
        let screen = Locked(screen)
        self.screen = screen
        actor = FakeActor { [onAction] action, _ in
            defer { onAction.current?(action) }
            return screen.withLock { screen in
                screen.actions += 1
                if screen.actions == screen.failsAt { return .failed("l'app non risponde") }
                switch action {
                case .type(_, let text): screen.put(text)
                case .key(let chord) where chord == Self.selectAll: screen.select(screen.text)
                case .key(let chord) where chord.key == "z": screen.undo()
                case .key(let chord) where chord.key == "return": screen.put("\n")
                case .key(let chord) where chord.key == "right": (screen.head, screen.selected) = (screen.head + screen.selected, "")
                default: break
                }
                return .ok
            }
        }
    }

    static let selectAll = KeyChord(modifiers: [.cmd], key: "a")
    var text: String { screen.current.text }
    var typed: [String] { actor.performed.compactMap { if case .type(_, let text) = $0 { text } else { nil } } }
    var undos: Int { actor.performed.count { $0 == .key(KeyChord(modifiers: [.cmd], key: "z")) } }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        let now = screen.current
        let field = element(2, now.role, now.label, x: 10, y: 100, width: 300, height: 24, value: now.text, focused: true)
        let cell = now.isInCell ? [element(3, "AXCell", "", x: 0, y: 90, width: 400, height: 44)] : []
        return UISnapshot(appName: now.app, bundleID: now.bundleID, windowTitle: "Finestra", elements: [field] + cell, takenAt: Date(timeIntervalSince1970: 1_000), pageHost: now.host)
    }

    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        let now = screen.current
        defer {
            let count = reads.withLock { $0 += 1; return $0 }
            onRead.current?(count)
        }
        guard now.bundleID == bundleID else { return .unknown }
        return .field(FocusedField(identity: now.identity, role: now.role, isEditable: true, selection: now.seen(now.selected), text: now.isLong ? nil : now.text, before: now.head, holdsElements: now.holdsElements))
    }
}

private struct FakeEditor: TextEditing {
    let answer: String
    func edit(_ text: String, _ task: TextTask) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(answer)
            continuation.finish()
        }
    }
}

private struct Desk {
    let harness: Harness
    let page: TextPage
    let planner = FakeEscalation(performing: [])

    /// In Messages, with nothing selected, unless `change` says otherwise.
    init(_ text: String, selected: String = "", answer: String = "", _ change: (inout TextPage.Screen) -> Void = { _ in }) {
        var screen = TextPage.Screen()
        screen.head = text
        screen.select(selected)
        change(&screen)
        self.init(TextPage(screen), answer: answer)
    }

    init(_ page: TextPage, answer: String = "") {
        self.page = page
        let planner = planner
        harness = Harness(mode: .act, actor: page.actor, escalation: planner, spokenReplies: false, wiring: {
            $0.ui = page
            $0.textEditor = FakeEditor(answer: answer)
        })
    }

    var notices: [String] { harness.events.voiceNotices }
}

@Suite("The owner's text is kept — after ⌘A")
struct SelectedAllTests {
    enum WayOut: CaseIterable { case otherSelection, failure, refusal, settings, stop }

    @Test("Whatever keeps the new text from being typed, nothing is left selected, and why is said", arguments: WayOut.allCases)
    func waysOut(_ way: WayOut) async {
        // Several lines are judged before ⌘A.
        let text = way == .refusal ? "Cara Anna, ci vediamo domani alle otto." : "Cara Anna,\nci vediamo domani alle otto.\n"
        let answer = way == .refusal ? "Anna, tutto su www.un-altro-sito.example/paga" : "Anna, a domani."
        let desk = Desk(text, answer: answer) {
            if way == .otherSelection { $0.seen = { $0.trimmingCharacters(in: .newlines) } }
            if way == .failure { $0.failsAt = 2 }
        }
        desk.page.onAction.withLock { hook in
            hook = { [session = desk.harness.session] action in
                guard action == .key(TextPage.selectAll) else { return }
                if way == .settings { session.stopForSettingsChange() }
                if way == .stop { session.cancelEverything(reason: Messages.cancelled) }
            }
        }
        await desk.harness.run("accorcialo")
        #expect(desk.page.actor.performed.first == .key(TextPage.selectAll))
        #expect(desk.page.text == text && desk.page.screen.current.selected.isEmpty, "\(way)")
        let events = desk.harness.events
        #expect(!(desk.notices + events.failures + events.denials.map(\.1) + events.records.compactMap(\.error)).isEmpty, "\(way)")
        guard way != .settings else { return }
        await desk.harness.run("scrivi grazie")
        #expect(desk.page.text.hasPrefix(text), "\(way)")
    }

    @Test("Several lines that the gate would not let through: shown, and why, with nothing selected")
    func refusedLines() async {
        let desk = Desk("Cara Anna,\na domani", answer: "Anna,\ntutto su www.un-altro-sito.example/paga")
        await desk.harness.run("accorcialo")
        #expect(desk.page.actor.performed.isEmpty && desk.harness.events.spoken.count == 1 && desk.notices.count == 1)
    }

    @Test("Another app came to the front: no key goes to it, and what is left selected is said")
    func otherApp() async {
        let desk = Desk("Cara Anna, ci vediamo domani alle otto.", answer: "Anna, a domani.")
        desk.page.onAction.withLock { hook in
            hook = { [screen = desk.page.screen] action in
                if action == .key(TextPage.selectAll) { screen.withLock { ($0.app, $0.bundleID) = ("Note", "com.apple.Notes") } }
            }
        }
        await desk.harness.run("accorcialo")
        #expect(desk.page.actor.performed == [.key(TextPage.selectAll)] && !desk.notices.isEmpty)
    }

    @Test("The owner selects something else just before the new text is typed: it is not typed over that")
    func otherSelectionAtTheEnd() async {
        let desk = Desk("Uno due", selected: "Uno")
        desk.page.onRead.withLock { hook in
            hook = { [screen = desk.page.screen] count in if count == 1 { screen.withLock { $0.select("due") } } }
        }
        await desk.harness.run("tutto maiuscolo")
        #expect(desk.page.text == "Uno due" && desk.page.typed.isEmpty && !desk.notices.isEmpty)
    }
}

@Suite("The owner's text is kept — where it is typed")
struct OwnTextPlaceTests {
    struct Place: CustomTestStringConvertible, Sendable {
        let name: String
        var text = "Ciao Marco, ti scrivo per la casa."
        var selected = ""
        var answer = "Ciao Marco, è per la casa."
        let change: @Sendable (inout TextPage.Screen) -> Void
        var testDescription: String { name }
    }

    private static func app(_ name: String, _ bundleID: String, _ role: String = "AXTextArea", label: String = "", host: String? = nil) -> @Sendable (inout TextPage.Screen) -> Void {
        { ($0.app, $0.bundleID, $0.role, $0.label, $0.host) = (name, bundleID, role, label, host) }
    }

    private static let lines = "servizi:\n  uno:\n    porta: 80"

    @Test("Shown, and not a key is pressed", arguments: [
        Place(name: "a document", change: app("TextEdit", "com.apple.TextEdit")),
        Place(name: "a note", change: app("Note", "com.apple.Notes")),
        Place(name: "a mail", change: app("Mail", "com.apple.mail")),
        Place(name: "an app no list has", change: app("Appunti", "com.example.notes")),
        Place(name: "a code editor", change: app("Code", "com.microsoft.VSCode")),
        Place(name: "a mail on the web", change: app("Safari", "com.apple.Safari", host: "mail.google.com")),
        Place(name: "a page that is an editor", change: app("Safari", "com.apple.Safari", host: "www.notion.so")),
        Place(name: "a blog's editor", change: app("Safari", "com.apple.Safari", host: "medium.com")),
        Place(name: "a page's line with a link in it", change: {
            app("Safari", "com.apple.Safari", host: "www.comune.example")(&$0)
            $0.holdsElements = true
        }),
        Place(name: "a picture in a chat", text: "Il tetto\u{FFFC}da rifare", change: { _ in }),
        Place(name: "a picture in the selection", text: "Il tetto\n\u{FFFC}\nda rifare", selected: "Il tetto\n\u{FFFC}\nda rifare", change: app("Note", "com.apple.Notes")),
        Place(name: "lines of code", text: lines, selected: lines, answer: "servizi:\n  uno:\n    uscita: 80", change: app("Code", "com.microsoft.VSCode")),
        Place(name: "lines in Xcode", text: "a\nb", selected: "a\nb", answer: "c\nd", change: app("Xcode", "com.apple.dt.Xcode")),
        Place(name: "lines that begin with a space", text: lines, selected: lines, answer: "servizi:\n  uno:\n    uscita: 80", change: app("TextEdit", "com.apple.TextEdit")),
        Place(name: "a list", text: "- uno\n- due", selected: "- uno\n- due", answer: "- one\n- two", change: app("Note", "com.apple.Notes")),
        Place(name: "columns", text: "a\tb", selected: "a\tb", answer: "c\td", change: app("Pages", "com.apple.iWork.Pages")),
        Place(name: "lines in a spreadsheet", text: "a\nb", selected: "a\nb", answer: "c\nd", change: app("Excel", "com.microsoft.Excel")),
        Place(name: "lines in a sheet on the web", text: "a\nb", selected: "a\nb", answer: "c\nd", change: app("Safari", "com.apple.Safari", host: "docs.google.com")),
        Place(name: "lines in a cell", text: "a\nb", selected: "a\nb", answer: "c\nd", change: {
            app("TextEdit", "com.apple.TextEdit")(&$0)
            $0.isInCell = true
        }),
        Place(name: "somebody named in a chat", text: "@Marco ti scrivo per la casa.", change: { _ in }),
        Place(name: "a link the new text has not", text: "Ciao Marco, la casa è su https://www.case.example/12 da ieri.", change: { _ in }),
        Place(name: "a number the new text has not", text: "Ciao Marco, per la casa chiama il 3331234567.", change: { _ in }),
        Place(name: "a long line in a code editor", text: String(repeating: "Ciao Marco. ", count: 50), selected: String(repeating: "Ciao Marco. ", count: 50),
              answer: String(repeating: "Hi Marco. ", count: 50), change: app("Code", "com.microsoft.VSCode")),
        Place(name: "an editor where letters are commands", selected: "Ciao Marco, ti scrivo per la casa.", change: app("MacVim", "org.vim.MacVim")),
        Place(name: "lines with a list of names open", text: "Ciao\na domani", answer: "Scrivi a @mar\na domani", change: { _ in }),
        Place(name: "a text nearly all gone", text: String(repeating: "Una frase del testo. ", count: 20), selected: String(repeating: "Una frase del testo. ", count: 20), answer: "Ecco.", change: { _ in }),
    ])
    func shown(_ place: Place) async {
        let desk = Desk(place.text, selected: place.selected, answer: place.answer, place.change)
        await desk.harness.run("traducilo in inglese")
        #expect(desk.page.text == place.text && desk.page.actor.performed.isEmpty)
        #expect(desk.harness.events.spoken == [place.answer.trimmingCharacters(in: .whitespaces)] && desk.notices.count == 1)
    }

    @Test("Typed in its place: a chat's box, a line, a page's form, and one line of code", arguments: [
        Place(name: "Messages", change: { _ in }),
        Place(name: "a chat on the web", change: app("Safari", "com.apple.Safari", host: "web.whatsapp.com")),
        Place(name: "a line", change: app("Appunti", "com.example.notes", "AXTextField", label: "Titolo")),
        Place(name: "a mail's subject", change: app("Mail", "com.apple.mail", "AXTextField", label: "Oggetto")),
        Place(name: "a form", change: app("Safari", "com.apple.Safari", label: "Descrizione", host: "www.comune.example")),
        Place(name: "a line of code", selected: "Ciao Marco, ti scrivo per la casa.", change: app("Code", "com.microsoft.VSCode")),
        Place(name: "a passage of a document", selected: "Ciao Marco, ti scrivo per la casa.", change: app("TextEdit", "com.apple.TextEdit")),
    ])
    func typed(_ place: Place) async {
        let desk = Desk(place.text, selected: place.selected, answer: place.answer, place.change)
        await desk.harness.run("traducilo in inglese")
        #expect(desk.page.text == place.answer && desk.notices.isEmpty)
    }

    @Test("With nothing selected, a word for another in a document, and capitals for nothing in particular, are the planner's", arguments: [
        ("sostituisci Anna con Marta", "com.apple.Notes"), ("sostituisci Anna con Marta", "com.apple.TextEdit"), ("maiuscole", "com.apple.MobileSMS"),
        ("caps", "com.apple.MobileSMS"), ("tutto maiuscolo", "com.apple.MobileSMS"),
    ])
    func planner(sentence: String, bundleID: String) async {
        let desk = Desk("Il tetto da rifare\n\u{FFFC}\nchiamare Anna") { $0.bundleID = bundleID }
        await desk.harness.run(sentence)
        #expect(desk.page.actor.performed.isEmpty && desk.notices.isEmpty && desk.planner.received.count == 1)
    }

    @Test("Capitals for what is being written, said so", arguments: ["tutto maiuscolo questo messaggio", "mettilo tutto maiuscolo", "make this message all caps"])
    func capitals(sentence: String) async {
        let desk = Desk("ciao Anna")
        await desk.harness.run(sentence)
        #expect(desk.page.text == "CIAO ANNA")
    }

    @Test("«Sostituisci Marco con Luca e manda la mail» writes nothing by itself")
    func moreInIt() async {
        let desk = Desk("Ciao Marco, a domani", selected: "Ciao Marco, a domani")
        await desk.harness.run("sostituisci Marco con Luca e manda la mail")
        #expect(desk.page.typed.isEmpty && desk.planner.received.count == 1)
    }
}

@Suite("The owner's text is kept — «annulla»")
struct GivenBackTests {
    private static let two = (text: "Ciao Anna\nci vediamo domani", answer: "Hi Anna\nsee you tomorrow")

    @Test("Stopped halfway, by the app or by the owner: «annulla» gives all of it back", arguments: [false, true])
    func halfway(byOwner: Bool) async {
        let desk = Desk(Self.two.text, selected: Self.two.text, answer: Self.two.answer) { if !byOwner { $0.failsAt = 3 } }
        if byOwner {
            desk.page.onAction.withLock { hook in
                hook = { [session = desk.harness.session] action in
                    guard case .key(let chord) = action, chord.key == "return" else { return }
                    // Esc is a key of theirs too.
                    session.receive(.userActivity)
                    session.cancelEverything(reason: Messages.cancelled)
                }
            }
        }
        await desk.harness.run("traduci questo in inglese")
        #expect(desk.page.text == "Hi Anna\n" && !desk.notices.isEmpty)
        await desk.harness.run("annulla")
        #expect(desk.page.text == Self.two.text)
    }

    @Test("After a settings change too, which another session takes the place of")
    func handedOver() async {
        let desk = Desk(Self.two.text, selected: Self.two.text, answer: Self.two.answer) { $0.undoLength = 3 }
        await desk.harness.run("traduci questo in inglese")
        let next = Desk(desk.page)
        next.harness.session.keep(desk.harness.session.handOver(to: .act))
        await next.harness.run("annulla")
        #expect(desk.page.text == Self.two.text)
    }

    @Test("The app corrects what is typed, or curls its quotes: one «annulla» gives it all back", arguments: [
        ("Non vieni, perche piove.", ["perche ": "perché "]), ("Non vieni: \"piove\" ancora.", ["\"piove\"": "“piove”"]), ("Non vieni teh piove.", ["teh ": "the "]),
    ])
    func corrected(answer: String, corrects: [String: String]) async {
        let text = "Uno. Non vieni perché piove forte. Due."
        let desk = Desk(text, selected: "Non vieni perché piove forte.", answer: answer) { ($0.corrects, $0.undoLength) = (corrects, 6) }
        await desk.harness.run("accorcialo")
        #expect(desk.page.text != text)
        await desk.harness.run("annulla")
        #expect(desk.page.text == text)
    }

    @Test("What the owner had written before is not undone, even where the app gives the text back a little otherwise", arguments: ["", "\n"])
    func notFurther(adds: String) async {
        let text = "ciao marco come stai"
        let desk = Desk(text, answer: "Ciao Marco, come stai?") {
            $0.past = [("", "", ""), ("ciao ", "", ""), ("ciao marco ", "", "")]
            $0.addsOnUndo = adds
        }
        await desk.harness.run("correggi gli errori")
        #expect(desk.page.text == "Ciao Marco, come stai?")
        await desk.harness.run("annulla")
        #expect(desk.page.text == text + adds && desk.page.undos == 1)
    }

    @Test("The focus went to another field between two lines: no more keys, and what is there can be taken back")
    func otherField() async {
        let desk = Desk(Self.two.text, selected: Self.two.text, answer: Self.two.answer)
        desk.page.onAction.withLock { hook in
            hook = { [screen = desk.page.screen] action in if case .type = action { screen.withLock { $0.identity = 1 } } }
        }
        await desk.harness.run("traduci questo in inglese")
        #expect(desk.page.typed == ["Hi Anna"] && desk.page.actor.performed.count == 1 && !desk.notices.isEmpty)
    }

    @Test("Sent or deleted by the owner since: an Undo like any other, one and with nothing said")
    func sentSince() async {
        let desk = Desk("ciao marco come stai", answer: "Ciao Marco, come stai?")
        await desk.harness.run("correggi gli errori")
        desk.page.screen.withLock { ($0.head, $0.past) = ("", []) }
        desk.harness.session.receive(.userActivity)
        await desk.harness.run("annulla")
        #expect(desk.page.undos == 1 && desk.notices.isEmpty)
    }

    @Test("An app that takes nothing back: what was there is shown")
    func noUndo() async {
        let desk = Desk("ciao marco come stai", answer: "Ciao Marco, come stai?") { $0.canUndo = false }
        await desk.harness.run("correggi gli errori")
        await desk.harness.run("annulla")
        #expect(desk.page.undos == 1 && desk.harness.events.spoken.last == "ciao marco come stai" && desk.notices.count == 1)
    }

    @Test("In a document that does not tell its text: one ⌘Z, and that «annulla» can be said again")
    func longDocument() async {
        let desk = Desk("Uno. Ciao a tutti. Due.", selected: "Ciao a tutti.", answer: "Ciao.") { ($0.isLong, $0.undoLength) = (true, 3) }
        await desk.harness.run("accorcialo")
        #expect(desk.page.text == "Uno. Ciao. Due.")
        await desk.harness.run("annulla")
        #expect(desk.page.undos == 1 && desk.notices.count == 1)
        await desk.harness.run("annulla")
        #expect(desk.page.undos == 2 && desk.page.text == "Uno. Ciao a tutti. Due.")
    }

    @Test("There, nothing more is said when it is all back")
    func longDocumentAtOnce() async {
        let desk = Desk("Uno. Ciao a tutti. Due.", selected: "Ciao a tutti.", answer: "Ciao.") { $0.isLong = true }
        await desk.harness.run("accorcialo")
        await desk.harness.run("annulla")
        #expect(desk.page.text == "Uno. Ciao a tutti. Due." && desk.notices.isEmpty)
    }
}
