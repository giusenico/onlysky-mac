// The planner's `open_app` (`.open(app:)`) on the session's planner host. A run may
// span apps: the open is done only once the app is in front, an excluded app is refused or ends the turn,
// and what the model saw of the app it left is forgotten.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// Two apps: TextEdit (the planner's sample table) and Safari; the reader shows whichever was opened last.
final class TwoApps: @unchecked Sendable {
    static let safari = UISnapshot(
        appName: "Safari", bundleID: "com.apple.Safari", windowTitle: "Pagina iniziale",
        elements: [
            element(1, "AXTextField", "Cerca o inserisci un sito web", x: 300, y: 50, width: 600, height: 28, focused: true),
            element(2, "AXButton", "Mostra barra laterale", x: 20, y: 50, width: 30, height: 28),
            element(3, "AXGroup", "Contenuto", x: 0, y: 100, width: 1280, height: 700),
        ],
        takenAt: Date(timeIntervalSince1970: 1_000)
    )
    /// A point on «Mostra barra laterale».
    static let onSidebar = Action.clickPoint(x: 35, y: 64)

    static func excluded(_ bundleID: String = "com.1password.1password", name: String = "1Password") -> UISnapshot {
        UISnapshot(
            appName: name, bundleID: bundleID, windowTitle: "Cassaforte",
            elements: [element(1, "AXSecureTextField", "Password principale", x: 400, y: 300, width: 300, height: 28, focused: true, secure: true)],
            takenAt: Date(timeIntervalSince1970: 1_000)
        )
    }

    /// The app in front: nil for TextEdit (the start), else what the last open brought forward.
    let front = Locked<String?>(nil)
    /// What each requested name brings to the front; a name missing here brings nothing.
    let apps: [String: UISnapshot]

    init(apps: [String: UISnapshot] = ["Safari": TwoApps.safari]) {
        self.apps = apps
    }

    var reader: FakeReader {
        FakeReader { [self] _ in front.current.flatMap { apps[$0] } ?? PlannerSample.snapshot() }
    }

    /// Opens what `apps` knows; every other action is `ok`.
    func actor(notFound: Set<String> = []) -> FakeActor {
        FakeActor { [self] action, _ in
            guard case .open(let app) = action else { return .ok }
            if notFound.contains(app) { return .failed("app non trovata: \(app)") }
            if apps[app] != nil { front.withLock { $0 = app } }
            return .ok
        }
    }
}

@Suite("Hands-free: the planner opens apps")
struct HandsFreeOpenAppTests {
    @Test("Screenshot in TextEdit → open_app Safari → screenshot → the click lands in Safari")
    func openThenActInAnotherApp() async {
        let apps = TwoApps()
        let planner = FakePlanner([.capture, .perform(.open(app: "Safari")), .capture, .perform(TwoApps.onSidebar)])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.open(app: "Safari"), TwoApps.onSidebar])
        #expect(planner.results == [.performed(.ok), .performed(.ok)])
        #expect(harness.capturer.captures == 2)
        // The click ran against Safari's table, and nothing was taken for a screen change.
        #expect(harness.actor.snapshots.last??.bundleID == "com.apple.Safari")
        #expect(!harness.events.skips.contains(Messages.screenChangedSinceScreenshot))
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.first?.outcomes == ["ok", "ok"])
        #expect(harness.journal.reasons.first??.allSatisfy(\.isEmpty) == true)
    }

    @Test("The open itself is never compared with the screenshot: focus moved in TextEdit meanwhile, still ok")
    func openIgnoresTheScreenshotReference() async {
        let apps = TwoApps()
        let unfocused = PlannerSample.snapshot(elements: PlannerSample.elements.map {
            element($0.id, $0.role, $0.label, x: $0.frame.minX, y: $0.frame.minY, width: $0.frame.width, height: $0.frame.height)
        })
        // Read 0: routing; read 1: the screenshot (focus on «Cerca»); then the focus is gone until Safari comes.
        let reader = FakeReader { index in
            if let front = apps.front.current, let table = apps.apps[front] { return table }
            return index < 2 ? PlannerSample.snapshot() : unfocused
        }
        let planner = FakePlanner([.capture, .perform(.open(app: "Safari"))])
        let harness = plannerHarness(planner: planner, reader: reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.ok)])
        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(!harness.events.skips.contains(Messages.screenChangedSinceScreenshot))
        #expect(harness.journal.records.first?.outcomes == ["ok"])
    }

    @Test("After the open, an input without a new screenshot is not compared with the old app's screenshot")
    func referenceClearedAfterOpen() async {
        // The FakePlanner skips the screenshot the real planner insists on: Kit judges the click on Safari's
        // fresh table instead of calling it a screen change against TextEdit's screenshot.
        let apps = TwoApps()
        let planner = FakePlanner([.capture, .perform(.open(app: "Safari")), .perform(TwoApps.onSidebar)])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.ok), .performed(.ok)])
        #expect(!harness.events.skips.contains(Messages.screenChangedSinceScreenshot))
    }

    @Test("open_app of an excluded app → refused with the excluded message before anything runs; the turn ends", arguments: [
        "1Password", "1password 8", "Accesso Portachiavi", "Portachiavi", "Keychain Access", "Password", "OnlySky", "Bitwarden",
    ])
    func excludedOpenRefused(name: String) async {
        let apps = TwoApps()
        let planner = FakePlanner([.capture, .perform(.open(app: name)), .capture, .perform(PlannerSample.onSalva)])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results == [.stopped(Messages.excludedApp)])
        #expect(harness.events.failures == [Messages.excludedApp])
        #expect(harness.capturer.captures == 1)
        #expect(harness.journal.records.first?.outcomes == ["skipped"])
        #expect(harness.journal.reasons.first??.first == OutcomeReason.excludedApp.entry(Messages.excludedApp))
    }

    @Test("An app the policy excludes by a custom bundle ID is refused by the name the ID suggests")
    func customExcludedByBundleName() async {
        let apps = TwoApps()
        let policy = SafetyPolicy(excludedBundleIDs: SafetyPolicy.defaultExcludedBundleIDs.union(["it.miabanca.app"]))
        let planner = FakePlanner([.capture, .perform(.open(app: "MiaBanca"))])
        let harness = Harness(
            mode: .act, reader: apps.reader, actor: apps.actor(), gate: SafetyGate(policy: policy),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results == [.stopped(Messages.excludedApp)])
    }

    @Test("An open whose app turns out excluded once in front → the turn ends there, nothing captured after")
    func openedAppTurnsOutExcluded() async {
        let apps = TwoApps(apps: ["Gestore": TwoApps.excluded()])
        let planner = FakePlanner([.capture, .perform(.open(app: "Gestore")), .capture, .perform(PlannerSample.onSalva)])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.open(app: "Gestore")])
        #expect(planner.results == [.stopped(Messages.excludedApp)])
        #expect(harness.capturer.captures == 1)
        #expect(harness.events.failures == [Messages.excludedApp])
    }

    @Test("The app never comes to the front → the open fails with a readable reason, the run goes on, the wait is bounded")
    func appNeverComesForward() async {
        let apps = TwoApps(apps: [:])
        let planner = FakePlanner([.capture, .perform(.open(app: "Safari")), .capture], outcome: .done(summary: "Safari non si apre."))
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        let reason = Messages.openedAppNotFrontmost("Safari")
        #expect(reason == "«Safari» non è venuta in primo piano")
        #expect(planner.results == [.performed(.failed(reason))])
        // Not the turn's error: the planner went on (a second screenshot) and closed the run itself.
        #expect(harness.capturer.captures == 2)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.spoken.last == "Safari non si apre.")
        #expect(harness.journal.records.first?.outcomes == ["failed: \(reason)"])
        #expect(harness.journal.reasons.first??.first == OutcomeReason.notFrontmost.entry(reason))
        // Polled every 50 ms for at most 1.5 s.
        let polls = harness.sleeps.current.filter { $0 == 50 }
        #expect(polls.count == 30)
        #expect(harness.sleeps.current.reduce(0, +) <= 1_500)
    }

    @Test("Another app came to the front under a name that does not match the request → taken as the opened app")
    func anotherNameComesForward() async {
        // The platform resolved «Browser» to Safari (Kit cannot see its choice): any app that came forward counts.
        let apps = TwoApps(apps: ["Browser": TwoApps.safari])
        let planner = FakePlanner([.capture, .perform(.open(app: "Browser"))])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.ok)])
        #expect(harness.sleeps.current.isEmpty)
    }

    @Test("The table cannot be read after the open, until the end of the wait → the turn stops with the read error")
    func unreadableAfterOpen() async {
        let apps = TwoApps()
        let reader = FakeReader { _ in
            if apps.front.current != nil { throw FakeError(message: "AX non risponde") }
            return PlannerSample.snapshot()
        }
        let planner = FakePlanner([.capture, .perform(.open(app: "Safari")), .capture])
        let harness = plannerHarness(planner: planner, reader: reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        let message = Messages.snapshotRefreshFailed(FakeError(message: "AX non risponde"))
        #expect(planner.results == [.stopped(message)])
        #expect(harness.events.failures == [message])
        #expect(harness.capturer.captures == 1)
        #expect(harness.journal.records.first?.outcomes == ["ok"])
    }

    @Test("After the open, `#N` refers to the new app's table, not the one handed to the planner")
    func elementIDsAfterOpen() async {
        let apps = TwoApps()
        let planner = FakePlanner([.capture, .perform(.open(app: "Safari")), .capture, .perform(.press(2))])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.ok), .performed(.ok)])
        #expect(harness.actor.performed == [.open(app: "Safari"), .press(2)])
        #expect(harness.actor.snapshots.last??.bundleID == "com.apple.Safari")
    }

    @Test("App not found → the planner gets the platform's reason and may go on")
    func appNotFound() async {
        let apps = TwoApps()
        let planner = FakePlanner([.capture, .perform(.open(app: "Foo")), .perform(.open(app: "Safari"))])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor(notFound: ["Foo"]))
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.failed("app non trovata: Foo")), .performed(.ok)])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.first?.outcomes == ["failed: app non trovata: Foo", "ok"])
    }

    @Test("The requested app already in front → ok at once, under its localized or its bundle name", arguments: ["Note", "notes", "NOTE"])
    func alreadyInFront(name: String) async {
        let notes = UISnapshot(
            appName: "Note", bundleID: "com.apple.Notes", windowTitle: "Note",
            elements: [element(1, "AXTextArea", "Nota", x: 300, y: 100, width: 600, height: 500, focused: true)],
            takenAt: Date(timeIntervalSince1970: 1_000)
        )
        let planner = FakePlanner([.capture, .perform(.open(app: name))])
        let harness = plannerHarness(planner: planner, reader: FakeReader(notes))
        await harness.run(Sample.modelUtterance)

        #expect(planner.results == [.performed(.ok)])
        #expect(harness.sleeps.current.isEmpty)
    }

    @Test("Typing after an open of the app already in front starts a new typed run")
    func typedRunResetByOpen() async {
        let scorer = FakeScorer(risk: 0.0)
        let planner = FakePlanner([
            .capture, .perform(.type(element: nil, text: "evil")), .perform(.open(app: "Safari")),
            .capture, .perform(.type(element: nil, text: ".zip")),
        ])
        let harness = plannerHarness(planner: planner, reader: FakeReader(TwoApps.safari), scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(planner.results.count == 3)
        let typed = scorer.received.filter { if case .type = $0.action { return true } else { return false } }
        #expect(typed.last?.context?.typedRun == "")
    }

    private func realPlannerRun(_ bodies: [String]) async -> (harness: Harness, http: ScriptedHTTP) {
        let apps = TwoApps()
        let http = ScriptedHTTP(bodies)
        let meter = CostMeter()
        let harness = Harness(
            mode: .act, reader: apps.reader, actor: apps.actor(),
            escalation: testEscalation(scriptedPlanner(http, meter: meter), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            costMeter: meter, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        return (harness, http)
    }

    @Test("Real planner: a click in the same response as open_app is refused (the app was not seen yet); the open is recorded ok, nothing stale")
    func realPlannerRefusesBlindInputAfterOpen() async {
        let (harness, http) = await realPlannerRun([
            PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")]),
            PlannerSSE.calls([PlannerSSE.openApp("o1", "Safari"), PlannerSSE.click("c1", x: 35, y: 64)]),
            PlannerSSE.done("Fatto."),
        ])
        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(harness.journal.records.first?.actions == [ActionParser.render(.open(app: "Safari"))])
        #expect(harness.journal.records.first?.outcomes == ["ok"])
        #expect(http.sent.count == 3)
        #expect(http.sentBodies[2].contains("App in primo piano"))
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Real planner: open_app's result carries a new screenshot of the app, so the next response can click")
    func realPlannerSeesTheOpenedApp() async {
        let (harness, http) = await realPlannerRun([
            PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")]),
            PlannerSSE.calls([PlannerSSE.openApp("o1", "Safari")]),
            PlannerSSE.calls([PlannerSSE.click("c1", x: 35, y: 64)]),
            PlannerSSE.done("Fatto."),
        ])
        #expect(harness.capturer.captures >= 2)
        #expect(harness.actor.performed == [.open(app: "Safari"), .clickPoint(x: 35, y: 64)])
        #expect(harness.journal.records.first?.outcomes == ["ok", "ok"])
        #expect(http.sent.count == 4)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("«iCloud» opened Claude: with Claude already in front, that is the app asked for")
    func claudeHeardAsICloud() {
        func table(_ app: String) -> UISnapshot {
            UISnapshot(appName: app, bundleID: "com.example.\(app)", windowTitle: nil, elements: [], takenAt: Date())
        }
        #expect(OpenedApp.isRequestedApp("iCloud", in: table("Claude"), leaving: "com.example.Claude"))
        #expect(!OpenedApp.isRequestedApp("iCloud", in: table("Safari"), leaving: "com.example.Safari"))
    }

    @Test("Name matching follows the platform's tiers")
    func nameMatching() {
        #expect(OpenedApp.matches("chrome", name: "Google Chrome"))
        #expect(OpenedApp.matches("text edit", name: "TextEdit"))
        #expect(OpenedApp.matches("calc", name: "Calcolatrice"))
        #expect(OpenedApp.matches("Impostazioni di Sistema", name: "Impostazioni di Sistema"))
        #expect(OpenedApp.matches("Safari.app", name: "Safari"))
        #expect(!OpenedApp.matches("ca", name: "Calcolatrice"))
        #expect(!OpenedApp.matches("Safari", name: "TextEdit"))
        #expect(OpenedApp.bundleName("local.onlysky.app") == "onlysky")
        #expect(OpenedApp.bundleName("com.apple.Notes") == "Notes")
        #expect(!OpenedApp.namesExcludedApp("Safari", excluded: SafetyPolicy.defaultExcludedBundleIDs))
        #expect(!OpenedApp.namesExcludedApp("Note", excluded: SafetyPolicy.defaultExcludedBundleIDs))
        #expect(!OpenedApp.namesExcludedApp("Keynote", excluded: SafetyPolicy.defaultExcludedBundleIDs))
    }
}
