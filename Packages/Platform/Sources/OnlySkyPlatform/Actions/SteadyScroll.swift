import CoreGraphics
import OnlySkyContract

extension SystemActor {
    /// The wheel keeps turning for `ms`, a few pixels at a time: a stretch of a scroll that goes on by itself, whose first step was performed as
    /// an action. The app of `snapshot` must still be in front (`.staleTarget`), and no password field may have the keyboard.
    public func scrollSteadily(_ direction: ScrollDirection, pointsPerSecond: Int, forMs ms: Int, snapshot: UISnapshot?) async -> ActionOutcome {
        await performer.scrollSteadily(direction, pointsPerSecond: pointsPerSecond, forMs: ms, snapshot: snapshot)
    }
}

extension ActionPerformer {
    /// Twenty steps in a second: smooth to read by, and little for the Mac to do.
    static let steadyStepMs = 50

    func scrollSteadily(_ direction: ScrollDirection, pointsPerSecond: Int, forMs ms: Int, snapshot: UISnapshot?) async -> ActionOutcome {
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        // The probe at every step is of the whole system; an app may have a password field that does not switch it on.
        if environment.secureInputState() != .none { return Self.secureEventInputRefusal }
        let point = ScrollTarget.location(cursor: environment.cursorLocation(), windowFrame: environment.focusedWindowFrame())
        let start = environment.uptime()
        var scrolled = 0
        for step in 1...max(ms / Self.steadyStepMs, 1) {
            let elapsed = Double(step * Self.steadyStepMs) / 1000
            guard await environment.sleep(until: start + elapsed) else { return .ok }
            if let blocked = inputGate(snapshot) { return blocked }
            // Counted from the start, so that a pace of less than a pixel a step is kept too.
            let points = Int((Double(pointsPerSecond) * elapsed).rounded()) - scrolled
            guard points > 0 else { continue }
            scrolled += points
            let (dx, dy) = switch direction {
            case .up: (0, points)
            case .down: (0, -points)
            case .left: (points, 0)
            case .right: (-points, 0)
            }
            guard await environment.scroll(deltaX: dx, deltaY: dy, at: point, modifiers: []) else { return .failed(tr("scorrimento non riuscito", "scrolling failed")) }
        }
        return .ok
    }
}
