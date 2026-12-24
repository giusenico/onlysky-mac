// Guida: where OnlySky's cursor and its note bubble sit beside the point the owner must click. The 44 pt
// square around the point stays free; the cursor rests diagonally beyond one of the square's corners (the
// cursor's own geometry) and the bubble sits beside the cursor, on the side away from the point; they flip
// sides at screen edges, and only shift the bubble along the screen when no side fits whole.
import CoreGraphics
import Foundation
import Testing
@testable import OnlySkyAppCore

@Suite("Guidance mark: placement")
struct GuidanceGeometryTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    static let bubble = CGSize(width: 180, height: 34)

    private func square(_ point: CGPoint) -> CGRect {
        CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
    }

    @Test("In the open: the cursor below-right of the square, the bubble to its right, tops aligned")
    func open() {
        let point = CGPoint(x: 600, y: 400)
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: Self.bubble, screens: [Self.screen])
        #expect(mark.square == square(point))
        #expect(mark.cursor == CursorPlacement(frame: CursorGeometry.window(at: .bottomRight, of: square(point)), corner: .bottomRight))
        #expect(mark.side == .trailing)
        #expect(mark.bubble.size == Self.bubble)
        #expect(mark.bubble.minX == mark.cursor.frame.maxX + GuidanceGeometry.bubbleGap)
        #expect(mark.bubble.minY == mark.cursor.frame.minY)
    }

    @Test("At the edges it flips: right edge → left; bottom → above; bottom-right corner → above-left")
    func edges() {
        let right = GuidanceGeometry.mark(point: CGPoint(x: 1420, y: 400), bubbleSize: Self.bubble, screens: [Self.screen])
        #expect(right.cursor.corner == .bottomLeft)
        #expect(right.side == .leading)
        #expect(right.bubble.maxX == right.cursor.frame.minX - GuidanceGeometry.bubbleGap)
        let bottom = GuidanceGeometry.mark(point: CGPoint(x: 600, y: 890), bubbleSize: Self.bubble, screens: [Self.screen])
        #expect(bottom.cursor.corner == .topRight)
        #expect(bottom.bubble.maxY == bottom.cursor.frame.maxY)
        let corner = GuidanceGeometry.mark(point: CGPoint(x: 1420, y: 890), bubbleSize: Self.bubble, screens: [Self.screen])
        #expect(corner.cursor.corner == .topLeft)
        let topLeft = GuidanceGeometry.mark(point: CGPoint(x: 8, y: 8), bubbleSize: Self.bubble, screens: [Self.screen])
        #expect(topLeft.cursor.corner == .bottomRight)
        for mark in [right, bottom, corner, topLeft] {
            #expect(Self.screen.contains(mark.cursor.frame) && Self.screen.contains(mark.bubble))
        }
    }

    @Test("No side fits whole: the bubble slides along the screen, still beside the cursor and off the square")
    func slides() {
        let short = CGRect(x: 0, y: 0, width: 1440, height: 120)
        let point = CGPoint(x: 600, y: 60)
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: CGSize(width: 180, height: 70), screens: [short])
        #expect(mark.cursor.corner == .bottomRight)
        #expect(mark.bubble.maxY == short.maxY)
        #expect(short.contains(mark.bubble) && short.contains(mark.cursor.frame))
        #expect(!mark.bubble.intersects(mark.square))
    }

    @Test("A bubble wider than either side: under the cursor, slid sideways to fit, never on the square")
    func tooWide() {
        let narrow = CGRect(x: 0, y: 0, width: 300, height: 600)
        let point = CGPoint(x: 150, y: 300)
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: CGSize(width: 260, height: 34), screens: [narrow])
        #expect(!mark.bubble.intersects(mark.square))
        #expect(!mark.cursor.frame.intersects(mark.square))
        // Under the cursor, slid sideways to fit whole.
        #expect(mark.side == .below)
        #expect(narrow.contains(mark.bubble))
        #expect(mark.bubble.minY > mark.cursor.frame.maxY)
    }

    @Test("Nothing fits whole: among the placements that show as much of the bubble, the cursor stays on screen")
    func cursorOnScreen() {
        let low = CGRect(x: 0, y: 0, width: 400, height: 100)
        let mark = GuidanceGeometry.mark(point: CGPoint(x: 200, y: 75), bubbleSize: CGSize(width: 300, height: 60), screens: [low])
        #expect(low.contains(mark.cursor.frame))
        #expect(mark.cursor.corner == .topRight)
        #expect(!mark.bubble.intersects(mark.square))
    }

    @Test("Several screens: it stays on the point's screen")
    func screens() {
        let second = CGRect(x: 1440, y: -200, width: 1280, height: 800)
        let left = GuidanceGeometry.mark(point: CGPoint(x: 1450, y: 300), bubbleSize: Self.bubble, screens: [Self.screen, second])
        #expect(second.contains(left.cursor.frame) && second.contains(left.bubble))
        let right = GuidanceGeometry.mark(point: CGPoint(x: 1430, y: 300), bubbleSize: Self.bubble, screens: [Self.screen, second])
        #expect(Self.screen.contains(right.cursor.frame) && Self.screen.contains(right.bubble))
        #expect(right.side == .leading)
    }

    @Test("Random points and bubbles: never on the square, never on each other; in the open always below-right, whole")
    func random() {
        var random = SeededRandom(seed: 7)
        let second = CGRect(x: 1440, y: -200, width: 1280, height: 800)
        let screens = [Self.screen, second]
        for _ in 0..<3000 {
            let onSecond = Bool.random(using: &random)
            let area = onSecond ? second : Self.screen
            let point = CGPoint(
                x: CGFloat.random(in: area.minX...area.maxX - 1, using: &random),
                y: CGFloat.random(in: area.minY...area.maxY - 1, using: &random)
            )
            let size = CGSize(width: CGFloat.random(in: 60...300, using: &random), height: CGFloat.random(in: 20...60, using: &random))
            let mark = GuidanceGeometry.mark(point: point, bubbleSize: size, screens: screens)
            #expect(!mark.cursor.frame.intersects(mark.square))
            #expect(!mark.bubble.intersects(mark.square))
            #expect(!mark.bubble.intersects(mark.cursor.frame))
            #expect(!mark.bubble.contains(point) && !mark.cursor.frame.contains(point))
            let open = area.insetBy(dx: 0, dy: 0)
            if point.x > open.minX + 70, point.x < open.maxX - 70 - size.width - 40, point.y > open.minY + 70, point.y < open.maxY - 70 - size.height {
                #expect(mark.cursor.corner == .bottomRight)
                #expect(area.contains(mark.cursor.frame) && area.contains(mark.bubble))
            }
        }
    }
}

@Suite("Guidance mark: the note")
struct GuidanceNoteTests {
    @Test("Cleaned to one line, at most 80 characters (then «…»); nothing visible: no bubble")
    func note() {
        #expect(GuidanceText.note("  Clicca su «Impostazioni»\n di Sistema  ") == "Clicca su «Impostazioni» di Sistema")
        #expect(GuidanceText.note(" \n ") == nil)
        #expect(GuidanceText.note("") == nil)
        let long = GuidanceText.note(String(repeating: "parola ", count: 40))
        #expect(GuidanceText.maxNoteLength == 80)
        #expect(long?.count ?? 0 <= GuidanceText.maxNoteLength)
        #expect(long?.hasSuffix("…") == true)
        let exact = String(repeating: "a", count: 80)
        #expect(GuidanceText.note(exact) == exact)
        #expect(GuidanceText.note(exact + "b") == String(repeating: "a", count: 79) + "…")
    }

    @Test("Any note as shown wraps in two lines at most: the bubble's own «…» is the only cut")
    func fitsTwoLines() {
        let notes = [
            "Clicca su «Impostazioni di Sistema…», poi scegli «Bluetooth» nella colonna a sinistra della finestra",
            "Nella barra laterale di sinistra, scorri fino a «Privacy e sicurezza» e fai clic sull'icona del lucchetto",
            String(repeating: "Impostazioni ", count: 12),
        ]
        for raw in notes {
            let shown = GuidanceText.note(raw) ?? ""
            #expect(GuidanceBubbleLayout.lines(for: shown) <= 2, "\(shown)")
        }
    }

    @Test("The bubble: one line for a short note, two at most, never wider than its maximum")
    func size() {
        let short = GuidanceBubbleLayout.size(for: "Clicca qui")
        let long = GuidanceBubbleLayout.size(for: GuidanceText.note(String(repeating: "Impostazioni ", count: 12)) ?? "")
        #expect(short.width < GuidanceBubbleLayout.maxWidth)
        #expect(long.width <= GuidanceBubbleLayout.maxWidth)
        #expect(long.height > short.height)
        #expect(long.height <= GuidanceBubbleLayout.height(lines: 2) + 0.5)
        #expect(short.height <= GuidanceBubbleLayout.height(lines: 1) + 0.5)
    }
}
