// The real `ComputerUsePlanner` on a scripted SSE transport, wired through the session: what the model
// receives after a refusal, the spend limit with the meter on the planner's client, a missing Screen
// Recording permission. No real API call: every response is hand-written.
//
// The scripts never rely on when the planner captures on its own (before its first request or only when
// the model asks): each one starts with the model asking for a `screenshot`.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Planner integration (real planner, scripted transport)")
struct PlannerIntegrationTests {
    private func harness(
        _ planner: ComputerUsePlanner, meter: CostMeter, capturer: FakeCapturer,
        confirm: Bool = false, scorer: RiskScoring? = nil, limits: RunLimits = RunLimits(), actor: FakeActor = FakeActor()
    ) -> Harness {
        Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor, confirm: confirm, scorer: scorer, limits: limits,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            costMeter: meter, capturer: capturer
        )
    }

    private static let screenshot = PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")])

    @Test("A left_click on «Elimina» (2x screenshot) asks for confirmation; refused → the model receives the refusal, nothing runs")
    func refusalReachesModel() async throws {
        let frame = CapturedFrame(jpeg: Data("frame".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 2.0, takenAt: Date(timeIntervalSince1970: 0))
        let http = ScriptedHTTP([
            Self.screenshot,
            PlannerSSE.calls([PlannerSSE.click("t1", x: 65, y: 58)]),
            PlannerSSE.done("Non ho eliminato nulla."),
        ])
        let meter = CostMeter()
        let harness = harness(scriptedPlanner(http, meter: meter), meter: meter, capturer: FakeCapturer(frame: frame), confirm: false)
        await harness.run(Sample.modelUtterance)

        let asked = try #require(harness.confirmer.asked.first)
        #expect(asked.action == .clickPoint(x: 130, y: 116))
        #expect(asked.targetLabel == "Elimina")
        #expect(harness.actor.performed.isEmpty)
        #expect(http.sent.count == 3)
        #expect(http.sentBodies.last?.contains("declined by user or policy") == true)
        #expect(harness.events.spoken == [plannerStart, "Non ho eliminato nulla."])
        #expect(harness.events.failures.isEmpty)
        // The planner's client reports into the session's meter: the turn's cost includes its requests.
        #expect((harness.journal.records.first?.costUSD ?? 0) > 0)
    }

    @Test("Batch of two clicks: the first one's confirmation refused → the second is neither gated nor performed")
    func refusalStopsTheBatch() async {
        let scorer = FakeScorer(risk: 0.0)
        let http = ScriptedHTTP([
            Self.screenshot,
            PlannerSSE.calls([PlannerSSE.click("t1", x: 130, y: 115), PlannerSSE.click("t2", x: 230, y: 215)]),
            PlannerSSE.done("Mi fermo qui."),
        ])
        let meter = CostMeter()
        let harness = harness(scriptedPlanner(http, meter: meter), meter: meter, capturer: FakeCapturer(frame: PlannerSample.frame), confirm: false, scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.targetLabel) == ["Elimina"])
        #expect(!scorer.received.contains { $0.target?.label == "Salva" })
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.count == 1)
    }

    @Test("Spend limit reached in the middle of a batch → stopped; no further action and no further request")
    func spendLimitStopsBatch() async {
        let meter = CostMeter()
        // The decider spends $0.60 when the first click is gated: the second click is over the $0.50 cap.
        let scorer = MeteredScorer(meter: meter, usd: 0.60)
        let http = ScriptedHTTP([
            Self.screenshot,
            PlannerSSE.calls([
                PlannerSSE.click("t1", x: 230, y: 215), PlannerSSE.click("t2", x: 230, y: 215), PlannerSSE.click("t3", x: 230, y: 215),
            ]),
            PlannerSSE.done("Fatto."),
        ])
        let harness = harness(scriptedPlanner(http, meter: meter), meter: meter, capturer: FakeCapturer(frame: PlannerSample.frame), scorer: scorer, limits: halfDollar)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(scorer.calls == 1)
        #expect(http.sent.count == 2)
        #expect(harness.events.spoken == [plannerStart, "Limite di spesa di $0.50 per esecuzione raggiunto: mi fermo dopo 1 azione eseguita. Di' «continua» per riprendere."])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("Screen Recording missing → the error names the permission; nothing is performed")
    func captureFailureNamesPermission() async {
        let http = ScriptedHTTP([Self.screenshot, PlannerSSE.calls([PlannerSSE.click("t1", x: 230, y: 215)]), PlannerSSE.done("Fatto.")])
        let meter = CostMeter()
        let capturer = FakeCapturer(error: PlatformError.permissionMissing(.screenRecording))
        let harness = harness(scriptedPlanner(http, meter: meter), meter: meter, capturer: capturer)
        await harness.run(Sample.modelUtterance)

        #expect(capturer.captures == 1)
        #expect(http.sent.count <= 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.failures.count == 1)
        #expect(harness.events.failures.first?.contains("Registrazione schermo") == true)
    }
    // MARK: - The host is asked before every request

    /// A response whose only call cannot be mapped (no coordinate): nothing performed, no screenshot.
    private static let unmappable = PlannerSSE.calls([PlannerSSE.Call(id: "u1", name: "left_click", input: "{}")])

    /// What one planner response costs on the meter.
    private func responseCost() async -> Double {
        let meter = CostMeter()
        let http = ScriptedHTTP([PlannerSSE.done("Fatto.")])
        let probe = harness(scriptedPlanner(http, meter: meter), meter: meter, capturer: FakeCapturer(frame: PlannerSample.frame))
        await probe.run(Sample.modelUtterance)
        return meter.totalUSD
    }

    @Test("Spend cap reached after mapping-error turns (no perform, no screenshot) → no further request")
    func capAfterMappingErrors() async {
        let cost = await responseCost()
        #expect(cost > 0)
        let limits = RunLimits(maxUSD: cost * 2)
        let http = ScriptedHTTP([Self.unmappable])
        let meter = CostMeter()
        let harness = harness(scriptedPlanner(http, meter: meter), meter: meter, capturer: FakeCapturer(frame: PlannerSample.frame), limits: limits)
        await harness.run(Sample.modelUtterance)

        #expect(http.sent.count == 2)
        #expect(harness.events.spoken.last == Messages.limit(.spend, limits, performed: 0))
        #expect(harness.events.failures.isEmpty)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Monthly cap reached during the run → no further request")
    func monthlyCapBeforeRequest() async {
        let cost = await responseCost()
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 12, 15))
        let ledger = testLedger(directory, clock: clock)
        _ = ledger.add(1 - cost * 1.5, capUSD: 1)            // the second response crosses the month's cap
        let http = ScriptedHTTP([Self.unmappable])
        let meter = CostMeter()
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(scriptedPlanner(http, meter: meter), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            costMeter: meter, clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), monthlyLedger: ledger, monthlyCapUSD: 1
        )
        await harness.run(Sample.modelUtterance)

        #expect(http.sent.count == 2)
        #expect(harness.events.failures.count == 1)
        #expect(harness.events.failures.first?.contains("tetto mensile") == true)
    }

    @Test("Spend cap reached by an action's round → its result never goes back")
    func capAfterAction() async {
        let http = ScriptedHTTP([
            Self.screenshot,
            PlannerSSE.calls([PlannerSSE.Call(id: "w1", name: "scroll", input: #"{"coordinate":[640,400],"scroll_direction":"down","scroll_amount":2}"#)]),
        ])
        let meter = CostMeter()
        let limits = halfDollar
        let actor = FakeActor { _, _ in
            meter.record(sonnetSpend(usd: 0.6))
            return .ok
        }
        let harness = harness(
            scriptedPlanner(http, meter: meter), meter: meter, capturer: FakeCapturer(frame: PlannerSample.frame), limits: limits, actor: actor
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.count == 1)
        #expect(http.sent.count == 2)           // the scroll's result never goes back
        #expect(harness.events.spoken.last == Messages.limit(.spend, limits, performed: 1))
        #expect(harness.events.failures.isEmpty)
    }
}
