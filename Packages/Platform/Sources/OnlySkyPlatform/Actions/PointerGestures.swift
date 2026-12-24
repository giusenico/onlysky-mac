// Pointer gestures beyond the plain left click: any button, 1–3 clicks, modifier-clicks, drags and
// hover. Internal for now: the Contract cases (`pointerClick`, `drag`, `movePointer`) arrive in a later
// sweep, and each maps onto one call here.
import CoreGraphics
import Foundation
import OnlySkyContract

/// One synthetic pointer event, as posted (`EventPoster.makeEvent`).
struct PointerEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case down, up, dragged, moved
    }

    var kind: Kind
    var button: MouseButton
    /// Global screen points, origin top-left of the main display.
    var location: CGPoint
    /// `mouseEventClickState`: 1…3 on the down/up pairs of a single/double/triple click; 0 for moves.
    var clickState: Int
    /// Set as event flags on this event only (never a key held down); ignored for moves.
    var modifiers: Set<Modifier>
}

/// What a point must still show right before the cursor moves there and again right before a button
/// goes down.
enum PointExpectation: Equatable, Sendable {
    /// What the gate judged there by live hit-test (`liveElement(at:)`; nil = nothing identifiable),
    /// compared by `PointExpectationRule`, as `perform(_:snapshot:expectedAtPoint:)` does for `click x y`.
    case judged(UIElement?)
    /// The table's row under the point against the system hit-test (`PointClickRule`), as the plain
    /// `click x y` does.
    case tableRow
}

/// Timing and paths of the gestures (pure).
enum PointerGestures {
    static let clickCounts = 1...3
    /// Gap between the clicks of a double or triple click: a quarter of the system double-click
    /// interval, at most `maxInterClickMs` (a quick human double click), at least `minInterClickMs`.
    /// The down/up of each click go out back to back, so a triple click takes about 2 gaps.
    static let maxInterClickMs = 70
    static let minInterClickMs = 15
    /// An up that fails to post is tried again up to this many times in all.
    static let releaseAttempts = 3

    /// Drag: one step every `dragStepPoints` along the line, `minDragSteps`…`maxDragSteps` of them,
    /// `dragStepMs` apart. The button is held `dragPressHoldMs` before the first step, and the pointer
    /// rests `dragDropPauseMs` over the drop target before the release (drop targets see the hover).
    static let dragStepPoints = 25.0
    static let minDragSteps = 10
    static let maxDragSteps = 30
    static let dragStepMs = 15
    static let dragPressHoldMs = 60
    static let dragDropPauseMs = 80
    /// Longest a drag can take from button down to release (pauses only; posting is immediate).
    static let maxDragDurationMs = dragPressHoldMs + maxDragSteps * dragStepMs + dragDropPauseMs

    static func interClickMs(doubleClickInterval: TimeInterval) -> Int {
        let quarter = Int(max(doubleClickInterval, 0) * 1000 / 4)
        return max(minInterClickMs, min(maxInterClickMs, quarter))
    }

    /// The drag steps after the start, evenly spaced along the line, the last exactly `end`. Enough of
    /// them that apps which need movement before starting a drag (Finder, web pages) see it.
    static func dragPath(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        let distance = hypot(end.x - start.x, end.y - start.y)
        let steps = min(max(Int(distance / dragStepPoints), minDragSteps), maxDragSteps)
        return (1...steps).map { step in
            guard step < steps else { return end }
            let t = CGFloat(step) / CGFloat(steps)
            return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
        }
    }
}

extension ActionPerformer {
    /// A release that could not be posted: the button may still be down.
    static var buttonNotReleased: ActionOutcome {
        .failed(
            tr("rilascio del pulsante non riuscito: il pulsante potrebbe essere ancora premuto (premilo e rilascialo)",
                "the button was not released: it may still be held down (press and release it)")
        )
    }

    /// `button` clicked `count` (1–3) times at `x`,`y`, holding `modifiers` (event flags on the clicks
    /// only). As the plain point click: refused under secure keyboard input, against an evicted table,
    /// off screen, with another app in front or without posting permission; `expectation` checked
    /// before the pointer moves there (`glide(to:)`) and again after the hover pause, right before the first
    /// button down. The clicks
    /// follow each other `PointerGestures.interClickMs` apart (well inside the system double-click
    /// interval), click states 1…`count`; between them secure input, the frontmost app and cancellation
    /// are checked again (the point is not hit-tested again: the second click of a double click lands
    /// on whatever the first one revealed, as a person's would). Every button that goes down comes up.
    func pointerClick(
        x: Int, y: Int, button: MouseButton, count: Int, modifiers: Set<Modifier>,
        snapshot: UISnapshot?, expectation: PointExpectation
    ) async -> ActionOutcome {
        guard PointerGestures.clickCounts.contains(count) else {
            return undone(tr("numero di clic non valido: \(count) (1–3)", "invalid number of clicks: \(count) (1–3)"))
        }
        if let refusal = gestureEntryGate(snapshot) { return refusal }
        let point = CGPoint(x: x, y: y)
        guard isOnDisplay(point) else { return undone(tr("punto \(x),\(y) fuori dagli schermi", "point \(x),\(y) is off the screens")) }
        if let blocked = inputGate(snapshot) { return blocked }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        // Read before hovering: nothing slow may sit between the last check and the first button down.
        let gapMs = count > 1 ? PointerGestures.interClickMs(doubleClickInterval: await environment.doubleClickInterval()) : 0
        guard let refusal = pointCheck(at: point, expectation: expectation, snapshot: snapshot) else { return stale(Self.rowGone) }
        if let reason = refusal() { return stale("point: \(reason)") }
        let failure = ActionOutcome.failed(tr("clic non riuscito in \(x),\(y)", "click failed at \(x),\(y)"))
        if let stopped = await approach(point, interrupted: tr("clic interrotto", "click interrupted"), failure: failure) { return stopped }
        guard await environment.sleep(milliseconds: Self.hoverPauseMs), !Task.isCancelled else {
            return .failed(tr("clic interrotto", "click interrupted"))
        }
        if let blocked = inputGate(snapshot) { return blocked }
        if let reason = refusal() { return stale("point: \(reason)") }
        for state in PointerGestures.clickCounts.lowerBound...count {
            if state > 1 {
                guard await environment.sleep(milliseconds: gapMs), !Task.isCancelled else {
                    return .failed(tr("clic interrotto dopo \(state - 1) di \(count)", "click interrupted after \(state - 1) of \(count)"))
                }
                if let blocked = inputGate(snapshot) { return blocked }
            }
            let down = PointerEvent(kind: .down, button: button, location: point, clickState: state, modifiers: modifiers)
            guard await environment.postPointer(down) else { return failure }
            guard await release(PointerEvent(kind: .up, button: button, location: point, clickState: state, modifiers: modifiers)) else {
                return Self.buttonNotReleased
            }
        }
        return .ok
    }

    /// Left button down at `fromX`,`fromY`, dragged in `PointerGestures.dragPath` steps, released at
    /// `toX`,`toY`, `modifiers` as flags on the down, the steps and the release. Both ends are checked
    /// (`start`: the dragged item; `end`: the drop target) before the pointer goes to the start (`glide(to:)`)
    /// and again after the hover pause there; if either changed no button goes down. Secure input, the frontmost app and
    /// cancellation are checked before every step and before the release, and the drop point is
    /// hit-tested once more after the pause over it, right before the release, against the same
    /// expectation (something that appears only while dragging, such as an upload overlay, is caught:
    /// `.staleTarget`). If any check fails, or a step cannot be posted, the pointer goes back to the
    /// start and the button is released there without modifiers (dropping where the item came from,
    /// not on whatever lay along the way). The button is always released, however the drag ends.
    func drag(
        fromX: Int, fromY: Int, toX: Int, toY: Int, modifiers: Set<Modifier>,
        snapshot: UISnapshot?, start: PointExpectation, end: PointExpectation
    ) async -> ActionOutcome {
        if let refusal = gestureEntryGate(snapshot) { return refusal }
        let from = CGPoint(x: fromX, y: fromY)
        let to = CGPoint(x: toX, y: toY)
        guard isOnDisplay(from) else {
            return undone(tr("punto \(fromX),\(fromY) fuori dagli schermi", "point \(fromX),\(fromY) is off the screens"))
        }
        guard isOnDisplay(to) else { return undone(tr("punto \(toX),\(toY) fuori dagli schermi", "point \(toX),\(toY) is off the screens")) }
        if let blocked = inputGate(snapshot) { return blocked }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        guard let startRefusal = pointCheck(at: from, expectation: start, snapshot: snapshot),
              let endRefusal = pointCheck(at: to, expectation: end, snapshot: snapshot) else { return stale(Self.rowGone) }
        func changed() -> String? { startRefusal().map { "start: \($0)" } ?? endRefusal().map { "drop: \($0)" } }
        if let reason = changed() { return stale(reason) }
        let failure = ActionOutcome.failed(tr("trascinamento non riuscito da \(fromX),\(fromY) a \(toX),\(toY)",
            "drag failed from \(fromX),\(fromY) to \(toX),\(toY)"))
        if let stopped = await approach(from, interrupted: tr("trascinamento interrotto", "drag interrupted"), failure: failure) { return stopped }
        guard await environment.sleep(milliseconds: Self.hoverPauseMs), !Task.isCancelled else {
            return .failed(tr("trascinamento interrotto", "drag interrupted"))
        }
        if let blocked = inputGate(snapshot) { return blocked }
        if let reason = changed() { return stale(reason) }
        guard await environment.postPointer(PointerEvent(kind: .down, button: .left, location: from, clickState: 1, modifiers: modifiers)) else {
            return failure
        }

        // The button is down: every way out below releases it.
        let interrupted = ActionOutcome.failed(tr("trascinamento interrotto: rilasciato al punto di partenza",
            "drag interrupted: released where it started"))
        var leftStart = false
        var abort: ActionOutcome?
        if !(await environment.sleep(milliseconds: PointerGestures.dragPressHoldMs)) || Task.isCancelled {
            abort = interrupted
        } else {
            for point in PointerGestures.dragPath(from: from, to: to) {
                if let blocked = inputGate(snapshot) { abort = blocked; break }
                leftStart = true
                let step = PointerEvent(kind: .dragged, button: .left, location: point, clickState: 1, modifiers: modifiers)
                guard await environment.postPointer(step) else { abort = failure; break }
                guard await environment.sleep(milliseconds: PointerGestures.dragStepMs), !Task.isCancelled else { abort = interrupted; break }
            }
        }
        if abort == nil {
            if !(await environment.sleep(milliseconds: PointerGestures.dragDropPauseMs)) || Task.isCancelled {
                abort = interrupted
            } else if let blocked = inputGate(snapshot) {
                abort = blocked
            } else if let reason = endRefusal() {
                // What is under the drop point now (an overlay shown only while dragging, a target that
                // moved) is not what the gate judged: nothing is dropped on it.
                abort = stale("drop, while dragging: \(reason)")
            }
        }
        if let abort {
            if leftStart {
                _ = await environment.postPointer(PointerEvent(kind: .dragged, button: .left, location: from, clickState: 1, modifiers: []))
            }
            let released = await release(PointerEvent(kind: .up, button: .left, location: from, clickState: 1, modifiers: []))
            return released ? abort : Self.buttonNotReleased
        }
        let drop = PointerEvent(kind: .up, button: .left, location: to, clickState: 1, modifiers: modifiers)
        return await release(drop) ? .ok : Self.buttonNotReleased
    }

    /// Moves the pointer to `x`,`y` (`glide(to:)`) without clicking (hover). No expectation: anything may be there,
    /// except what OnlySky may not touch (another process than the frontmost app, an excluded app,
    /// OnlySky's own windows: `LiveHit.refused` → `.staleTarget`). Refused under secure keyboard input,
    /// against an evicted table, off screen, with another app in front or without posting permission.
    func movePointer(x: Int, y: Int, snapshot: UISnapshot?) async -> ActionOutcome {
        if let refusal = gestureEntryGate(snapshot) { return refusal }
        let point = CGPoint(x: x, y: y)
        guard isOnDisplay(point) else { return undone(tr("punto \(x),\(y) fuori dagli schermi", "point \(x),\(y) is off the screens")) }
        if let blocked = inputGate(snapshot) { return blocked }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        if environment.liveHit(at: point) == .refused { return stale(PointRefusal.otherApp) }
        let failure = ActionOutcome.failed(tr("spostamento del puntatore non riuscito in \(x),\(y)", "moving the pointer to \(x),\(y) failed"))
        return await approach(point, interrupted: tr("spostamento del puntatore interrotto",
            "moving the pointer interrupted"), failure: failure) ?? .ok
    }

    // MARK: - Shared steps

    /// As at the top of `perform`: secure keyboard input off, the table not evicted.
    private func gestureEntryGate(_ snapshot: UISnapshot?) -> ActionOutcome? {
        if environment.secureEventInputEnabled() { return Self.secureEventInputRefusal }
        if let snapshot, environment.snapshotRetention(snapshot) == .evicted { return stale(Self.evicted) }
        return nil
    }

    /// The check run before moving and again right before a button goes down. Nil when the table's
    /// judged row cannot be found again unchanged (stale before anything moves). It answers why the point is refused; nil: it is not.
    private func pointCheck(at point: CGPoint, expectation: PointExpectation, snapshot: UISnapshot?) -> (() -> String?)? {
        switch expectation {
        case .judged(let expected):
            return { PointExpectationRule.refusal(live: environment.liveHit(at: point), expected: expected) }
        case .tableRow:
            let row: PointRow?
            switch lookUpJudgedRow(at: point, snapshot: snapshot) {
            case .stale: return nil
            case .none: row = nil
            case .row(let found): row = found
            }
            return { pointClickAllowed(at: point, row: row, snapshot: snapshot) ? nil : "not the row judged" }
        }
    }

    /// The up for a button that is down, tried again if posting fails. Never checks cancellation or
    /// secure input: a button must not stay down.
    private func release(_ up: PointerEvent) async -> Bool {
        for _ in 0..<PointerGestures.releaseAttempts {
            if await environment.postPointer(up) { return true }
        }
        return false
    }
}

extension PointerEvent {
    /// A move with no button and no flags.
    static func move(to point: CGPoint) -> PointerEvent {
        PointerEvent(kind: .moved, button: .left, location: point, clickState: 0, modifiers: [])
    }
}
