// The way of the real pointer to a target, as pure maths: no event is built or posted here.
import CoreGraphics
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("PointerPath")
struct PointerPathTests {
    /// From short hops to across two displays (the second one left of and above the main one).
    static let routes: [(from: CGPoint, to: CGPoint)] = [
        (CGPoint(x: 100, y: 100), CGPoint(x: 105, y: 100)),
        (CGPoint(x: 100, y: 100), CGPoint(x: 160, y: 130)),
        (CGPoint(x: 700, y: 400), CGPoint(x: 100.5, y: 733.25)),
        (CGPoint(x: 20, y: 20), CGPoint(x: 1500, y: 960)),
        (CGPoint(x: 1400, y: 900), CGPoint(x: -1700, y: -300)),
    ]

    @Test("starts at the pointer, ends exactly on the target, also when asked for a later time", arguments: routes)
    func ends(route: (from: CGPoint, to: CGPoint)) {
        let path = PointerPath(from: route.from, to: route.to)
        #expect(path.point(atMs: 0) == route.from)
        #expect(path.point(atMs: -5) == route.from)
        #expect(path.point(atMs: path.durationMs) == route.to)
        #expect(path.point(atMs: path.durationMs + 1000) == route.to)
        #expect(path.points.last == route.to)
        #expect(path.points.first != route.from) // the pointer is already there: the first step moves it
    }

    @Test("progress only grows, slow at both ends and fastest in the middle", arguments: routes)
    func progress(route: (from: CGPoint, to: CGPoint)) {
        let path = PointerPath(from: route.from, to: route.to)
        let samples = stride(from: 0, through: path.durationMs, by: 1).map(path.progress(atMs:))
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(samples.allSatisfy { (0...1).contains($0) })
        #expect(abs(path.progress(atMs: path.durationMs / 2) - 0.5) < 1e-9)
        let tenth = path.durationMs / 10
        let first = path.progress(atMs: tenth)
        let middle = path.progress(atMs: 5.5 * tenth) - path.progress(atMs: 4.5 * tenth)
        let last = 1 - path.progress(atMs: 9 * tenth)
        #expect(first < 0.02 && last < 0.02 && middle > 0.15)
    }

    @Test("every point is on the straight line between the ends, in order, across displays too", arguments: routes)
    func straight(route: (from: CGPoint, to: CGPoint)) {
        let path = PointerPath(from: route.from, to: route.to)
        let (dx, dy) = (route.to.x - route.from.x, route.to.y - route.from.y)
        let length = hypot(dx, dy)
        var travelled = 0.0
        for point in path.points {
            let (px, py) = (point.x - route.from.x, point.y - route.from.y)
            #expect(abs(px * dy - py * dx) / length < 1e-6) // distance from the line
            let along = (px * dx + py * dy) / length
            #expect(along >= travelled - 1e-9 && along <= length + 1e-9)
            travelled = along
        }
    }

    @Test("one step about every 8 ms: the count follows the duration", arguments: routes)
    func stepCount(route: (from: CGPoint, to: CGPoint)) {
        let path = PointerPath(from: route.from, to: route.to)
        #expect(PointerPath.stepMs == 8)
        #expect(path.points.count == Int((path.durationMs / 8).rounded(.up)))
        #expect((15...40).contains(path.points.count))
    }

    @Test("duration from distance: nothing under 4 pt, 120 ms for short hops, never more than 320 ms")
    func duration() {
        #expect(PointerPath.durationMs(distance: 0) == 0)
        #expect(PointerPath.durationMs(distance: 3.9) == 0)
        #expect(PointerPath.durationMs(distance: 4) == 120)
        #expect(PointerPath.durationMs(distance: 80) == 120)
        #expect(PointerPath.durationMs(distance: 1800) == 320)
        #expect(PointerPath.durationMs(distance: 50_000) == 320)
        let durations = stride(from: 4.0, through: 3000, by: 7).map(PointerPath.durationMs(distance:))
        #expect(zip(durations, durations.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(durations.allSatisfy { (120...320).contains($0) })
        #expect((150...220).contains(PointerPath.durationMs(distance: 500)))
    }

    @Test("a distance that is not a number gives no glide instead of an endless one")
    func degenerate() {
        #expect(PointerPath.durationMs(distance: .nan) == 0)
        #expect(PointerPath.durationMs(distance: .infinity) == 320)
    }

    @Test("zero distance, or less than 4 pt: one move, straight onto the target")
    func zeroDistance() {
        let point = CGPoint(x: 300, y: 200)
        let still = PointerPath(from: point, to: point)
        #expect(still.durationMs == 0)
        #expect(still.points == [point])
        #expect(still.point(atMs: 0) == point)
        let near = PointerPath(from: CGPoint(x: 298, y: 199), to: point)
        #expect(near.durationMs == 0)
        #expect(near.points == [point])
    }

    @Test("the next step is the next 8 ms mark: a late wake-up skips the ones it missed, the last is the end")
    func nextStep() {
        let path = PointerPath(from: .zero, to: CGPoint(x: 50, y: 0)) // 120 ms
        #expect(path.nextStepMs(after: 0) == 8)
        #expect(path.nextStepMs(after: 8) == 16)
        #expect(path.nextStepMs(after: 8.4) == 16)
        #expect(path.nextStepMs(after: 53) == 56)
        #expect(path.nextStepMs(after: 119) == 120)
        #expect(path.nextStepMs(after: 500) == 120)
    }
}
