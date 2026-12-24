// A run of keys does not wait for the screen after each one. What the skipped settle was for is made up
// before anything that looks at the screen or lands on a point, and every key is still judged on a table of its own.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// What happened on the fake Mac, in order: "read" (the table), "settle 1500", "do", "shot", "zoom".
private final class Trace: ScreenSettling, @unchecked Sendable {
    let log = Locked<[String]>([])
    let clock: Locked<Date>
    let settles: Bool

    init(clock: Locked<Date>, settles: Bool) { (self.clock, self.settles) = (clock, settles) }

    func note(_ what: String) { log.withLock { $0.append(what) } }

    /// 120 ms: the least the real settler takes on a still screen (two frames of about 40 ms, 40 apart).
    func waitForSettle(timeoutMs: Int) async -> Bool {
        note("settle \(timeoutMs)")
        clock.withLock { $0 = $0.addingTimeInterval(0.12) }
        return settles
    }
}

private final class TraceCapturer: FakeCapturer, RegionCapturing, @unchecked Sendable {
    let trace: Trace
    init(_ trace: Trace) {
        self.trace = trace
        super.init(frame: PlannerSample.frame)
    }
    override func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        trace.note("shot")
        return try await super.captureFrame(maxLongEdge: maxLongEdge)
    }
    func captureRegion(_ region: CGRect, maxLongEdge: Int) async throws -> CapturedFrame? {
        trace.note("zoom")
        return PlannerSample.frame
    }
}

private func key(_ name: String, _ modifiers: Set<Modifier> = []) -> Action { .key(KeyChord(modifiers: modifiers, key: name)) }

@Suite("Fast runs of keys")
struct FastKeysTests {
    private static let down = key("down")

    private struct Rig {
        let harness: Harness
        let planner: FakePlanner
        let trace: Trace
        /// After the first screenshot.
        var steps: [String] { Array(trace.log.current.drop { $0 != "shot" }.dropFirst()) }
        var settles: [String] { trace.log.current.filter { $0.hasPrefix("settle") } }
    }

    private func run(
        _ steps: [FakePlanner.Step], tables: [UISnapshot] = [PlannerSample.snapshot()], settles: Bool = true, secureAfter: Int = .max,
        confirm: Bool = false
    ) async throws -> Rig {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let trace = Trace(clock: clock, settles: settles)
        let done = Locked(0)
        let planner = FakePlanner([.capture] + steps, outcome: .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act,
            reader: FakeReader { index in
                trace.note("read")
                return tables[min(index, tables.count - 1)]
            },
            actor: FakeActor(outcome: { _, _ in
                trace.note("do")
                done.withLock { $0 += 1 }
                return .ok
            }),
            confirm: confirm, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            clock: clock, capturer: TraceCapturer(trace), secureInput: SecureInputProbe { done.current >= secureAfter }, screen: trace
        )
        await harness.run(Sample.modelUtterance, advancingAfter: 0)
        return Rig(harness: harness, planner: planner, trace: trace)
    }

    @Test("Ten arrows: one settle instead of ten, a table for each")
    func run() async throws {
        let rig = try await run([.batch(Array(repeating: Self.down, count: 10))])
        #expect(rig.steps == Array(repeating: ["read", "do"], count: 10).flatMap { $0 } + ["settle 1500"])
        // 9 settles of at least 120 ms.
        let tookMs = Int((rig.harness.clock.current.timeIntervalSince1970 * 1_000).rounded()) - 1_000_000_000
        #expect(tookMs == 120)
    }

    @Test("Only plain keys, on both sides", arguments: [
        ([key("t", [.cmd]), key("down")], ["settle 1500", "settle 1500"]),
        ([key("down"), key("t", [.cmd])], ["settle 1500", "settle 1500"]),
        ([key("down"), key("a", [.ctrl])], ["settle 1500", "settle 1500"]),
        ([key("left", [.alt]), key("down")], ["settle 1500", "settle 1500"]),
        ([key("down", [.shift]), key("down", [.shift])], ["settle 1500"]),
        ([key("down"), .scroll(.down, amount: 2)], ["settle 1500", "settle 1500"]),
        ([.scroll(.down, amount: 2), key("down")], ["settle 1500", "settle 1500"]),
        ([key("down"), .wait(ms: 100)], ["settle 1500"]),
    ])
    func plainOnly(actions: [Action], settles: [String]) async throws {
        let rig = try await run([.batch(actions)])
        #expect(rig.settles == settles)
        #expect(rig.planner.results.allSatisfy { $0 == .performed(.ok) })
    }

    @Test("After typing, a key waits at most 250 ms; other actions as before")
    func afterTyping() async throws {
        let typed = Action.type(element: nil, text: "voli per Roma")
        #expect(try await run([.batch([typed, key("tab")])]).settles == ["settle 250", "settle 1500"])
        #expect(try await run([.batch([typed, key("a", [.cmd])])]).settles == ["settle 250", "settle 1500"])
        #expect(try await run([.batch([typed, typed])]).settles == ["settle 1500", "settle 1500"])
        #expect(try await run([.batch([typed])]).settles == ["settle 1500"])
        // A line break is a Return.
        #expect(try await run([.batch([.type(element: nil, text: "ciao\n"), key("tab")])]).settles == ["settle 1500", "settle 1500"])
    }

    @Test("Return and space act on what has the focus: a short settle before them, the whole one after", arguments: ["return", "Enter", "space"])
    func activation(name: String) async throws {
        #expect(try await run([.batch([key("tab"), key(name)])]).settles == ["settle 250", "settle 1500"])
        #expect(try await run([.batch([key(name), key("down")])]).settles.first == "settle 1500")
    }

    // MARK: - Made up for

    @Test("The next key never comes: the settle is made up before the table and the screenshot")
    func beforeAScreenshot() async throws {
        let rig = try await run([.performPlanning(Self.down, next: Self.down), .capture])
        #expect(rig.steps == ["read", "do", "settle 1500", "read", "shot"])
    }

    @Test("…before a zoom")
    func beforeAZoom() async throws {
        let rig = try await run([.performPlanning(Self.down, next: Self.down), .zoom(CGRect(x: 0, y: 0, width: 100, height: 100))])
        #expect(rig.steps == ["read", "do", "settle 1500", "read", "zoom"])
    }

    @Test("…before any other action, judged after it", arguments: [PlannerSample.onSalva, .scroll(.down, amount: 1), key("s", [.cmd]), .open(app: "Safari")])
    func beforeAnotherAction(action: Action) async throws {
        let rig = try await run([.performPlanning(Self.down, next: Self.down), .perform(action)])
        #expect(Array(rig.steps.prefix(5)) == ["read", "do", "settle 1500", "read", "do"])
    }

    @Test("…before the control of a confirmation is looked up")
    func beforeAConfirmation() async throws {
        let rig = try await run([.performPlanning(Self.down, next: Self.down), .confirmAt("Elimino", CGPoint(x: 130, y: 115))])
        #expect(Array(rig.steps.prefix(4)) == ["read", "do", "settle 1500", "read"])
        #expect(rig.harness.confirmer.asked.count == 1)
    }

    @Test("Once is enough; and a short settle that found the screen still leaves nothing to make up")
    func once() async throws {
        #expect(try await run([.performPlanning(Self.down, next: Self.down), .capture, .capture]).settles == ["settle 1500"])
        #expect(try await run([.performPlanning(key("tab"), next: key("return")), .capture]).settles == ["settle 250"])
    }

    @Test("A short settle that ran out is made up; a whole one that ran out is not")
    func ranOut() async throws {
        #expect(try await run([.performPlanning(key("tab"), next: key("return")), .capture], settles: false).settles == ["settle 250", "settle 1500"])
        #expect(try await run([.perform(Self.down), .capture], settles: false).settles == ["settle 1500"])
    }

    // MARK: - While the model still writes

    @Test("A line and the Return that ends it: no settle in between; the whole one after the Return")
    func linesOfOneText() async throws {
        let line = Action.type(element: nil, text: "Cara Anna,")
        let enter = key("return")
        let rig = try await run([.performUpcoming(line, .sameText(enter)), .performUpcoming(enter, .sameText(line)), .perform(line), .capture])
        #expect(rig.steps == ["read", "do", "read", "do", "settle 1500", "read", "do", "settle 1500", "read", "shot"])
        // The Return never comes: made up for.
        #expect(try await run([.performUpcoming(line, .sameText(enter)), .capture]).settles == ["settle 1500"])
        // A line break inside is a Return already.
        #expect(try await run([.performUpcoming(.type(element: nil, text: "a\nb"), .sameText(enter)), .perform(enter)]).settles.count == 2)
    }

    @Test("A text of many lines in a multi-line field: the Return only breaks the line, no settle between them; elsewhere it may do anything")
    func linesInATextArea() async throws {
        let line = Action.type(element: nil, text: "Cara Anna,")
        let enter = key("return")
        let steps: [FakePlanner.Step] = [
            .performUpcoming(line, .sameText(enter)), .performUpcoming(enter, .sameText(line)), .performUpcoming(line, .sameText(enter)), .perform(enter), .capture,
        ]
        func table(_ role: String) -> UISnapshot {
            PlannerSample.snapshot(elements: [element(1, role, "Testo", x: 100, y: 100, width: 300, height: 200, focused: true)])
        }
        #expect(try await run(steps, tables: [table("AXTextArea")]).settles == ["settle 1500"])
        #expect(try await run(steps, tables: [table("AXTextField")]).settles == ["settle 1500", "settle 1500"])
        // The text ends there: whatever comes next is another matter.
        #expect(try await run([.performUpcoming(enter, .action(line)), .perform(line)], tables: [table("AXTextArea")]).settles == ["settle 1500", "settle 1500"])
    }

    @Test("What comes next is not known yet: the settle goes on meanwhile, and is waited for before a look at the screen")
    func unknownThenLook() async throws {
        let rig = try await run([.performUpcoming(PlannerSample.onSalva, .unknown), .capture])
        #expect(rig.settles == ["settle 1500"])
        #expect(rig.steps.last == "shot")
        #expect(try #require(rig.steps.firstIndex(of: "settle 1500")) < rig.steps.count - 1)
        #expect(rig.harness.journal.records.first?.marks[TurnClock.settled.rawValue] != nil)
    }

    @Test("…and before another action that needs it; a plain key after a plain key does not wait for it")
    func unknownThenAction() async throws {
        let click = try await run([.performUpcoming(Self.down, .unknown), .perform(PlannerSample.onSalva)])
        #expect(click.harness.actor.performed == [Self.down, PlannerSample.onSalva])
        #expect(click.settles == ["settle 1500", "settle 1500"])
        let keys = try await run([.performUpcoming(Self.down, .unknown), .performUpcoming(Self.down, .unknown), .performUpcoming(Self.down, .nothing)])
        #expect(keys.harness.actor.performed.count == 3)
        #expect(keys.planner.results.allSatisfy { $0 == .performed(.ok) })
    }

    @Test("A settle dropped for a key is still owed to the screenshot after it")
    func droppedThenLook() async throws {
        let rig = try await run([.performUpcoming(Self.down, .unknown), .performUpcoming(Self.down, .action(Self.down)), .capture])
        let shot = try #require(rig.steps.lastIndex(of: "shot"))
        #expect(rig.steps[..<shot].suffix(2) == ["settle 1500", "read"])
    }

    @Test("An app being opened is waited for at once, whatever comes next")
    func unknownAfterOpen() async throws {
        let rig = try await run([.performUpcoming(.open(app: "Safari"), .unknown), .capture])
        #expect(rig.settles.first == "settle 1500")
        #expect(rig.harness.events.failures.isEmpty)
    }

    @Test("Secure input comes on meanwhile: no frame is compared for what comes next, which is refused")
    func unknownThenSecure() async throws {
        let rig = try await run([.performUpcoming(Self.down, .unknown), .perform(Self.down), .capture], secureAfter: 1)
        #expect(rig.harness.actor.performed.count == 1)
        #expect(rig.settles.count <= 1)
    }

    // MARK: - As strict as before

    @Test("An excluded app comes to the front in the middle of a run: the next key is refused")
    func excludedApp() async throws {
        let plain = PlannerSample.snapshot()
        let excluded = PlannerSample.snapshot(app: "1Password", bundleID: "com.1password.1password")
        let rig = try await run([.batch([Self.down, Self.down, Self.down])], tables: [plain, plain, plain, plain, excluded])
        #expect(rig.harness.actor.performed.count < 3)
        #expect(rig.harness.events.failures == [Messages.excludedApp])
    }

    @Test("Secure input comes on in the middle: the next key is refused, and no frame is compared")
    func secureInput() async throws {
        let rig = try await run([.batch([Self.down, Self.down, Self.down]), .capture], secureAfter: 2)
        #expect(rig.harness.actor.performed.count == 2)
        #expect(rig.settles.isEmpty)
    }

    @Test("A key that needs a confirmation still gets it, judged on what has the focus after the last one")
    func confirmation() async throws {
        let field = PlannerSample.snapshot()
        let button = PlannerSample.snapshot(elements: [
            element(1, "AXButton", "Elimina", x: 100, y: 100, width: 80, height: 30, focused: true),
            element(2, "AXTextField", "Cerca", x: 300, y: 100, width: 200, height: 24),
        ])
        let rig = try await run([.batch([key("tab"), key("return")])], tables: [field, field, field, button])
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.harness.actor.performed == [key("tab")])
    }
}
