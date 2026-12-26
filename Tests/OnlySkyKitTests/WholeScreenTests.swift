// With its last window closed an app stays in front with nothing to read: the screen is still there to be looked at.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("The whole screen, not only the window in front")
struct WholeScreenTests {
    private static let whatsapp = "net.whatsapp.WhatsApp"
    private static let windowless = PlannerSample.snapshot(app: "WhatsApp", bundleID: whatsapp, elements: [])
    private static let firefox = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox")
    private static let open: [OpenApp] = [
        OpenApp(name: "WhatsApp", bundleID: whatsapp), OpenApp(name: "Firefox", bundleID: "org.mozilla.firefox"),
        OpenApp(name: "1Password", bundleID: "com.1password.1password"), OpenApp(name: "OnlySky", bundleID: "local.onlysky.app"),
        OpenApp(name: "Senza nome", bundleID: ""), OpenApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap"),
    ]

    private func harness(
        _ planner: FakePlanner, reader: FakeReader, front: FakeFrontWindow?, actor: FakeActor = FakeActor(), observations: Bool = false,
        openApps: [OpenApp]? = nil
    ) -> Harness {
        Harness(
            mode: .act, reader: reader, actor: actor, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), plannerObservations: observations, frontWindow: front, openApps: openApps
        )
    }

    @Test("The app in front has no window: the planner looks at the screen all the same, and goes to another app")
    func noWindow() async {
        let actor = FakeActor()
        let reader = FakeReader { _ in actor.performed.isEmpty ? Self.windowless : Self.firefox }
        let planner = FakePlanner([.capture, .perform(.open(app: "Firefox")), .capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let harness = harness(planner, reader: reader, front: FakeFrontWindow(nil), actor: actor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures.isEmpty)
        #expect(harness.capturer.captures == 2)
        #expect(actor.performed == [.open(app: "Firefox"), PlannerSample.onSalva])
        // Nothing is coming: not the six seconds of an app that is starting, and no «aspetto che sia pronta».
        #expect(harness.sleeps.current.reduce(0, +) <= SessionTiming.live.noWindowTimeoutMs + 100)
        #expect(harness.events.asides.isEmpty)
    }

    @Test("Never when nobody can say whose screen it is, or for an excluded app")
    func stillRefused() async {
        let excluded = PlannerSample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: [])
        let nameless = PlannerSample.snapshot(app: "", bundleID: " ", elements: [])
        for table in [excluded, nameless] {
            let planner = FakePlanner([.capture])
            let harness = harness(planner, reader: FakeReader(table), front: FakeFrontWindow(nil))
            await harness.run(Sample.modelUtterance)
            #expect(planner.runs.isEmpty)
            #expect(harness.capturer.captures == 0)
            #expect(harness.events.failures.count == 1)
        }
        // Not asked yet, or nobody to ask: as before.
        let guardrail = CaptureGuard(excludedBundleIDs: [], displays: { DisplayLayout([PlannerSample.mainDisplay]) })
        #expect(guardrail.refusal(for: Self.windowless) == Messages.emptyTableForPlanner)
        #expect(guardrail.refusal(for: Self.windowless, front: .noWindow) == nil)
    }

    @Test("An app this turn has just opened is still waited for: its window is on the way")
    func openedNow() async {
        let actor = FakeActor()
        let opened = Locked<Int?>(nil)
        let reader = FakeReader { index in
            guard !actor.performed.isEmpty else { return PlannerSample.snapshot() }
            let first = opened.withLock { value -> Int in
                if value == nil { value = index }
                return value!
            }
            return index - first < 9 ? PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox", elements: []) : Self.firefox
        }
        let planner = FakePlanner([.capture, .perform(.open(app: "Firefox")), .capture], outcome: .done(summary: "Fatto."))
        let harness = harness(planner, reader: reader, front: FakeFrontWindow(nil), actor: actor)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.asides.map(\.text) == ["Un attimo: aspetto che «Firefox» sia pronta."])
    }

    @Test("The planner is told which other apps are open, never an excluded one")
    func openApps() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Firefox."))
        let harness = harness(planner, reader: FakeReader(Self.windowless), front: FakeFrontWindow(nil), observations: true, openApps: Self.open)
        await harness.run("Che browser vedi aperto adesso?")

        let text = try #require(planner.observations.first??.screenText)
        #expect(text == "App: «WhatsApp» — nessuna finestra aperta: sullo schermo si vedono le altre app\nAltre app aperte: «Firefox», «Slack»")
    }

    @Test("The open apps come before the elements, few and short")
    func openAppsText() throws {
        let many = (0 ..< 60).map { "App \($0) " + String(repeating: "x", count: 80) }
        let lines = try #require(ObservationText.render(PlannerSample.snapshot(), openApps: many)).split(separator: "\n")
        #expect(lines[1].hasPrefix("Altre app aperte: «App 0 "))
        #expect(lines[1].count < ObservationText.maxOpenApps * (ObservationText.maxAppNameLength + 4) + 20)
        #expect(lines.count > 2)
    }
}
