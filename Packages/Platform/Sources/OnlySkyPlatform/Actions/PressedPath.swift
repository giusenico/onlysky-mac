// Every gesture that keeps the left button down while the pointer stays or moves: a drag, a stroke, press and hold.
import CoreGraphics
import Foundation
import OnlySkyContract

struct PressedPath {
    /// The points asked for: the button goes down at the first, and comes up at the last.
    var points: [CGPoint]
    /// Where the pointer goes after the first point, ending at the last; empty: it stays where it is.
    var steps: [CGPoint]
    var stepMs: Int
    /// Before the first step, or for the whole of it.
    var holdMs: Int
    var modifiers: Set<Modifier>
    var failure: String
    var interrupted: String
}

extension ActionPerformer {
    /// Presses at the first point, follows the steps, releases at the last. Both ends are checked (`start`: what is taken; `end`: where it
    /// goes) before the pointer goes to the start (`glide(to:)`) and again after the hover pause there; if either changed no button goes
    /// down. Secure input, the frontmost app and cancellation are checked before every step, all along a hold and before the release, and
    /// the last point is hit-tested once more after the pause over it, right before the release (something that appears only while
    /// dragging, such as an upload overlay, is caught: `.staleTarget`). With the button down, the app a drag ends on may come to the front.
    ///
    /// If any check fails, or a step cannot be posted, the pointer goes back to the start and the button is released there without modifiers
    /// (dropping where the item came from, not on whatever lay along the way). The button is always released, however the gesture ends.
    /// A press and hold is judged once, before it: what a long press brings up under the pointer is what it was for.
    func press(_ path: PressedPath, snapshot: UISnapshot?, start: PointExpectation, end: PointExpectation) async -> ActionOutcome {
        if let refusal = gestureEntryGate(snapshot) { return refusal }
        guard let from = path.points.first, let to = path.points.last else { return undone(path.failure) }
        if let outside = path.points.first(where: { !isOnDisplay($0) }) {
            let (x, y) = (Int(outside.x), Int(outside.y))
            return undone(tr("punto \(x),\(y) fuori dagli schermi", "point \(x),\(y) is off the screens"))
        }
        if let blocked = inputGate(snapshot) { return blocked }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        let moves = !path.steps.isEmpty
        guard let startRefusal = pointCheck(at: from, expectation: start, snapshot: snapshot),
              let endRefusal = moves ? pointCheck(at: to, expectation: end, snapshot: snapshot) : { nil } else { return stale(Self.rowGone) }
        func changed() -> String? { startRefusal().map { "start: \($0)" } ?? endRefusal().map { "drop: \($0)" } }
        if let reason = changed() { return stale(reason) }
        let failure = ActionOutcome.failed(path.failure)
        if let stopped = await approach(from, interrupted: path.interrupted, failure: failure) { return stopped }
        guard await environment.sleep(milliseconds: Self.hoverPauseMs), !Task.isCancelled else { return .failed(path.interrupted) }
        if let blocked = inputGate(snapshot) { return blocked }
        if let reason = changed() { return stale(reason) }
        func event(_ kind: PointerEvent.Kind, at point: CGPoint, _ modifiers: Set<Modifier>) -> PointerEvent {
            PointerEvent(kind: kind, button: .left, location: point, clickState: 1, modifiers: modifiers)
        }
        guard await environment.postPointer(event(.down, at: from, path.modifiers)) else { return failure }

        // The button is down: every way out below releases it.
        let interrupted = ActionOutcome.failed(tr("\(path.interrupted): rilasciato al punto di partenza", "\(path.interrupted): released where it started"))
        let dropPID: pid_t? = if case .otherApp(let spot, _) = end { spot.pid } else { nil }
        func gate() -> ActionOutcome? { inputGate(snapshot, orInFront: dropPID) }
        func refusalAtRelease() -> String? {
            guard case .otherApp(let spot, anywhereInWindow: true) = end else { return endRefusal() }
            return DropRule.refusal(live: environment.dropHit(at: to, besides: nil), expected: spot, anywhereInWindow: true)
        }
        var leftStart = false
        var abort = await hold(milliseconds: path.holdMs, gate: gate, interrupted: interrupted)
        for point in path.steps {
            if abort == nil { abort = gate() }
            guard abort == nil else { break }
            leftStart = true
            if !(await environment.postPointer(event(.dragged, at: point, path.modifiers))) {
                abort = failure
            } else if !(await environment.sleep(milliseconds: path.stepMs)) || Task.isCancelled {
                abort = interrupted
            }
        }
        if abort == nil, moves, !(await environment.sleep(milliseconds: PointerGestures.dragDropPauseMs)) || Task.isCancelled { abort = interrupted }
        if abort == nil { abort = gate() }
        // What is under the last point now (an overlay shown only while dragging, a target that moved) may not be what the gate
        // judged: then nothing is dropped on it.
        if abort == nil, moves, let reason = refusalAtRelease() { abort = stale("drop, while dragging: \(reason)") }
        guard let abort else {
            return await release(event(.up, at: to, path.modifiers)) ? .ok : Self.buttonNotReleased
        }
        if leftStart { _ = await environment.postPointer(event(.dragged, at: from, [])) }
        return await release(event(.up, at: from, [])) ? abort : Self.buttonNotReleased
    }

    /// Stays put for that long, looking up often enough to let go at once.
    private func hold(milliseconds: Int, gate: () -> ActionOutcome?, interrupted: ActionOutcome) async -> ActionOutcome? {
        var left = milliseconds
        while left > 0 {
            let slice = min(left, PointerGestures.dragPressHoldMs)
            if !(await environment.sleep(milliseconds: slice)) || Task.isCancelled { return interrupted }
            left -= slice
            if left > 0, let blocked = gate() { return blocked }
        }
        return nil
    }
}
