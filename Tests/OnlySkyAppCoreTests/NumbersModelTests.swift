// Where the number of each control goes, and how the numbers get out of the way of a click.
import CoreGraphics
import Foundation
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let second = CGRect(x: 1440, y: 0, width: 1000, height: 800)
private let size = CGSize(width: 20, height: 16)

private func control(_ number: Int, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, text: Int = 8) -> ShownNumbers.Control {
    .init(number: number, frame: CGRect(x: x, y: y, width: width, height: height), textLength: text)
}

private func place(_ controls: [ShownNumbers.Control], texts: [CGRect] = [], on screens: [CGRect] = [screen]) -> [NumberBoard] {
    NumberBadgeGeometry.boards(ShownNumbers(controls: controls, texts: texts), badgeSize: { _ in size }, screens: screens)
}

@Suite("Numbers: where they go")
struct NumberBadgeGeometryTests {
    @Test("Beside its control, on its line, never on its text")
    func beside() throws {
        let button = control(1, 300, 200, 100, 30)
        let badge = try #require(place([button]).first?.badges.first)
        #expect(badge.number == 1 && badge.frame.size == size)
        #expect(!badge.frame.intersects(button.frame) && badge.frame.insetBy(dx: -2, dy: 0).intersects(button.frame))
        #expect(abs(badge.frame.midY - button.frame.midY) <= 1)
    }

    @Test("In a wide row or field past its text, where the eye goes; not when the text fills it")
    func inside() throws {
        let row = try #require(place([control(1, 300, 200, 180, 28)]).first?.badges.first)
        #expect(row.frame.maxX <= 480 && row.frame.minX >= 440)
        let table = try #require(place([control(1, 100, 200, 1000, 24)]).first?.badges.first)
        #expect(table.frame.minX > 100 && table.frame.maxX < 700)
        let full = control(1, 300, 200, 180, 28, text: 40)
        #expect(try !#require(place([full]).first?.badges.first).frame.intersects(full.frame))
    }

    @Test("An icon's number is over its middle when there is something at both its sides")
    func icon() throws {
        let icons = (0..<3).map { control($0 + 1, CGFloat($0) * 30 + 300, 200, 28, 28, text: 0) }
        let badge = try #require(place(icons).first?.badges.first { $0.number == 2 })
        #expect(abs(badge.frame.midX - icons[1].frame.midX) <= 1 && !badge.frame.intersects(icons[1].frame))
    }

    @Test("Where there is text or another control, on the free side; at the edge of the display, inside it")
    func freeSide() throws {
        let left = try #require(place([control(1, 300, 200, 100, 30)], texts: [CGRect(x: 200, y: 200, width: 98, height: 30)]).first?.badges.first)
        #expect(left.frame.minX >= 400)
        let atEdge = try #require(place([control(1, 0, 200, 100, 30)]).first?.badges.first)
        #expect(screen.contains(atEdge.frame) && atEdge.frame.minX >= 100)
        let corner = try #require(place([control(1, 0, 0, 1440, 900, text: 0)]).first?.badges.first)
        #expect(screen.contains(corner.frame))
    }

    @Test("A dense toolbar, a list and a grid of 80: each has its number, on the display, and no two of them overlap")
    func dense() {
        let toolbar = (0..<20).map { control($0 + 1, CGFloat($0) * 32 + 40, 40, 30, 28, text: 0) }
        let list = (0..<30).map { control($0 + 21, 0, CGFloat($0) * 24 + 100, 220, 24) }
        let links = (0..<30).map { control($0 + 51, CGFloat($0 % 3) * 200 + 260, CGFloat($0 / 3) * 20 + 100, 150, 16) }
        let badges = place(toolbar + list + links).flatMap(\.badges)
        #expect(badges.map(\.number) == Array(1...80))
        for (index, one) in badges.enumerated() {
            #expect(screen.contains(one.frame))
            for other in badges[(index + 1)...] { #expect(!one.frame.intersects(other.frame), "\(one.number) \(other.number)") }
        }
    }

    @Test("A tall control is numbered at its top")
    func tall() throws {
        let badge = try #require(place([control(1, 300, 200, 400, 500)]).first?.badges.first)
        #expect(badge.frame.minY < 220)
    }

    @Test("One board for each display, just big enough; what is on no display has none")
    func displays() {
        let boards = place([control(1, 300, 200, 100, 30), control(2, 1500, 100, 100, 30), control(3, 1700, 300, 100, 30), control(4, 5000, 0, 10, 10)], on: [screen, second])
        #expect(boards.map { $0.badges.map(\.number) } == [[1], [2, 3]])
        #expect(second.contains(boards[1].frame) && screen.contains(boards[0].frame))
        for board in boards { #expect(board.badges.allSatisfy { board.frame.contains($0.frame) } && board.frame.width < 400) }
    }
}

@Suite("Numbers: the model")
@MainActor
struct NumbersModelTests {
    private func model(_ screens: [CGRect] = [screen, second]) -> NumbersModel {
        let model = NumbersModel(badgeSize: { _ in size })
        model.screens = { screens }
        model.apply(.numbers(ShownNumbers(controls: [control(1, 300, 200, 100, 30), control(2, 1500, 100, 100, 30)])))
        return model
    }

    @Test("Up when Kit says so, gone when it says so and with the session; nothing else moves them")
    func shows() {
        let model = model()
        #expect(model.boards.count == 2)
        model.apply(.state(.thinking))
        model.apply(.state(.idle))
        #expect(model.boards.count == 2)
        model.apply(.numbers(ShownNumbers()))
        #expect(model.boards.isEmpty)
        let other = self.model()
        other.reset()
        #expect(other.boards.isEmpty)
    }

    @Test("A click is about to be checked there: that display's are out of the way, the other's stay")
    func clears() throws {
        let model = model()
        let badge = try #require(model.boards.first?.badges.first).frame
        model.clear(boxes: OverlayClearance.boxes(for: [CGPoint(x: badge.midX, y: badge.midY)]))
        #expect(model.boards.map { $0.badges.map(\.number) } == [[2]])
    }

    @Test("Wide enough for the digits; the bar and the drawn cursor have nothing to do with them")
    func looks() {
        #expect(NumberBadgeLayout.size(for: 80).width > NumberBadgeLayout.size(for: 8).width - 1 && NumberBadgeLayout.size(for: 8).height <= 18)
        let state = BarState()
        #expect(BarReducer.reduce(state, .numbers(ShownNumbers()), mode: .act) == state)
    }
}
