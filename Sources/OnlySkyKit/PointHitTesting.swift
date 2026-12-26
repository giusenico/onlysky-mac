// OnlySkyKit — what a coordinate click needs beyond `UIActing`: the live control under the
// point, and a click that runs only while that same control is still there. Pointer gestures add the drag's
// drop point and the points an action will hit-test (for clearing the app's overlays first). `SystemActor`
// offers all of them; the frozen `UIActing` protocol stays as it is.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyPlatform

protocol PointHitTesting: Sendable {
    /// The control under `point` (global screen points) by live hit-test, as a table row would show it, with
    /// `id` 0; nil when nothing identifiable is there, or outside the frontmost app, in OnlySky's own windows
    /// or in an excluded app.
    func liveElement(at point: CGPoint) async -> UIElement?
    /// `perform`, except `click x y`: it runs only if the live element at the point still matches
    /// `expectedAtPoint` (role, label, frame within 40 pt, secure flag), or with nil, only while the point is
    /// still nothing identifiable or a plain unlabeled container. Otherwise `.staleTarget`, nothing clicked.
    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?) async -> ActionOutcome
    /// The point actions checked against what the gate judged by live hit-test: `click x y` and
    /// `pointerClick` against `expectedAtPoint`; a drag's dragged item against `expectedAtPoint` and its drop
    /// target against `expectedAtDrop` (nil: nothing identifiable there).
    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, expectedAtDrop: UIElement?) async -> ActionOutcome
    /// Whose window a drag or a stroke would end on at `point`: the app in front (`liveElement` reads it), another one, or none it may touch.
    func dropPlace(at point: CGPoint) async -> DropPlace
    /// A drag or a stroke that ends on `drop`, in another app: its window and what was judged there must still be there when the button
    /// goes down and when it is released (`anywhereInWindow`: then the window is enough, the owner approved the drop there).
    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, drop: DropSpot, anywhereInWindow: Bool) async -> ActionOutcome
    /// The screen points `perform` will hit-test for `action` (both ends of a drag, the centre of element N),
    /// read without performing anything; empty when it hit-tests nothing.
    func hitTestPoints(for action: Action, snapshot: UISnapshot?) async -> [CGPoint]
    /// Why the last action was answered `.staleTarget`: fixed words and roles, for the journal. Nil: not known, or it was not.
    func lastRefusal() async -> String?
    /// The last action failed, and surely did nothing: another way may be tried.
    func lastFailureDidNothing() async -> Bool
}

extension SystemActor: PointHitTesting {}
