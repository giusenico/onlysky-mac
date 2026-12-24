// One capture, or one app, that never answers must not hold every later command.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("Time limits", .timeLimit(.minutes(1)))
struct TimeLimitTests {
    private static func never() async { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }

    @Test("The value when it comes in time; nil at the limit, and at once when cancelled")
    func within() async {
        #expect(await TimeLimit.within(milliseconds: 5_000) { 7 } == 7)
        #expect(await TimeLimit.within(milliseconds: 20) { await Self.never(); return 7 } == nil)
        let cancelled = Task { await TimeLimit.within(milliseconds: 60_000) { await Self.never(); return 7 } }
        cancelled.cancel()
        #expect(await cancelled.value == nil)
    }

    private struct Stuck: ScreenCapturing {
        func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
            await TimeLimitTests.never()
            throw PlatformError.noDisplay
        }
    }

    @Test("Waiting for the screen to settle ends at its own limit, and at a stop, whatever a capture does")
    func settler() async {
        let settler = FrameSettler(capturer: Stuck())
        #expect(await settler.waitForSettle(timeoutMs: 40) == false)
        #expect(await settler.waitForChange(timeoutMs: 40) == .unavailable)
        let waiting = Task { await settler.waitForSettle(timeoutMs: 60_000) }
        waiting.cancel()
        #expect(await waiting.value == false)
    }
}
