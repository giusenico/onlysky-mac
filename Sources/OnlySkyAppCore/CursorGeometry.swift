// OnlySkyAppCore — where OnlySky's own cursor may be. The platform hit-tests a point before every click (the
// centre of the element's *visible* part, or the point itself) and refuses a click that lands on an OnlySky
// window, so the cursor's window must never cover it. Since the app cannot know the visible part, the
// keep-out box is the whole target frame grown by 2 pt (for a bare point, a 44 pt square centred on it); a
// drag will give two points, so everything takes a list of boxes.
//
// At rest the window sits just beyond a corner of the box (bottom-right first, the tip a few points from the
// corner); at a screen edge, or when another corner can be reached along a clear path and bottom-right
// cannot, another corner, with the arrow mirrored to point at the box. It glides only along a straight line
// on which no frame of the window touches any box (start and end included); otherwise it moves there at once. All in top-left screen points (the contract's frames).
import CoreGraphics
import Foundation
import OnlySkyContract

/// The corner of the keep-out box the cursor's tip points at ("bottom" = larger y, top-left coordinates).
public enum CursorCorner: CaseIterable, Equatable, Sendable {
    case bottomRight, bottomLeft, topRight, topLeft

    /// The arrow is drawn pointing up-left; mirrored horizontally when the box is to its right…
    public var mirrorsHorizontally: Bool { self == .bottomLeft || self == .topLeft }
    /// …and vertically when the box is below it.
    public var mirrorsVertically: Bool { self == .topRight || self == .topLeft }
}

public struct CursorPlacement: Equatable, Sendable {
    /// The cursor's window (top-left screen points).
    public let frame: CGRect
    public let corner: CursorCorner

    public init(frame: CGRect, corner: CursorCorner) {
        self.frame = frame
        self.corner = corner
    }
}

public enum CursorGeometry {
    /// The cursor's window: the arrow (a little larger than the system's), its shadow and its ripple.
    public static let windowSize = CGSize(width: 28, height: 34)
    /// Between the keep-out box and the window.
    public static let gap: CGFloat = 2
    /// The target frame is grown by this much.
    public static let targetMargin: CGFloat = 2
    /// A bare point (a click by coordinates) is kept out as a square this wide, centred on it.
    public static let unknownPointSide: CGFloat = 44
    /// Where the arrow's tip is drawn, from the window's corner next to the box.
    public static let tipInset: CGFloat = 1.5
    /// A path counts as crossing a box it passes within this distance of (rounding to pixels).
    static let pathTolerance: CGFloat = 0.5
    public static let minGlide: TimeInterval = 0.18
    public static let maxGlide: TimeInterval = 0.45
    /// Glide time per point travelled, between the two bounds.
    static let glidePerPoint: TimeInterval = 0.0004

    // MARK: Keep-out

    /// The boxes the cursor must keep clear of while this action is hit-tested: the target frame grown by
    /// 2 pt; for a click, a pointer click or a pointer move by coordinates, the 44 pt square on the point
    /// (with Kit's frame if larger); for a drag or a stroke, both ends' squares (after Kit's frame, if any), the
    /// drop last. Empty for actions not aimed at a point (keys, typing into the focus, scroll, open, wait).
    public static func keepOut(for action: Action, frame: CGRect?) -> [CGRect] {
        let usable = frame.flatMap { OverlayGeometry.isUsable($0) ? $0 : nil }
        let grown = usable.map { $0.insetBy(dx: -targetMargin, dy: -targetMargin) }
        switch action {
        case .clickPoint(let x, let y), .pointerClick(let x, let y, _, _, _), .movePointer(let x, let y):
            let square = pointBox(CGPoint(x: x, y: y))
            return [usable.map { $0.union(square) } ?? square]
        case .drag, .stroke:
            if let ends = dragEnds(of: action) { return (grown.map { [$0] } ?? []) + [pointBox(ends.from), pointBox(ends.to)] }
            guard case .stroke(let points, _, _, _) = action, let point = points.first else { return [] }
            let square = pointBox(CGPoint(x: point.x, y: point.y))
            return [usable.map { $0.union(square) } ?? square]
        case .press, .clickElement, .type, .key, .holdKey, .scroll, .open, .wait, .say, .ask, .escalate, .done:
            return grown.map { [$0] } ?? []
        }
    }

    /// A drag's two ends, or a stroke's that goes somewhere; nil for any other action.
    public static func dragEnds(of action: Action) -> (from: CGPoint, to: CGPoint)? {
        guard let points = way(of: action)?.points, let first = points.first, let last = points.last else { return nil }
        return (first, last)
    }

    /// The points a drag or a stroke goes through, and about how long the platform takes; nil for any other action.
    public static func way(of action: Action) -> (points: [CGPoint], duration: TimeInterval)? {
        switch action {
        case .drag(let fromX, let fromY, let toX, let toY, _):
            let (from, to) = (CGPoint(x: fromX, y: fromY), CGPoint(x: toX, y: toY))
            return ([from, to], dragDuration(from: from, to: to))
        case .stroke(let points, let holdMs, _, _) where points.count > 1:
            let way = points.map { CGPoint(x: $0.x, y: $0.y) }
            // A step of 8 ms every 10 pt, 300 at most.
            let steps = min(300, zip(way, way.dropFirst()).reduce(0) { $0 + Double(hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y)) } / 10)
            return (way, (Double(max(60, holdMs)) + steps * 8 + 80) / 1000)
        default:
            return nil
        }
    }

    /// About as long as the platform's drag takes from button down to release: 60 ms held, one 15 ms step
    /// every 25 pt (10 to 30 of them), 80 ms over the drop.
    public static func dragDuration(from: CGPoint, to: CGPoint) -> TimeInterval {
        let distance = Double(hypot(to.x - from.x, to.y - from.y))
        let steps = min(max(Int(distance / 25), 10), 30)
        return Double(60 + steps * 15 + 80) / 1000
    }

    /// One 44 pt square per point (a drag's start and end).
    public static func keepOut(points: [CGPoint]) -> [CGRect] {
        points.map(pointBox)
    }

    private static func pointBox(_ point: CGPoint) -> CGRect {
        CGRect(x: point.x - unknownPointSide / 2, y: point.y - unknownPointSide / 2, width: unknownPointSide, height: unknownPointSide)
    }

    // MARK: Rest

    /// Where the cursor rests for `keepOut` (by its last box, the action's own target): among the corners
    /// whose window touches no box — those lying whole on one of `screens` if any — the first, bottom-right
    /// first, that can be reached from `from` along a clear straight path; if none can, the first. Nil when
    /// there is no box, or every corner touches one.
    public static func resting(keepOut: [CGRect], screens: [CGRect], from: CGRect? = nil) -> CursorPlacement? {
        guard let anchor = keepOut.last else { return nil }
        return resting(anchor: anchor, keepOut: keepOut, screens: screens, from: from)
    }

    /// The same, by a chosen box (a drag's start), still clear of every box.
    public static func resting(anchor: CGRect, keepOut: [CGRect], screens: [CGRect], from: CGRect? = nil) -> CursorPlacement? {
        let candidates = CursorCorner.allCases.map { CursorPlacement(frame: window(at: $0, of: anchor), corner: $0) }
        let clear = candidates.filter { candidate in keepOut.allSatisfy { !candidate.frame.intersects($0) } }
        let onScreen = clear.filter { candidate in screens.contains { $0.contains(candidate.frame) } }
        let usable = onScreen.isEmpty ? clear : onScreen
        guard let from else { return usable.first }
        return usable.first { pathIsClear(from: from, to: $0.frame, keepOut: keepOut) } ?? usable.first
    }

    /// The cursor's window diagonally beyond `box`'s `corner`, `gap` away.
    public static func window(at corner: CursorCorner, of box: CGRect) -> CGRect {
        let size = windowSize
        let x = corner.mirrorsHorizontally ? box.minX - gap - size.width : box.maxX + gap
        let y = corner.mirrorsVertically ? box.minY - gap - size.height : box.maxY + gap
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    /// The arrow's tip (top-left screen points).
    public static func tip(of placement: CursorPlacement) -> CGPoint {
        let frame = placement.frame
        return CGPoint(
            x: placement.corner.mirrorsHorizontally ? frame.maxX - tipInset : frame.minX + tipInset,
            y: placement.corner.mirrorsVertically ? frame.maxY - tipInset : frame.minY + tipInset
        )
    }

    // MARK: Glide

    /// Whether the window (same size at both ends) can move in a straight line from `from` to `to` without any
    /// of its frames touching any box, the two ends included. Exact: the window at origin `o` meets a box
    /// when `o` is inside the box grown by the window's size, so the segment of origins is clipped against
    /// that region (with half a point of tolerance).
    public static func pathIsClear(from: CGRect, to: CGRect, keepOut: [CGRect]) -> Bool {
        guard from.size == to.size else { return false }
        let start = from.origin
        let delta = CGPoint(x: to.minX - from.minX, y: to.minY - from.minY)
        return keepOut.allSatisfy { box in
            let region = CGRect(
                x: box.minX - from.width - pathTolerance, y: box.minY - from.height - pathTolerance,
                width: box.width + from.width + 2 * pathTolerance, height: box.height + from.height + 2 * pathTolerance
            )
            return !segment(from: start, delta: delta, meets: region)
        }
    }

    /// Whether `start + t·delta`, t in [0, 1], enters the open `region`.
    private static func segment(from start: CGPoint, delta: CGPoint, meets region: CGRect) -> Bool {
        var low = 0.0
        var high = 1.0
        for (origin, step, minimum, maximum) in [
            (Double(start.x), Double(delta.x), Double(region.minX), Double(region.maxX)),
            (Double(start.y), Double(delta.y), Double(region.minY), Double(region.maxY)),
        ] {
            if step == 0 {
                guard origin > minimum, origin < maximum else { return false }
            } else {
                let a = (minimum - origin) / step
                let b = (maximum - origin) / step
                low = max(low, min(a, b))
                high = min(high, max(a, b))
            }
        }
        return low < high
    }

    /// The window at `progress` (0…1, already eased) along the straight path.
    public static func frame(from: CGRect, to: CGRect, progress: Double) -> CGRect {
        if progress <= 0 { return from }
        if progress >= 1 { return to }
        let t = CGFloat(progress)
        return CGRect(x: from.minX + (to.minX - from.minX) * t, y: from.minY + (to.minY - from.minY) * t, width: from.width, height: from.height)
    }

    /// Ease in and out (smoothstep): the speed changes, the path does not.
    public static func eased(_ t: Double) -> Double {
        let clamped = min(1, max(0, t))
        return clamped * clamped * (3 - 2 * clamped)
    }

    public static func glideDuration(from: CGRect, to: CGRect) -> TimeInterval {
        let distance = Double(hypot(to.minX - from.minX, to.minY - from.minY))
        return min(maxGlide, max(minGlide, minGlide + distance * glidePerPoint))
    }
}
