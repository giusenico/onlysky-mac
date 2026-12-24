// OnlySkyAppCore — Guida: where OnlySky's cursor and its note bubble sit beside the point the owner has to
// click (top-left global screen points, as Kit gives it). The 44 pt square around the point stays free:
// the cursor rests diagonally beyond one of its corners (`CursorGeometry.window(at:of:)`, pointing back at
// it), and the bubble sits beside the cursor on the side away from the point, so neither can cover the
// control. Corners are tried in the cursor's own order (below-right, below-left, above-right, above-left):
// the first where both fit whole on the point's screen wins; if none does, the bubble may slide along the
// screen's height (still beside the cursor), then sit under or over the cursor (sliding sideways); failing
// all that, the placement that shows the most of the bubble.
import CoreGraphics
import Foundation
import OnlySkyContract

/// Where the bubble sits relative to the cursor.
public enum GuidanceBubbleSide: Equatable, Sendable {
    /// To the cursor's right.
    case trailing
    /// To its left.
    case leading
    /// Under it.
    case below
    /// Over it.
    case above
}

public struct GuidanceMark: Equatable, Sendable {
    public let point: CGPoint
    /// The point's 44 pt square, which nothing of OnlySky covers.
    public let square: CGRect
    public let cursor: CursorPlacement
    public let bubble: CGRect
    public let side: GuidanceBubbleSide
}

public enum GuidanceGeometry {
    /// Between the cursor's window and the bubble.
    public static let bubbleGap: CGFloat = 6

    public static func mark(point: CGPoint, bubbleSize: CGSize, screens: [CGRect]) -> GuidanceMark {
        let square = CursorGeometry.keepOut(points: [point]).first
            ?? CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
        let beside = CursorCorner.allCases.map { besideCursor($0, square: square, point: point, size: bubbleSize) }
        guard let screen = screen(for: point, in: screens) else { return beside[0] }
        func whole(_ mark: GuidanceMark) -> Bool { screen.contains(mark.cursor.frame) && screen.contains(mark.bubble) }
        if let mark = beside.first(where: whole) { return mark }
        let slid = beside.map { slideVertically($0, within: screen) }
        if let mark = slid.first(where: whole) { return mark }
        let stacked = CursorCorner.allCases.map { stackedOnCursor($0, square: square, point: point, size: bubbleSize, within: screen) }
        if let mark = stacked.first(where: whole) { return mark }
        // The most of the bubble on screen, a cursor on screen first.
        return (slid + stacked).max { lhs, rhs in
            score(lhs, on: screen) < score(rhs, on: screen)
        } ?? beside[0]
    }

    /// The bubble beside the cursor, on the side away from the point: tops aligned below the square, bottoms
    /// aligned above it.
    private static func besideCursor(_ corner: CursorCorner, square: CGRect, point: CGPoint, size: CGSize) -> GuidanceMark {
        let cursor = CursorPlacement(frame: CursorGeometry.window(at: corner, of: square), corner: corner)
        let x = corner.mirrorsHorizontally ? cursor.frame.minX - bubbleGap - size.width : cursor.frame.maxX + bubbleGap
        let y = corner.mirrorsVertically ? cursor.frame.maxY - size.height : cursor.frame.minY
        return GuidanceMark(
            point: point, square: square, cursor: cursor, bubble: CGRect(origin: CGPoint(x: x, y: y), size: size),
            side: corner.mirrorsHorizontally ? .leading : .trailing
        )
    }

    /// Beside the cursor still, moved up or down to fit the screen's height (it stays clear of the square:
    /// the cursor lies between them).
    private static func slideVertically(_ mark: GuidanceMark, within screen: CGRect) -> GuidanceMark {
        var bubble = mark.bubble
        bubble.origin.y = clamp(bubble.minY, low: screen.minY, high: screen.maxY - bubble.height)
        return GuidanceMark(point: mark.point, square: mark.square, cursor: mark.cursor, bubble: bubble, side: mark.side)
    }

    /// Under the cursor (below the square) or over it (above the square), slid sideways to fit the screen.
    private static func stackedOnCursor(
        _ corner: CursorCorner, square: CGRect, point: CGPoint, size: CGSize, within screen: CGRect
    ) -> GuidanceMark {
        let cursor = CursorPlacement(frame: CursorGeometry.window(at: corner, of: square), corner: corner)
        let y = corner.mirrorsVertically ? cursor.frame.minY - bubbleGap - size.height : cursor.frame.maxY + bubbleGap
        let preferredX = corner.mirrorsHorizontally ? cursor.frame.maxX - size.width : cursor.frame.minX
        let x = clamp(preferredX, low: screen.minX, high: screen.maxX - size.width)
        return GuidanceMark(
            point: point, square: square, cursor: cursor, bubble: CGRect(origin: CGPoint(x: x, y: y), size: size),
            side: corner.mirrorsVertically ? .above : .below
        )
    }

    private static func score(_ mark: GuidanceMark, on screen: CGRect) -> CGFloat {
        let shown = mark.bubble.intersection(screen)
        let area = shown.isNull ? 0 : shown.width * shown.height
        return (screen.contains(mark.cursor.frame) ? 1_000_000_000 : 0) + area
    }

    /// The screen holding the point, else the nearest one.
    static func screen(for point: CGPoint, in screens: [CGRect]) -> CGRect? {
        screenIndex(for: point, in: screens).map { screens[$0] }
    }

    static func screenIndex(for point: CGPoint, in screens: [CGRect]) -> Int? {
        if let holding = screens.firstIndex(where: { $0.contains(point) }) { return holding }
        return screens.indices.min { distance(point, screens[$0]) < distance(point, screens[$1]) }
    }

    private static func distance(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }

    private static func clamp(_ value: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
        high < low ? low : min(max(value, low), high)
    }
}

/// The note as the bubble shows it.
public enum GuidanceText {
    /// Kit's note is at most 200 characters; the bubble shows 80 at most, in two lines at most.
    public static let maxNoteLength = 80

    /// One line, cleaned, at most `maxNoteLength` characters (the last one «…» when cut); nil when nothing
    /// visible is left.
    public static func note(_ raw: String) -> String? {
        let shown = flatten(raw, maxLength: maxNoteLength)
        return shown.isEmpty || shown == "…" ? nil : shown
    }

    /// One line, cleaned and trimmed, at most `maxLength` characters (the last one «…» when cut).
    public static func flatten(_ raw: String, maxLength: Int) -> String {
        let flat = raw.map { $0.isNewline ? " " : String($0) }.joined()
        // `clean` adds «…» past its limit: whole within `maxLength`, else cut one short so «…» still fits.
        let whole = DisplayText.clean(flat, maxLength: maxLength)
        let cut = whole.count > maxLength ? DisplayText.clean(flat, maxLength: maxLength - 1) : whole
        let shown = cut.trimmingCharacters(in: .whitespaces)
        guard shown.hasSuffix("…") else { return shown }
        return String(shown.dropLast()).trimmingCharacters(in: .whitespaces) + "…"
    }
}
