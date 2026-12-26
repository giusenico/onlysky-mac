// A stroke: the button goes down once, the pointer follows a path, the button comes up. With one point, press and hold.
import CoreGraphics
import Foundation
import OnlySkyContract

extension ActionPerformer {
    /// `press(_:snapshot:start:end:)` along `StrokePath.steps`, within `GestureLimits`.
    func stroke(
        points: [StrokePoint], holdMs: Int, smooth: Bool, modifiers: Set<Modifier>, snapshot: UISnapshot?, start: PointExpectation, end: PointExpectation
    ) async -> ActionOutcome {
        guard (1...GestureLimits.maxStrokePoints).contains(points.count) else {
            return undone(tr("tratto di \(points.count) punti (1–\(GestureLimits.maxStrokePoints))", "stroke of \(points.count) points (1–\(GestureLimits.maxStrokePoints))"))
        }
        let path = points.map { CGPoint(x: $0.x, y: $0.y) }
        let moves = points.count > 1
        return await press(PressedPath(
            points: path, steps: moves ? StrokePath.steps(through: path, smooth: smooth) : [], stepMs: StrokePath.stepMs,
            holdMs: min(max(holdMs, PointerGestures.dragPressHoldMs), GestureLimits.maxPressHoldMs), modifiers: modifiers,
            failure: moves ? tr("tratto non riuscito", "stroke failed") : tr("pressione prolungata non riuscita", "press and hold failed"),
            interrupted: moves ? tr("tratto interrotto", "stroke interrupted") : tr("pressione prolungata interrotta", "press and hold interrupted")
        ), snapshot: snapshot, start: start, end: end)
    }
}

/// Where the pointer passes along a stroke (pure).
enum StrokePath {
    /// Close enough together for a drawing app to join them into a line without corners.
    static let stepPoints = 10.0
    static let stepMs = 8
    /// A longer path takes longer steps: about two and a half seconds at most.
    static let maxSteps = 300.0

    /// The steps after the first point, through every other one, the last exactly there.
    static func steps(through points: [CGPoint], smooth: Bool) -> [CGPoint] {
        var knots: [CGPoint] = []
        for point in points where point != knots.last { knots.append(point) }
        guard knots.count > 1 else { return knots }
        let lengths = zip(knots, knots.dropFirst()).map { Double(hypot($1.x - $0.x, $1.y - $0.y)) }
        let step = max(stepPoints, lengths.reduce(0, +) / maxSteps)
        let slopes = smooth ? slopes(at: knots, lengths: lengths) : []
        return lengths.indices.flatMap { index -> [CGPoint] in
            let (a, b, length) = (knots[index], knots[index + 1], lengths[index])
            let count = max(1, Int((length / step).rounded(.up)))
            return (1...count).map { number in
                guard number < count else { return b }
                let t = Double(number) / Double(count)
                guard smooth else { return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
                return curve(from: a, slopes[index], to: b, slopes[index + 1], length: length, at: t)
            }
        }
    }

    /// The direction the curve has at each point: between those of the two segments that meet there, nearer the shorter one's. A shape that
    /// ends where it began has no corner there either.
    private static func slopes(at knots: [CGPoint], lengths: [Double]) -> [CGVector] {
        let along = lengths.indices.map { CGVector(dx: (knots[$0 + 1].x - knots[$0].x) / lengths[$0], dy: (knots[$0 + 1].y - knots[$0].y) / lengths[$0]) }
        func meeting(_ before: Int, _ after: Int) -> CGVector {
            let (p, q) = (lengths[after], lengths[before])
            return CGVector(dx: (along[before].dx * p + along[after].dx * q) / (p + q), dy: (along[before].dy * p + along[after].dy * q) / (p + q))
        }
        // An open end bends as the rest does.
        func free(_ segment: CGVector, _ other: CGVector) -> CGVector { CGVector(dx: (3 * segment.dx - other.dx) / 2, dy: (3 * segment.dy - other.dy) / 2) }
        let last = along.count - 1
        guard last > 0 else { return [along[0], along[0]] }
        let inner = (1...last).map { meeting($0 - 1, $0) }
        if knots.first == knots.last, knots.count > 3 {
            let seam = meeting(last, 0)
            return [seam] + inner + [seam]
        }
        return [free(along[0], inner[0])] + inner + [free(along[last], inner[last - 1])]
    }

    private static func curve(from a: CGPoint, _ m: CGVector, to b: CGPoint, _ n: CGVector, length: Double, at t: Double) -> CGPoint {
        let (t2, t3) = (t * t, t * t * t)
        let (h00, h10, h01, h11) = (2 * t3 - 3 * t2 + 1, t3 - 2 * t2 + t, 3 * t2 - 2 * t3, t3 - t2)
        return CGPoint(
            x: h00 * a.x + h10 * length * m.dx + h01 * b.x + h11 * length * n.dx,
            y: h00 * a.y + h10 * length * m.dy + h01 * b.y + h11 * length * n.dy
        )
    }
}
