import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("CaptureGeometry")
struct CaptureGeometryTests {
    @Test("a Retina display is scaled so the long edge is maxLongEdge")
    func retina() {
        let size = CaptureGeometry.outputSize(pointSize: CGSize(width: 1512, height: 982), backingScale: 2, maxLongEdge: 1280)
        #expect(size.width == 1280)
        #expect(size.height == 831)
        #expect(CaptureGeometry.pointsPerPixel(pointWidth: 1512, pixelWidth: size.width) == 1.18125)
    }

    @Test("a display smaller than the limit keeps its native pixels")
    func native() {
        let size = CaptureGeometry.outputSize(pointSize: CGSize(width: 1920, height: 1080), backingScale: 1, maxLongEdge: 4000)
        #expect(size.width == 1920 && size.height == 1080)
        #expect(CaptureGeometry.pointsPerPixel(pointWidth: 1920, pixelWidth: 1920) == 1)
    }

    @Test("portrait displays limit the height")
    func portrait() {
        let size = CaptureGeometry.outputSize(pointSize: CGSize(width: 1080, height: 1920), backingScale: 1, maxLongEdge: 1280)
        #expect(size.width == 720 && size.height == 1280)
    }

    @Test("degenerate limits still give at least one pixel")
    func degenerate() {
        let size = CaptureGeometry.outputSize(pointSize: CGSize(width: 1512, height: 982), backingScale: 2, maxLongEdge: 1)
        #expect(size.width == 1 && size.height == 1)
    }
}

@Suite("LumaFrame")
struct LumaFrameTests {
    @Test("JPEG decodes to a luma grid of the requested size")
    func decode() throws {
        let frame = try #require(LumaFrame(jpeg: makeJPEG(gray: 0.5), width: 32, height: 20))
        #expect(frame.width == 32 && frame.height == 20)
        #expect(frame.pixels.count == 640)
        let mean = frame.pixels.reduce(0) { $0 + Int($1) } / frame.pixels.count
        #expect((100...160).contains(mean))
    }

    @Test("identical images do not change, different ones do")
    func compare() throws {
        let a = try #require(LumaFrame(jpeg: makeJPEG(gray: 0.9)))
        let a2 = try #require(LumaFrame(jpeg: makeJPEG(gray: 0.9)))
        let b = try #require(LumaFrame(jpeg: makeJPEG(gray: 0.9, square: rect(0, 0, 80, 50))))
        #expect(a.changedFraction(comparedTo: a2) == 0)
        #expect(a.changedFraction(comparedTo: b) > 0.2)
    }

    @Test("garbage data is not a frame")
    func garbage() {
        #expect(LumaFrame(jpeg: Data([1, 2, 3])) == nil)
    }

    @Test("frames of different sizes count as fully changed")
    func sizeMismatch() throws {
        let a = try #require(LumaFrame(jpeg: makeJPEG(gray: 0.5), width: 8, height: 8))
        let b = try #require(LumaFrame(jpeg: makeJPEG(gray: 0.5), width: 16, height: 8))
        #expect(a.changedFraction(comparedTo: b) == 1)
    }
}

@Suite("FrameSettler")
struct FrameSettlerTests {
    static let a = makeJPEG(gray: 0.9)
    static let b = makeJPEG(gray: 0.9, square: rect(0, 0, 80, 50))
    static let c = makeJPEG(gray: 0.2)

    func settler(_ capturer: FakeCapturer, clock: FakeClock, slept: SleepLog) -> FrameSettler {
        FrameSettler(
            capturer: capturer,
            clock: { clock.now },
            sleep: { ms in
                slept.append(ms)
                clock.advance(Double(ms) / 1000)
            }
        )
    }

    @Test("two consecutive near-identical frames mean settled")
    func settles() async {
        let clock = FakeClock(), slept = SleepLog()
        let capturer = FakeCapturer(frames: [Self.a, Self.b, Self.b])
        #expect(await settler(capturer, clock: clock, slept: slept).waitForSettle(timeoutMs: 1500) == true)
        #expect(slept.values == [80, 80])
        #expect(capturer.requestedEdges.allSatisfy { $0 == FrameSettler.defaultSampleLongEdge })
    }

    /// Captures that each take `captureMs` on the fake clock.
    func settle(_ frames: [Data], captureMs: Int, timeoutMs: Int = 1500) async -> (settled: Bool, slept: [Int]) {
        let clock = FakeClock(), slept = SleepLog()
        let capturer = SlowCapturer(FakeCapturer(frames: frames)) { clock.advance(Double(captureMs) / 1000) }
        let settler = FrameSettler(capturer: capturer, clock: { clock.now }, sleep: { ms in
            slept.append(ms)
            clock.advance(Double(ms) / 1000)
        })
        return (await settler.waitForSettle(timeoutMs: timeoutMs), slept.values)
    }

    @Test("the first pause is what the capture itself leaves of 80 ms, never under 40; the later ones are 80")
    func firstPauseIsShorter() async {
        #expect(await settle([Self.a], captureMs: 45) == (true, [40]))
        #expect(await settle([Self.a], captureMs: 30) == (true, [50]))
        #expect(await settle([Self.a], captureMs: 0) == (true, [80])) // two frames closer than that prove little
        #expect(await settle([Self.a], captureMs: 300) == (true, [40]))
        #expect(await settle([Self.a, Self.b, Self.c, Self.c], captureMs: 45) == (true, [40, 80, 80]))
    }

    @Test("an already still screen settles after one poll")
    func alreadyStill() async {
        let clock = FakeClock(), slept = SleepLog()
        let capturer = FakeCapturer(frames: [Self.a])
        #expect(await settler(capturer, clock: clock, slept: slept).waitForSettle(timeoutMs: 1500) == true)
        #expect(capturer.captureCount == 2)
    }

    @Test("a screen that keeps changing times out")
    func timesOut() async {
        let clock = FakeClock(), slept = SleepLog()
        let frames = (0..<40).map { $0 % 2 == 0 ? Self.a : Self.c }
        let capturer = FakeCapturer(frames: frames, repeatLast: false)
        #expect(await settler(capturer, clock: clock, slept: slept).waitForSettle(timeoutMs: 400) == false)
        #expect(slept.values.reduce(0, +) <= 400)
        #expect(clock.now >= 0.4)
    }

    @Test("when capture is unavailable it waits briefly and reports not settled")
    func captureUnavailable() async {
        let clock = FakeClock(), slept = SleepLog()
        let result = await settler(FakeCapturer(failing: true), clock: clock, slept: slept).waitForSettle(timeoutMs: 1500)
        #expect(result == false)
        #expect(slept.values == [250])
    }

    @Test("a zero timeout returns at once")
    func zeroTimeout() async {
        let clock = FakeClock(), slept = SleepLog()
        let capturer = FakeCapturer(frames: [Self.a])
        #expect(await settler(capturer, clock: clock, slept: slept).waitForSettle(timeoutMs: 0) == false)
        #expect(capturer.captureCount == 0)
        #expect(slept.values.isEmpty)
    }
}

@Suite("FrameSettler waiting for a change")
struct ScreenChangeTests {
    static let a = FrameSettlerTests.a
    static let b = FrameSettlerTests.b
    static let c = FrameSettlerTests.c

    func wait(_ frames: [Data], repeatLast: Bool = true, timeoutMs: Int = 2000) async -> (change: ScreenChange, slept: [Int], captures: Int) {
        let clock = FakeClock(), slept = SleepLog()
        let capturer = FakeCapturer(frames: frames, repeatLast: repeatLast)
        let waiting: any ScreenChangeWaiting = FrameSettlerTests().settler(capturer, clock: clock, slept: slept)
        let change = await waiting.waitForChange(timeoutMs: timeoutMs)
        return (change, slept.values, capturer.captureCount)
    }

    @Test("nothing changes: waits the whole time, then says so")
    func unchanged() async {
        let result = await wait([Self.a], timeoutMs: 1000)
        #expect(result.change == .unchanged)
        #expect((1000...1001).contains(result.slept.reduce(0, +))) // the last pause is rounded up
    }

    /// A piece of 64 points moved on a board, on a screen 1,470 points wide.
    static let still = makeJPEG(gray: 0.9, width: 640, height: 400)
    static let pieceMoved = makeJPEG(gray: 0.9, square: rect(300, 200, 16, 16), width: 640, height: 400)
    static let caretShown = makeJPEG(gray: 0.9, square: rect(300, 200, 1, 8), width: 640, height: 400)

    @Test("a small change counts too, one that settling after an action would not notice")
    func smallChange() async throws {
        let (before, after) = (try #require(LumaFrame(jpeg: Self.still)), try #require(LumaFrame(jpeg: Self.pieceMoved)))
        #expect(after.changedFraction(comparedTo: before) <= FrameSettler.defaultMaxChangedFraction)
        let result = await wait([Self.still, Self.still, Self.pieceMoved], timeoutMs: 5000)
        #expect(result.change == .changedAndSettled)
        #expect(result.slept.reduce(0, +) < 1000)
    }

    @Test("a caret that blinks is no change")
    func caret() async {
        let frames = (0..<40).map { $0 % 6 < 3 ? Self.still : Self.caretShown }
        #expect(await wait(frames, timeoutMs: 1000).change == .unchanged)
    }

    @Test("still for a moment is not settled: a pause in the middle of a movement")
    func pauseInTheMiddle() async {
        let result = await wait([Self.a, Self.b, Self.b, Self.b, Self.c], timeoutMs: 5000)
        #expect(result.change == .changedAndSettled)
        #expect(result.captures == 9)
    }

    @Test("waiting for stillness alone: over once the screen has been still that long, with no change to wait for")
    func stillness() async {
        func still(_ frames: [Data], timeoutMs: Int = 5000) async -> (ScreenChange, Int) {
            let clock = FakeClock(), slept = SleepLog()
            let settler = FrameSettlerTests().settler(FakeCapturer(frames: frames), clock: clock, slept: slept)
            return (await settler.waitForStillness(ms: 800, timeoutMs: timeoutMs), slept.values.reduce(0, +))
        }
        #expect(await still([Self.a]) == (.changedAndSettled, 840))
        #expect(await still([Self.a, Self.b, Self.c, Self.a]).0 == .changedAndSettled)
        #expect(await still((0..<80).map { $0 % 2 == 0 ? Self.a : Self.c }, timeoutMs: 400).0 == .stillChanging)
    }

    @Test("a change ends the wait once the screen has been still for a moment, long before the timeout")
    func changed() async {
        let result = await wait([Self.a, Self.a, Self.a, Self.b, Self.c, Self.b, Self.b], timeoutMs: 5000)
        #expect(result.change == .changedAndSettled)
        #expect(result.slept == [40] + Array(repeating: 80, count: 8))
    }

    @Test("two equal frames at the start are not a change: only a difference from the first frame counts")
    func stillAtFirst() async {
        let result = await wait(Array(repeating: Self.a, count: 10) + [Self.b])
        #expect(result.change == .changedAndSettled)
        #expect(result.captures == 15)
    }

    @Test("something that appears and goes away was a change")
    func flash() async {
        let result = await wait([Self.a, Self.b, Self.a])
        #expect(result.change == .changedAndSettled)
        #expect(result.captures == 7)
    }

    @Test("a slow change, too small from one frame to the next, is seen against the first frame")
    func slowChange() async throws {
        let frames = (0..<12).map { makeJPEG(gray: 0.9, square: rect(0, 0, 40, Double($0) * 2.5)) }
        let clock = FakeClock()
        let luma = try frames.map { try #require(LumaFrame(jpeg: $0, width: FrameSettler.watchedWidth, height: FrameSettler.watchedHeight)) }
        let step = try #require(zip(luma, luma.dropFirst()).map { $1.changedFraction(comparedTo: $0) }.max())
        let settler = FrameSettler(
            capturer: FakeCapturer(frames: frames), maxWatchedFraction: step, clock: { clock.now }, sleep: { clock.advance(Double($0) / 1000) }
        )
        #expect(luma[11].changedFraction(comparedTo: luma[0]) > 3 * step)
        #expect(await settler.waitForChange(timeoutMs: 3000) == .changedAndSettled)
    }

    @Test("a screen that never stops changing: still changing at the timeout")
    func stillChanging() async {
        let result = await wait((0..<40).map { $0 % 2 == 0 ? Self.a : Self.c }, repeatLast: false, timeoutMs: 400)
        #expect(result.change == .stillChanging)
        #expect((400...401).contains(result.slept.reduce(0, +)))
    }

    @Test("a change already there at the first look, 40 ms in, still takes a moment to settle")
    func earlyChange() async {
        let result = await wait([Self.a, Self.b, Self.b])
        #expect(result.change == .changedAndSettled)
        #expect(result.slept == [40, 80, 80, 80, 80])
    }

    @Test("a change seen only in the last frame has not settled")
    func changedAtTheEnd() async {
        let result = await wait([Self.a, Self.a, Self.b], timeoutMs: 120)
        #expect(result.change == .stillChanging)
    }

    @Test("frames that cannot be read, at the start or later: unavailable, at once")
    func unavailable() async {
        let clock = FakeClock(), slept = SleepLog()
        let settler = FrameSettlerTests().settler(FakeCapturer(failing: true), clock: clock, slept: slept)
        #expect(await settler.waitForChange(timeoutMs: 1500) == .unavailable)
        #expect(slept.values.isEmpty)
        let later = await wait([Self.a, Self.a], repeatLast: false)
        #expect(later.change == .unavailable)
        #expect(later.slept == [40, 80])
    }

    @Test("a zero timeout returns at once, with no capture")
    func zeroTimeout() async {
        let result = await wait([Self.a], timeoutMs: 0)
        #expect(result.change == .unchanged)
        #expect(result.captures == 0)
    }

    @Test("a cancelled caller returns at once from the pause between frames")
    func cancelledWhileWaiting() async {
        let settler = FrameSettler(
            capturer: FakeCapturer(frames: [Self.a]), pollIntervalMs: 60_000,
            clock: { ProcessInfo.processInfo.systemUptime },
            sleep: { try? await Task.sleep(nanoseconds: UInt64($0) * 1_000_000) }
        )
        let waiting = Task { await settler.waitForChange(timeoutMs: 60_000) }
        try? await Task.sleep(nanoseconds: 20_000_000)
        waiting.cancel()
        #expect(await waiting.value == .unavailable)
    }

    @Test("a cancelled caller does not wait for a capture that is taking long", .timeLimit(.minutes(1)))
    func cancelledWhileCapturing() async {
        let capturer = StuckCapturer()
        let waiting = Task { await FrameSettler(capturer: capturer).waitForChange(timeoutMs: 60_000) }
        await capturer.started()
        waiting.cancel()
        #expect(await waiting.value == .unavailable)
        capturer.release()
    }
}

/// Another capturer's frames, each announced: a test moves its clock by what a capture takes.
private final class SlowCapturer: ScreenCapturing {
    private let capturer: FakeCapturer
    private let onCapture: @Sendable () -> Void

    init(_ capturer: FakeCapturer, onCapture: @escaping @Sendable () -> Void) {
        self.capturer = capturer
        self.onCapture = onCapture
    }

    func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        onCapture()
        return try await capturer.captureFrame(maxLongEdge: maxLongEdge)
    }
}

/// A capture that ignores cancellation and ends only when released.
private final class StuckCapturer: ScreenCapturing, @unchecked Sendable {
    private let begun = AsyncStream<Void>.makeStream()
    private let end = AsyncStream<Void>.makeStream()

    func started() async { for await _ in begun.stream { return } }
    func release() { end.continuation.finish() }

    func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        begun.continuation.yield()
        let stream = end.stream
        await Task.detached { for await _ in stream {} }.value
        throw FakeCaptureError.unavailable
    }
}

final class SleepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [Int] = []
    func append(_ ms: Int) { lock.lock(); log.append(ms); lock.unlock() }
    var values: [Int] { lock.lock(); defer { lock.unlock() }; return log }
}
