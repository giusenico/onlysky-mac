// A short tap on the talk key (down → up in under 300 ms) toggles continuous listening; a hold stays
// push-to-talk exactly as before. The tiny capture a tap started is discarded through Kit's existing cancel
// path: the tap's `talkUp` becomes `talkCancelled`.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyAppCore

@Suite("Talk key: tap vs hold")
struct TalkTapFilterTests {
    private func run(_ events: [(InputEvent, TimeInterval)]) -> [TalkTapFilter.Output] {
        var filter = TalkTapFilter()
        return events.flatMap { filter.process($0.0, at: $0.1) }
    }

    @Test("The threshold is a named 300 ms")
    func threshold() {
        #expect(TalkTapFilter.tapThreshold == 0.3)
    }

    @Test("Under 300 ms is a tap: the up becomes a cancel, and the tap is reported after it")
    func tap() {
        #expect(run([(.talkDown, 10), (.talkUp, 10.299)]) == [.forward(.talkDown), .forward(.talkCancelled), .tap])
        #expect(run([(.talkDown, 10), (.talkUp, 10)]) == [.forward(.talkDown), .forward(.talkCancelled), .tap])
    }

    @Test("300 ms or more is a hold: push-to-talk exactly as before")
    func hold() {
        #expect(run([(.talkDown, 10), (.talkUp, 10.3)]) == [.forward(.talkDown), .forward(.talkUp)])
        // Exactly the threshold (no rounding: 0.3 − 0 is 0.3) is a hold.
        #expect(run([(.talkDown, 0), (.talkUp, TalkTapFilter.tapThreshold)]) == [.forward(.talkDown), .forward(.talkUp)])
        #expect(run([(.talkDown, 10), (.talkUp, 14)]) == [.forward(.talkDown), .forward(.talkUp)])
    }

    @Test("A chord (talkCancelled) ends the hold: no tap, and a stray up later is passed on untouched")
    func chord() {
        #expect(run([(.talkDown, 10), (.talkCancelled, 10.05), (.talkUp, 10.1)])
            == [.forward(.talkDown), .forward(.talkCancelled), .forward(.talkUp)])
    }

    @Test("Other events pass through and do not disturb a hold; two taps are two toggles")
    func others() {
        #expect(run([(.talkDown, 1), (.userActivity, 1.1), (.doubleEscape, 1.15), (.talkUp, 1.2)])
            == [.forward(.talkDown), .forward(.userActivity), .forward(.doubleEscape), .forward(.talkCancelled), .tap])
        #expect(run([(.talkUp, 5)]) == [.forward(.talkUp)])
        let two = run([(.talkDown, 1), (.talkUp, 1.1), (.talkDown, 2), (.talkUp, 2.1)])
        #expect(two.filter { $0 == .tap }.count == 2)
    }
}

/// An input monitor driven by the test.
final class FakeInputMonitor: InputMonitoring, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<InputEvent>.Continuation?
    private var starts = 0
    private var stops = 0

    var startCount: Int { lock.withLock { starts } }
    var stopCount: Int { lock.withLock { stops } }

    func start() throws -> AsyncStream<InputEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: InputEvent.self)
        lock.withLock {
            starts += 1
            self.continuation = continuation
        }
        return stream
    }

    func stop() {
        lock.withLock {
            stops += 1
            continuation?.finish()
            continuation = nil
        }
    }

    func send(_ event: InputEvent) {
        _ = lock.withLock { continuation?.yield(event) }
    }
}

/// A clock the test sets by hand, read from the monitor's pump.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 0
    var now: TimeInterval {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

@Suite("Talk key: the monitor Kit sees")
struct TalkTapInputMonitorTests {
    private final class Taps: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func add() { lock.withLock { count += 1 } }
    }

    @Test("A tap reaches Kit as down + cancel and calls onTap once; a hold reaches Kit unchanged")
    func passesThrough() async throws {
        let inner = FakeInputMonitor()
        let clock = FakeClock()
        let taps = Taps()
        let monitor = TalkTapInputMonitor(inner: inner, clock: { clock.now }, onTap: { taps.add() })
        let stream = try monitor.start()
        var iterator = stream.makeAsyncIterator()

        clock.now = 1
        inner.send(.talkDown)
        #expect(await iterator.next() == .talkDown)
        clock.now = 1.1
        inner.send(.talkUp)
        #expect(await iterator.next() == .talkCancelled)

        clock.now = 5
        inner.send(.talkDown)
        #expect(await iterator.next() == .talkDown)
        clock.now = 6
        inner.send(.talkUp)
        #expect(await iterator.next() == .talkUp)
        #expect(taps.value == 1)

        monitor.stop()
        #expect(inner.stopCount == 1)
        #expect(await iterator.next() == nil)
    }

    @Test("Started again (Kit restarts the monitor): the new stream works, the inner monitor restarts too")
    func restart() async throws {
        let inner = FakeInputMonitor()
        let monitor = TalkTapInputMonitor(inner: inner, clock: { 0 }, onTap: {})
        _ = try monitor.start()
        let second = try monitor.start()
        var iterator = second.makeAsyncIterator()
        inner.send(.doubleEscape)
        #expect(await iterator.next() == .doubleEscape)
        #expect(inner.startCount == 2)
        monitor.stop()
    }
}

@Suite("User activity: the owner's answer to a confirmation is not «you used mouse or keyboard»")
struct ConfirmationQuietWindowTests {
    @Test("Quiet while the panel is up and for 400 ms after the answer (the click / Esc key up, modifier release)")
    func window() {
        let clock = FakeClock()
        let quiet = ConfirmationQuietWindow(clock: { clock.now })
        #expect(ConfirmationQuietWindow.quietAfterAnswer == 0.4)
        clock.now = -2
        #expect(quiet.allowsActivity())
        quiet.confirmationShown()
        #expect(!quiet.allowsActivity())
        clock.now = 0                      // answered at 0: the boundary below is exact
        quiet.confirmationAnswered()
        clock.now = 0.399
        #expect(!quiet.allowsActivity())
        clock.now = ConfirmationQuietWindow.quietAfterAnswer
        #expect(quiet.allowsActivity())
        // A second panel shown inside the window keeps it quiet until its own answer.
        quiet.confirmationAnswered()
        quiet.confirmationShown()
        clock.now = 20
        #expect(!quiet.allowsActivity())
    }

    @Test("Only user activity is held back: talk key, double Esc and taps pass during the quiet window")
    func onlyActivity() async throws {
        let inner = FakeInputMonitor()
        let clock = FakeClock()
        let quiet = ConfirmationQuietWindow(clock: { clock.now })
        let monitor = TalkTapInputMonitor(inner: inner, clock: { clock.now }, quiet: quiet, onTap: {})
        let stream = try monitor.start()
        var iterator = stream.makeAsyncIterator()

        clock.now = 1
        quiet.confirmationShown()
        inner.send(.userActivity)          // the the click key down: held back
        quiet.confirmationAnswered()
        clock.now = 1.25
        inner.send(.userActivity)          // key up / ⌘ release: held back
        inner.send(.escapePressed)         // a physical Esc is never held back (it closes the reply)
        #expect(await iterator.next() == .escapePressed)
        inner.send(.doubleEscape)          // the kill switch always passes
        #expect(await iterator.next() == .doubleEscape)
        clock.now = 1.5
        inner.send(.userActivity)          // a real click afterwards counts again
        #expect(await iterator.next() == .userActivity)
        inner.send(.talkDown)
        #expect(await iterator.next() == .talkDown)
        monitor.stop()
    }
}

@Suite("Talk-key filter: Esc")
struct TalkTapEscapeTests {
    @Test("A physical Esc is forwarded unchanged, alone or before the double Esc, and never ends a talk hold")
    func escapeForwarded() {
        var filter = TalkTapFilter()
        #expect(filter.process(.escapePressed, at: 1) == [.forward(.escapePressed)])
        #expect(filter.process(.escapePressed, at: 1.2) == [.forward(.escapePressed)])
        #expect(filter.process(.doubleEscape, at: 1.2) == [.forward(.doubleEscape)])
        // During a hold: forwarded, and the hold still ends as a hold (not as a tap).
        #expect(filter.process(.talkDown, at: 2) == [.forward(.talkDown)])
        #expect(filter.process(.escapePressed, at: 2.1) == [.forward(.escapePressed)])
        #expect(filter.process(.talkUp, at: 3) == [.forward(.talkUp)])
    }
}
