// More than one display: the planner sees the one with the window in front, may look at another, and acts only where its last
// screenshot still is. The displays are made up: none of the Mac's own is asked about.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let main = PlannerSample.mainDisplay
private let left = CGRect(x: -1920, y: -98, width: 1920, height: 1080)
private let two = DisplayLayout([main, left])

/// A Mac with displays that come and go, and the window in front on one of them.
private final class Desk: FakeCapturer, DisplayCapturing, RegionCapturing, @unchecked Sendable {
    let layout: Locked<DisplayLayout>
    /// The display of the window in front, by name.
    let front = Locked("main")
    /// Every display but the main one is unplugged right after this capture (from 1), and its window comes to the main one.
    let unpluggedAfter = Locked<Int?>(nil)
    let asked = Locked<[String]>([])
    let regions = Locked<[CGRect]>([])

    init(_ layout: DisplayLayout = two) {
        self.layout = Locked(layout)
        super.init(frame: PlannerSample.frame)
    }

    private func shot(_ name: String) -> CapturedFrame? {
        let layout = layout.current
        guard let index = layout.index(named: name) else { return nil }
        let bounds = layout.bounds[index]
        let ppp = bounds.width / 1280
        return CapturedFrame(
            jpeg: Data(name.utf8), pixelWidth: 1280, pixelHeight: Int((bounds.height / ppp).rounded()), pointsPerPixel: ppp,
            takenAt: Date(timeIntervalSince1970: 0), origin: bounds.origin, displays: layout
        )
    }

    override func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        _ = try await super.captureFrame(maxLongEdge: maxLongEdge)
        guard let shot = shot(front.current) else { throw PlatformError.noDisplay }
        if captures == unpluggedAfter.current {
            layout.withLock { $0 = DisplayLayout([main]) }
            front.withLock { $0 = "main" }
        }
        return shot
    }

    func captureDisplay(named name: String, maxLongEdge: Int) async throws -> CapturedFrame? {
        asked.withLock { $0.append(name) }
        return shot(name)
    }

    func captureRegion(_ region: CGRect, maxLongEdge: Int) async throws -> CapturedFrame? {
        regions.withLock { $0.append(region) }
        return shot("main")
    }
}

/// The window of the sample, moved to the display on the left: Salva at (−1000, 200), 80 × 30.
private let onLeft = PlannerSample.snapshot(elements: [
    element(1, "AXTextField", "Cerca", x: -1_500, y: 100, width: 200, height: 24, focused: true),
    element(4, "AXButton", "Salva", x: -1_000, y: 200, width: 80, height: 30),
])

@Suite("Several displays", .timeLimit(.minutes(1)))
struct DisplaysTests {
    private func harness(
        _ http: ScriptedHTTP, desk: Desk, reader: FakeReader = FakeReader(PlannerSample.snapshot()), actor: FakeActor = FakeActor()
    ) -> Harness {
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: "test-key"), http: http, costMeter: meter)
        let escalation = testEscalation(
            services.planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()), displays: { desk.layout.current }
        )
        return Harness(mode: .act, reader: reader, actor: actor, escalation: escalation, costMeter: meter, capturer: desk)
    }

    private static let screenshot = PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")])
    private static func look(_ name: String, _ id: String = "l1") -> PlannerSSE.Call {
        PlannerSSE.Call(id: id, name: "look_at_display", input: #"{"display":"\#(name)"}"#, toolset: nil)
    }

    @Test("The window in front is on another display: it is seen there, and clicked there")
    func otherDisplay() async throws {
        let desk = Desk()
        desk.front.withLock { $0 = "left" }
        // 640 × 1.5 − 1920, 209 × 1.5 − 98.
        let http = ScriptedHTTP([Self.screenshot, PlannerSSE.calls([PlannerSSE.click("c1", x: 640, y: 209)]), PlannerSSE.done("Salvato.")])
        let harness = harness(http, desk: desk, reader: FakeReader(onLeft))
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed == [.clickPoint(x: -960, y: 216)])
        #expect(harness.events.failures.isEmpty)
        #expect(http.sentBodies.first?.contains("look_at_display") == true) // the first request has no screen: the host was asked
        #expect(http.sentBodies.last?.contains(#"This is the display \"left\". The others: \"main\"."#) == true)
    }

    @Test("Another display is looked at under the rules of a screenshot, then clicked")
    func lookedAt() async throws {
        let desk = Desk()
        let http = ScriptedHTTP([
            Self.screenshot, PlannerSSE.calls([Self.look("left")]), PlannerSSE.calls([PlannerSSE.click("c1", x: 100, y: 100)]), PlannerSSE.done("Fatto."),
        ])
        let actor = FakeActor()
        actor.liveAnswers.withLock { $0 = [element(0, "AXButton", "Apri", x: -1_800, y: 40, width: 80, height: 30)] }
        let harness = harness(http, desk: desk, actor: actor)
        await harness.run(Sample.modelUtterance)
        #expect(desk.asked.current == ["left"])
        #expect(harness.actor.performed == [.clickPoint(x: -1770, y: 52)])
    }

    @Test("An excluded app in front, or a password field: no other display is looked at either", arguments: ["excluded", "secure"])
    func rules(what: String) async {
        let desk = Desk()
        let now = Locked(PlannerSample.snapshot())
        let secure = Locked(false)
        let planner = FakePlanner([.capture, .call {
            if what == "secure" { secure.withLock { $0 = true } }
            else { now.withLock { $0 = PlannerSample.snapshot(app: "1Password", bundleID: "com.1password.1password") } }
        }, .look("left")])
        let harness = Harness(
            mode: .act, reader: FakeReader { _ in now.current },
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()), displays: { desk.layout.current }),
            capturer: desk, secureInput: SecureInputProbe { secure.current }
        )
        await harness.run(Sample.modelUtterance)
        #expect(desk.captures == 1 && desk.asked.current.isEmpty)
        #expect(planner.looks == ["cancelled"])
    }

    @Test("A display unplugged after the screenshot: nothing is clicked elsewhere, the reason is said, and the model sees the screen again")
    func unplugged() async throws {
        let desk = Desk()
        desk.front.withLock { $0 = "left" }
        let reader = FakeReader { _ in desk.front.current == "left" ? onLeft : PlannerSample.snapshot() }
        let http = ScriptedHTTP([
            Self.screenshot,
            PlannerSSE.calls([PlannerSSE.click("c1", x: 640, y: 209), PlannerSSE.click("c2", x: 640, y: 209)]),
            PlannerSSE.calls([PlannerSSE.click("c3", x: 230, y: 215)]),
            PlannerSSE.done("Salvato."),
        ])
        desk.unpluggedAfter.withLock { $0 = 1 }
        let harness = harness(http, desk: desk, reader: reader)
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(harness.events.skips.contains(Messages.displaysChanged))
        #expect(http.sentBodies[2].contains(Messages.displaysChanged))
        #expect(harness.events.spoken.last == "Salvato.")
    }

    @Test("What lands on no point goes on: the keys are for the app, wherever its window is")
    func keysGoOn() async {
        let desk = Desk()
        let planner = FakePlanner([.capture, .call { desk.layout.withLock { $0 = DisplayLayout([main]) } }, .perform(.key(KeyChord(modifiers: [.cmd], key: "s"))), .perform(PlannerSample.onSalva)])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()), displays: { desk.layout.current }),
            capturer: desk
        )
        await harness.run(Sample.modelUtterance)
        #expect(planner.results == [.performed(.ok), .performed(.failed(Messages.displaysChanged))])
    }

    @Test("Guida: nothing is marked where the screenshot no longer is, and the owner's step is not waited for: the planner looks again")
    func noMarkElsewhere() async {
        let desk = Desk()
        let planner = FakePlanner([
            .capture, .call { desk.layout.withLock { $0 = DisplayLayout([main]) } }, .point(CGPoint(x: 130, y: 115), "Clicca qui"), .waitForUser,
            .capture, .point(CGPoint(x: 130, y: 115), "Clicca qui"),
        ])
        let harness = Harness(
            mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()), displays: { desk.layout.current }),
            capturer: desk
        )
        await harness.run(Sample.modelUtterance)
        #expect(planner.waits == [.acted])
        #expect(harness.events.skips.contains(Messages.displaysChanged))
        #expect(harness.events.guidance.filter { if case .guidancePoint = $0 { true } else { false } }.count == 1)
    }

    @Test("An approval given before the displays changed goes with them: the click is asked about again")
    func approvalGoes() async {
        let desk = Desk()
        let onElimina = PlannerSample.onElimina
        let planner = FakePlanner([
            .capture, .confirmAt("Elimina il file", CGPoint(x: 130, y: 115)), .call { desk.layout.withLock { $0 = DisplayLayout([main]) } },
            .perform(onElimina), .capture, .perform(onElimina),
        ])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()), displays: { desk.layout.current }),
            capturer: desk
        )
        await harness.run(Sample.modelUtterance)
        #expect(planner.confirmations == [.approved])
        #expect(planner.results == [.performed(.failed(Messages.displaysChanged)), .performed(.ok)])
        #expect(harness.confirmer.asked.count == 2)
        #expect(harness.actor.performed == [onElimina])
    }

    @Test("One display: no tool for others, and the request says nothing of displays")
    func one() async {
        let desk = Desk(DisplayLayout([main]))
        let http = ScriptedHTTP([Self.screenshot, PlannerSSE.calls([PlannerSSE.click("c1", x: 230, y: 215)]), PlannerSSE.done("Salvato.")])
        let harness = harness(http, desk: desk)
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(http.sentBodies.count == 3)
        #expect(!http.sentBodies.contains { $0.contains("look_at_display") || $0.contains("This is the display") })
    }

    @Test("The guard: any display will do; an excluded app is refused on all of them, a window on none too")
    func guardrail() {
        let guardrail = CaptureGuard(excludedBundleIDs: ["com.1password.1password"], displays: { two })
        #expect(guardrail.refusal(for: onLeft) == nil)
        #expect(guardrail.refusal(for: PlannerSample.snapshot()) == nil)
        let vault = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: onLeft.elements)
        #expect(guardrail.refusal(for: vault) == Messages.captureExcludedApp("1Password"))
        let empty = PlannerSample.snapshot(elements: [])
        func window(_ frame: CGRect) -> WindowInFront { .window(FrontWindow(bundleID: "a.b", appName: "A", frame: frame)) }
        #expect(guardrail.refusal(for: empty, front: window(CGRect(x: -900, y: 0, width: 500, height: 400))) == nil)
        #expect(guardrail.refusal(for: empty, front: window(CGRect(x: -9_000, y: 0, width: 500, height: 400))) == Messages.windowOffScreen)
        // Not known which there are: not refused for it, as before.
        #expect(CaptureGuard(excludedBundleIDs: [], displays: { DisplayLayout() }).refusal(for: onLeft) == nil)
    }
}
