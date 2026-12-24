// The vision planner wired into the session: every planner action goes through the turn's own
// pipeline (limits → target → gate → confirmation → actor), screenshots only on the planner path in act
// mode, and the planner's outcome becomes the turn's last word.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

func plannerHarness(
    mode: ExecutionMode = .act,
    planner: FakePlanner?,
    reader: FakeReader = FakeReader(PlannerSample.snapshot()),
    actor: FakeActor = FakeActor(),
    capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame),
    executor: (any ActionLineStreaming)? = nil,
    confirm: Bool = false,
    scorer: RiskScoring? = nil,
    limits: RunLimits = RunLimits(),
    costMeter: CostMeter = CostMeter(),
    clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)),
    runner: any BackgroundTaskRunning = testRunner(TestLauncher(), tasksRoot: makeTasksRoot()),
    holdConfirmation: Bool = false,
    modelUnavailableMessage: String? = nil,
    plannerObservations: Bool = false
) -> Harness {
    Harness(
        mode: mode, reader: reader, actor: actor, executor: executor, confirm: confirm, scorer: scorer,
        limits: limits, escalation: testEscalation(planner, runner: runner), costMeter: costMeter,
        clock: clock, capturer: capturer, holdConfirmation: holdConfirmation,
        modelUnavailableMessage: modelUnavailableMessage, plannerObservations: plannerObservations
    )
}

/// Said before the planner's first screenshot in act mode.
let plannerStart = "Guardo lo schermo."

private func isStopped(_ result: PlannerActionResult) -> Bool {
    if case .stopped = result { return true }
    return false
}

@Suite("Planner escalation")
struct PlannerEscalationTests {
    // MARK: - Every action through the gate

    @Test("A planner click on «Elimina» asks for confirmation; refused → denied to the planner, never performed")
    func clickOnDeleteAsksConfirmation() async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina)])
        let harness = plannerHarness(planner: planner, confirm: false)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.planner])
        #expect(harness.confirmer.asked.map(\.targetLabel) == ["Elimina"])
        #expect(harness.confirmer.asked.first?.reason.contains("elimina") == true)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.count == 1)
        guard case .denied(let reason) = planner.results.first else {
            Issue.record("the planner must receive .denied, got \(planner.results)")
            return
        }
        #expect(reason.contains("non confermata"))
    }

    @Test("A denial does not end the turn: the planner may go on another way")
    func plannerContinuesAfterDenial() async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina), .perform(PlannerSample.onSalva)])
        let harness = plannerHarness(planner: planner, confirm: false)
        await harness.run(Sample.modelUtterance)

        #expect(planner.results.count == 2)
        #expect(planner.results.last == .performed(.ok))
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        // The refusal is in the record's actions; the turn itself ended well.
        #expect(harness.journal.records.first?.error == nil)
        #expect(harness.journal.records.first?.actions.count == 2)
        #expect(harness.events.spoken == [plannerStart, "Fatto."])
    }

    @Test("A click on a point no element contains asks for confirmation, even when the decider says 0", arguments: [true, false])
    func unknownPointNeedsConfirmation(approved: Bool) async {
        let scorer = FakeScorer(risk: 0.0)
        let planner = FakePlanner([.capture, .perform(PlannerSample.nowhere)])
        let harness = plannerHarness(planner: planner, confirm: approved, scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.reason) == ["elemento sconosciuto alle coordinate"])
        #expect(scorer.received.isEmpty)
        if approved {
            #expect(harness.actor.performed == [PlannerSample.nowhere])
            #expect(planner.results == [.performed(.ok)])
        } else {
            #expect(harness.actor.performed.isEmpty)
            if case .denied = planner.results.first {} else { Issue.record("expected .denied, got \(planner.results)") }
        }
    }

    @Test("Before each click the screen is read again: the hit-test and the actor use that fresh table")
    func clickUsesFreshSnapshot() async {
        // The screen changed while the model was thinking: in the table read right before the click
        // «Salva» sits where «Elimina» was at screenshot time.
        // Same app and same focused field as at screenshot time (otherwise the click is stale, see
        // PlannerFreshnessTests): only the layout under the point changed.
        let fresh = PlannerSample.snapshot(elements: PlannerSample.elements.filter { $0.focused } + [
            element(3, "AXGroup", "Contenuto", x: 0, y: 0, width: 520, height: 320),
            element(4, "AXButton", "Salva", x: 100, y: 100, width: 80, height: 30),
        ], takenAt: 2_000)
        // Reads: the turn's table, the check before the screenshot, the read before the click.
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 1_500), fresh])
        let scorer = FakeScorer(risk: 0.0)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina)])
        let harness = plannerHarness(planner: planner, reader: reader, scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(scorer.received.map(\.target?.label) == ["Salva"])
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.actor.performed == [PlannerSample.onElimina])
        #expect(harness.actor.snapshots == [fresh])
    }

    @Test("A click on an unknown point in an app that became excluded is never offered for confirmation: the run stops")
    func unknownPointInExcludedAppDenied() async {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: PlannerSample.elements, takenAt: 2_000)
        // The app in front changes after the first action (right after the screenshot it would be stale,
        // see PlannerFreshnessTests): the read before the second click sees the excluded one.
        let reader = FakeReader(sequence: [
            PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 1_500), PlannerSample.snapshot(takenAt: 1_800), excluded,
        ])
        let planner = FakePlanner([.capture, .perform(.scroll(.down, amount: 1)), .perform(PlannerSample.nowhere)])
        let harness = plannerHarness(planner: planner, reader: reader, confirm: true)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.actor.performed == [.scroll(.down, amount: 1)])
        #expect(harness.events.failures == [Messages.excludedApp])
        if case .stopped = planner.results.last {} else { Issue.record("expected .stopped, got \(planner.results)") }
    }

    @Test("Screenshots are taken through the session's capturer at long edge 1280")
    func capturesAt1280() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture, .perform(.scroll(.down, amount: 2)), .capture])
        let harness = plannerHarness(planner: planner, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.longEdges == [1280, 1280])
        #expect(harness.actor.performed == [.scroll(.down, amount: 2)])
    }

    // MARK: - Limits

    @Test("The turn's spend is at the cap after an action → the action reports stopped, so the planner sends no further request")
    func spendAtCapStopsBeforeNextRequest() async {
        let meter = CostMeter()
        let usage = sonnetSpend(usd: 0.30)
        // Exactly at the cap: not over it (the per-action check lets the action run), but no request may follow.
        let limits = RunLimits(maxUSD: Pricing.usd(for: usage))
        let planner = FakePlanner([
            .capture, .spend(usage), .perform(.scroll(.down, amount: 2)), .perform(.scroll(.down, amount: 2)),
        ], meter: meter, honoursStops: false)
        let harness = plannerHarness(planner: planner, limits: limits, costMeter: meter)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.scroll(.down, amount: 2)])
        #expect(planner.results.count == 2 && planner.results.allSatisfy(isStopped))
        #expect(harness.events.spoken.last == Messages.limit(.spend, limits, performed: 1))
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The turn's spend is at the cap before a screenshot → no capture, no request")
    func spendAtCapStopsBeforeCapture() async {
        let meter = CostMeter()
        let usage = sonnetSpend(usd: 0.30)
        let limits = RunLimits(maxUSD: Pricing.usd(for: usage))
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.spend(usage), .capture], meter: meter, honoursStops: false)
        let harness = plannerHarness(planner: planner, capturer: capturer, limits: limits, costMeter: meter)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 0)
        #expect(harness.events.spoken.last == Messages.limit(.spend, limits, performed: 0))
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Spend limit reached in the middle of a batch → stopped, no further action runs")
    func spendLimitMidBatch() async {
        let meter = CostMeter()
        let click = FakePlanner.Step.perform(PlannerSample.onSalva)
        let planner = FakePlanner([.capture, click, click, .spend(sonnetSpend(usd: 0.6)), click, click], meter: meter, honoursStops: false)
        let harness = plannerHarness(planner: planner, limits: halfDollar, costMeter: meter)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.count == 2)
        #expect(planner.results.prefix(2).allSatisfy { $0 == .performed(.ok) })
        #expect(planner.results.dropFirst(2).allSatisfy(isStopped))
        #expect(harness.events.spoken.last == "Limite di spesa di $0.50 per esecuzione raggiunto: mi fermo dopo 2 azioni eseguite. Di' «continua» per riprendere.")
        #expect(harness.events.spoken.first == plannerStart && harness.events.spoken.count == 2)
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The time limit is checked before every screenshot, not only before actions")
    func timeLimitBeforeScreenshot() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([
            .capture,
            .call { clock.withLock { $0 = $0.addingTimeInterval(310) } },
            .capture,
        ])
        let harness = plannerHarness(planner: planner, capturer: capturer, clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 1)
        #expect(harness.events.spoken.last == "Limite di 300 s per esecuzione raggiunto: mi fermo, nessuna azione eseguita. Di' «continua» per riprendere.")
        #expect(harness.events.failures.isEmpty)
    }

    // MARK: - No screenshot where none is needed

    @Test("No screenshot and no planner for the instant, element and executor routes")
    func noScreenshotOutsidePlanner() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(
            planner: planner, reader: FakeReader(Sample.snapshot()), capturer: capturer,
            executor: FakeExecutor(lines: ["press #3"])
        )
        await harness.run("scorri giù")
        await harness.run("clicca Avanti")
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes.map(\.name) == ["instant", "element", "executor"])
        #expect(harness.actor.performed.count == 3)
        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
    }

    @Test("Dry-run is guide mode: the planner runs as a guide on every planner path; no process, ever")
    func dryRunGuides() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture])
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let runner = testRunner(launcher, tasksRoot: root)
        let sparse = plannerHarness(mode: .dryRun, planner: planner, capturer: capturer, runner: runner)
        await sparse.run(Sample.modelUtterance)
        await sparse.run("in background riordina i download")
        let full = plannerHarness(
            mode: .dryRun, planner: planner, reader: FakeReader(Sample.snapshot()), capturer: capturer,
            executor: FakeExecutor(lines: ["escalate"]), runner: runner
        )
        await full.run(Sample.modelUtterance)

        #expect(sparse.events.skips == ["Guida: avvierei un compito in background: riordina i download"])
        #expect(full.events.skips.isEmpty)
        #expect(sparse.events.failures.isEmpty && full.events.failures.isEmpty)
        // The sparse table's planner turn and the executor's «escalate»: each a guide that looks once.
        #expect(planner.modes == [.guide, .guide])
        #expect(capturer.captures == 2)
        #expect(sparse.actor.performed.isEmpty && full.actor.performed.isEmpty)
        #expect(launcher.requests.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    // MARK: - Hand-over

    @Test("«pensa bene, …» starts the planner on the stronger model; a plain request does not")
    func deepThinkingStartsEscalated() async {
        let planner = FakePlanner()
        let harness = plannerHarness(planner: planner)
        await harness.run("pensa bene, compila il modulo con i miei dati")
        await harness.run(Sample.modelUtterance)

        #expect(planner.runs == [
            .init(goal: "pensa bene, compila il modulo con i miei dati", startEscalated: true),
            .init(goal: Sample.modelUtterance, startEscalated: false),
        ])
    }

    @Test("escalate mid-stream hands over to the planner once; afterwards its host is inert")
    func escalateHandsOverOnce() async throws {
        // «Salva» (#3) of the turn's table: a leaf, judged as itself.
        let onSalva = Action.clickPoint(x: 140, y: 25)
        let planner = FakePlanner([.capture, .perform(onSalva)])
        let harness = plannerHarness(
            planner: planner, reader: FakeReader(Sample.snapshot()),
            executor: FakeExecutor(lines: ["escalate", "escalate", "press #3"])
        )
        await harness.run(Sample.modelUtterance)

        #expect(planner.runs.count == 1)
        #expect(harness.actor.performed == [onSalva])
        #expect(harness.journal.records.first?.route == "executor")

        let host = try #require(planner.host)
        let eventsAfterTurn = harness.events.all.count
        let late = await host.perform(.press(3))
        #expect(isStopped(late))
        await #expect(throws: (any Error).self) { _ = try await host.captureFrame() }
        #expect(harness.actor.performed == [onSalva])
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.events.all.count == eventsAfterTurn)
    }

    enum Interruption: String, CaseIterable {
        case cancel, doubleEscape, userActivity
    }

    @Test("cancel(), double Escape or the user's own input during a planner run → no further action, the run ends", arguments: Interruption.allCases)
    func interruptionEndsPlannerRun(_ interruption: Interruption) async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let planner = FakePlanner(
            [.capture] + Array(repeating: .perform(PlannerSample.onSalva), count: 3),
            honoursStops: false
        )
        let harness = plannerHarness(planner: planner, actor: actor)
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        let entered = await eventually { actor.entered.isOpen }
        #expect(entered)
        guard entered else {   // fail instead of hanging when the click never reaches the actor
            harness.session.cancel()
            await turn.value
            return
        }
        #expect(harness.session.state == .acting)

        switch interruption {
        case .cancel: harness.session.cancel()
        case .doubleEscape: harness.input.send(.doubleEscape)
        case .userActivity: harness.input.send(.userActivity)
        }
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(actor.performed.count == 1)
        #expect(planner.ended.isOpen)
        #expect(planner.results.count == 3)
        #expect(planner.results.allSatisfy(isStopped))
        // The owner's stop: one written reply after «Guardo lo schermo.», no error.
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.spoken.count == 2 && harness.events.spoken.first == plannerStart)
        #expect(harness.session.state == .idle)
    }

    // MARK: - Outcomes

    @Test("done → a short spoken confirmation (the summary if present), no error")
    func doneIsSpoken() async {
        let summarised = plannerHarness(planner: FakePlanner(outcome: .done(summary: "Ho compilato il modulo.")))
        await summarised.run(Sample.modelUtterance)
        let silent = plannerHarness(planner: FakePlanner(outcome: .done(summary: nil)))
        await silent.run(Sample.modelUtterance)

        #expect(summarised.events.spoken == [plannerStart, "Ho compilato il modulo."])
        #expect(silent.events.spoken == [plannerStart, "Fatto."])
        #expect(summarised.events.failures.isEmpty && silent.events.failures.isEmpty)
        // Each line is spoken by a task of its own: with a planner that takes no time their order is not certain.
        #expect(await eventually { Set(summarised.speaker.spoken) == [plannerStart, "Ho compilato il modulo."] })
        #expect(summarised.journal.records.first?.error == nil)
    }

    @Test("ask → the question is spoken and the turn ends without error")
    func askIsSpoken() async {
        let harness = plannerHarness(planner: FakePlanner(outcome: .ask("Quale file devo aprire?")))
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.spoken == [plannerStart, "Quale file devo aprire?"])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("stopped or failed from the planner itself → a visible Italian error", arguments: [
        PlannerOutcome.stopped("Mi sono fermato: due azioni di fila sono state rifiutate."),
        PlannerOutcome.failed("Errore di rete: non riesco a raggiungere Claude."),
    ])
    func plannerErrorsAreVisible(_ outcome: PlannerOutcome) async {
        let harness = plannerHarness(planner: FakePlanner(outcome: outcome))
        await harness.run(Sample.modelUtterance)

        switch outcome {
        case .stopped(let text), .failed(let text): #expect(harness.events.failures == [text])
        default: Issue.record("unexpected argument")
        }
        #expect(harness.events.spoken == [plannerStart])
    }

    // MARK: - Missing key, permission, screen

    @Test("No API key → the readable missing-key error, and no screenshot")
    func noKeyFails() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let harness = plannerHarness(planner: nil, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures == [Messages.missingKey])
        #expect(harness.events.failures.first?.contains("onlysky key set") == true)
        #expect(capturer.captures == 0)
    }

    @Test("Screen Recording missing (capture throws) → an error naming the permission", arguments: [
        PlatformError.permissionMissing(.screenRecording) as any Error,
        FakeError(message: "cattura non riuscita") as any Error,
    ])
    func captureFailureNamesPermission(_ error: any Error) async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let harness = plannerHarness(planner: planner, capturer: FakeCapturer(error: error))
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures.count == 1)
        #expect(harness.events.failures.first?.contains("Registrazione schermo") == true)
        #expect(harness.actor.performed.isEmpty)
    }

    // MARK: - Excluded apps and the main display

    @Test("Frontmost app excluded (a password manager, OnlySky itself) → not routed, nothing captured, the planner never starts", arguments: [
        "com.1password.1password", "com.apple.keychainaccess", "local.onlysky.app",
    ])
    func excludedAppNeverCaptured(_ bundleID: String) async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let table = Sample.snapshot(app: "Esclusa", bundleID: bundleID, elements: PlannerSample.elements)
        let harness = plannerHarness(planner: planner, reader: FakeReader(table), capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes.isEmpty)
        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.events.failures == [Messages.excludedApp])
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("The app becomes excluded during the run → no further screenshot, no further action, the run ends")
    func appBecomesExcludedMidRun() async {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: PlannerSample.elements, takenAt: 3_000)
        // Reads: the turn's table, the check before the first screenshot, the read before the scroll, the
        // check before the second screenshot.
        let reader = FakeReader(sequence: [
            PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), PlannerSample.snapshot(takenAt: 2_500), excluded,
        ])
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(
            [.capture, .perform(.scroll(.down, amount: 2)), .capture, .perform(PlannerSample.onSalva)],
            honoursStops: false
        )
        let harness = plannerHarness(planner: planner, reader: reader, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 1)
        #expect(harness.actor.performed == [.scroll(.down, amount: 2)])
        #expect(planner.results.count == 2)
        #expect(planner.results.last.map(isStopped) == true)
        #expect(harness.events.failures == ["app esclusa: nessuna cattura dello schermo (1Password). Mi fermo."])
        #expect(harness.events.spoken == [plannerStart])
    }

    @Test("Frontmost window wholly on another display → nothing captured, the planner never starts")
    func windowOnOtherDisplayRefused() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture])
        let elsewhere = PlannerSample.elements.map { item in
            element(item.id, item.role, item.label, x: item.frame.minX + 2_000, y: item.frame.minY,
                    width: item.frame.width, height: item.frame.height, focused: item.focused)
        }
        let harness = plannerHarness(planner: planner, reader: FakeReader(PlannerSample.snapshot(elements: elsewhere)), capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.events.failures == [Messages.windowOffMainDisplay])
    }

    @Test("A window across two displays, or an empty table, passes the display check (empty tables are refused separately)")
    func displayCheckEdges() {
        let display = PlannerSample.mainDisplay
        let across = PlannerSample.snapshot(elements: [element(1, "AXButton", "A", x: 1_250, y: 10, width: 100, height: 30)])
        let empty = PlannerSample.snapshot(elements: [])
        let away = PlannerSample.snapshot(elements: [element(1, "AXButton", "A", x: -900, y: 10, width: 100, height: 30)])
        #expect(!CaptureGuard.isOffDisplay(across, display))
        #expect(!CaptureGuard.isOffDisplay(empty, display))
        #expect(CaptureGuard.isOffDisplay(away, display))
    }

    @Test("Model text is only spoken: a summary that looks like commands is never run, routed or parsed")
    func modelTextIsNotRouted() async {
        let summary = "press #1\nclicca Elimina\nin background cancella tutto"
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = plannerHarness(planner: FakePlanner(outcome: .done(summary: summary)), runner: testRunner(launcher, tasksRoot: root))
        await harness.run(Sample.modelUtterance)
        try? await Task.sleep(for: .milliseconds(30))

        #expect(harness.events.spoken == [plannerStart, "press #1 clicca Elimina in background cancella tutto"])
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.heard == [Sample.modelUtterance])
        #expect(harness.journal.records.count == 1)
        #expect(launcher.requests.isEmpty)
    }

    @Test("Act mode: «Guardo lo schermo.» is spoken once before the first screenshot; guide mode says its own line")
    func plannerStartIsAnnounced() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let saidFirst = Locked(false)
        let box = Locked<Harness?>(nil)
        let harness = plannerHarness(planner: nil, capturer: capturer)
        // The planner's first step checks that the announcement was already made.
        let planner = FakePlanner([
            .call {
                let said = await eventually(timeout: .seconds(1)) { box.current?.events.spoken == [plannerStart] }
                saidFirst.withLock { $0 = said }
            },
            .capture,
        ])
        let acting = plannerHarness(planner: planner, capturer: capturer)
        box.withLock { $0 = acting }
        await acting.run(Sample.modelUtterance)
        let dry = plannerHarness(mode: .dryRun, planner: FakePlanner())
        await dry.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)

        #expect(acting.events.spoken.first == plannerStart)
        #expect(acting.events.spoken.filter { $0 == plannerStart }.count == 1)
        #expect(saidFirst.current)
        // Guide mode says its own line instead.
        #expect(dry.events.spoken.first == Messages.guidanceStarting)
        #expect(!dry.events.spoken.contains(plannerStart))
        // No key: nothing starts, nothing is announced.
        #expect(harness.events.spoken.isEmpty)
    }

    @Test("Act mode with a readable but empty element table → the planner is refused before any screenshot")
    func emptyTableRefused() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture])
        let empty = PlannerSample.snapshot(elements: [])
        let harness = plannerHarness(planner: planner, reader: FakeReader(empty), capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.planner])
        #expect(harness.events.failures == [Messages.emptyTableForPlanner])
        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
    }

    @Test("The key exists but cannot be read → the planner path says so, not «missing key»")
    func unreadableKeyOnPlannerPath() async {
        let harness = plannerHarness(planner: nil, modelUnavailableMessage: Messages.keyUnreadable)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures == [Messages.keyUnreadable])
        #expect(Messages.keyUnreadable.contains("la chiave c'è ma non è leggibile dal Portachiavi"))
    }

    @Test("Act mode without a readable element table → no screenshot is sent; the turn says why")
    func unreadableScreenFailsBeforeCapture() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner, reader: FakeReader(error: FakeError(message: "AX negato")), capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.planner])
        #expect(harness.events.failures.first?.contains("Non riesco a leggere gli elementi dello schermo") == true)
        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
    }
}
