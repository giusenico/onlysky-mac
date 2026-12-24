// OnlySkyAppCore — where what OnlySky draws over the apps goes (`draw_on_screen`), in top-left global screen points as Kit gives it.
// Each mark is a small window of its own, just big enough for it, so that one in the way of a click can go alone. The card sits in a
// corner of the screen the marks are on: the top right one, or the first that hides neither a mark nor Guida's own.
import CoreGraphics
import Foundation
import OnlySkyModels

/// A mark as its window draws it.
public struct DrawnMark: Equatable, Sendable {
    public enum Shape: Equatable, Sendable {
        /// These fill the window but for `DrawingGeometry.edge`.
        case circle, rectangle, underline
        /// In the window's own points (top-left).
        case arrow(from: CGPoint, to: CGPoint)
        case label(String)
    }

    public var shape: Shape
    public var colour: ScreenDrawing.Colour
    /// The window (top-left screen points).
    public var frame: CGRect

    public init(shape: Shape, colour: ScreenDrawing.Colour, frame: CGRect) {
        self.shape = shape
        self.colour = colour
        self.frame = frame
    }
}

public struct DrawnCard: Equatable, Sendable {
    public var card: ScreenDrawing.Card
    public var frame: CGRect

    public init(card: ScreenDrawing.Card, frame: CGRect) {
        self.card = card
        self.frame = frame
    }
}

/// A screen, both frames in top-left points; `visible`: without the menu bar and the Dock.
public struct DrawingScreen: Equatable, Sendable {
    public var frame: CGRect
    public var visible: CGRect

    public init(frame: CGRect, visible: CGRect) {
        self.frame = frame
        self.visible = visible
    }
}

public enum DrawingCorner: CaseIterable, Sendable {
    case topTrailing, topLeading, bottomTrailing, bottomLeading
}

public enum DrawingGeometry {
    /// Between a mark's line and its window's edge: half the line, its white rim and its shade.
    public static let edge: CGFloat = 7
    /// Room for the arrow's head.
    static let arrowEdge: CGFloat = 16
    /// Between the card and the sides of the screen; between it and what it must not hide.
    public static let margin: CGFloat = 16
    public static let gap: CGFloat = 12
    static let labelMargin: CGFloat = 4

    public static func marks(_ marks: [ScreenDrawing.Mark], labelSize: (String) -> CGSize, screens: [DrawingScreen]) -> [DrawnMark] {
        var labels: [CGRect] = []
        return marks.map { mark in
            let drawn = place(mark, labelSize: labelSize, screens: screens, off: labels)
            if case .label = drawn.shape { labels.append(drawn.frame) }
            return drawn
        }
    }

    private static func place(
        _ mark: ScreenDrawing.Mark, labelSize: (String) -> CGSize, screens: [DrawingScreen], off labels: [CGRect]
    ) -> DrawnMark {
        func drawn(_ shape: DrawnMark.Shape, _ frame: CGRect) -> DrawnMark { DrawnMark(shape: shape, colour: mark.colour, frame: frame) }
        switch mark.shape {
        case .circle(let region):
            return drawn(.circle, oval(around: region).insetBy(dx: -edge, dy: -edge))
        case .rectangle(let region):
            return drawn(.rectangle, region.insetBy(dx: -5 - edge, dy: -5 - edge))
        case .underline(let region):
            return drawn(.underline, CGRect(x: region.minX, y: region.maxY + 3, width: region.width, height: 1).insetBy(dx: -edge, dy: -edge))
        case .arrow(let from, let to):
            let frame = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
                .insetBy(dx: -arrowEdge, dy: -arrowEdge)
            func inside(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }
            return drawn(.arrow(from: inside(from), to: inside(to)), frame)
        case .label(let words, let point):
            let text = GuidanceText.flatten(words, maxLength: ScreenDrawing.maxLabelLength)
            let size = labelSize(text)
            var frame = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
            let room = GuidanceGeometry.screenIndex(for: point, in: screens.map(\.frame)).map { screens[$0].visible.insetBy(dx: labelMargin, dy: labelMargin) }
            if let room { frame = moved(frame, into: room) }
            // Under the labels already there, or over them where the screen ends.
            for step in [size.height + labelMargin, -size.height - labelMargin] {
                var candidate = frame
                while labels.contains(where: { $0.intersects(candidate) }) { candidate.origin.y += step }
                if room?.contains(candidate) ?? true { return drawn(.label(text), candidate) }
            }
            return drawn(.label(text), frame)
        }
    }

    /// Round the whole of `region`, corners included: a wide low one (a line of text) is not circled by a much taller oval.
    static func oval(around region: CGRect) -> CGRect {
        let halfWidth = max(14, region.width / 2 + min(region.width * 0.1, 30) + 8)
        let across = min(0.99, region.width / 2 / halfWidth)
        let halfHeight = max(14, region.height / 2 + 8, min(region.height / 2 / (1 - across * across).squareRoot(), region.height / 2 + 36) + 2)
        return CGRect(x: region.midX - halfWidth, y: region.midY - halfHeight, width: halfWidth * 2, height: halfHeight * 2)
    }

    /// The first corner clear of everything, `current` before the others: a card that jumps about is not read. If a mark is in every one,
    /// the corner that hides least of them; nil when each is on one of `boxes`, which must be free.
    public static func card(
        size: CGSize, screen: DrawingScreen, current: DrawingCorner?, off boxes: [CGRect], sparing marks: [CGRect]
    ) -> (corner: DrawingCorner, frame: CGRect)? {
        let corners = (current.map { [$0] } ?? []) + DrawingCorner.allCases.filter { $0 != current }
        let places = corners.map { corner in (corner: corner, frame: frame(size: size, at: corner, of: screen.visible)) }
            .filter { place in !boxes.contains { $0.intersects(place.frame) } }
        func hidden(_ frame: CGRect) -> CGFloat {
            marks.reduce(0) { sum, mark in
                let common = mark.intersection(frame.insetBy(dx: -gap, dy: -gap))
                return sum + (common.isNull ? 0 : common.width * common.height)
            }
        }
        return places.first { hidden($0.frame) == 0 } ?? places.min { hidden($0.frame) < hidden($1.frame) }
    }

    private static func frame(size: CGSize, at corner: DrawingCorner, of room: CGRect) -> CGRect {
        let isLeading = corner == .topLeading || corner == .bottomLeading
        let isTop = corner == .topLeading || corner == .topTrailing
        return CGRect(
            x: isLeading ? room.minX + margin : room.maxX - margin - size.width, y: isTop ? room.minY + margin : room.maxY - margin - size.height,
            width: size.width, height: size.height
        )
    }

    private static func moved(_ frame: CGRect, into room: CGRect) -> CGRect {
        var frame = frame
        frame.origin.x = max(room.minX, min(frame.minX, room.maxX - frame.width))
        frame.origin.y = max(room.minY, min(frame.minY, room.maxY - frame.height))
        return frame
    }
}
