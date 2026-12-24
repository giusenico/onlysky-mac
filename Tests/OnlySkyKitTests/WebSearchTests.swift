// «cerca su Google …» needs no model: the default browser, a new tab, the words, Return.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("A web search without a model")
struct WebSearchTests {
    private static let sentence = "cerca su Google voli per Roma"
    private static let search: [Action] = [
        .open(app: "Firefox"), .key(KeyChord(modifiers: [.cmd], key: "t")), .type(element: nil, text: "voli per Roma"),
        .key(KeyChord(modifiers: [], key: "return")),
    ]

    /// `after`: what else happens on the Mac when an action is performed.
    private func make(
        mode: ExecutionMode = .act, browser: String? = "Firefox", front start: String = "Mail", opens: Bool = true,
        secureInput: SecureInputProbe = SecureInputProbe { false }, gate: SafetyGate? = nil, confirm: Bool = false,
        emptyReads: Int = 0, frontWindow: (any FrontWindowLocating)? = nil,
        after: @escaping @Sendable (Action, Locked<String>) -> Void = { _, _ in }
    ) -> (harness: Harness, planner: FakePlanner, screen: FakeScreen) {
        let front = Locked(start)
        let newTab = Locked(false)
        let empty = Locked(emptyReads)
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let screen = FakeScreen(clock: clock, takesMs: 120)
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let harness = Harness(
            mode: mode,
            reader: FakeReader { _ in
                // The app just opened has no elements for its first `emptyReads` tables.
                let starting = front.current != start && empty.withLock { left in
                    defer { left -= 1 }
                    return left > 0
                }
                let elements = newTab.current && front.current != start ? AppsOnScreen.inAddressField : PlannerSample.elements
                return PlannerSample.snapshot(
                    app: front.current, bundleID: "test.\(front.current.lowercased())", elements: starting ? [] : elements
                )
            },
            actor: FakeActor(resolving: { action, _ in
                if opens, case .open(let app) = action { front.withLock { $0 = app } }
                if action == Self.search[1] { newTab.withLock { $0 = true } }
                after(action, front)
                return .ok
            }),
            confirm: confirm, gate: gate, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), secureInput: secureInput, screen: screen, frontWindow: frontWindow,
            defaultBrowser: browser
        )
        return (harness, planner, screen)
    }

    @Test("The default browser, a new tab, the words, Return; no model, no screenshot")
    func searches() async throws {
        let (harness, planner, screen) = make()
        await harness.run(Self.sentence, advancingAfter: 0)
        #expect(harness.actor.performed == Self.search)
        #expect(planner.runs.isEmpty && harness.capturer.captures == 0)
        #expect(harness.events.routes == [.webSearch("voli per Roma")])
        #expect(harness.events.spoken == ["Cerco «voli per Roma» su Firefox."])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.journal.records.first?.utterance == Self.sentence)
        // Open and its window, the tab, the words (short), the results.
        #expect(screen.waits == [.settle(1_500), .settle(1_500), .settle(1_500), .settle(250), .settle(1_500)])
        let tookMs = Int((harness.clock.current.timeIntervalSince1970 * 1_000).rounded()) - 1_000_000_000
        #expect(tookMs == 600)
        // Looking for the cursor costs no table of its own: the words are judged on the one that showed it.
        #expect(harness.reader.calls == 5)
        // A reply: what is said next is heard as a follow-up.
        #expect(harness.session.inConversation(now: harness.clock.current))
    }

    @Test("The browser is still starting: its window is waited for, or ⌘T would be lost; one whose elements cannot be read is not")
    func starting() async throws {
        // In front for more than 1.5 s with no window.
        let (harness, _, _) = make(emptyReads: 12)
        await harness.run(Self.sentence)
        #expect(harness.actor.performed == Self.search)
        #expect(harness.reader.calls >= 13)

        // Never an element, but a window there: nothing to wait for before the new tab. Where its cursor is cannot be told, so the
        // words are left to the planner after 1.5 s of looking.
        let window = FakeFrontWindow(FrontWindow(bundleID: "test.firefox", appName: "Firefox", frame: CGRect(x: 0, y: 0, width: 800, height: 600)))
        let tabAt = Locked<Date?>(nil)
        let kept = Locked<Harness?>(nil)
        let (unreadable, planner, _) = make(emptyReads: 1_000, frontWindow: window, after: { action, _ in
            if action == Self.search[1] { tabAt.withLock { $0 = kept.current?.clock.current } }
        })
        kept.withLock { $0 = unreadable }
        await unreadable.run(Self.sentence, advancingAfter: 0)
        #expect(unreadable.actor.performed == Array(Self.search.prefix(2)))
        #expect(planner.runs.count == 1)
        #expect(try #require(tabAt.current).timeIntervalSince1970 - 1_000_000 < 1.5)
    }

    @Test("No default browser known: Safari")
    func safari() async {
        let (harness, _, _) = make(browser: nil)
        await harness.run(Self.sentence)
        #expect(harness.actor.performed.first == .open(app: "Safari"))
        #expect(harness.actor.performed.count == 4)
        #expect(harness.events.spoken == ["Cerco «voli per Roma» su Safari."])
    }

    @Test("The browser does not come to the front: nothing is typed, nothing is claimed")
    func notInFront() async {
        let (harness, planner, _) = make(opens: false)
        await harness.run(Self.sentence)
        #expect(harness.actor.performed == [.open(app: "Firefox")])
        #expect(harness.events.failures.count == 1)
        #expect(!harness.events.spoken.contains { $0.hasPrefix("Cerco") })
        #expect(planner.runs.isEmpty)
    }

    @Test("Another app takes the front half way: the words never reach it", arguments: [0, 1, 2])
    func anotherApp(step: Int) async {
        let (harness, _, _) = make(after: { action, front in
            if action == Self.search[step] { front.withLock { $0 = action == .open(app: "Firefox") ? "Firefox" : "Mail" } }
        })
        await harness.run(Self.sentence)
        #expect(harness.actor.performed == (step == 0 ? Self.search : Array(Self.search.prefix(step + 1))))
        #expect(harness.events.failures == (step == 0 ? [] : ["«Firefox» non è più in primo piano: mi fermo."]))
    }

    @Test("Every action goes through the gate: strict or relaxed, a sensitive browser asks for each")
    func gate() async {
        let policy = SafetyPolicy(sensitiveBundleIDs: ["test.firefox"], profile: .relaxed)
        let (harness, _, _) = make(gate: SafetyGate(policy: policy))
        await harness.run(Self.sentence)
        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [.open(app: "Firefox")])
    }

    @Test("Secure input on: nothing is typed")
    func secureInput() async {
        let (harness, _, _) = make(secureInput: SecureInputProbe { true })
        await harness.run(Self.sentence)
        #expect(!harness.actor.performed.contains { if case .type = $0 { true } else { false } })
        #expect(!harness.actor.performed.contains(Self.search[1]))
    }

    @Test("With an excluded app in front it is refused, as before")
    func excludedApp() async {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: [])
        let harness = Harness(mode: .act, reader: FakeReader(excluded))
        await harness.run(Self.sentence)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.failures == [Messages.excludedApp])
    }

    @Test("Dry-run shows the steps and claims nothing")
    func dryRun() async {
        let (harness, planner, _) = make(mode: .dryRun)
        await harness.run(Self.sentence)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.journal.records.first?.actions.count == 4)
        #expect(harness.events.spoken.isEmpty && planner.runs.isEmpty)
    }

    @Test("Heard with nothing open, it waits for the judge", arguments: [(AddresseeVerdict.forAssistant, 4), (.notForAssistant, 0)])
    func judged(verdict: AddresseeVerdict, actions: Int) async throws {
        let judge = FakeJudge([verdict])
        let mac = AppsOnScreen()
        let rig = try await ListeningRig.make([Self.sentence], judge: judge, mode: .act, reader: mac.reader, actor: mac.actor, spokenReplies: false)
        await rig.hear(0)
        #expect(await eventually { rig.session.state == .idle && (!rig.events.records.isEmpty || !rig.events.ignoredSpeech.isEmpty) })
        #expect(judge.calls.map(\.transcript) == [Self.sentence])
        #expect(rig.harness.actor.performed.count == actions)
    }
}

@Suite("What the live session asks the system")
struct SystemLookupTests {
    @Test("The window in front and the default browser are there; nothing is asked while building")
    func wired() {
        var dependencies = Harness().session.deps
        #expect(dependencies.frontWindow == nil)
        dependencies.defaultBrowser = nil
        LiveComposition.applySystemLookups(to: &dependencies)
        #expect(dependencies.frontWindow is SystemFrontWindow)
        #expect(dependencies.defaultBrowser != nil)
    }
}
