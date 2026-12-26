// One round of the planner, from an action done to the next one: what is made ready meanwhile instead of in between.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// What happened on the fake Mac, in order: "read" (the table), "ready" (the next capture is prepared), "do", "settle", "shot"; and
/// "written": the model has ended the call it was writing.
private final class RoundTrace: ScreenSettling, @unchecked Sendable {
    let log = Locked<[String]>([])
    var reads: Int { log.current.count { $0 == "read" } }
    func note(_ what: String) { log.withLock { $0.append(what) } }
    func waitForSettle(timeoutMs: Int) async -> Bool {
        note("settle")
        return true
    }
}

private final class RoundCapturer: FakeCapturer, CapturePreparing, @unchecked Sendable {
    let trace: RoundTrace
    let onPicture: @Sendable () -> Void
    init(_ trace: RoundTrace, onPicture: @escaping @Sendable () -> Void) {
        (self.trace, self.onPicture) = (trace, onPicture)
        super.init(frame: PlannerSample.frame)
    }
    func prepareToCapture() { trace.note("ready") }
    override func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        trace.note("shot")
        onPicture()
        return try await super.captureFrame(maxLongEdge: maxLongEdge)
    }
}

/// The app in front as the window server tells it, and whether a password is being typed.
private final class RoundDesk: FrontWindowLocating, @unchecked Sendable {
    let front = Locked(Sample.bundleID)
    let secure = Locked(false)
    /// How many times it was asked either.
    let asked = Locked(0)
    let clock = Locked(Date(timeIntervalSince1970: 1_000_000))

    func frontWindow() async -> FrontWindow? {
        asked.withLock { $0 += 1 }
        return FrontWindow(bundleID: front.current, appName: "", frame: CGRect(x: 0, y: 0, width: 520, height: 320))
    }
    var probe: SecureInputProbe {
        SecureInputProbe { [self] in
            asked.withLock { $0 += 1 }
            return secure.current
        }
    }
    func pass(ms: Int) { clock.withLock { $0 = $0.addingTimeInterval(Double(ms) / 1_000) } }
}

@Suite("A round of the planner: what is made ready meanwhile")
struct RoundSpeedTests {
    private func steps(
        _ steps: [FakePlanner.Step], mode: ExecutionMode = .act, trace: RoundTrace = RoundTrace(), desk: RoundDesk? = nil,
        onPicture: @escaping @Sendable () -> Void = {}, table: @escaping @Sendable () async -> UISnapshot = { PlannerSample.snapshot() }
    ) async throws -> [String] {
        let harness = Harness(
            mode: mode,
            reader: FakeReader { _ in
                trace.note("read")
                return await table()
            },
            actor: FakeActor(outcome: { _, _ in
                trace.note("do")
                return .ok
            }),
            gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(FakePlanner([.capture] + steps, outcome: .done(summary: "Fatto.")),
                                       runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            clock: desk?.clock ?? Locked(Date(timeIntervalSince1970: 1_000_000)), capturer: RoundCapturer(trace, onPicture: onPicture),
            secureInput: desk?.probe ?? SecureInputProbe { false }, screen: trace, frontWindow: desk
        )
        await harness.run(Sample.modelUtterance, advancingAfter: 0)
        return Array(trace.log.current.drop { $0 != "shot" }.dropFirst())
    }

    @Test("What the captures after an action need is made ready while the action runs; a dry run captures nothing after it")
    func capturePrepared() async throws {
        let down = Action.key(KeyChord(modifiers: [], key: "down"))
        #expect(try await steps([.perform(down), .capture]) == ["read", "ready", "do", "settle", "read", "shot"])
        #expect(try await !steps([.perform(down)], mode: .dryRun).contains("ready"))
    }

    // MARK: The table of an action, read while the model writes it

    private static let down = Action.key(KeyChord(modifiers: [], key: "down"))
    private static let salva = PlannerSample.onSalva

    /// `first` is done, `then` is announced; what `meanwhile` says happens before it is written to its end and done.
    private func written(
        after first: Action? = nil, _ then: Action = salva, reads: Bool = true, mode: ExecutionMode = .act, before: @escaping @Sendable (RoundDesk) -> Void = { _ in },
        meanwhile: @escaping @Sendable (RoundDesk) -> Void = { _ in }
    ) async throws -> [String] {
        let (trace, desk) = (RoundTrace(), RoundDesk())
        let known = Locked((reads: 0, asked: 0))
        let done: [FakePlanner.Step] = first.map { [.performUpcoming($0, .unknown)] } ?? []
        return try await steps(done + [
            .call {
                before(desk)
                known.withLock { $0 = (trace.reads, desk.asked.current) }
            },
            .coming,
            .call {
                let start = known.current
                #expect(await eventually { reads ? trace.reads > start.reads : mode == .dryRun || desk.asked.current > start.asked })
                trace.note("written")
                meanwhile(desk)
            },
            .perform(then),
        ], mode: mode, trace: trace, desk: desk)
    }

    @Test("The table of an action is read while the model writes it, once what was done before has settled: the action reads none")
    func tableAhead() async throws {
        #expect(try await written() == ["read", "written", "ready", "do", "settle"])
        #expect(try await written(after: Self.down) == ["read", "ready", "do", "settle", "read", "written", "ready", "do", "settle"])
        #expect(try await written(after: Self.salva, Self.down) == ["read", "ready", "do", "settle", "read", "written", "ready", "do", "settle"])
        // Up to the age every table may have.
        #expect(try await written(meanwhile: { $0.pass(ms: 300) }) == ["read", "written", "ready", "do", "settle"])
    }

    @Test("A table read ahead that is no longer good is not used: too old, another app in front. The action reads its own")
    func tableAheadRefused() async throws {
        #expect(try await written(meanwhile: { $0.pass(ms: 301) }) == ["read", "written", "read", "ready", "do", "settle"])
        #expect(try await written(meanwhile: { $0.front.withLock { $0 = "com.example.altra" } }) == ["read", "written", "read", "ready", "do", "settle"])
    }

    @Test("Nothing is read ahead with secure input on, with an excluded app in front, or in a dry run; secure input that comes on meanwhile stops the action")
    func tableAheadNotRead() async throws {
        #expect(try await written(reads: false, before: { $0.secure.withLock { $0 = true } }) == ["written", "read"])
        #expect(try await written(reads: false, before: { $0.front.withLock { $0 = "com.apple.keychainaccess" } }) == ["written", "read", "ready", "do", "settle"])
        #expect(try await written(reads: false, mode: .dryRun).prefix(1) == ["written"])
        #expect(try await written(meanwhile: { $0.secure.withLock { $0 = true } }) == ["read", "written", "read"])
    }

    @Test("What is done on the Mac meanwhile makes it worth nothing: the next action reads its own")
    func tableAheadAfterAnAction() async throws {
        let (trace, desk) = (RoundTrace(), RoundDesk())
        let seen = try await steps([
            .coming, .call { #expect(await eventually { trace.reads > 1 }) }, .perform(Self.down), .perform(Self.salva),
        ], trace: trace, desk: desk)
        #expect(seen == ["read", "ready", "do", "settle", "read", "ready", "do", "settle"])
    }

    // MARK: The screenshot, never older than the table the next action is compared with

    @Test("The focus moves right after the picture, which does not show it: the next key is not pressed there")
    func movesAfterThePicture() async throws {
        let (looks, moved) = (Locked(false), Locked(false))
        let elsewhere = PlannerSample.snapshot(elements: PlannerSample.elements.map { element in
            UIElement(
                id: element.id, role: element.role, label: element.label, value: element.value, frame: element.frame, enabled: element.enabled,
                focused: element.label == "Salva", secure: element.secure
            )
        })
        let seen = try await steps([.call { looks.withLock { $0 = true } }, .capture, .perform(Self.down)], desk: RoundDesk(), onPicture: {
            if looks.current { moved.withLock { $0 = true } }
        }) {
            // Were it taken beside the table, it would be there before the table is.
            for _ in 0..<2_000 where looks.current && !moved.current { await Task.yield() }
            return moved.current ? elsewhere : PlannerSample.snapshot()
        }
        #expect(!seen.contains("do"))
    }
}
