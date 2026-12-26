// The field that has the focus, what is selected in it and what stands before the cursor.
import CoreGraphics
import Testing
@testable import OnlySkyPlatform

private struct FakeTextNode: AXTextNode {
    var identity = 7
    var role = "AXTextArea"
    var subrole: String?
    var value = ""
    var range: Range<Int>?
    var selected: String?
    var selections = 1
    var writable = true
    var children: [FakeTextNode] = []
    var readsText: () -> Void = {}

    func readInfo() -> AXNodeInfo<FakeTextNode>? {
        AXNodeInfo(role: role, subrole: subrole, frame: CGRect(x: 1, y: 2, width: 300, height: 40), enabled: true, focused: true, children: children)
    }
    func readValue() -> String? { readsText(); return value }
    func readWholeText(maxCharacters: Int) -> String? { readsText(); return String(value.prefix(maxCharacters)) }
    func readSelectedRange() -> Range<Int>? { range }
    func readSelectionCount() -> Int? { selections }
    func readLength() -> Int? { value.utf16.count }
    func readText(in range: Range<Int>) -> String? {
        readsText()
        let units = Array(value.utf16)
        return range.upperBound <= units.count ? String(decoding: units[range], as: UTF16.self) : nil
    }
    func readSelectedText() -> String? { readsText(); return selected }
    func isWritable() -> Bool { writable }
}

@Suite("The field that has the focus")
struct FocusedFieldTests {
    private func field(_ node: FakeTextNode, max: Int = 100) -> FocusedField? {
        guard case .field(let field) = FocusedFieldCollector.read(node, maxCharacters: max) else { return nil }
        return field
    }

    @Test("What is selected, the whole text, what stands before")
    func selection() {
        let read = field(FakeTextNode(value: "Ciao Marco, come va?", range: 5..<10, selected: "Marco"))
        #expect(read?.selection == "Marco" && read?.text == "Ciao Marco, come va?" && read?.before == "Ciao " && read?.isEditable == true)
        #expect(read?.frame == CGRect(x: 1, y: 2, width: 300, height: 40) && read?.identity == 7)
    }

    @Test("Nothing selected is not «the app does not say»")
    func nothingSelected() {
        #expect(field(FakeTextNode(value: "Ciao", range: 4..<4))?.selection == "")
        #expect(field(FakeTextNode(value: "Ciao"))?.selection == nil)
        #expect(field(FakeTextNode(value: "Ciao 👍", range: 7..<7))?.before == "Ciao 👍")
        #expect(field(FakeTextNode(value: "Ciao", range: 0..<0))?.before == "" && field(FakeTextNode(value: "Ciao"))?.before == nil)
    }

    @Test("A password field says only that it is one: nothing in it is read")
    func secure() {
        let node = FakeTextNode(role: "AXTextField", subrole: "AXSecureTextField", value: "segreto", range: 0..<7, selected: "segreto", readsText: { Issue.record("read") })
        let read = field(node)
        #expect(read?.isSecure == true && read?.selection == nil && read?.text == nil && read?.before == nil && read?.isEditable == false)
    }

    @Test("A long selection is told as such; a long field keeps its text")
    func long() {
        let text = String(repeating: "a", count: 200)
        #expect(FocusedFieldCollector.read(FakeTextNode(value: text, range: 0..<200, selected: text), maxCharacters: 100) == .selectionTooLong)
        #expect(FocusedFieldCollector.read(FakeTextNode(role: "AXWebArea", selected: text), maxCharacters: 100) == .selectionTooLong)
        #expect(field(FakeTextNode(value: text, range: 3..<5, selected: "aa"))?.text == nil)
    }

    @Test("More than text in it is told, however deep, when all of it is meant")
    func elements() {
        func area(_ inside: [FakeTextNode], range: Range<Int> = 4..<4, selected: String = "") -> FakeTextNode { FakeTextNode(value: "Ciao", range: range, selected: selected, children: inside) }
        let words = FakeTextNode(role: "AXStaticText", value: "Ciao"), link = FakeTextNode(role: "AXLink", value: "Ciao", children: [words])
        #expect(field(area([FakeTextNode(role: "AXGroup", children: [words, link])]))?.holdsElements == true && field(area([link], range: 0..<1, selected: " "))?.holdsElements == true)
        #expect(field(area([FakeTextNode(role: "AXGroup", children: [words])]))?.holdsElements == false && field(area([]))?.holdsElements == false)
        // A chat's box may call itself a line; the button that empties a line is not in its text.
        func line(_ inside: String) -> FakeTextNode { FakeTextNode(role: "AXTextField", value: "Ciao", range: 4..<4, selected: "", children: [FakeTextNode(role: inside)]) }
        #expect(field(line("AXLink"))?.holdsElements == true && field(line("AXButton"))?.holdsElements == false)
        #expect(field(area([link], range: 0..<4, selected: "Ciao"))?.holdsElements == false && field(area([link]), max: 0)?.holdsElements == false)
    }

    @Test("Only which field it is, when no text is asked for")
    func placeOnly() {
        let read = field(FakeTextNode(value: "Ciao,", range: 5..<5, selected: ""), max: 0)
        #expect(read?.before == "Ciao," && read?.selection == nil && read?.text == nil && read?.hasSelection == false)
        #expect(field(FakeTextNode(value: "Ciao,", range: 0..<4, selected: "Ciao"), max: 0)?.hasSelection == true)
    }

    @Test("Of a long text, the end of what stands before the cursor")
    func longBefore() {
        let text = String(repeating: "ab", count: 2_000)
        #expect(field(FakeTextNode(value: text, range: 3_999..<3_999), max: 0)?.before == String(text.prefix(3_999).suffix(2_000)))
    }

    @Test("Selected in several places, only the first of them is told: nothing is typed over them all")
    func several() {
        let read = field(FakeTextNode(value: "uno due uno", range: 0..<3, selected: "uno", selections: 2))
        #expect(read?.selection == "uno" && read?.isEditable == false)
    }

    @Test("What is selected in a page can be read and not replaced")
    func page() {
        let read = field(FakeTextNode(role: "AXWebArea", selected: "un paragrafo"))
        #expect(read?.selection == "un paragrafo" && read?.isEditable == false && read?.text == nil)
    }
}
