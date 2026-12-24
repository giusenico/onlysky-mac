// OnlySkyKit — the screen seen before anybody speaks.
//
// While listening is on the session keeps the latest look at the screen: the element table of the app in front and, when a planner could
// be shown it, the screenshot. One look, in memory: a new one replaces it, and nothing of it is written, logged or sent from here. What
// is said finds it ready (`Session.readyLook`): the label it may name, the screen its turn starts with.
//
// It looks as soon as listening starts, when another app comes in front and when somebody starts speaking; then every
// `screenWatchSpeakingMs` while they speak, and otherwise (or while people talk among themselves) every `screenWatchIdleMs`, slower and
// slower while nothing changes.
//
// It never looks, and forgets what it saw, while secure keyboard input is on, with an excluded app, OnlySky's own window or the lock
// screen in front (asked before anything is read) or with the display off. While a turn runs, a voice is learned or the board draws it
// does not look either: a turn looks for itself. It goes with listening.
//
// No action is judged on it: each has its own fresh table (`TurnRun+Act`).
import Foundation
import OnlySkyContract
import OnlySkyCore

/// One look at the screen.
struct ScreenLook: Sendable {
    let table: UISnapshot
    /// When the table was read: the frame is newer.
    let readAt: Date
    var frame: CapturedFrame?
}

/// The latest look, and the task that takes it.
final class ScreenWatch: Sendable {
    struct Seen: Sendable {
        let look: ScreenLook
        /// The window in front before the table was read, and still after the frame.
        let front: FrontWindow
    }

    private struct State {
        var seen: Seen?
        var watching: Task<Void, Never>?
        var isOver = false
    }

    private let state = LockedState(State())

    deinit { state.withLock { $0.watching }?.cancel() }

    var seen: Seen? { state.withLock { $0.seen } }

    /// Nothing is kept once it is over: a look may end after that.
    func keep(_ seen: Seen?) { state.withLock { if !$0.isOver { $0.seen = seen } } }

    func run(_ watching: Task<Void, Never>) { state.withLock { $0.watching = watching } }

    func stop() {
        state.withLock { state -> Task<Void, Never>? in
            state.isOver = true
            state.seen = nil
            defer { state.watching = nil }
            return state.watching
        }?.cancel()
    }
}

/// When the next look is due.
struct ScreenPace {
    private var last: (at: Date, front: FrontWindow, segment: Int?)?
    private var idleMs = 0

    /// `segment`: the sentence being spoken now.
    func isDue(front: FrontWindow, segment: Int?, now: Date, timing: SessionTiming) -> Bool {
        guard let last, last.front.bundleID == front.bundleID, segment == nil || segment == last.segment else { return true }
        let quick = segment != nil || last.front != front
        let ms = now.timeIntervalSince(last.at) * 1_000
        return ms < 0 || ms >= Double(quick ? timing.screenWatchSpeakingMs : max(idleMs, timing.screenWatchIdleMs))
    }

    /// `changed`: this look shows something else than the one before.
    mutating func looked(at now: Date, front: FrontWindow, segment: Int?, changed: Bool, timing: SessionTiming) {
        idleMs = changed ? timing.screenWatchIdleMs : min(max(idleMs, timing.screenWatchIdleMs) * 2, timing.screenWatchIdleMaxMs)
        last = (now, front, segment)
    }

    mutating func startAgain() { self = ScreenPace() }
}

extension Session {
    /// In front while the screen is locked.
    private static let lockScreens: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]

    /// Whose elements and windows are never looked at.
    var neverLookedAt: Set<String> { deps.gate.policy.offLimitsBundleIDs }

    /// Starts watching for the listening session `generation`; nil when it does not watch.
    func watchScreen(generation: Int) -> ScreenWatch? {
        guard deps.watchesScreen, let locator = deps.frontWindow else { return nil }
        let watch = ScreenWatch()
        let pollMs = timing.screenWatchPollMs
        watch.run(Task { [weak self, weak watch] in
            var pace = ScreenPace()
            while !Task.isCancelled {
                guard await self?.lookIfDue(watch, pace: &pace, locator: locator, generation: generation) == true else { return }
                // In real time, like the watchdog: the session clock decides when a look is due.
                try? await Task.sleep(for: .milliseconds(pollMs))
            }
        })
        return watch
    }

    /// False when this listening session is over.
    private func lookIfDue(
        _ watch: ScreenWatch?, pace: inout ScreenPace, locator: any FrontWindowLocating, generation: Int
    ) async -> Bool {
        guard let watch, isListening(generation) else { return false }
        let isFree = shared.withLock { !Self.turnRunning($0) && $0.enrolment == nil && $0.board?.isDrawing != true }
        guard isFree, let front = await frontToWatch(locator) else {
            watch.keep(nil)
            pace.startAgain()
            return true
        }
        let now = timing.now()
        // People talking among themselves, or a television, do not make it look faster.
        let segment = peopleTalking(now: now) ? nil : deps.continuousListener?.openSegmentID
        guard pace.isDue(front: front, segment: segment, now: now, timing: timing) else { return true }
        let before = watch.seen
        var look = (try? await deps.ui.snapshot(maxElements: timing.maxElements)).map { ScreenLook(table: $0, readAt: now) }
        if let table = look?.table, let edge = captureEdge(for: table) {
            look?.frame = try? await deps.capturer.captureFrame(maxLongEdge: edge)
        }
        // Another app may have come in front meanwhile, or a password field: then this look is worth nothing.
        guard let look, !look.table.elements.isEmpty, look.table.bundleID.caseInsensitiveCompare(front.bundleID) == .orderedSame,
              await frontToWatch(locator)?.bundleID == front.bundleID, !Task.isCancelled else {
            watch.keep(nil)
            pace.looked(at: now, front: front, segment: segment, changed: true, timing: timing)
            return true
        }
        watch.keep(ScreenWatch.Seen(look: look, front: front))
        noteWork(on: look.table)
        let changed = before.map {
            $0.look.table.elements != look.table.elements || $0.look.table.windowTitle != look.table.windowTitle || $0.front != front
        } ?? true
        pace.looked(at: now, front: front, segment: segment, changed: changed, timing: timing)
        return true
    }

    /// The window in front, if the screen may be looked at.
    private func frontToWatch(_ locator: any FrontWindowLocating) async -> FrontWindow? {
        guard !deps.secureInput.isEnabled, deps.screenIsOn?() ?? true, let front = await locator.frontWindow(), !front.bundleID.isEmpty,
              !CaptureGuard.isExcluded(front.bundleID, by: neverLookedAt.union(Self.lockScreens)) else { return nil }
        return front
    }

    /// The latest look, if it is what the screen shows as far as can be told without reading it: recent, the same window in the same
    /// place in front, secure input off.
    func readyLook() async -> ScreenLook? {
        guard let watch = shared.withLock({ $0.openMic.watch }), let locator = deps.frontWindow, let seen = watch.seen,
              timing.now().timeIntervalSince(seen.look.readAt) * 1_000 <= Double(timing.preparedScreenMaxAgeMs),
              await frontToWatch(locator) == seen.front else { return nil }
        return seen.look
    }

    /// The long edge of the screenshot the planner would start with, were `table` on screen; nil when it may not look.
    func captureEdge(for table: UISnapshot) -> Int? {
        guard plannerObservationsAllowed, let handler = deps.escalation else { return nil }
        return handler.firstCaptureEdge(for: table, excluding: neverLookedAt)
    }
}
