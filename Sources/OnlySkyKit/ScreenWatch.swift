// OnlySkyKit — the screen seen before anybody speaks.
//
// While listening is on the session keeps the latest look at the screen: the element table of the app in front and, when a planner could
// be shown it and somebody is speaking or the window is a new one, the screenshot. One look, in memory: a new one replaces it, and nothing
// of it is written, logged or sent from here. What is said finds it ready (`Session.readyLook`): the label it may name, the screen its turn
// starts with.
//
// It looks as soon as listening starts, when another app comes in front and when somebody starts speaking; then every
// `screenWatchSpeakingMs` while they speak, and otherwise (or while people talk among themselves) every `screenWatchIdleMs`, slower and
// slower while nothing changes, and slower still once nobody has spoken or touched the Mac for a while: the first word or key makes it
// look again.
//
// Between two looks it sleeps: what may change that wakes it (`ScreenWatch.wake`). Only a window that the owner opens or moves in the same
// app says nothing, so while their hands are at work, and while a turn runs, it checks every `screenWatchPollMs`.
//
// It never looks, and forgets what it saw, while secure keyboard input is on, with an excluded app, OnlySky's own window or the lock
// screen in front (asked before anything is read); with the display off or the Mac locked it does not even wake until that is over. While
// a turn runs, a voice is learned or the board draws it does not look either: a turn looks for itself. It goes with listening.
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
        /// It sleeps until the next look: it does not check by itself what the owner's hands do.
        var isQuiet = false
    }

    private let state = LockedState(State())
    let nap = Nap()

    deinit { state.withLock { $0.watching }?.cancel() }

    var seen: Seen? { state.withLock { $0.seen } }

    /// Nothing is kept once it is over: a look may end after that.
    func keep(_ seen: Seen?) { state.withLock { if !$0.isOver { $0.seen = seen } } }

    func run(_ watching: Task<Void, Never>) { state.withLock { $0.watching = watching } }

    /// What is in front, or how soon to look, may be another.
    func wake() { nap.wake() }

    /// A click or a key of the owner's: only the first one after a quiet time.
    func wakeForHands() {
        if state.withLock({ state in
            defer { state.isQuiet = false }
            return state.isQuiet
        }) { wake() }
    }

    func isQuiet(_ isQuiet: Bool) { state.withLock { $0.isQuiet = isQuiet } }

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

    /// How long until it is due, 0 when it is. `segment`: the sentence being spoken now. `isAlone`: nobody seems to be at the Mac.
    func msLeft(front: FrontWindow, segment: Int?, now: Date, isAlone: Bool = false, timing: SessionTiming) -> Double {
        guard let last, last.front.bundleID == front.bundleID, segment == nil || segment == last.segment else { return 0 }
        let quick = segment != nil || last.front != front
        let idle = min(max(idleMs, timing.screenWatchIdleMs), isAlone ? timing.screenWatchAloneMaxMs : timing.screenWatchIdleMaxMs)
        let ms = now.timeIntervalSince(last.at) * 1_000
        let left = Double(quick ? timing.screenWatchSpeakingMs : idle) - ms
        // Clocks are not that exact: less than half a millisecond is not worth another sleep.
        return ms < 0 || left < 0.5 ? 0 : left
    }

    /// `changed`: this look shows something else than the one before.
    mutating func looked(at now: Date, front: FrontWindow, segment: Int?, changed: Bool, timing: SessionTiming) {
        idleMs = changed ? timing.screenWatchIdleMs : min(max(idleMs, timing.screenWatchIdleMs) * 2, timing.screenWatchAloneMaxMs)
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
        (deps.continuousListener as? SpeechTelling)?.tellSpeech { [weak watch] in watch?.wake() }
        watch.run(Task { [weak self, weak watch, timing, nap = watch.nap] in
            var (pace, lastSign) = (ScreenPace(), timing.now())
            while !Task.isCancelled {
                switch await self?.lookIfDue(watch, pace: &pace, lastSign: &lastSign, locator: locator, generation: generation) ?? .over {
                case .ms(let ms): await nap.rest(.milliseconds(ms), timing.rest)
                case .untilWoken: await nap.rest(nil, timing.rest)
                case .over: return
                }
            }
        })
        return watch
    }

    /// How long the watch sleeps if nothing wakes it.
    private enum ScreenRest {
        case ms(Double), untilWoken
        /// This listening session has ended.
        case over
    }

    /// `lastSign`: when somebody last spoke or used the mouse or the keyboard.
    private func lookIfDue(
        _ watch: ScreenWatch?, pace: inout ScreenPace, lastSign: inout Date, locator: any FrontWindowLocating, generation: Int
    ) async -> ScreenRest {
        guard let watch, isListening(generation) else { return .over }
        watch.isQuiet(true)
        guard !screenIsDark else {
            watch.keep(nil)
            pace.startAgain()
            return .untilWoken
        }
        let (isFree, lastInput) = shared.withLock {
            (!Self.turnRunning($0) && $0.enrolment == nil && $0.board?.isDrawing != true && $0.dictation == nil, $0.alerts.lastInput)
        }
        // People talking among themselves, or a television, do not make it look faster.
        let segment = { [self] in peopleTalking(now: timing.now()) ? nil : deps.continuousListener?.openSegmentID }
        lastSign = max(lastSign, segment() == nil ? .distantPast : timing.now(), lastInput ?? .distantPast)
        let quietMs = timing.now().timeIntervalSince(lastSign) * 1_000
        let isAlone = quietMs >= Double(timing.screenWatchAloneAfterMs)
        let handsAreAtWork = lastInput.map { timing.now().timeIntervalSince($0) * 1_000 < Double(timing.screenWatchHandsMs) } ?? false
        let checksMs = isFree && !handsAreAtWork ? Double.infinity : Double(timing.screenWatchPollMs)
        if checksMs.isFinite { watch.isQuiet(false) }
        guard isFree, let front = await frontToWatch(locator) else {
            watch.keep(nil)
            pace.startAgain()
            // Only the hands leave a password field, and an app that is never looked at goes with a word of macOS.
            return .ms(min(checksMs, Double(isAlone ? timing.screenWatchAloneMaxMs : timing.screenWatchIdleMaxMs)))
        }
        func msLeft() -> Double { pace.msLeft(front: front, segment: segment(), now: timing.now(), isAlone: isAlone, timing: timing) }
        if msLeft() == 0 { await look(watch, at: front, segment: segment(), pace: &pace, locator: locator) }
        return .ms(max(1, min(checksMs, msLeft())))
    }

    private func look(
        _ watch: ScreenWatch, at front: FrontWindow, segment: Int?, pace: inout ScreenPace, locator: any FrontWindowLocating
    ) async {
        let now = timing.now()
        let before = watch.seen
        var look = (try? await deps.ui.snapshot(maxElements: timing.maxElements)).map { ScreenLook(table: $0, readAt: now) }
        // With nobody speaking and the same window in front the table will do: the first word asks for a new look, and a picture with it.
        if segment != nil || before?.front != front, let table = look?.table, let edge = captureEdge(for: table) {
            look?.frame = try? await deps.capturer.captureFrame(maxLongEdge: edge)
        }
        // Another app may have come in front meanwhile, or a password field: then this look is worth nothing.
        guard let look, !look.table.elements.isEmpty, look.table.bundleID.caseInsensitiveCompare(front.bundleID) == .orderedSame,
              await frontToWatch(locator)?.bundleID == front.bundleID, !Task.isCancelled else {
            watch.keep(nil)
            pace.looked(at: now, front: front, segment: segment, changed: true, timing: timing)
            return
        }
        watch.keep(ScreenWatch.Seen(look: look, front: front))
        noteWork(on: look.table)
        let changed = before.map {
            $0.look.table.elements != look.table.elements || $0.look.table.windowTitle != look.table.windowTitle || $0.front != front
        } ?? true
        pace.looked(at: now, front: front, segment: segment, changed: changed, timing: timing)
    }

    /// The window in front, if the screen may be looked at.
    func frontToWatch(_ locator: any FrontWindowLocating) async -> FrontWindow? {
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
