// The real pointer's way to a target, before a click, a gesture, a hover, a scroll or an action through
// Accessibility: the owner sees it travel along `PointerPath`, posted as OnlySky's own events.
import CoreGraphics
import Foundation
import OnlySkyContract

/// How the pointer's way to a target ended.
enum GlideEnd: Equatable, Sendable {
    /// The last move put it exactly on the target.
    case arrived
    /// The task was cancelled: the pointer stopped where it was.
    case interrupted
    /// Secure keyboard input came on: the pointer stopped where it was.
    case secureInput
    /// A move could not be posted.
    case failed
}

extension ActionPerformer {
    /// Moves the real pointer from where it is to `target` (`pointerMotion`: a glide, a calmer one, or one move; one
    /// move also when its place is unknown). Cancellation and secure keyboard input are checked before
    /// every step. The steps are placed by the clock, not by counting pauses: one that wakes up late lands
    /// where the pointer should be by then, so the way never takes longer. The owner's own movements
    /// meanwhile change nothing: every step is an absolute position. No thread is held between steps.
    func glide(to target: CGPoint) async -> GlideEnd {
        let current = environment.cursorLocation()
        let path = PointerPath(from: current ?? target, to: target, motion: pointerMotion)
        let began = environment.uptime()
        var previous = current
        var elapsed = 0.0
        repeat {
            let due = path.nextStepMs(after: elapsed)
            if due > 0, !(await environment.sleep(until: began + due / 1000)) { return .interrupted }
            if Task.isCancelled { return .interrupted }
            if environment.secureEventInputEnabled() { return .secureInput }
            elapsed = max(due, (environment.uptime() - began) * 1000)
            let point = path.point(atMs: elapsed)
            guard await environment.moveMouse(to: point, from: previous) else { return .failed }
            previous = point
        } while elapsed < path.durationMs
        return .arrived
    }

    /// `glide(to:)` for an action that needs the pointer at `point`: nil once it is there, otherwise why
    /// the action stops, before any button goes down.
    func approach(_ point: CGPoint, interrupted: String, failure: ActionOutcome) async -> ActionOutcome? {
        switch await glide(to: point) {
        case .arrived: return nil
        case .interrupted: return .failed(interrupted)
        case .secureInput: return Self.secureEventInputRefusal
        case .failed: return failure
        }
    }
}
