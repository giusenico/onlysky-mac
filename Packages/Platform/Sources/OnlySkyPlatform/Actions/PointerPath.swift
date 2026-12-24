import CoreGraphics
import Foundation

/// How the real pointer reaches a target (`SystemActor`).
public enum PointerMotion: Equatable, Sendable {
    /// It travels there in view, as a hand would move it (`PointerPath`: 120–320 ms).
    case glide
    /// The same way in twice the time, easier to follow with the eyes.
    case calm
    /// One move, straight onto the target.
    case jump
}

/// The way of the pointer from where it is to a target (pure): a straight line covered with
/// minimum-jerk easing, the speed profile of a hand reaching for something (still at both ends, fastest
/// halfway). Positions are asked for by elapsed time, so a step that comes late lands further along
/// instead of making the way longer. The two ends may lie on different displays.
struct PointerPath: Equatable, Sendable {
    /// Time between two steps: about one per frame of a 120 Hz display.
    static let stepMs = 8.0
    /// Below this distance there is nothing to show: one move, onto the target.
    static let noGlidePoints = 4.0
    /// Up to `shortHopPoints` a glide takes `minDurationMs`; from there it grows with the distance, up
    /// to `maxDurationMs` from `acrossScreenPoints` on.
    static let shortHopPoints = 100.0
    static let acrossScreenPoints = 1500.0
    static let minDurationMs = 120.0
    static let maxDurationMs = 320.0

    let start: CGPoint
    let end: CGPoint
    /// 0 when the pointer goes straight to `end`.
    let durationMs: Double

    init(from start: CGPoint, to end: CGPoint, motion: PointerMotion = .glide) {
        self.start = motion == .jump ? end : start
        self.end = end
        let glideMs = Self.durationMs(distance: hypot(end.x - self.start.x, end.y - self.start.y))
        durationMs = motion == .calm ? glideMs * 2 : glideMs
    }

    static func durationMs(distance: Double) -> Double {
        guard distance >= noGlidePoints else { return 0 }
        let share = (distance - shortHopPoints) / (acrossScreenPoints - shortHopPoints)
        return minDurationMs + (maxDurationMs - minDurationMs) * min(max(share, 0), 1)
    }

    /// The share of the way covered after `elapsed` milliseconds, 0…1: 10t³ − 15t⁴ + 6t⁵.
    func progress(atMs elapsed: Double) -> Double {
        guard elapsed < durationMs else { return 1 }
        let t = max(elapsed, 0) / durationMs
        return min(max(t * t * t * (10 + t * (6 * t - 15)), 0), 1)
    }

    /// Where the pointer is after `elapsed` milliseconds: exactly `end` from `durationMs` on.
    func point(atMs elapsed: Double) -> CGPoint {
        guard elapsed < durationMs else { return end }
        let share = progress(atMs: elapsed)
        return CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
    }

    /// When the next step is due: the first multiple of `stepMs` after `elapsed`, at most `durationMs`.
    func nextStepMs(after elapsed: Double) -> Double {
        min(((elapsed / Self.stepMs).rounded(.down) + 1) * Self.stepMs, durationMs)
    }

    /// Every step when none comes late, `end` last.
    var points: [CGPoint] {
        var points: [CGPoint] = []
        var elapsed = 0.0
        repeat {
            elapsed = nextStepMs(after: elapsed)
            points.append(point(atMs: elapsed))
        } while elapsed < durationMs
        return points
    }
}
