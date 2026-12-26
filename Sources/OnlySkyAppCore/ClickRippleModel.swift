// OnlySkyAppCore — Azione: the click, shown where it was performed. The real system pointer goes to every target
// by itself there (Platform), so no drawn cursor travels beside it: only a ripple around the point once the click
// went through (one ring per click, a menu mark for a right click; for a drag, at the drop), and nothing after.
// Moves, keys, typing and scrolling draw nothing. Guida and dry-run keep the drawn cursor (`CursorModel`).
//
// The point is never guessed: the action's own coordinates, or, for an element, the point Kit clears for it
// between its `willPerform` and its outcome (`clear(boxes:)`: the centre of the element's visible part, where the
// click lands). Neither known: nothing is drawn.
//
// Never on a point being hit-tested, or the click would hit OnlySky's window and fail as `.staleTarget`: a ripple is
// drawn only by the outcome of the very action under way, so never between a `willPerform` and that action's
// outcome; one still playing goes when the next action's target, or a point Kit is about to clear, is near it.
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit

public struct ClickRippleDisplay: Equatable, Sendable {
    /// The window's side: the ripple's largest ring and the right click's mark fit in it.
    public static let side: CGFloat = 64
    public static let rippleDuration: TimeInterval = 0.45
    /// Each extra click's ring starts this much later.
    public static let extraClickDuration: TimeInterval = 0.12

    public static func duration(clicks: Int) -> TimeInterval {
        rippleDuration + extraClickDuration * Double(max(0, min(3, clicks) - 1))
    }

    /// Where the click landed (top-left screen points).
    public var point: CGPoint
    /// 1–3.
    public var clicks: Int
    public var button: MouseButton
    /// One more for each ripple: two clicks on one spot are two ripples.
    public var number: Int

    public init(point: CGPoint, clicks: Int, button: MouseButton, number: Int) {
        self.point = point
        self.clicks = clicks
        self.button = button
        self.number = number
    }

    /// The window (top-left screen points), centred on the point.
    public var frame: CGRect {
        CGRect(x: point.x - Self.side / 2, y: point.y - Self.side / 2, width: Self.side, height: Self.side)
    }
}

@MainActor
public final class ClickRippleModel: ObservableObject, HitTestClearing {
    @Published public private(set) var display: ClickRippleDisplay?

    /// The running session's mode: ripples only in Azione.
    public var mode: ExecutionMode = .dryRun {
        didSet { if mode != .act { reset() } }
    }

    private let scheduler: Scheduling
    /// The action under way, and the last point Kit cleared for it.
    private var inFlight: (action: Action, point: CGPoint?)?
    private var number = 0
    private var endWork: ScheduledWork?

    public init(scheduler: Scheduling) {
        self.scheduler = scheduler
    }

    public func apply(_ event: SessionEvent) {
        guard mode == .act else { return }
        switch event {
        case .willPerform(let action, let frame):
            inFlight = (action, nil)
            hide(near: CursorGeometry.keepOut(for: action, frame: frame))
        case .performed(let action, let outcome):
            // Another action's end (a `wait`, a late one) says nothing about the one under way.
            guard let current = inFlight, current.action == action else { return }
            inFlight = nil
            if outcome == .ok { show(action, cleared: current.point) }
        case .denied, .finished, .state(.idle):
            inFlight = nil
        default:
            break
        }
    }

    /// Kit is about to hit-test these squares: a ripple touching one is out when this returns.
    public func clear(boxes: [CGRect]) {
        if inFlight != nil, let box = boxes.last { inFlight?.point = CGPoint(x: box.midX, y: box.midY) }
        hide(near: boxes)
    }

    /// Another session's events start now: nothing of the old one is shown.
    public func reset() {
        inFlight = nil
        hide()
    }

    private func show(_ action: Action, cleared: CGPoint?) {
        guard let click = Self.click(of: action), let point = Self.point(of: action) ?? cleared else { return }
        hide()
        number += 1
        display = ClickRippleDisplay(point: point, clicks: click.count, button: click.button, number: number)
        endWork = scheduler.schedule(after: ClickRippleDisplay.duration(clicks: click.count)) { [weak self] in self?.hide() }
    }

    private func hide(near boxes: [CGRect]) {
        guard let frame = display?.frame, boxes.contains(where: { $0.intersects(frame) }) else { return }
        hide()
    }

    private func hide() {
        endWork?.cancel()
        endWork = nil
        if display != nil { display = nil }
    }

    /// The clicks and the button; nil for an action that does not click.
    static func click(of action: Action) -> (count: Int, button: MouseButton)? {
        switch action {
        case .press, .clickElement, .clickPoint, .drag:
            return (1, .left)
        case .pointerClick(_, _, let button, let count, _):
            return (min(3, max(1, count)), button)
        // Of a stroke, what it drew is there to see.
        case .stroke(let points, _, _, _):
            return points.count == 1 ? (1, .left) : nil
        case .movePointer, .type, .key, .holdKey, .scroll, .open, .wait, .say, .ask, .escalate, .done:
            return nil
        }
    }

    /// The point the action itself names (a drag: its drop); nil for an element.
    private static func point(of action: Action) -> CGPoint? {
        switch action {
        case .clickPoint(let x, let y), .pointerClick(let x, let y, _, _, _): return CGPoint(x: x, y: y)
        case .drag: return CursorGeometry.dragEnds(of: action)?.to
        case .stroke(let points, _, _, _): return points.last.map { CGPoint(x: $0.x, y: $0.y) }
        default: return nil
        }
    }
}
