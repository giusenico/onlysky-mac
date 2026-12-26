// A stretch of a scroll that goes on by itself: small steps at the pace asked for, and none in another app or beside a password field.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("A stretch of a steady scroll")
struct SteadyScrollPlatformTests {
    private let env = FakeActorEnvironment()
    private var performer: ActionPerformer { ActionPerformer(environment: env) }

    private func scroll(_ direction: ScrollDirection = .down, _ pointsPerSecond: Int = 100, forMs ms: Int = 400) async -> ActionOutcome {
        await performer.scrollSteadily(direction, pointsPerSecond: pointsPerSecond, forMs: ms, snapshot: ActionPerformerTests.snapshot)
    }

    @Test("the pace asked for, in small steps", arguments: [(12, 5), (25, 10), (100, 40), (450, 180)])
    func pace(_ pointsPerSecond: Int, _ points: Int) async {
        let start = env.clock
        #expect(await scroll(.down, pointsPerSecond) == .ok)
        #expect(-env.scrolls.reduce(0) { $0 + $1.deltaY } == points)
        #expect(env.scrolls.count <= 8 && env.scrolls.allSatisfy { $0.deltaX == 0 && $0.deltaY < 0 && $0.point == CGPoint(x: 400, y: 300) })
        #expect(abs(env.clock - start - 0.4) < 0.001)
    }

    @Test("the other ways")
    func directions() async {
        for direction in [ScrollDirection.up, .left, .right] { #expect(await scroll(direction, forMs: 50) == .ok) }
        #expect(env.scrolls.map { [$0.deltaX, $0.deltaY] } == [[0, 5], [5, 0], [-5, 0]])
    }

    @Test("another app comes to the front, or the keyboard goes to a password: not one step more")
    func checked() async {
        env.onScroll = { [env] in env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200) }
        #expect(await scroll() == .staleTarget)
        #expect(env.scrolls.count == 1)
        env.frontmost = FakeActorEnvironment.app
        env.onScroll = { [env] in env.secureInput = .secureEventInput }
        #expect(SecureInputProbe.isRefusal(await scroll()))
        #expect(env.scrolls.count == 2)
        env.secureInput = .focusedSecureField
        #expect(SecureInputProbe.isRefusal(await scroll()))
        #expect(env.scrolls.count == 2)
    }

    @Test("an old table is enough while its app is in front; cancelled, it stops")
    func table() async {
        env.snapshotPIDValue = nil
        env.retention = .evicted
        #expect(await scroll() == .ok)
        let before = env.scrolls.count
        let task = Task { withUnsafeCurrentTask { $0?.cancel() }; return await scroll() }
        #expect(await task.value == .ok)
        #expect(env.scrolls.count == before)
    }

    @Test("without the permission to post, nothing")
    func permission() async {
        env.postingAllowed = false
        #expect(await scroll() != .ok)
        #expect(env.scrolls.isEmpty)
    }
}
