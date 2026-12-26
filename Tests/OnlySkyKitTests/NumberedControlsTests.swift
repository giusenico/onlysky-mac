// Which controls get a number, and which control a number still is on a newer table.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

private func table(_ elements: [UIElement]) -> UISnapshot {
    UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: "Uno", elements: elements, takenAt: Date(timeIntervalSince1970: 1))
}

private func ids(_ elements: [UIElement], max: Int = NumberedControls.max) -> [Int] {
    NumberedControls.choose(from: table(elements), max: max).map(\.element.id)
}

@Suite("Numbers: which controls")
struct NumberedControlsTests {
    @Test("One number for what is one thing to press: a button in a button of its size, the cells of a row, a picture and a title that lead to one page")
    func merged() {
        #expect(ids([element(1, "AXButton", "", x: 10, y: 10, width: 40, height: 40), element(2, "AXButton", "Salva", x: 12, y: 12, width: 36, height: 36)]) == [2])
        #expect(ids([element(1, "AXCell", "", x: 0, y: 0, width: 20, height: 20), element(2, "AXCell", "Rapporto", x: 20, y: 0, width: 200, height: 20), element(3, "AXCell", "Ieri", x: 220, y: 0, width: 80, height: 20)]) == [2])
        #expect(ids([element(1, "AXLink", "Notizia", x: 0, y: 0, width: 60, height: 60), element(2, "AXLink", "Notizia", x: 68, y: 10, width: 200, height: 20)]) == [1])
    }

    @Test("Two numbers for two things: neighbours of a toolbar, a button in a row, rows, links of two names, pictures of a grid")
    func apart() {
        #expect(ids([element(1, "AXButton", "", x: 0, y: 0, width: 28, height: 28), element(2, "AXButton", "", x: 28, y: 0, width: 28, height: 28)]) == [1, 2])
        #expect(ids([element(1, "AXCell", "Rapporto", x: 0, y: 0, width: 300, height: 24), element(2, "AXButton", "", x: 270, y: 2, width: 20, height: 20)]) == [1, 2])
        #expect(ids([element(1, "AXCell", "Uno", x: 0, y: 0, width: 300, height: 24), element(2, "AXCell", "Due", x: 0, y: 24, width: 300, height: 24)]) == [1, 2])
        #expect(ids([element(1, "AXLink", "Uno", x: 0, y: 0, width: 60, height: 20), element(2, "AXLink", "Due", x: 64, y: 0, width: 60, height: 20)]) == [1, 2])
        #expect(ids([element(1, "AXCell", "a.png", x: 0, y: 0, width: 100, height: 100), element(2, "AXCell", "b.png", x: 120, y: 0, width: 100, height: 100)]) == [1, 2])
    }

    @Test("Eighty at most: the cells give way first, then the links; the numbers stay in reading order")
    func most() {
        let cells = (0..<100).map { element($0 + 1, "AXCell", "Riga \($0)", x: 0, y: Double($0 * 30), width: 100, height: 20) }
        #expect(ids(cells).count == 80)
        let mixed = [element(1, "AXCell", "Riga", x: 0, y: 0, width: 100, height: 20), element(2, "AXLink", "Pagina", x: 0, y: 40, width: 100, height: 20), element(3, "AXButton", "Salva", x: 0, y: 80, width: 100, height: 20)]
        #expect(ids(mixed, max: 2) == [2, 3] && ids(mixed, max: 1) == [3])
    }

    @Test("Nothing on what is too thin to be seen")
    func thin() { #expect(ids([element(1, "AXButton", "Nascosto", x: 0, y: 0, width: 1, height: 1)]).isEmpty) }

    @Test("The same icon, or the same name, in every row, and the rows change places: each is told by the name in its row", arguments: ["", "Rispondi"])
    func beside(_ label: String) throws {
        func row(_ id: Int, _ name: String, _ y: Double) -> [UIElement] {
            [element(id, "AXStaticText", name, x: 0, y: y, width: 100, height: 20), element(id + 1, "AXButton", label, x: 200, y: y, width: 20, height: 20)]
        }
        let drawn = table(row(1, "Marta", 0) + row(3, "Luca", 30))
        let first = try #require(NumberedControls.choose(from: drawn).first)
        #expect(NumberedControls.find(first, drawnFrom: drawn, in: drawn)?.id == 2)
        #expect(NumberedControls.find(first, drawnFrom: drawn, in: table(row(1, "Luca", 0) + row(3, "Marta", 30)))?.id == 4)
    }

    @Test("A button or two more are no reason to draw again; another page of them is")
    func changed() {
        func buttons(_ range: Range<Int>) -> UISnapshot { table(range.map { element($0, "AXButton", "B\($0)", x: 0, y: Double($0 * 30), width: 80, height: 20) }) }
        let drawn = buttons(0..<20)
        let items = NumberedControls.choose(from: drawn)
        #expect(!NumberedControls.hasChanged(items, drawnFrom: drawn, to: drawn))
        #expect(!NumberedControls.hasChanged(items, drawnFrom: drawn, to: buttons(0..<22)))
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: buttons(10..<30)))
    }
}
