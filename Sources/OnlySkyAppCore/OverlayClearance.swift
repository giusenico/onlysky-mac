// OnlySkyAppCore — before it hit-tests a point (a click, the check before a click by coordinates, a drag's
// two ends), Kit asks the app to clear it (`OverlayClearing.clear(points:)`). On the main actor, in one go,
// every OnlySky overlay within the keep-out margin of a point — the 44 pt square `CursorGeometry` uses for a
// bare point — is ordered out before `clear` returns: first each model hides or steps aside (its window
// controller follows synchronously, in the same main-actor turn, with no animation), then each window
// controller orders out any of its windows still on a square. Nothing waits for an animation. Overlays
// elsewhere stay. The geometry rules (the cursor never rests or glides over its own target, the bar steps
// aside from the target frame) remain as a second line of defence.
import CoreGraphics
import Foundation
import OnlySkyKit

/// Something OnlySky draws over other apps that can get out of the way of a hit-test.
@MainActor
public protocol HitTestClearing: AnyObject {
    /// Orders out, synchronously and without animation, whatever of it touches any of `boxes` (top-left
    /// screen points); returns only once that is done.
    func clear(boxes: [CGRect])
}

@MainActor
public final class OverlayClearance {
    private var members: [any HitTestClearing] = []

    public init() {}

    /// Members are asked in the order added: models first, then their window controllers.
    public func add(_ member: any HitTestClearing) {
        members.append(member)
    }

    /// Every overlay on one of the points' squares is out when this returns.
    public func clear(points: [CGPoint]) {
        let boxes = Self.boxes(for: points)
        guard !boxes.isEmpty else { return }
        for member in members { member.clear(boxes: boxes) }
    }

    /// The 44 pt square of each usable point.
    public static func boxes(for points: [CGPoint]) -> [CGRect] {
        CursorGeometry.keepOut(points: points.filter { $0.x.isFinite && $0.y.isFinite })
    }

    /// A window (top-left screen points) that touches any of `boxes` must go.
    public static func mustOrderOut(windowFrame: CGRect, boxes: [CGRect]) -> Bool {
        OverlayGeometry.isUsable(windowFrame) && boxes.contains { $0.intersects(windowFrame) }
    }
}

/// Kit's side (`SessionDependencies.overlays`): hops to the main actor, clears, and returns once every
/// overlay on the points is out.
public struct SessionOverlayClearing: OverlayClearing {
    private let clearance: OverlayClearance

    public init(clearance: OverlayClearance) {
        self.clearance = clearance
    }

    public func clear(points: [CGPoint]) async {
        await clearance.clear(points: points)
    }
}
