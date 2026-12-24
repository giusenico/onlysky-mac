// What OnlySky draws over the apps: where each mark's window and the card go, and how they get out of the way of a click, of Guida's
// mark and of the approval panel.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import OnlySkyModels
import Testing
@testable import OnlySkyAppCore

private let screen = DrawingScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 25, width: 1440, height: 805))
private let second = DrawingScreen(frame: CGRect(x: 1440, y: 0, width: 1000, height: 800), visible: CGRect(x: 1440, y: 25, width: 1000, height: 775))
private let labelSize = CGSize(width: 90, height: 28)
private let cardSize = CGSize(width: 260, height: 180)
private let topRight = CGRect(x: 1440 - 16 - 260, y: 25 + 16, width: 260, height: 180)
private let topLeft = CGRect(x: 16, y: 25 + 16, width: 260, height: 180)
private let region = CGRect(x: 600, y: 400, width: 200, height: 30)
private let list = ScreenDrawing.Card(title: "Spesa", rows: [.init("Pane", done: true)])

private func place(_ shapes: ScreenDrawing.Shape..., on screens: [DrawingScreen] = [screen]) -> [DrawnMark] {
    DrawingGeometry.marks(shapes.map { ScreenDrawing.Mark($0, colour: .red) }, labelSize: { _ in labelSize }, screens: screens)
}

@Suite("Drawing: where the marks go")
struct DrawingGeometryTests {
    @Test("A circle goes round the whole region, corners included, without spreading over what is around it")
    func circle() throws {
        for size in [CGSize(width: 200, height: 30), CGSize(width: 20, height: 20), CGSize(width: 900, height: 24), CGSize(width: 500, height: 300)] {
            let inside = CGRect(origin: CGPoint(x: 300, y: 300), size: size)
            let mark = try #require(place(.circle(inside)).first)
            #expect(mark.shape == .circle && mark.colour == .red)
            let oval = mark.frame.insetBy(dx: DrawingGeometry.edge, dy: DrawingGeometry.edge)
            #expect(abs(oval.midX - inside.midX) < 0.01 && abs(oval.midY - inside.midY) < 0.01)
            // The region's corner in the oval's own terms: 1 is on the line.
            let corner = pow(inside.width / oval.width, 2) + pow(inside.height / oval.height, 2)
            #expect(corner <= 1.001 || size.height == 300, "\(size)")
            #expect(oval.width - inside.width <= 2 * 50 && oval.height - inside.height <= 2 * 40, "\(size)")
        }
    }

    @Test("A rectangle just outside the region; an underline just under it")
    func box() throws {
        let marks = place(.rectangle(region), .underline(region))
        let rectangle = marks[0].frame.insetBy(dx: DrawingGeometry.edge, dy: DrawingGeometry.edge)
        #expect(rectangle.contains(region) && rectangle.width - region.width <= 12)
        let line = marks[1].frame.insetBy(dx: DrawingGeometry.edge, dy: DrawingGeometry.edge)
        #expect(line.minX == region.minX && line.width == region.width && line.minY >= region.maxY && line.minY <= region.maxY + 6)
    }

    @Test("An arrow's window holds both ends with room for the head, whichever way it goes; its points are the window's own", arguments: [
        (CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 250)), (CGPoint(x: 300, y: 250), CGPoint(x: 100, y: 100)), (CGPoint(x: 200, y: 400), CGPoint(x: 200, y: 200)),
    ])
    func arrow(_ from: CGPoint, _ to: CGPoint) throws {
        let mark = try #require(place(.arrow(from: from, to: to)).first)
        guard case .arrow(let start, let end) = mark.shape else { Issue.record("not an arrow"); return }
        #expect(CGPoint(x: start.x + mark.frame.minX, y: start.y + mark.frame.minY) == from)
        #expect(CGPoint(x: end.x + mark.frame.minX, y: end.y + mark.frame.minY) == to)
        #expect(mark.frame.insetBy(dx: 16, dy: 16).insetBy(dx: -0.01, dy: -0.01).contains(from))
        #expect(mark.frame.width >= 32 && mark.frame.height >= 32)
    }

    @Test("A label is centred on its point, stays whole on that screen, and never lies on another label")
    func labels() {
        #expect(place(.label("Qui", at: CGPoint(x: 500, y: 300)))[0].frame == CGRect(x: 455, y: 286, width: 90, height: 28))
        #expect(place(.label("Qui", at: CGPoint(x: 5, y: 3)))[0].frame == CGRect(x: 4, y: 29, width: 90, height: 28))
        #expect(place(.label("Qui", at: CGPoint(x: 1450, y: 300)), on: [screen, second])[0].frame.minX == 1444)
        let same = CGPoint(x: 500, y: 300)
        let frames = place(.label("A", at: same), .label("B", at: same), .label("C", at: same)).map(\.frame)
        for (index, frame) in frames.enumerated() { #expect(!frames[..<index].contains { $0.intersects(frame) }) }
    }

    @Test("Words are one plain line")
    func plain() {
        #expect(place(.label("Clicca\nqui\u{202E}", at: CGPoint(x: 500, y: 300)))[0].shape == .label("Clicca qui"))
    }
}

@MainActor
private final class DrawingRig {
    let model = DrawingsModel(labelSize: { _ in labelSize }, cardSize: { _ in cardSize })
    let cursor = CursorModel(scheduler: ManualScheduler())
    let guidance: GuidanceModel

    init(_ screens: [DrawingScreen] = [screen]) {
        model.screens = { screens }
        cursor.screens = screens.map(\.frame)
        guidance = GuidanceModel(cursor: cursor, bubbleSize: { _ in CGSize(width: 180, height: 34) })
        model.follow(guidance)
    }

    func draw(_ marks: [ScreenDrawing.Shape] = [], card: ScreenDrawing.Card? = list) {
        model.apply(.drawings(ScreenDrawing(marks: marks.map { .init($0) }, card: card)))
    }
}

@Suite("Drawing: what is shown")
@MainActor
struct DrawingsModelTests {
    @Test("The card is at the top right, below the menu bar; the words are plain; nothing up, nothing shown")
    func shows() {
        let rig = DrawingRig()
        rig.draw([.circle(region)], card: .init(title: "Lista\ndella spesa", rows: [.init("Pane\u{202E}", done: true)]))
        #expect(rig.model.display.marks.count == 1)
        #expect(rig.model.display.card?.frame == topRight)
        #expect(rig.model.display.card?.card.title == "Lista della spesa" && rig.model.display.card?.card.rows == [.init("Pane", done: true)])
        rig.model.apply(.drawings(ScreenDrawing()))
        #expect(rig.model.display == DrawingsDisplay())
    }

    @Test("It is on the marks' screen, in a corner that hides none of them, and stays there while it changes")
    func corner() {
        let rig = DrawingRig([screen, second])
        rig.draw([.circle(CGRect(x: 2300, y: 100, width: 60, height: 20))])
        let left = CGRect(x: 1456, y: 41, width: 260, height: 180)
        #expect(rig.model.display.card?.frame == left)
        rig.draw(card: .init(title: "Altro"))
        #expect(rig.model.display.card?.frame == left)
    }

    @Test("Guida's mark under the card: it moves to another corner")
    func offGuidance() {
        let rig = DrawingRig()
        rig.draw()
        rig.guidance.apply(.guidancePoint(point: CGPoint(x: 1300, y: 100), note: "Qui"))
        #expect(rig.model.display.card?.frame == topLeft)
    }

    @Test("A click under a mark or the card: that mark goes, the others stay; the card moves off it, at once")
    func clearsForClicks() {
        let rig = DrawingRig()
        rig.draw([.circle(region), .circle(CGRect(x: 100, y: 700, width: 60, height: 20))])
        rig.model.clear(boxes: [CGRect(x: 1300, y: 100, width: 44, height: 44)])
        #expect(rig.model.display.marks.count == 2 && rig.model.display.card?.frame == topLeft)
        rig.model.clear(boxes: [CGRect(x: 650, y: 400, width: 44, height: 44)])
        #expect(rig.model.display.marks.count == 1 && rig.model.display.card?.frame == topLeft)
    }

    @Test("No corner is free of the click: the card goes, and is back when the turn is over")
    func noCorner() {
        let rig = DrawingRig([DrawingScreen(frame: CGRect(x: 0, y: 0, width: 400, height: 300), visible: CGRect(x: 0, y: 0, width: 400, height: 300))])
        rig.draw()
        #expect(rig.model.display.card != nil)
        rig.model.clear(boxes: [CGRect(x: 178, y: 128, width: 44, height: 44)])
        #expect(rig.model.display.card == nil)
        rig.model.apply(.state(.idle))
        #expect(rig.model.display.card != nil)
    }

    @Test("The approval panel is never under what is drawn")
    func offApproval() {
        let rig = DrawingRig()
        rig.draw([.circle(region)])
        rig.model.approvalShown(frame: CGRect(x: 500, y: 60, width: 900, height: 500))
        #expect(rig.model.display.marks.isEmpty && rig.model.display.card?.frame == topLeft)
    }

    @Test("A new session starts with nothing drawn")
    func reset() {
        let rig = DrawingRig()
        rig.draw([.circle(region)])
        #expect(rig.model.display != DrawingsDisplay())
        rig.model.reset()
        #expect(rig.model.display == DrawingsDisplay())
    }

    @Test("A `wait` in Azione leaves the mark where it points")
    func waitKeepsMark() {
        let rig = DrawingRig()
        rig.cursor.mode = .act
        rig.guidance.apply(.guidancePoint(point: CGPoint(x: 600, y: 400), note: "Qui"))
        rig.cursor.apply(.willPerform(.wait(ms: 500), frame: nil))
        #expect(rig.cursor.display != nil && rig.guidance.bubble != nil)
    }
}

@Suite("Drawing: readable")
struct DrawingLookTests {
    private static func luminance(_ hex: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    private static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (high + 0.05) / (low + 0.05)
    }

    @Test("White words on every colour read at 4.5:1, and every line stands out of its own white rim", arguments: ScreenDrawing.Colour.allCases)
    func colours(_ colour: ScreenDrawing.Colour) {
        #expect(Self.contrast(colour.sky.ground, 0xFFFFFF) >= 4.5)
        #expect(Self.contrast(colour.sky.line, 0xFFFFFF) >= 2.3)
    }

    @Test("A card is as big as its words, within its bounds; eight long rows still fit on a small screen")
    func cardSize() {
        let small = DrawnCardLayout.size(for: .init(title: "Ok"))
        let full = DrawnCardLayout.size(for: .init(
            title: String(repeating: "Titolo ", count: 8), rows: Array(repeating: .init(String(repeating: "parola ", count: 14), done: false), count: ScreenDrawing.maxRows)
        ))
        #expect(small.width == DrawnCardLayout.minWidth && small.height < 60)
        #expect(full.width == DrawnCardLayout.maxWidth && full.height > 300 && full.height < 480)
    }
}
