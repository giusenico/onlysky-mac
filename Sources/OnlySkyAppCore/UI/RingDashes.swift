// OnlySkyAppCore — the dashes of the ring «in attesa di conferma»: amber, round-ended, evenly spread along a strip with a
// dash at each end, so the four corners look alike whatever the target's size; a thin dark edge keeps them
// visible on a white page.
import AppKit

extension RingDisplay {
    /// The dashed ring's colour, also the panel's location icon.
    public static let amber = NSColor(srgbRed: 1.0, green: 0.75, blue: 0.0, alpha: 1)
}

public enum RingDashes {
    static let dash: CGFloat = 10
    static let space: CGFloat = 6
    static let edge = NSColor(srgbRed: 0.45, green: 0.27, blue: 0, alpha: 0.85)

    /// Where each dash starts along `length`, and how long it is.
    static func dashes(along length: CGFloat) -> (starts: [CGFloat], dash: CGFloat) {
        guard length > dash * 2 else { return ([0], max(0, length)) }
        let spaces = max(1, ((length - dash) / (dash + space)).rounded())
        let period = (length - dash) / spaces
        return ((0...Int(spaces)).map { CGFloat($0) * period }, dash)
    }

    /// Draws the dashes of one strip in the current context.
    public static func draw(in bounds: NSRect) {
        let horizontal = bounds.width >= bounds.height
        let (starts, dash) = dashes(along: horizontal ? bounds.width : bounds.height)
        for start in starts {
            let rect = horizontal
                ? NSRect(x: bounds.minX + start, y: bounds.minY, width: dash, height: bounds.height)
                : NSRect(x: bounds.minX, y: bounds.minY + start, width: bounds.width, height: dash)
            let piece = rect.insetBy(dx: 0.375, dy: 0.375)
            let radius = min(piece.width, piece.height) / 2
            let path = NSBezierPath(roundedRect: piece, xRadius: radius, yRadius: radius)
            RingDisplay.amber.setFill()
            path.fill()
            edge.setStroke()
            path.lineWidth = 0.75
            path.stroke()
        }
    }
}
