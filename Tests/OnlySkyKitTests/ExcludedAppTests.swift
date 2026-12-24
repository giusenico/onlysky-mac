// An excluded app in front (password managers, Keychain Access, OnlySky itself): nothing about
// its UI leaves the machine and nothing acts on it. The real executor, risk scorer and planner run on a
// scripted transport, so "no request" is counted on the wire; nothing is captured, launched or performed.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Excluded app in front")
struct ExcludedAppTests {
    /// Every label and value of the two tables, none of which may reach the journal.
    static let uiText = ["Avanti", "Password", "Indietro", "Invia", "Nome", "Mario", "Contenuto", "Voce 8", "Elimina", "Cerca"]

    static func excluded(_ elements: [UIElement], bundleID: String = "com.1password.1password", takenAt: TimeInterval = 1_000) -> UISnapshot {
        Sample.snapshot(app: "1Password", bundleID: bundleID, elements: elements, takenAt: takenAt)
    }

    /// The real model services (executor, scorer, planner) on `http`; the gate asks the real scorer.
    private func liveHarness(
        _ http: ScriptedHTTP, reader: FakeReader, launcher: TestLauncher = TestLauncher(), capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame),
        scored: Bool = true, actor: FakeActor = FakeActor()
    ) -> Harness {
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: "test-key"), http: http, costMeter: meter)
        return Harness(
            mode: .act, reader: reader, actor: actor, executor: services.executor, gate: scored ? services.gate : SafetyGate(),
            escalation: testEscalation(services.planner, runner: testRunner(launcher, tasksRoot: makeTasksRoot())),
            costMeter: meter, capturer: capturer
        )
    }

    @Test("Every route with an excluded app in front: zero requests, zero scorer calls, zero actions, no capture, no launch, one message each")
    func everyRouteRefused() async throws {
        let http = ScriptedHTTP([PlannerSSE.done("press #3")])
        let launcher = TestLauncher()
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let rich = liveHarness(http, reader: FakeReader(Self.excluded(Sample.elements)), launcher: launcher, capturer: capturer)
        let utterances = [Sample.modelUtterance, "clicca Salva", "scorri giù", "annulla", "in background riordina i download"]
        for utterance in utterances { await rich.run(utterance) }

        let sparse = liveHarness(http, reader: FakeReader(Self.excluded(PlannerSample.elements)), capturer: capturer)
        await sparse.run(Sample.modelUtterance)

        #expect(http.sent.isEmpty)
        #expect(rich.actor.performed.isEmpty && sparse.actor.performed.isEmpty)
        #expect(capturer.captures == 0)
        #expect(launcher.processes.isEmpty)
        #expect(rich.confirmer.asked.isEmpty)
        #expect(rich.events.failures == Array(repeating: Messages.excludedApp, count: utterances.count))
        #expect(sparse.events.failures == [Messages.excludedApp])
        #expect(Messages.excludedApp == "app esclusa: OnlySky non legge né agisce qui")

        let records = rich.journal.records + sparse.journal.records
        #expect(records.count == utterances.count + 1)
        for record in records {
            #expect(record.actions.isEmpty && record.outcomes.isEmpty)
            #expect(record.error == Messages.excludedApp)
            let line = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
            for text in Self.uiText { #expect(!line.contains(text), "journal holds UI text \(text)") }
        }
        // No event carries the table either (no element match, no route that read it).
        #expect(!rich.events.all.contains { if case .routed = $0 { return true } else { return false } })
    }

    @Test("OnlySky's own window is excluded with the default policy")
    func ownWindowRefused() async {
        let http = ScriptedHTTP([PlannerSSE.done("press #3")])
        let harness = liveHarness(http, reader: FakeReader(Self.excluded(Sample.elements, bundleID: "local.onlysky.app")))
        await harness.run(Sample.modelUtterance)

        #expect(http.sent.isEmpty)
        #expect(harness.events.failures == [Messages.excludedApp])
    }

    @Test("Still allowed in an excluded app: «apri Safari» (switches away) and the stop words")
    func openAndStopAllowed() async {
        let http = ScriptedHTTP([PlannerSSE.done("press #3")])
        let harness = liveHarness(http, reader: FakeReader(Self.excluded(Sample.elements)))
        await harness.run("apri Safari")
        await harness.run("ferma")

        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(harness.events.failures.isEmpty)
        #expect(http.sent.isEmpty)
    }

    @Test("The app becomes excluded during an executor run → the next action stops; no further request")
    func becomesExcludedDuringExecutorRun() async {
        let http = ScriptedHTTP([PlannerSSE.done("press #3\npress #4")])
        // Reads: the turn's table (TextEdit), then the fresh one before the second press (1Password).
        let reader = FakeReader(sequence: [Sample.snapshot(), Self.excluded(Sample.elements, takenAt: 2_000)])
        let harness = liveHarness(http, reader: reader, scored: false)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(http.sent.count == 1)
        #expect(harness.events.failures == [Messages.excludedApp])
    }

    @Test("The app becomes excluded before an executor re-plan → no re-plan request")
    func becomesExcludedBeforeReplan() async {
        let http = ScriptedHTTP([PlannerSSE.done("press #3")])
        let reader = FakeReader(sequence: [Sample.snapshot(), Self.excluded(Sample.elements, takenAt: 2_000)])
        let actor = FakeActor { _, _ in .staleTarget }
        let harness = liveHarness(http, reader: reader, scored: false, actor: actor)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3)])
        #expect(http.sent.count == 1)
        #expect(harness.events.failures == [Messages.excludedApp])
    }

    @Test("The app becomes excluded between the planner's screenshot and its click → stopped; no further request")
    func becomesExcludedDuringPlannerRun() async {
        let http = ScriptedHTTP([
            PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")]),
            PlannerSSE.calls([PlannerSSE.click("t1", x: 230, y: 215)]),
            PlannerSSE.done("Fatto."),
        ])
        // Reads: the turn's table, the one at screenshot time, the one right before the click (1Password).
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), Self.excluded(PlannerSample.elements, takenAt: 3_000)])
        let harness = liveHarness(http, reader: reader, scored: false)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(http.sent.count == 2)
        #expect(harness.events.failures == [Messages.excludedApp])
    }
}
