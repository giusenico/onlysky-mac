// OnlySkyKit — OnlySky's own windows (the on-screen cursor, the bar) must not sit under a point the platform
// hit-tests: a hit on OnlySky's own window makes Platform refuse the action. Before every live hit-test Kit
// asks the app to clear those points (`SessionDependencies.overlays`), waiting at most
// `SessionTiming.overlayClearTimeoutMs`; with no answer it goes on and Platform still fails closed.
import CoreGraphics
import Foundation

/// The app's overlays (cursor, bar), moved or hidden away from points about to be hit-tested.
public protocol OverlayClearing: Sendable {
    /// Moves or hides OnlySky's own windows away from `points` (global screen points) and returns once they
    /// are clear. Kit waits at most `SessionTiming.overlayClearTimeoutMs` for it.
    func clear(points: [CGPoint]) async
}
