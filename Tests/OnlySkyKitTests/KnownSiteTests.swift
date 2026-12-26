// «Apri YouTube» with no app of that name: the site, in a new tab of the default browser, and no model. Like a web search
// (`WebSearchTests`), with an address for words.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("A website opened by name")
struct KnownSiteTests {
    private static let steps: [Action] = [
        .open(app: "YouTube"), .open(app: "Firefox"), .key(KeyChord(modifiers: [.cmd], key: "t")), .type(element: nil, text: "youtube.com"), .key(KeyChord(modifiers: [], key: "return")),
    ]

    private func make(mode: ExecutionMode = .act, hasApp: Bool = false, seesCursor: Bool = true, canPlan: Bool = true, confirm: Bool = false) -> (harness: Harness, planner: FakePlanner) {
        let front = Locked("Mail"), newTab = Locked(false)
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let harness = Harness(
            mode: mode,
            reader: FakeReader { _ in
                let elements = newTab.current && seesCursor ? AppsOnScreen.inAddressField : PlannerSample.elements
                return PlannerSample.snapshot(app: front.current, bundleID: front.current == "Firefox" ? "org.mozilla.firefox" : "test.\(front.current.lowercased())", elements: elements)
            },
            actor: FakeActor(resolving: { action, _ in
                if !hasApp, case .open("YouTube") = action { return MissingApp.outcome("YouTube") }
                if case .open(let app) = action { front.withLock { $0 = app } }
                if action == Self.steps[2] { newTab.withLock { $0 = true } }
                return .ok
            }),
            confirm: confirm, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: canPlan ? testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())) : nil,
            clock: Locked(Date(timeIntervalSince1970: 1_000_000)), capturer: FakeCapturer(frame: PlannerSample.frame), defaultBrowser: "Firefox"
        )
        return (harness, planner)
    }

    @Test("The default browser, a new tab, the address, Return; nothing failed, nothing is asked", arguments: ["Apri YouTube", "vai su youtube", "Go to YouTube"])
    func opens(_ sentence: String) async {
        let (harness, planner) = make()
        await harness.run(sentence)
        #expect(harness.actor.performed == Self.steps)
        #expect(harness.events.spoken == ["Apro YouTube in Firefox."])
        #expect(harness.events.failures.isEmpty && harness.confirmer.asked.isEmpty && planner.runs.isEmpty)
        #expect(!harness.events.all.contains { if case .performed(_, .failed) = $0 { true } else { false } })
    }

    @Test("An app of that name is what opens")
    func app() async {
        let (harness, planner) = make(hasApp: true)
        await harness.run("Apri YouTube")
        #expect(harness.actor.performed == [.open(app: "YouTube")])
        #expect(planner.runs.isEmpty && harness.events.failures.isEmpty)
    }

    @Test("The cursor of the new tab is not seen: nothing is typed, the planner goes on and is told the address")
    func noCursor() async throws {
        let (harness, planner) = make(seesCursor: false)
        await harness.run("Apri YouTube")
        #expect(harness.actor.performed == Array(Self.steps.prefix(3)))
        let told = try #require(planner.alreadyDone.first ?? nil)
        #expect(told.contains("YouTube") && told.contains("youtube.com"))
    }

    @Test("Dry-run: only what would be opened")
    func dryRun() async {
        let (harness, _) = make(mode: .dryRun)
        await harness.run("Apri YouTube")
        #expect(harness.actor.performed.isEmpty && harness.events.failures.isEmpty)
    }

    @Test("«Vai alla terza scheda» with a browser in front is its shortcut")
    func tab() async {
        let snapshot = PlannerSample.snapshot(app: "Safari", bundleID: "com.apple.Safari", elements: PlannerSample.elements)
        let harness = Harness(mode: .act, reader: FakeReader(snapshot))
        await harness.run("Vai alla terza scheda")
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [.cmd], key: "3"))])
    }
}
