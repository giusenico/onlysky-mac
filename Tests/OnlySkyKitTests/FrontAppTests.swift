// The window in front closed, and the app that was there before brought back.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let relaxed = SafetyGate(policy: SafetyPolicy(excludedBundleIDs: ["com.example.vault"], profile: .relaxed))
private func handler(_ planner: FakePlanner) -> PlannerEscalation { testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())) }

@Suite("The window in front, and the app of before")
struct WindowAndAppTests {
    private func harness(_ bundleID: String = "com.apple.Safari", mode: ExecutionMode = .act, actor: FakeActor = FakeActor(), planner: FakePlanner? = nil) -> Harness {
        Harness(
            mode: mode, reader: FakeReader(PlannerSample.snapshot(app: "App", bundleID: bundleID)), actor: actor, gate: relaxed, escalation: planner.map(handler), capturer: FakeCapturer(frame: PlannerSample.frame),
            wiring: { $0.previousApp = { $0 == "com.apple.Notes" ? nil : OpenApp(name: "Note", bundleID: "com.apple.Notes") } }
        )
    }

    @Test("Closed at once, without asking", arguments: ["Chiudi la finestra", "Close the window"])
    func closes(_ said: String) async {
        let harness = harness()
        await harness.run(said)
        #expect(harness.actor.performed == [WindowButton.close.action])
        #expect(harness.confirmer.asked.isEmpty && harness.events.failures.isEmpty)
    }

    @Test("Never an excluded app's; a terminal's may be running something: it asks")
    func guarded() async {
        let vault = harness("com.example.vault")
        await vault.run("Chiudi la finestra")
        #expect(vault.actor.performed.isEmpty && !vault.events.failures.isEmpty)
        let terminal = harness("com.apple.Terminal")
        await terminal.run("Chiudi la finestra")
        #expect(terminal.actor.performed.isEmpty && terminal.confirmer.asked.count == 1)
    }

    @Test("A window with no such button is the planner's")
    func noButton() async {
        let planner = FakePlanner([], outcome: .done(summary: "Chiusa."))
        let actor = FakeActor(resolving: { _, _ in .failed("la finestra davanti non ha un pulsante per chiuderla") })
        actor.didNothing.withLock { $0 = true }
        let harness = harness(actor: actor, planner: planner)
        await harness.run("Chiudi la finestra")
        #expect(planner.runs.map(\.goal) == ["Chiudi la finestra"])
    }

    @Test("The app of before comes to the front as with «apri», from an excluded one too", arguments: ["com.apple.Safari", "com.example.vault"])
    func previous(_ front: String) async {
        for said in ["Torna all'app di prima", "Go back to the previous app"] {
            let harness = harness(front)
            await harness.run(said)
            #expect(harness.actor.performed == [.open(app: "Note")])
            #expect(harness.confirmer.asked.isEmpty && harness.events.failures.isEmpty)
        }
    }

    @Test("With none known it is the planner's")
    func noPrevious() async {
        let planner = FakePlanner([], outcome: .done(summary: "Fatto."))
        let harness = harness("com.apple.Notes", planner: planner)
        await harness.run("Torna all'app di prima")
        #expect(harness.actor.performed.isEmpty && planner.runs.count == 1)
    }

    @Test("Guide only says it")
    func guide() async {
        for said in ["Chiudi la finestra", "Torna all'app di prima", "Cerca pasta in questa pagina"] {
            let harness = harness(mode: .dryRun)
            await harness.run(said)
            #expect(harness.actor.performed.isEmpty && !harness.events.willPerform.isEmpty, "\(said)")
        }
    }

    @Test("Said in the room, or in a conversation with OnlySky: whom it is for is asked first", arguments: [false, true])
    func room(_ inConversation: Bool) async throws {
        // «In questa pagina» is said to nobody else once OnlySky is being talked to (`OpenMicFilter`): there it is taken as it always was.
        for said in ["Chiudi la finestra.", "Torna all'app di prima."] + (inConversation ? [] : ["Cerca pasta in questa pagina."]) {
            let judge = FakeJudge([.notForAssistant])
            let rig = try await ListeningRig.make([said], judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot(app: "Safari", bundleID: "com.apple.Safari")), wiring: {
                $0.previousApp = { _ in OpenApp(name: "Note", bundleID: "com.apple.Notes") }
            })
            if inConversation { rig.session.openConversationWindow() }
            await rig.hear(0)
            #expect(await eventually { judge.calls.count == 1 }, "\(said)")
            #expect(await eventually { rig.events.ignoredSpeech.count == 1 }, "\(said)")
            #expect(rig.harness.actor.performed.isEmpty, "\(said)")
        }
    }
}
