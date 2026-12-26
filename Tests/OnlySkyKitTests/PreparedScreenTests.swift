// While the addressee judge thinks about a likely order, the table and the first screenshot are made ready
// in memory. Nothing of them leaves the Mac before the verdict, and they go with the sentence, or when no longer good.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// A likely order for the planner, with no conversation open.
private let order = "cerca voli per Roma"
private let tableMs = 150
private let captureMs = 120

/// A capturer that takes `captureMs` on the session's clock, and may be held.
private final class TimedCapturer: FakeCapturer, @unchecked Sendable {
    private let clock: Locked<Date>
    private let hold: Latch?
    private let displays: Locked<DisplayLayout>
    let cancelled = Locked(0)

    init(clock: Locked<Date>, hold: Latch?, fails: Bool, displays: Locked<DisplayLayout>) {
        self.clock = clock
        self.displays = displays
        self.hold = hold
        super.init(frame: fails ? nil : PlannerSample.frame)
    }

    override func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        let frame = try await super.captureFrame(maxLongEdge: maxLongEdge)
        if captures == 1, let hold { await hold.wait() }
        if Task.isCancelled { cancelled.withLock { $0 += 1 } }
        clock.withLock { $0 = $0.addingTimeInterval(Double(captureMs) / 1_000) }
        // Always of the main display: where the window goes afterwards is up to the test.
        return CapturedFrame(
            jpeg: frame.jpeg, pixelWidth: frame.pixelWidth, pixelHeight: frame.pixelHeight, pointsPerPixel: frame.pointsPerPixel,
            takenAt: frame.takenAt, displays: displays.current
        )
    }
}

/// A judge that runs `thinking` before its verdict and notes when it gave it.
private final class TimedJudge: AddresseeJudging, @unchecked Sendable {
    let verdict: AddresseeVerdict
    let clock: Locked<Date>
    let thinking: @Sendable () async -> Void
    let gaveAt = Locked<Date?>(nil)

    init(_ verdict: AddresseeVerdict, clock: Locked<Date>, thinking: @escaping @Sendable () async -> Void) {
        self.verdict = verdict
        self.clock = clock
        self.thinking = thinking
    }

    func judge(transcript: String, recentTurns: String?) async -> AddresseeJudgement {
        await thinking()
        gaveAt.withLock { $0 = clock.current }
        return AddresseeJudgement(verdict: verdict, usage: nil)
    }

    func judge(transcript: String, recentTurns: String?, peopleTalking: Bool) async -> AddresseeJudgement {
        await judge(transcript: transcript, recentTurns: recentTurns)
    }
}

@Suite("The screen made ready while the judge thinks")
struct PreparedScreenTests {
    private struct Mac {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let front = Locked(PlannerSample.snapshot())
        let secure = Locked(false)
        let startedAt = Locked<Date?>(nil)
        let displays = Locked(DisplayLayout([PlannerSample.mainDisplay]))
        let window = Locked(CGRect(x: 0, y: 0, width: 520, height: 320))
    }

    private struct FrontOf: FrontWindowLocating {
        let front: Locked<UISnapshot>
        let window: Locked<CGRect>
        func frontWindow() async -> FrontWindow? {
            FrontWindow(bundleID: front.current.bundleID, appName: front.current.appName, frame: window.current)
        }
    }

    private struct Setup {
        let rig: ListeningRig
        let capturer: TimedCapturer
        let planner: FakePlanner
        let judge: TimedJudge
        let mac: Mac
        /// Session clock from the verdict to the planner's start, in milliseconds.
        var waitedMs: Int? {
            guard let from = judge.gaveAt.current, let to = mac.startedAt.current else { return nil }
            return Int((to.timeIntervalSince(from) * 1_000).rounded())
        }
    }

    private func setup(
        _ sentence: String = order, verdict: AddresseeVerdict = .forAssistant, mac: Mac = Mac(), knowsFront: Bool = true, observations: Bool = true,
        capped: Bool = false, hold: Latch? = nil, fails: Bool = false, steps: [FakePlanner.Step] = [], mode: ExecutionMode = .act,
        responder: FakeResponder? = FakeResponder([.text("Bene.")]), thinking: @escaping @Sendable (Mac, FakeCapturer) async -> Void = { _, _ in }
    ) async throws -> Setup {
        let clock = mac.clock
        let capturer = TimedCapturer(clock: clock, hold: hold, fails: fails, displays: mac.displays)
        let judge = TimedJudge(verdict, clock: clock) { await thinking(mac, capturer) }
        let planner = FakePlanner([.call { mac.startedAt.withLock { $0 = clock.current } }] + steps, outcome: .done(summary: "Ecco."))
        let ledger = MonthlyLedger(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("prepared-\(UUID().uuidString)"),
            now: { Date(timeIntervalSince1970: 1_000_000) }, calendar: Calendar(identifier: .gregorian)
        )
        let rig = try await ListeningRig.make(
            [sentence], judge: judge, mode: mode,
            reader: FakeReader { _ in
                clock.withLock { $0 = $0.addingTimeInterval(Double(tableMs) / 1_000) }
                return mac.front.current
            },
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()), displays: { mac.displays.current }),
            clock: clock,
            monthlyLedger: capped ? ledger : nil, monthlyCapUSD: capped ? 0 : nil, spokenReplies: false, capturer: capturer, responder: responder,
            secureInput: SecureInputProbe { mac.secure.current }, plannerObservations: observations,
            frontWindow: knowsFront ? FrontOf(front: mac.front, window: mac.window) : nil
        )
        return Setup(rig: rig, capturer: capturer, planner: planner, judge: judge, mac: mac)
    }

    /// The judge waits until the first screenshot is ready, then `ms` more pass.
    private static func ready(_ ms: Int = 0) -> @Sendable (Mac, FakeCapturer) async -> Void {
        { mac, capturer in
            let before = mac.clock.current
            _ = await eventually { capturer.captures == 1 && mac.clock.current > before }
            mac.clock.withLock { $0 = $0.addingTimeInterval(Double(ms) / 1_000) }
        }
    }

    private func finished(_ setup: Setup) async -> Bool {
        await eventually { setup.rig.session.state == .idle && (!setup.rig.events.records.isEmpty || !setup.rig.events.ignoredSpeech.isEmpty) }
    }

    @Test("Judged for OnlySky: the planner starts at once on what is ready, instead of two tables and a capture later")
    func saves() async throws {
        let quick = try await setup(thinking: Self.ready(600))
        await quick.rig.hear(0)
        #expect(await finished(quick))
        #expect(quick.planner.runs.map(\.goal) == [order])
        #expect(quick.waitedMs == 0)
        #expect(quick.rig.harness.reader.calls == 1 && quick.capturer.captures == 1)
        #expect(quick.capturer.longEdges == [PlannerEscalation.captureLongEdge])
        let screen = try #require(quick.planner.observations.first ?? nil)
        #expect(screen.frame.jpeg == PlannerSample.frame.jpeg)
        #expect(screen.screenText == ObservationText.render(PlannerSample.snapshot()))

        // As it was: with no way to tell which app is in front nothing is made ready.
        let slow = try await setup(knowsFront: false)
        await slow.rig.hear(0)
        #expect(await finished(slow))
        #expect(slow.waitedMs == 2 * tableMs + captureMs)
        #expect(slow.rig.harness.reader.calls == 3 && slow.capturer.captures == 1)
    }

    @Test("Nothing leaves the Mac before the verdict; the capture still running then is waited for, not made twice")
    func inFlight() async throws {
        let (verdict, capture) = (Latch(), Latch())
        let setup = try await setup(hold: capture) { _, _ in await verdict.wait() }
        setup.rig.listener.hear(0)
        #expect(await eventually { setup.capturer.captures == 1 })
        #expect(setup.planner.runs.isEmpty && setup.rig.events.records.isEmpty)
        verdict.signal()
        #expect(await eventually { setup.rig.session.state != .idle })
        #expect(setup.planner.runs.isEmpty)
        capture.signal()
        #expect(await finished(setup))
        #expect(setup.capturer.captures == 1 && setup.rig.harness.reader.calls == 1)
        #expect((setup.planner.observations.first ?? nil) != nil)
    }

    @Test("Dropped with the sentence", arguments: [AddresseeVerdict.notForAssistant, .conversation])
    func dropped(verdict: AddresseeVerdict) async throws {
        let capture = Latch()
        // An order runs even if the judge calls it talk: only talk is dropped with a word of its own.
        let said = verdict == .conversation ? "secondo te questa pagina è chiara" : order
        let setup = try await setup(said, verdict: verdict, hold: capture) { _, capturer in _ = await eventually { capturer.captures == 1 } }
        await setup.rig.hear(0)
        #expect(await finished(setup))
        #expect(setup.planner.runs.isEmpty)
        capture.signal()
        #expect(await eventually { setup.capturer.cancelled.current == 1 })
        #expect(setup.rig.harness.journal.records.count == (verdict == .conversation ? 1 : 0))
    }

    @Test("Over 1.5 s old, another app in front, secure input: looked at again, under the usual rules", arguments: ["old", "app", "secure"])
    func noLongerGood(what: String) async throws {
        let other = PlannerSample.snapshot(app: "Mail", bundleID: "com.apple.mail")
        let setup = try await setup { mac, capturer in
            await Self.ready(what == "old" ? 1_400 : 0)(mac, capturer)
            if what == "app" { mac.front.withLock { $0 = other } }
            if what == "secure" { mac.secure.withLock { $0 = true } }
        }
        await setup.rig.hear(0)
        #expect(await finished(setup))
        if what == "secure" {
            #expect(setup.planner.runs.isEmpty && setup.capturer.captures == 1)
            return
        }
        #expect(setup.capturer.captures == 2 && setup.rig.harness.reader.calls == 3)
        #expect(setup.waitedMs == 2 * tableMs + captureMs)
        let screen = try #require(setup.planner.observations.first ?? nil)
        #expect(screen.screenText == ObservationText.render(what == "app" ? other : PlannerSample.snapshot()))
    }

    @Test("The window went to another display, or a display came or went: that picture is not of where the window is, or its place is unknown", arguments: [
        "moved", "plugged", "unplugged", "stayed",
    ])
    func otherDisplay(what: String) async throws {
        let (main, right) = (PlannerSample.mainDisplay, CGRect(x: 1_280, y: 0, width: 1_920, height: 1_080))
        let mac = Mac()
        if what != "plugged" { mac.displays.withLock { $0 = DisplayLayout([main, right]) } }
        let setup = try await setup(mac: mac) { mac, capturer in
            await Self.ready()(mac, capturer)
            switch what {
            case "moved": mac.window.withLock { $0 = CGRect(x: 1_500, y: 100, width: 520, height: 320) }
            case "plugged": mac.displays.withLock { $0 = DisplayLayout([main, right]) }
            case "unplugged": mac.displays.withLock { $0 = DisplayLayout([main]) }
            default: mac.window.withLock { $0 = CGRect(x: 100, y: 100, width: 520, height: 320) } // moved, on the same one
            }
        }
        await setup.rig.hear(0)
        #expect(await finished(setup))
        #expect(setup.capturer.captures == (what == "stayed" ? 1 : 2))
        let screen = try #require(setup.planner.observations.first ?? nil)
        #expect(screen.frame.displays == mac.displays.current)
    }

    @Test("Never made ready: an excluded app, a window off the screen, secure input, an empty table", arguments: ["excluded", "display", "secure", "empty"])
    func never(what: String) async throws {
        let mac = Mac()
        switch what {
        case "excluded": mac.front.withLock { $0 = PlannerSample.snapshot(app: "1Password", bundleID: "com.1password.1password") }
        case "display": mac.front.withLock { $0 = PlannerSample.snapshot(elements: [element(1, "AXButton", "Salva", x: 5_000, y: 100, width: 80, height: 30)]) }
        case "empty": mac.front.withLock { $0 = PlannerSample.snapshot(elements: []) }
        default: mac.secure.withLock { $0 = true }
        }
        let seen = Locked(-1)
        let setup = try await setup(verdict: .notForAssistant, mac: mac) { _, capturer in
            for _ in 0..<50 { await Task.yield() }
            seen.withLock { $0 = capturer.captures }
        }
        await setup.rig.hear(0)
        #expect(await finished(setup))
        #expect(seen.current == 0 && setup.capturer.captures == 0)
    }

    @Test("Nor for a doubtful sentence, talk, a command in the sentence, observations off, the monthly cap", arguments: ["unsure", "talk", "trailing", "off", "cap"])
    func notNeeded(what: String) async throws {
        let sentence = switch what {
        case "unsure": "E l'hai montato tu?"
        case "talk": "OnlySky, come stai?"
        case "trailing": trailingFirefox
        default: order
        }
        let setup = try await setup(sentence, verdict: .notForAssistant, observations: what != "off", capped: what == "cap") { _, _ in
            for _ in 0..<50 { await Task.yield() }
        }
        await setup.rig.hear(0)
        #expect(await finished(setup))
        #expect(setup.capturer.captures == 0)
    }

    @Test("A capture that fails changes nothing: the planner looks for itself")
    func fails() async throws {
        let setup = try await setup(fails: true)
        await setup.rig.hear(0)
        #expect(await finished(setup))
        #expect(setup.planner.runs.count == 1)
        #expect(setup.planner.observations.count == 1 && (setup.planner.observations.first ?? nil) == nil)
    }

    @Test("Actions are still judged on a table of their own, against what the model saw")
    func freshForActions() async throws {
        let setup = try await setup(steps: [.perform(PlannerSample.onSalva)], thinking: Self.ready())
        await setup.rig.hear(0)
        #expect(await finished(setup))
        #expect(setup.rig.harness.reader.calls == 2)
        #expect(setup.rig.harness.actor.performed == [PlannerSample.onSalva])

        // The screen changed after the shot. Another app: the planner is told to look again. Another button at that point: the
        // gate judges the one that is there now.
        let mail = PlannerSample.snapshot(app: "Mail", bundleID: "com.apple.mail")
        let pay = PlannerSample.snapshot(elements: [element(1, "AXButton", "Paga", x: 200, y: 200, width: 80, height: 30)])
        for (changed, asked) in [(mail, 0), (pay, 1)] {
            let mac = Mac()
            let after = try await self.setup(
                mac: mac, steps: [.call { mac.front.withLock { $0 = changed } }, .perform(PlannerSample.onSalva)], thinking: Self.ready()
            )
            await after.rig.hear(0)
            #expect(await finished(after))
            #expect(after.rig.harness.actor.performed.isEmpty)
            #expect(after.rig.harness.confirmer.asked.count == asked)
            #expect((after.planner.results.first == .performed(.staleTarget)) == (asked == 0))
        }
    }
}
