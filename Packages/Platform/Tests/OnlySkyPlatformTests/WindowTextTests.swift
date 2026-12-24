// The whole text of the window in front (`WindowTextReader`): what is scrolled out of view too, in the order of the page.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("The whole text of the window in front")
struct WindowTextTests {
    private func text(_ value: String, frame: CGRect? = nil) -> FakeAXNode { FakeAXNode("AXStaticText", value: value, frame: frame) }

    private func window(_ children: [FakeAXNode]) -> FakeAXNode {
        FakeAXNode("AXWindow", title: "Claude", frame: rect(0, 0, 800, 600), children: children)
    }

    private func read(_ root: FakeAXNode, max: Int = 10_000, seconds: TimeInterval = 100, clock: FakeClock = FakeClock(0)) -> WindowText {
        WindowTextCollector().collect(root: root, maxCharacters: max, deadline: seconds, clock: { clock.now })
    }

    @Test("In the order of the page, one line each, what is scrolled out of view included")
    func offScreen() {
        let area = FakeAXNode("AXScrollArea", frame: rect(0, 0, 800, 600), children: [
            text("Prima", frame: rect(0, -4_000, 100, 20)), FakeAXNode("AXGroup", children: [text("Seconda", frame: rect(0, 10, 100, 20))]),
            text("Ultima", frame: rect(0, 9_000, 100, 20)),
        ])
        #expect(read(window([area])) == WindowText(text: "Prima\nSeconda\nUltima", isComplete: true))
    }

    @Test("A page that gives its text in one read is not visited; one that does not is read piece by piece")
    func wholePage() {
        let page = FakeAXNode("AXWebArea", children: [text("pezzo")])
        page.whole = "Titolo\n\n  Primo   paragrafo\u{200B}\nSecondo"
        #expect(read(window([page])).text == "Titolo\nPrimo paragrafo\nSecondo")
        #expect(page.children[0].infoReads == 0)
        page.whole = "  \n "
        #expect(read(window([page])).text == "pezzo")
    }

    @Test("Long texts are whole: a label's limit does not cut them; a field says its label and value")
    func longText() {
        let long = String(repeating: "parola ", count: 200).trimmingCharacters(in: .whitespaces)
        let area = FakeAXNode("AXTextArea", title: "Note", value: "inizio…")
        area.whole = long
        let field = FakeAXNode("AXTextField", title: "Oggetto", value: "Ciao")
        #expect(read(window([text(long), area, field])).text == [long, "Note: " + long, "Oggetto: Ciao"].joined(separator: "\n"))
    }

    @Test("A label counts only where no text inside says it; window buttons, scroll bars and hidden parts say nothing")
    func labels() {
        let row = FakeAXNode("AXCell", title: "Luca Rossi", children: [text("Luca Rossi")])
        let message = FakeAXNode("AXGenericElement", desc: "Messaggio di Luca, ci vediamo alle 9")
        let close = FakeAXNode("AXButton", subrole: "AXCloseButton", desc: "Chiudi")
        let bar = FakeAXNode("AXScrollBar", title: "barra", children: [text("no")])
        let hidden = FakeAXNode("AXGroup", hidden: true, children: [text("nascosto")])
        #expect(read(window([close, row, message, bar, hidden])).text == "Luca Rossi\nMessaggio di Luca, ci vediamo alle 9")
    }

    @Test("A password field gives nothing, neither its value nor its children are read")
    func secure() {
        let password = FakeAXNode("AXTextField", subrole: "AXSecureTextField", title: "Password", value: "segreto", children: [text("segreto")])
        password.whole = "segreto"
        #expect(read(window([password])).text == "")
        #expect(password.valueReads == 0)
        #expect(password.children[0].infoReads == 0)
    }

    @Test("Out of time or of room, what was read comes back as incomplete")
    func limits() {
        let clock = FakeClock(0)
        let lines = (1...5).map { text("riga \($0)") }
        for line in lines { line.onRead = { clock.advance(1) } }
        #expect(read(window(lines), seconds: 2.5, clock: clock) == WindowText(text: "riga 1\nriga 2\nriga 3", isComplete: false))
        for line in lines { line.onRead = nil }
        #expect(read(window(lines), max: 15) == WindowText(text: "riga 1\nriga 2\nr", isComplete: false))
    }
}

@Suite("Reading it from the app in front")
struct WindowTextReaderTests {
    @Test("Without the permission or an app it throws; without a window there is no text")
    func refusals() async throws {
        let env = FakeSnapshotEnvironment()
        env.trusted = false
        await #expect(throws: PlatformError.permissionMissing(.accessibility)) { try await WindowTextReader(environment: env).read(of: "com.example.app", maxCharacters: 100) }
        env.trusted = true
        #expect(try await WindowTextReader(environment: env, pause: { _ in }).read(of: "com.example.app", maxCharacters: 100)?.text == "")
        env.app = nil
        await #expect(throws: PlatformError.noFrontmostApplication) { try await WindowTextReader(environment: env).read(of: "com.example.app", maxCharacters: 100) }
    }

    @Test("An app that keeps its elements to itself is asked for them, and read again when they are there")
    func asksForTheTree() async throws {
        let env = FakeSnapshotEnvironment()
        env.window = FakeAXNode("AXWindow", title: "Claude", frame: rect(0, 0, 800, 600))
        let reader = WindowTextReader(environment: env, pause: { _ in
            env.window?.children = [FakeAXNode("AXStaticText", value: "Ecco la chat")]
        })
        #expect(try await reader.read(of: "com.example.app", maxCharacters: 100) == WindowText(text: "Ecco la chat", isComplete: true))
        #expect(env.treeRequests.count == 1)
    }

    @Test("Another app came to the front since the caller judged it: nothing is read")
    func anotherApp() async throws {
        let env = FakeSnapshotEnvironment()
        let window = FakeAXNode("AXWindow", children: [FakeAXNode("AXStaticText", value: "segreto")])
        env.window = window
        #expect(try await WindowTextReader(environment: env).read(of: "com.apple.Safari", maxCharacters: 100) == nil)
        #expect(window.infoReads == 0)
    }

    @Test("A window with no text is read seven times at most when its app has just been asked, then three")
    func givesUp() async throws {
        let env = FakeSnapshotEnvironment()
        let window = FakeAXNode("AXWindow", title: "Foto", frame: rect(0, 0, 800, 600))
        env.window = window
        let reader = WindowTextReader(environment: env, pause: { _ in })
        #expect(try await reader.read(of: "com.example.app", maxCharacters: 100)?.text == "")
        #expect(window.infoReads == 7)
        #expect(try await reader.read(of: "com.example.app", maxCharacters: 100)?.text == "")
        #expect(window.infoReads == 10)
    }
}
