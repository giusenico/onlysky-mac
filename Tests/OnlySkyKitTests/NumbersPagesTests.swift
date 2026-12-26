// More controls than numbers: «altri numeri», «i numeri di prima» (`Session+NumberPages`).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// `count` buttons, one under the other.
private func buttons(_ count: Int) -> [UIElement] { (1...count).map { element($0, "AXButton", "B\($0)", x: 0, y: Double($0 * 30), width: 80, height: 20) } }

private let more = "Ce ne sono altri: di' «altri numeri»."

@Suite("More controls than numbers")
struct NumbersPagesTests {
    @Test("What the first eighty left out, numbered from 1, none twice")
    func pages() {
        let links = (1...90).map { element($0, "AXLink", "L\($0)", x: 0, y: Double($0 * 30), width: 80, height: 20) }
        let table = NumbersScreen(links + [element(100, "AXButton", "Salva", x: 0, y: 4_000, width: 80, height: 20)]).table.current
        let (first, second) = (NumberedControls.choose(from: table), NumberedControls.choose(from: table, page: 1))
        #expect(NumberedControls.pageCount(of: table) == 2)
        #expect(first.map(\.element.id) == Array(1...79) + [100])
        #expect(second.map(\.element.id) == Array(80...90) && second.map(\.number) == Array(1...11))
        #expect(NumberedControls.pageCount(of: NumbersScreen(buttons(80)).table.current) == 1 && NumberedControls.choose(from: table, page: 2).isEmpty)
        #expect(!NumberedControls.hasChanged(second, drawnFrom: table, page: 1, to: table))
    }

    @Test("Said once; «altri numeri» shows them, and the number is of these; «i numeri di prima» goes back; past either end it says so")
    func turns() async throws {
        let rig = try NumbersRig(NumbersScreen(buttons(100)))
        await rig.show("mostra i numeri", 80)
        #expect(await eventually { rig.events.asides.map(\.text) == [more] })
        await rig.show("altri numeri", 20)
        #expect(rig.events.numbers.last?.controls.first == .init(number: 1, frame: CGRect(x: 0, y: 81 * 30, width: 80, height: 20), textLength: 3))
        await rig.harness.session.handle(utterance: "altri numeri")
        #expect(await eventually { rig.events.asides.map(\.text) == [more, "Non ce ne sono altri."] })
        await rig.show("i numeri di prima", 80)
        await rig.harness.session.handle(utterance: "i numeri di prima")
        #expect(await eventually { rig.events.asides.map(\.text) == [more, "Non ce ne sono altri.", "Sono già i primi."] })
        await rig.show("altri numeri", 20)
        await rig.harness.session.handle(utterance: "due")
        #expect(await eventually { rig.harness.actor.performed == [.press(82)] })
        // Asked for again they start again, and say it again.
        await rig.show("mostra i numeri", 80)
        #expect(await eventually { rig.events.asides.map(\.text).filter { $0 == more }.count == 2 })
    }

    @Test("Kept, they stay on the page after a press; another window starts from the first")
    func kept() async throws {
        let rig = try NumbersRig(NumbersScreen(buttons(100)))
        await rig.show("tieni i numeri", 80)
        await rig.show("altri numeri", 20)
        await rig.harness.session.handle(utterance: "due")
        #expect(await eventually { rig.events.numbersUp == [80, 20, 0, 20] })
        rig.screen.show(buttons(90), title: "Due")
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.events.numbersUp == [80, 20, 0, 20, 80] })
        #expect(rig.events.asides.map(\.text) == [more])
    }

    @Test("With all of them numbered nothing is said, and «altri numeri» says there are none; with none up it is a request like any other")
    func few() async throws {
        let rig = try NumbersRig()
        #expect(rig.harness.session.numbersCommand("altri numeri") == nil && rig.harness.session.numbersCommand("i numeri di prima") == nil)
        await rig.show()
        await rig.harness.session.handle(utterance: "altri numeri")
        #expect(await eventually { rig.events.asides.map(\.text) == ["Non ce ne sono altri."] })
        #expect(rig.events.numbersUp == [5])
    }
}
