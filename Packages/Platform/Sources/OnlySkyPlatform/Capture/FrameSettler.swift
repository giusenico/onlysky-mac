import Foundation
import OnlySkyContract

/// `ScreenSettling` from low-resolution frames: settled when two consecutive frames are nearly
/// identical, polling every ~80 ms until the timeout, the first time sooner. `ScreenChangeWaiting` from the
/// finer frames: waits for the screen to differ from what it showed at the start, even by little, then to be still.
public struct FrameSettler: ScreenSettling, ScreenChangeWaiting {
    static let defaultPollIntervalMs = 80
    /// The pause before the second frame.
    static let firstPollMs = 40
    static let defaultSampleLongEdge = 160
    /// Above this fraction of changed pixels two frames differ.
    static let defaultMaxChangedFraction = 0.005
    /// Frames to wait with are compared on a finer grid, about 6 points to a pixel on a laptop's screen: a chess piece that moves, a
    /// message that comes in, are a few dozen pixels of it and nothing of the coarse one.
    static let watchedLongEdge = 320
    static let watchedWidth = 256
    static let watchedHeight = 160
    /// 24 pixels of that grid, some 30×30 points: more than a caret, the clock or a small spinner.
    static let defaultMaxWatchedFraction = 24.0 / Double(watchedWidth * watchedHeight)
    /// A change is over once the screen has been still this long.
    static let stillMs = 320
    /// How long to wait when frames cannot be captured at all (no permission): a short fixed pause.
    static let unavailableFallbackMs = 250

    let capturer: ScreenCapturing
    let pollIntervalMs: Int
    let sampleLongEdge: Int
    let maxChangedFraction: Double
    let maxWatchedFraction: Double
    let clock: @Sendable () -> TimeInterval
    let sleep: @Sendable (Int) async -> Void

    public init(capturer: ScreenCapturing) {
        self.init(capturer: capturer, clock: { ProcessInfo.processInfo.systemUptime }, sleep: { ms in
            try? await Task.sleep(nanoseconds: UInt64(max(ms, 0)) * 1_000_000)
        })
    }

    init(
        capturer: ScreenCapturing,
        pollIntervalMs: Int = FrameSettler.defaultPollIntervalMs,
        sampleLongEdge: Int = FrameSettler.defaultSampleLongEdge,
        maxChangedFraction: Double = FrameSettler.defaultMaxChangedFraction,
        maxWatchedFraction: Double = FrameSettler.defaultMaxWatchedFraction,
        clock: @escaping @Sendable () -> TimeInterval,
        sleep: @escaping @Sendable (Int) async -> Void
    ) {
        self.capturer = capturer
        self.pollIntervalMs = pollIntervalMs
        self.sampleLongEdge = sampleLongEdge
        self.maxChangedFraction = maxChangedFraction
        self.maxWatchedFraction = maxWatchedFraction
        self.clock = clock
        self.sleep = sleep
    }

    public func waitForSettle(timeoutMs: Int) async -> Bool {
        guard timeoutMs > 0 else { return false }
        let start = clock()
        let deadline = start + Double(timeoutMs) / 1000
        guard var previous = await sample(within: timeoutMs) else {
            // No frames (no Screen Recording permission, no display): a short pause, "not settled".
            await sleep(min(timeoutMs, Self.unavailableFallbackMs))
            return false
        }
        // The first two frames can already mean "settled", so they must be a poll interval apart: closer, an app
        // about to answer the last action, or a slow animation, looks still. Capturing takes part of that time
        // (about 40 ms on an M4 Pro), and only the rest is waited for.
        var pauseMs = min(pollIntervalMs, max(Self.firstPollMs, pollIntervalMs - Int(((clock() - start) * 1000).rounded())))
        while !Task.isCancelled {
            let remainingMs = Int(((deadline - clock()) * 1000).rounded(.up))
            guard remainingMs > 0 else { return false }
            await sleep(min(pauseMs, remainingMs))
            pauseMs = pollIntervalMs
            guard let current = await sample(within: remainingMs) else { return false }
            if current.changedFraction(comparedTo: previous) <= maxChangedFraction { return true }
            previous = current
        }
        return false
    }

    /// Every frame is compared with the one taken when the wait starts (so a slow change is seen, however
    /// small from one frame to the next); after a difference, returns once the screen has been still for `stillMs`.
    /// Something that appears and goes away counts as a change. Unlike `waitForSettle`, when frames cannot
    /// be read it does not pause: `.unavailable` at once, and the caller decides how long to wait. Like it, a
    /// cancelled caller returns at once, even during a capture. A timeout of 0 or less is `.unchanged`.
    public func waitForChange(timeoutMs: Int) async -> ScreenChange {
        await watch(timeoutMs: timeoutMs, stillMs: Self.stillMs, needsChange: true)
    }

    public func waitForStillness(ms: Int, timeoutMs: Int) async -> ScreenChange {
        await watch(timeoutMs: timeoutMs, stillMs: ms, needsChange: false)
    }

    private func watch(timeoutMs: Int, stillMs: Int, needsChange: Bool) async -> ScreenChange {
        guard timeoutMs > 0 else { return .unchanged }
        let deadline = clock() + Double(timeoutMs) / 1000
        guard let first = await sample(within: timeoutMs, fine: true) else { return .unavailable }
        // What the screen has been showing without moving, and since when.
        var (resting, since) = (first, clock())
        var changed = !needsChange
        // The first look can be sooner whatever a capture takes: it can only find a change, never settle one.
        var pauseMs = min(pollIntervalMs, Self.firstPollMs)
        while !Task.isCancelled {
            let remainingMs = Int(((deadline - clock()) * 1000).rounded(.up))
            guard remainingMs > 0 else { return changed ? .stillChanging : .unchanged }
            await sleep(min(pauseMs, remainingMs))
            pauseMs = pollIntervalMs
            guard !Task.isCancelled, let current = await sample(within: remainingMs, fine: true) else { return .unavailable }
            changed = changed || current.changedFraction(comparedTo: first) > maxWatchedFraction
            if current.changedFraction(comparedTo: resting) > maxWatchedFraction {
                (resting, since) = (current, clock())
            } else if changed, Int(((clock() - since) * 1000).rounded()) >= stillMs {
                return .changedAndSettled
            }
        }
        return .unavailable
    }

    /// `sample()`, or nil once `milliseconds` are over or the caller is cancelled: a capture under way cannot be stopped, so it
    /// is left to finish on its own.
    private func sample(within milliseconds: Int, fine: Bool = false) async -> LumaFrame? {
        await TimeLimit.within(milliseconds: milliseconds) { await sample(fine: fine) } ?? nil
    }

    private func sample(fine: Bool) async -> LumaFrame? {
        guard let frame = try? await capturer.captureFrame(maxLongEdge: fine ? Self.watchedLongEdge : sampleLongEdge) else { return nil }
        return fine
            ? LumaFrame(jpeg: frame.jpeg, width: Self.watchedWidth, height: Self.watchedHeight, origin: frame.origin)
            : LumaFrame(jpeg: frame.jpeg, origin: frame.origin)
    }
}
