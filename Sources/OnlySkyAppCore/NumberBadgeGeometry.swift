// OnlySkyAppCore — where the number of each control goes («mostra i numeri»), in top-left global screen points as Kit gives them: in a wide
// control past its text, else beside the control when there is room, else where it hides least. Never over another number if there is any other place, and always on the display its
// control is on.
import CoreGraphics
import OnlySkyKit

public struct NumberBadge: Equatable, Sendable {
    public let number: Int
    public let frame: CGRect
}

/// The numbers of one display: one window, no bigger than they need.
public struct NumberBoard: Equatable, Sendable {
    public let frame: CGRect
    public let badges: [NumberBadge]
}

public enum NumberBadgeGeometry {
    /// Between a number and its control.
    static let gap: CGFloat = 1
    /// Room around the outermost numbers for their shade.
    static let edge: CGFloat = 3
    /// From here a row or a field is likely to have room of its own past its text; from `veryWide` its end is too far from the text.
    static let wide: CGFloat = 120
    static let veryWide: CGFloat = 320
    /// A character of a control's text, rather more than less, and what comes before the text.
    static let character: CGFloat = 8
    static let lead: CGFloat = 30

    public static func boards(_ shown: ShownNumbers, badgeSize: (Int) -> CGSize, screens: [CGRect]) -> [NumberBoard] {
        var placed: [NumberBadge] = []
        var boards: [[NumberBadge]] = screens.map { _ in [] }
        for control in shown.controls {
            let frame = control.frame
            guard let screen = screens.firstIndex(where: { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else { continue }
            let area = screens[screen]
            let others = shown.controls.filter { $0.number != control.number && !$0.frame.contains(frame) }.map(\.frame)
            let best = places(of: badgeSize(control.number), for: control).enumerated().filter { area.contains($0.element) }.map { index, place in
                (place, cost(place, control, others: others, texts: shown.texts, placed: placed) + CGFloat(index) * 0.01)
            }.min { $0.1 < $1.1 }
            guard let best else { continue }
            let badge = NumberBadge(number: control.number, frame: best.0)
            placed.append(badge)
            boards[screen].append(badge)
        }
        return boards.compactMap { badges in
            guard let first = badges.first else { return nil }
            return NumberBoard(frame: badges.reduce(first.frame) { $0.union($1.frame) }.insetBy(dx: -edge, dy: -edge).integral, badges: badges)
        }
    }

    /// Those one would look at first come first. A tall control is numbered at its top, where its first line is.
    private static func places(of size: CGSize, for control: ShownNumbers.Control) -> [CGRect] {
        let frame = control.frame
        let (w, h) = (size.width, size.height)
        let middle = frame.height > h * 3 ? frame.minY + gap : frame.midY - h / 2
        let isSmall = frame.width < w * 2
        let (left, right) = isSmall ? (frame.midX - w / 2, frame.midX - w / 2) : (frame.minX, frame.maxX - w)
        let end = frame.maxX - w - gap * 3
        let inside = CGPoint(x: frame.width >= veryWide && control.textLength > 0 ? min(end, textFrame(of: control).maxX + gap) : end, y: middle)
        let beside = [
            CGPoint(x: frame.minX - w - gap, y: middle), CGPoint(x: frame.maxX + gap, y: middle),
            CGPoint(x: left, y: frame.minY - h - gap), CGPoint(x: left, y: frame.maxY + gap),
            CGPoint(x: right, y: frame.minY - h - gap), CGPoint(x: right, y: frame.maxY + gap),
        ]
        // Across a corner, then inside it.
        let corners = [
            CGPoint(x: frame.minX - w / 2, y: frame.minY - h / 2), CGPoint(x: frame.maxX - w / 2, y: frame.minY - h / 2),
            CGPoint(x: frame.minX + gap, y: frame.minY + gap), CGPoint(x: frame.maxX - w - gap, y: frame.maxY - h - gap),
        ]
        return ((frame.width >= wide ? [inside] + beside : beside + [inside]) + corners).map { CGRect(x: $0.x.rounded(), y: $0.y.rounded(), width: w, height: h) }
    }

    /// Where its text may be, whether it begins at the left or is in the middle.
    private static func textFrame(of control: ShownNumbers.Control) -> CGRect {
        guard control.textLength > 0 else { return .null }
        let (frame, width) = (control.frame, CGFloat(control.textLength) * character)
        return CGRect(x: frame.minX, y: frame.minY, width: min(frame.width, max(lead + width, (frame.width + width) / 2)), height: frame.height)
    }

    /// How much it hides, as shares of its own size: another number most of all, then its control's text, other text, another control.
    private static func cost(_ place: CGRect, _ control: ShownNumbers.Control, others: [CGRect], texts: [CGRect], placed: [NumberBadge]) -> CGFloat {
        func share(_ frame: CGRect) -> CGFloat {
            let common = place.intersection(frame)
            return common.isNull ? 0 : common.width * common.height / (place.width * place.height)
        }
        // An icon is in the middle of its control.
        var cost = control.textLength > 0 ? share(textFrame(of: control)) * 4 : share(control.frame) * (control.frame.width < wide ? 0.5 : 0)
        for badge in placed { cost += share(badge.frame) * 12 }
        for text in texts { cost += share(text) * 3 }
        for other in others { cost += share(other) * 2 }
        return cost
    }
}
