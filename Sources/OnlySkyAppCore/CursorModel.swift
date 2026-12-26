// OnlySkyAppCore — OnlySky's own drawn cursor, for dry-run and Guida: it shows where OnlySky would act. On
// `willPerform(_, frame:)` it glides to the action's target and rests just beyond it (`CursorGeometry`); a drag
// goes to its start and then travels to its drop over about the drag's time, a stroke along its points. It rests while the turn goes on and
// fades out shortly after the turn ends. Reduce Motion: no glide, it appears at the target (a drag's drop).
//
// In Azione it does not follow the actions: the real system pointer goes to every target by itself, and a click
// shows as a ripple where it was performed (`ClickRippleModel`).
//
// Purely visual. Kit clears the points it is about to hit-test (`clear(boxes:)`, through `OverlayClearance`): the
// cursor goes at once if it is near one, remembering its spot. As a second line of defence, every frame it
// publishes keeps clear of the current action's keep-out boxes from the moment `willPerform` is applied: glides
// run in steps this model publishes itself (so the host always knows where the window is), only along a path
// `CursorGeometry.pathIsClear` allows, else the cursor moves there at once. Removed at once on a denial, a
// failure, a stale target, (Azione) a skipped action, and when a confirmation's frame lies under it.
//
// Guida (`GuidanceModel`): `showMark` glides it beside the point the owner has to click and it stays there —
// the end of the turn does not fade it — until `clearMark` (faded when the guided run ends, at once on Esc)
// or an action's own `willPerform` moves it (Azione: takes it away).
import CoreGraphics
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit

public struct CursorDisplay: Equatable, Sendable {
    /// The window (top-left screen points).
    public var frame: CGRect
    public var corner: CursorCorner
    /// Bumped each time the cursor appears or jumps instead of gliding: the window fades in (unless Reduce
    /// Motion is on).
    public var appearance: Int
    /// The frame is a step of a glide.
    public var isGliding: Bool
    /// The turn ended: the window fades out where it is, then the model publishes nil.
    public var isFadingOut: Bool

    public init(frame: CGRect, corner: CursorCorner, appearance: Int, isGliding: Bool = false, isFadingOut: Bool = false) {
        self.frame = frame
        self.corner = corner
        self.appearance = appearance
        self.isGliding = isGliding
        self.isFadingOut = isFadingOut
    }
}

@MainActor
public final class CursorModel: ObservableObject, HitTestClearing {
    public static let stepInterval: TimeInterval = 1.0 / 60
    public static let fadeDuration: TimeInterval = 0.25

    /// How long it rests after the turn ends before fading: in dry-run Kit ends the turn right after the last
    /// `willPerform`.
    public static let restAfterTurn: TimeInterval = 1.2

    @Published public private(set) var display: CursorDisplay?

    public var mode: ExecutionMode = .dryRun
    /// Set by the host from the system setting.
    public var reduceMotion = false
    /// The screens (top-left screen points), to keep the cursor whole on one.
    public var screens: [CGRect] = []

    private let scheduler: Scheduling
    /// Where it rests (also while cleared out of the way), so the next action can glide from there.
    private var spot: CursorPlacement?
    /// Guida's mark is up: the cursor stays where it points (no fade when the turn ends).
    public private(set) var markActive = false
    private var appearances = 0
    private var glideWork: ScheduledWork?
    private var fadeWork: ScheduledWork?

    public init(scheduler: Scheduling) {
        self.scheduler = scheduler
    }

    public func apply(_ event: SessionEvent) {
        switch event {
        case .willPerform(.wait, _) where markActive:
            break // The mark is still what the owner looks at.
        case .willPerform(let action, let frame):
            let markWasUp = markActive
            markActive = false
            if mode == .dryRun {
                move(for: action, frame: frame)
            } else if markWasUp {
                remove(forget: true)
            }
        case .performed(_, .ok):
            break
        case .performed, .denied, .failed:
            remove(forget: true)
        case .skipped:
            if mode == .act { remove(forget: true) }
        case .finished, .state(.idle):
            scheduleFade()
        case .state, .partial, .heard, .routed, .spoke, .replyPartial, .voice, .continuousListening, .ignoredSpeech,
             .escapePressed, .instructionQueued, .actionTarget, .guidancePoint, .guidanceCleared, .guidanceWaiting, .aside, .voiceState, .voiceNotice,
             .taskPaused, .bar, .readOn, .pace, .board, .boardHearing, .boardCopyAsked, .dictation, .drawings, .numbers, .help, .killSwitch:
            break
        }
    }

    /// Kit is about to hit-test these squares: out at once if the cursor touches one (its spot remembered,
    /// so the next action glides on from there).
    public func clear(boxes: [CGRect]) {
        guard let current = display, boxes.contains(where: { $0.intersects(current.frame) }) else { return }
        remove(forget: false)
    }

    /// The approval panel appeared for an action at `frame`: out of the way if the cursor is on it.
    public func confirmationShown(frame: CGRect?) {
        guard let frame, OverlayGeometry.isUsable(frame), let current = display else { return }
        let box = frame.insetBy(dx: -CursorGeometry.targetMargin, dy: -CursorGeometry.targetMargin)
        if current.frame.intersects(box) { remove(forget: false) }
    }

    /// The session was rebuilt: no outcome will arrive.
    public func reset() {
        markActive = false
        remove(forget: true)
    }

    /// Guida: glide to `placement` (beside the point; Reduce Motion: appear there) and stay. The glide keeps
    /// clear of `keepOut` (the point's square), else the cursor moves there at once.
    public func showMark(_ placement: CursorPlacement, keepOut: [CGRect]) {
        cancelFade()
        cancelGlide()
        markActive = true
        let start = display?.frame ?? spot?.frame
        spot = placement
        run([Leg(to: placement, duration: nil, eased: true)][...], from: start, boxes: keepOut)
    }

    /// Guida's mark is gone: fade out where it is (`fading`), or go at once (Esc). Nothing if no mark is up.
    public func clearMark(fading: Bool) {
        guard markActive else { return }
        markActive = false
        guard fading, var current = display else {
            remove(forget: true)
            return
        }
        cancelGlide()
        cancelFade()
        current.isGliding = false
        current.isFadingOut = true
        display = current
        fadeWork = scheduler.schedule(after: Self.fadeDuration) { [weak self] in
            guard let self else { return }
            self.fadeWork = nil
            self.remove(forget: true)
        }
    }

    // MARK: - Moving

    /// One stretch of a move: to `to`, in `duration` (nil: the glide's own), eased or at an even pace.
    private struct Leg {
        let to: CursorPlacement
        let duration: TimeInterval?
        let eased: Bool
    }

    private func move(for action: Action, frame: CGRect?) {
        let boxes = CursorGeometry.keepOut(for: action, frame: frame)
        // An action not aimed at a point: nothing is hit-tested, the cursor stays where it rests.
        guard !boxes.isEmpty else { return }
        cancelFade()
        cancelGlide()
        let start = display?.frame ?? spot?.frame
        guard let legs = legs(for: action, boxes: boxes, from: reduceMotion ? nil : start), let last = legs.last else {
            remove(forget: true)
            return
        }
        spot = last.to
        run(legs[...], from: start, boxes: boxes)
    }

    /// A drag or a stroke: to its start, then on its way to the drop at the platform's pace (Reduce Motion: straight to the drop).
    /// Anything else: to its target.
    private func legs(for action: Action, boxes: [CGRect], from start: CGRect?) -> [Leg]? {
        if !reduceMotion, let way = CursorGeometry.way(of: action), boxes.count >= 2 {
            guard let first = CursorGeometry.resting(anchor: boxes[boxes.count - 2], keepOut: boxes, screens: screens, from: start) else { return nil }
            let (between, left) = legs(along: way, from: first, keepOut: boxes)
            guard let drop = CursorGeometry.resting(anchor: boxes[boxes.count - 1], keepOut: boxes, screens: screens, from: between.last?.to.frame ?? first.frame)
            else { return nil }
            return [Leg(to: first, duration: nil, eased: true)] + between + [Leg(to: drop, duration: left, eased: false)]
        }
        return CursorGeometry.resting(keepOut: boxes, screens: screens, from: start).map { [Leg(to: $0, duration: nil, eased: true)] }
    }

    /// Beside each point between the two ends, as far from it as `first` is from the start, and the time left for the end. Points a few frames
    /// apart are passed over, and so are those it could not go to without touching an end.
    private func legs(
        along way: (points: [CGPoint], duration: TimeInterval), from first: CursorPlacement, keepOut boxes: [CGRect]
    ) -> (legs: [Leg], left: TimeInterval) {
        let lengths = zip(way.points, way.points.dropFirst()).map { Double(hypot($1.x - $0.x, $1.y - $0.y)) }
        let pace = way.duration / max(1, lengths.reduce(0, +))
        var legs: [Leg] = []
        var (last, waited, left) = (first.frame, 0.0, way.duration)
        for (point, length) in zip(way.points.dropFirst().dropLast(), lengths) {
            waited += length * pace
            let frame = first.frame.offsetBy(dx: point.x - way.points[0].x, dy: point.y - way.points[0].y)
            guard waited >= 3 * Self.stepInterval, CursorGeometry.pathIsClear(from: last, to: frame, keepOut: boxes) else { continue }
            legs.append(Leg(to: CursorPlacement(frame: frame, corner: first.corner), duration: waited, eased: false))
            (last, left, waited) = (frame, left - waited, 0)
        }
        return (legs, max(0, left))
    }

    /// Each leg glides when its straight path is clear (and motion is allowed), else the cursor moves there
    /// at once (a new appearance: it fades in); then the next leg.
    private func run(_ legs: ArraySlice<Leg>, from start: CGRect?, boxes: [CGRect]) {
        guard let leg = legs.first else { return }
        let rest = legs.dropFirst()
        if let start, !reduceMotion, start != leg.to.frame,
           CursorGeometry.pathIsClear(from: start, to: leg.to.frame, keepOut: boxes) {
            glide(from: start, leg: leg) { [weak self] in self?.run(rest, from: leg.to.frame, boxes: boxes) }
            return
        }
        if var current = display, current.frame == leg.to.frame {
            current.corner = leg.to.corner
            current.isGliding = false
            display = current
        } else {
            appearances += 1
            display = CursorDisplay(frame: leg.to.frame, corner: leg.to.corner, appearance: appearances)
        }
        run(rest, from: leg.to.frame, boxes: boxes)
    }

    private func glide(from start: CGRect, leg: Leg, then next: @escaping () -> Void) {
        if display == nil { appearances += 1 }
        let duration = leg.duration ?? CursorGeometry.glideDuration(from: start, to: leg.to.frame)
        let steps = max(1, Int((duration / Self.stepInterval).rounded()))
        display = CursorDisplay(frame: start, corner: leg.to.corner, appearance: appearances, isGliding: true)
        step(1, of: steps, from: start, leg: leg, then: next)
    }

    private func step(_ index: Int, of steps: Int, from start: CGRect, leg: Leg, then next: @escaping () -> Void) {
        glideWork = scheduler.schedule(after: Self.stepInterval) { [weak self] in
            guard let self, var current = self.display else { return }
            let last = index >= steps
            let progress = Double(index) / Double(steps)
            current.frame = last ? leg.to.frame
                : CursorGeometry.frame(from: start, to: leg.to.frame, progress: leg.eased ? CursorGeometry.eased(progress) : progress)
            current.isGliding = !last
            self.display = current
            if last {
                self.glideWork = nil
                next()
            } else {
                self.step(index + 1, of: steps, from: start, leg: leg, then: next)
            }
        }
    }

    // MARK: - Leaving

    private func remove(forget: Bool) {
        cancelGlide()
        // Not `cancelFade()`: un-fading on the way out would blink the cursor back for a moment.
        fadeWork?.cancel()
        fadeWork = nil
        if forget { spot = nil }
        if display != nil { display = nil }
    }

    private func scheduleFade() {
        // Guida's mark stays until it is cleared.
        guard !markActive else { return }
        // A fade under way (the mark cleared just before the turn's end) runs out: restarting it would blink.
        guard display?.isFadingOut != true else { return }
        cancelFade()
        guard display != nil else {
            spot = nil
            return
        }
        fadeWork = scheduler.schedule(after: Self.restAfterTurn) { [weak self] in
            guard let self, var current = self.display else { return }
            current.isFadingOut = true
            self.display = current
            self.fadeWork = self.scheduler.schedule(after: Self.fadeDuration) { [weak self] in
                guard let self else { return }
                self.fadeWork = nil
                self.remove(forget: true)
            }
        }
    }

    private func cancelGlide() {
        glideWork?.cancel()
        glideWork = nil
    }

    private func cancelFade() {
        fadeWork?.cancel()
        fadeWork = nil
        if var current = display, current.isFadingOut {
            current.isFadingOut = false
            display = current
        }
    }
}
