// OnlySkyAppCore — the bar's window going from one size to another: the pill opening to a slab, a slab growing with a
// reply, closing again. The window is always exactly the bar, at every step (`BarWindowController` sets the frames one by
// one, so nothing is ever anywhere the code does not know), and every step stays inside the two ends.
//
// It never glides when something must be kept clear (a click's target, a confirmation's frame, Guida's mark), to
// another place, with Reduce Motion, or around a reply beside a task: then the window is simply there.
import CoreGraphics
import Foundation

public struct BarGlide: Equatable, Sendable {
    public let from: CGRect
    public let to: CGRect

    public init(from: CGRect, to: CGRect) {
        self.from = from
        self.to = to
    }

    /// Whether the window may take its time from what it shows to `next`, staying in the same place on screen.
    public static func isAllowed(from shown: BarContent?, to next: BarDisplay, reduceMotion: Bool) -> Bool {
        guard let shown, !reduceMotion else { return false }
        return next.keepOut.isEmpty && next.avoid.isEmpty && shown.asides.isEmpty && next.content.asides.isEmpty
    }

    public func isDone(at elapsed: TimeInterval) -> Bool { elapsed >= SkyMotion.glide }

    /// The window at `elapsed` seconds, to half a point.
    public func frame(at elapsed: TimeInterval) -> CGRect {
        guard !isDone(at: elapsed) else { return to }
        let done = Self.ease(elapsed / SkyMotion.glide)
        func step(_ a: CGFloat, _ b: CGFloat) -> CGFloat { ((a + (b - a) * done) * 2).rounded() / 2 }
        // The edges, not the size: each stays between where it was and where it goes.
        let left = step(from.minX, to.minX), right = step(from.maxX, to.maxX)
        let bottom = step(from.minY, to.minY), top = step(from.maxY, to.maxY)
        return CGRect(x: left, y: bottom, width: max(1, right - left), height: max(1, top - bottom))
    }

    /// Leaves at once and settles softly, with no overshoot (a critically damped spring), 0…1.
    static func ease(_ progress: Double) -> Double {
        func spring(_ t: Double) -> Double { 1 - (1 + 7 * t) * exp(-7 * t) }
        return min(1, max(0, spring(min(1, max(0, progress))) / spring(1)))
    }
}
