import CoreGraphics
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("ElementCollector")
struct ElementCollectorTests {
    let collector = ElementCollector()

    func collect(_ root: FakeAXNode, max: Int = 150) -> CollectionResult<FakeAXNode> {
        collector.collect(root: root, maxElements: max, deadline: nil, clock: { 0 })
    }

    func window(_ children: [FakeAXNode], title: String? = "Documento") -> FakeAXNode {
        FakeAXNode("AXWindow", title: title, frame: rect(0, 0, 1000, 800), children: children)
    }

    @Test("keeps actionable and text elements, numbers them from 1 in reading order")
    func filterOrderNumber() throws {
        let nameLabel = FakeAXNode("AXStaticText", value: "Nome", frame: rect(10, 102, 60, 18))
        let nameField = FakeAXNode("AXTextField", placeholder: "Il tuo nome", value: "Luca", frame: rect(80, 98, 200, 24))
        let send = FakeAXNode("AXButton", title: "Invia", frame: rect(300, 300, 80, 30))
        let cancel = FakeAXNode("AXButton", frame: rect(200, 301, 80, 30), children: [
            FakeAXNode("AXStaticText", value: "Annulla", frame: rect(210, 306, 60, 18)),
        ])
        let unlabeled = FakeAXNode("AXButton", frame: rect(500, 500, 20, 20))
        let image = FakeAXNode("AXImage", desc: "logo", frame: rect(10, 10, 40, 40))
        let link = FakeAXNode("AXLink", title: "Guida", frame: rect(10, 700, 50, 18))
        let offscreen = FakeAXNode("AXButton", title: "Lontano", frame: rect(10, 2000, 80, 30))
        let zeroSize = FakeAXNode("AXButton", title: "Vuoto", frame: rect(10, 400, 0, 0))
        let group = FakeAXNode("AXGroup", children: [nameField, nameLabel])
        let root = window([image, send, group, cancel, unlabeled, link, offscreen, zeroSize])

        let result = collect(root)
        let elements = result.elements.map(\.element)
        try #require(elements.count == 5)

        #expect(elements.map(\.id) == [1, 2, 3, 4, 5])
        #expect(elements.map(\.label) == ["Nome", "Il tuo nome", "Annulla", "Invia", "Guida"])
        #expect(elements.map(\.role) == ["AXStaticText", "AXTextField", "AXButton", "AXButton", "AXLink"])
        #expect(elements[0].value == nil)
        #expect(elements[1].value == "Luca")
        #expect(elements[3].frame == rect(300, 300, 80, 30))
        #expect(result.rootTitle == "Documento")
        #expect(result.timedOut == false)
        // The collected node of each row is the node it was read from.
        #expect(result.elements[3].node === send)
        #expect(result.elements[2].node === cancel)
    }

    @Test("for the numbers a control with no name is listed too, with an empty label; what is hidden, off screen or no control still is not")
    func unnamedControls() {
        let icon = FakeAXNode("AXButton", frame: rect(500, 500, 20, 20))
        let drawn = FakeAXNode("AXButton", frame: rect(540, 500, 20, 20), children: [FakeAXNode("AXImage", frame: rect(542, 502, 16, 16))])
        let named = FakeAXNode("AXButton", title: "Invia", frame: rect(580, 500, 80, 20))
        let hidden = FakeAXNode("AXButton", frame: rect(700, 500, 20, 20), hidden: true)
        let offscreen = FakeAXNode("AXButton", frame: rect(10, 2000, 20, 20))
        let root = window([icon, drawn, named, hidden, offscreen, FakeAXNode("AXImage", frame: rect(10, 10, 40, 40)), FakeAXNode("AXGroup", frame: rect(10, 60, 40, 40))])
        let all = ElementCollector(keepsUnnamed: true).collect(root: root, maxElements: 150, deadline: nil, clock: { 0 })
        #expect(all.elements.map(\.element.label) == ["", "", "Invia"])
        #expect(all.elements.map(\.element.id) == [1, 2, 3])
        #expect(all.elements.first?.node === icon)
        #expect(collect(root).elements.map(\.element.label) == ["Invia"])
    }

    @Test("secure fields: secure = true, value nil, and the value is never read",
          arguments: [("AXTextField", "AXSecureTextField"), ("AXSecureTextField", nil as String?)])
    func secureField(role: String, subrole: String?) throws {
        let password = FakeAXNode(role, subrole: subrole, title: "Password", value: "hunter2", frame: rect(10, 10, 200, 24))
        let result = collect(window([password]))
        let element = try #require(result.elements.first?.element)
        #expect(element.secure)
        #expect(element.value == nil)
        #expect(element.label == "Password")
        #expect(password.valueReads == 0)
    }

    @Test("values are read only for value-bearing roles")
    func valueRoles() {
        let button = FakeAXNode("AXButton", title: "OK", value: "ignored", frame: rect(10, 10, 50, 20))
        let checkbox = FakeAXNode("AXCheckBox", title: "Ricorda", value: "1", frame: rect(10, 50, 100, 20))
        let result = collect(window([button, checkbox]))
        #expect(button.valueReads == 0)
        #expect(result.elements.map(\.element.value) == [nil, "1"])
    }

    @Test("label precedence: title, then description, then placeholder")
    func labelPrecedence() {
        let a = FakeAXNode("AXButton", title: "Titolo", desc: "Descrizione", frame: rect(10, 10, 50, 20))
        let b = FakeAXNode("AXButton", desc: "Descrizione", frame: rect(10, 50, 50, 20))
        let c = FakeAXNode("AXTextField", placeholder: "Cerca", frame: rect(10, 90, 50, 20))
        let d = FakeAXNode("AXTextField", title: "  ", frame: rect(10, 130, 50, 20))
        let labels = collect(window([a, b, c, d])).elements.map(\.element.label)
        #expect(labels == ["Titolo", "Descrizione", "Cerca", ""])
    }

    @Test("labels collapse whitespace and are clipped to 120 characters")
    func clipping() throws {
        let long = String(repeating: "parola ", count: 40)
        let node = FakeAXNode("AXButton", title: "  Salva\n  con   nome  ", frame: rect(10, 10, 50, 20))
        let longNode = FakeAXNode("AXButton", title: long, frame: rect(10, 50, 50, 20))
        let labels = collect(window([node, longNode])).elements.map(\.element.label)
        try #require(labels.count == 2)
        #expect(labels[0] == "Salva con nome")
        #expect(labels[1].count == 120)
        #expect(labels[1].hasSuffix("…"))
    }

    @Test("enabled and focused are carried over")
    func flags() throws {
        let disabled = FakeAXNode("AXButton", title: "Invia", frame: rect(10, 10, 50, 20), enabled: false)
        let focused = FakeAXNode("AXTextField", title: "A", frame: rect(10, 50, 50, 20), focused: true)
        let elements = collect(window([disabled, focused])).elements.map(\.element)
        try #require(elements.count == 2)
        #expect(elements[0].enabled == false && elements[0].focused == false)
        #expect(elements[1].enabled == true && elements[1].focused == true)
    }

    @Test("stops at maxElements and still numbers from 1")
    func maxElements() {
        let buttons = (0..<200).map { FakeAXNode("AXButton", title: "B\($0)", frame: rect(10, Double($0) * 3, 50, 2)) }
        let elements = collect(window(buttons), max: 150).elements.map(\.element)
        #expect(elements.count == 150)
        #expect(elements.map(\.id) == Array(1...150))
    }

    @Test("breadth first: shallow elements win when the table is full")
    func breadthFirst() {
        let deep = FakeAXNode("AXGroup", children: [FakeAXNode("AXButton", title: "Profondo", frame: rect(10, 10, 50, 20))])
        let shallow = FakeAXNode("AXButton", title: "Superficiale", frame: rect(10, 500, 50, 20))
        let labels = collect(window([deep, shallow]), max: 1).elements.map(\.element.label)
        #expect(labels == ["Superficiale"])
    }

    @Test("returns what it has when the deadline passes")
    func deadline() {
        let clock = FakeClock()
        let buttons = (0..<10).map { FakeAXNode("AXButton", title: "B\($0)", frame: rect(10, Double($0) * 30, 50, 20)) }
        let root = window(buttons)
        for node in root.subtree { node.onRead = { clock.advance(0.04) } }
        let result = collector.collect(root: root, maxElements: 150, deadline: 0.15, clock: { clock.now })
        #expect(result.timedOut)
        #expect(result.elements.count == 3)
        #expect(buttons[4].infoReads == 0)
    }

    @Test("elements clipped out of a scroll area are dropped, offscreen subtrees are not read")
    func clipping_scrollArea() {
        let visible = FakeAXNode("AXButton", title: "Visibile", frame: rect(10, 150, 80, 20))
        let hidden = FakeAXNode("AXButton", title: "Nascosto", frame: rect(10, 400, 80, 20))
        let scroll = FakeAXNode("AXScrollArea", frame: rect(0, 100, 500, 200), children: [visible, hidden])
        let farChild = FakeAXNode("AXButton", title: "Figlio", frame: rect(10, 3010, 80, 20))
        let farGroup = FakeAXNode("AXGroup", frame: rect(0, 3000, 500, 200), children: [farChild])
        let labels = collect(window([scroll, farGroup])).elements.map(\.element.label)
        #expect(labels == ["Visibile"])
        #expect(farChild.infoReads == 0)
    }

    @Test("invalid nodes are skipped")
    func invalidNode() {
        let broken = FakeAXNode("AXButton", title: "Rotto", frame: rect(10, 10, 50, 20))
        broken.valid = false
        let ok = FakeAXNode("AXButton", title: "OK", frame: rect(10, 50, 50, 20))
        #expect(collect(window([broken, ok])).elements.map(\.element.label) == ["OK"])
    }

    @Test("text inside a labelled button is not a separate row")
    func noDuplicateText() {
        let button = FakeAXNode("AXButton", title: "Invia", frame: rect(10, 10, 80, 30), children: [
            FakeAXNode("AXStaticText", value: "Invia", frame: rect(15, 15, 60, 18)),
        ])
        #expect(collect(window([button])).elements.map(\.element.label) == ["Invia"])
    }

    @Test("an unlabeled cell is labelled by all its direct texts, which are not rows of their own")
    func cellTexts() throws {
        let cell = FakeAXNode("AXCell", frame: rect(0, 100, 600, 24), children: [
            FakeAXNode("AXStaticText", value: "Luca Rossi", frame: rect(5, 102, 100, 18)),
            FakeAXNode("AXImage", desc: "allegato", frame: rect(110, 102, 16, 16)),
            FakeAXNode("AXStaticText", value: "Riunione di lunedì", frame: rect(130, 102, 200, 18)),
            FakeAXNode("AXStaticText", value: "10:30", frame: rect(540, 102, 50, 18)),
        ])
        let row = FakeAXNode("AXRow", frame: rect(0, 100, 600, 24), children: [cell])
        let table = FakeAXNode("AXTable", frame: rect(0, 80, 600, 400), children: [row])
        let result = collect(window([table]))
        try #require(result.elements.count == 1)
        #expect(result.elements[0].element.role == "AXCell")
        #expect(result.elements[0].element.label == "Luca Rossi Riunione di lunedì 10:30")
        #expect(ElementDescriber.describe(cell)?.label == "Luca Rossi Riunione di lunedì 10:30")
    }

    @Test("labels fold title, then description, then help, then placeholder")
    func labelFold() throws {
        let titled = FakeAXNode("AXButton", title: "Invia", desc: "invia messaggio", help: "Invia ora", frame: rect(10, 10, 40, 20))
        let iconOnly = FakeAXNode("AXButton", desc: "Elimina", help: "Sposta nel cestino", frame: rect(60, 10, 20, 20))
        let helpOnly = FakeAXNode("AXButton", help: "Archivia il messaggio", frame: rect(90, 10, 20, 20))
        let field = FakeAXNode("AXTextField", help: "Importo in euro", placeholder: "0,00", frame: rect(120, 10, 100, 20))
        let result = collect(window([titled, iconOnly, helpOnly, field]))
        #expect(result.elements.map(\.element.label) == ["Invia", "Elimina", "Archivia il messaggio", "Importo in euro"])
        #expect(ElementDescriber.describe(helpOnly)?.label == "Archivia il messaggio")
    }

    @Test("hidden elements and their subtrees are skipped")
    func hidden() throws {
        let hiddenGroup = FakeAXNode("AXGroup", frame: rect(0, 0, 500, 100), hidden: true, children: [
            FakeAXNode("AXButton", title: "Segreto", frame: rect(10, 10, 80, 30)),
        ])
        let hiddenButton = FakeAXNode("AXButton", title: "Nascosto", frame: rect(10, 200, 80, 30), hidden: true)
        let visible = FakeAXNode("AXButton", title: "Visibile", frame: rect(10, 300, 80, 30))
        let result = collect(window([hiddenGroup, hiddenButton, visible]))
        #expect(result.elements.map(\.element.label) == ["Visibile"])
        #expect(ElementDescriber.describe(hiddenButton) == nil)
    }

    @Test("each row records the area it was visible in (window ∩ scroll areas)")
    func clipRecorded() throws {
        let inside = FakeAXNode("AXButton", title: "Dentro", frame: rect(10, 10, 80, 30))
        let row = FakeAXNode("AXCell", title: "Riga", frame: rect(0, 380, 300, 40))
        let scroll = FakeAXNode("AXScrollArea", frame: rect(0, 100, 600, 300), children: [row])
        let result = collect(window([inside, scroll]))
        try #require(result.elements.count == 2)
        #expect(result.elements[0].clip == rect(0, 0, 1000, 800))
        #expect(result.elements[1].clip == rect(0, 100, 600, 300))
    }

    @Test("children read to label a cell are not read again when visited")
    func singleRead() throws {
        let button = FakeAXNode("AXButton", title: "Rispondi", frame: rect(400, 102, 60, 18))
        let group = FakeAXNode("AXGroup", frame: rect(390, 100, 80, 22), children: [button])
        let text = FakeAXNode("AXStaticText", value: "Luca", frame: rect(5, 102, 100, 18))
        let cell = FakeAXNode("AXCell", frame: rect(0, 100, 600, 24), children: [text, group])
        let result = collect(window([cell]))
        #expect(result.elements.map(\.element.label) == ["Luca", "Rispondi"])
        #expect(group.infoReads == 1)
        #expect(text.infoReads == 1)
    }

    @Test("an unlabeled secure field does not read its children")
    func secureNoChildren() throws {
        let child = FakeAXNode("AXStaticText", value: "••••", frame: rect(12, 12, 50, 18))
        let field = FakeAXNode("AXTextField", subrole: "AXSecureTextField", value: "segreto", frame: rect(10, 10, 200, 24), children: [child])
        let result = collect(window([field]))
        try #require(result.elements.count == 1)
        #expect(result.elements[0].element.label == "")
        #expect(child.infoReads == 0 && field.valueReads == 0)
        #expect(ElementDescriber.describe(field)?.label == "")
        #expect(child.infoReads == 0 && field.valueReads == 0)
    }

    @Test("a window with no qualifying children gives an empty table")
    func emptyWindow() {
        let result = collect(window([FakeAXNode("AXGroup", frame: rect(0, 0, 10, 10))], title: nil))
        #expect(result.elements.isEmpty)
        #expect(result.rootTitle == nil)
    }
}

@Suite("ReadingOrder")
struct ReadingOrderTests {
    @Test("rows by top edge within 8 pt, then left to right")
    func rows() {
        let frames = [rect(300, 100, 10, 10), rect(10, 103, 10, 10), rect(0, 200, 10, 10), rect(150, 99, 10, 30)]
        #expect(ReadingOrder.sortedIndices(frames) == [1, 3, 0, 2])
    }

    @Test("ties keep the original order")
    func stable() {
        let frames = [rect(10, 10, 5, 5), rect(10, 10, 5, 5), rect(10, 10, 5, 5)]
        #expect(ReadingOrder.sortedIndices(frames) == [0, 1, 2])
    }
}

@Suite("ElementDescriber")
struct ElementDescriberTests {
    @Test("describes a node with the same label the collector gives it")
    func consistentWithCollector() throws {
        let button = FakeAXNode("AXButton", frame: rect(200, 300, 80, 30), children: [
            FakeAXNode("AXStaticText", value: "Annulla", frame: rect(210, 306, 60, 18)),
        ])
        let field = FakeAXNode("AXTextField", subrole: "AXSecureTextField", title: "Password", value: "x", frame: rect(10, 10, 100, 20))
        let text = FakeAXNode("AXStaticText", value: "  Ciao\nmondo ", frame: rect(10, 50, 100, 20))
        let root = FakeAXNode("AXWindow", frame: rect(0, 0, 1000, 800), children: [button, field, text])
        let collected = ElementCollector().collect(root: root, maxElements: 150, deadline: nil, clock: { 0 }).elements
        try #require(collected.count == 3)

        for item in collected {
            let observed = try #require(ElementDescriber.describe(item.node))
            #expect(observed.role == item.element.role)
            #expect(observed.label == item.element.label)
            #expect(observed.frame == item.element.frame)
            #expect(observed.secure == item.element.secure)
        }
        #expect(field.valueReads == 0)
    }

    @Test("an invalid node cannot be described")
    func invalid() {
        let node = FakeAXNode("AXButton", title: "X", frame: rect(0, 0, 1, 1))
        node.valid = false
        #expect(ElementDescriber.describe(node) == nil)
    }
}
