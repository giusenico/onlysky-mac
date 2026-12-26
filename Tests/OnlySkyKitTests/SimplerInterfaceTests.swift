// Simpler interface (Kit side): every physical Esc reaches the app as `.escapePressed` (it closes the written
// reply without a monitor of its own), and a turn that stopped before finishing without anything breaking
// ends with a written reply, never with `.failed`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

extension EventLog {
    var escapes: Int {
        all.filter { if case .escapePressed = $0 { return true } else { return false } }.count
    }
}

@Suite("Simpler interface — Esc for the app")
struct EscapePressedTests {
    @Test("Idle: one Esc → one .escapePressed; no turn, no state change, listening untouched, nothing journaled")
    func idleEscape() async throws {
        let harness = Harness(mode: .act)
        try harness.session.start(preparingVoice: false)
        harness.input.send(.escapePressed)
        #expect(await harness.events.waitUntil { _ in harness.events.escapes == 1 })
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.events.escapes == 1)
        #expect(harness.session.state == .idle)
        #expect(harness.journal.records.isEmpty)
        #expect(harness.events.failures.isEmpty)
        #expect(!harness.events.all.contains { if case .continuousListening = $0 { return true } else { return false } })
        #expect(SessionEventText.line(for: .escapePressed, mode: .act) == "tasto Esc premuto")
    }

    @Test("A double Esc: both presses reach the app, then the kill switch acts as before")
    func pair() async throws {
        let rig = try await ListeningRig.make([], mode: .act)
        rig.harness.input.send(.escapePressed)
        rig.harness.input.send(.escapePressed)
        rig.harness.input.send(.doubleEscape)
        #expect(await rig.events.waitUntil { _ in rig.events.skips.contains(Messages.listeningOffByEscape) })
        #expect(!rig.session.isContinuousListening)
        #expect(rig.events.listeningStatuses.last == .off)
        #expect(rig.events.escapes == 2)
    }

    @Test("A single Esc alone does not stop a running turn (the press's user activity does, as before)")
    func turnKeepsRunning() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(mode: .act, actor: actor)
        try harness.session.start(preparingVoice: false)
        let turn = Task { await harness.session.handle(utterance: "scorri giù") }
        await actor.entered.wait()
        harness.input.send(.escapePressed)
        #expect(await harness.events.waitUntil { _ in harness.events.escapes == 1 })
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.events.failures.isEmpty)
        actor.release?.signal()
        await turn.value
        #expect(harness.journal.records.first?.error == nil)
        #expect(harness.journal.records.count == 1)
    }

    @Test("No monitor running (never started, or the session stopped): nothing is emitted")
    func noMonitor() async throws {
        let harness = Harness(mode: .act)
        harness.input.send(.escapePressed)
        try harness.session.start(preparingVoice: false)
        harness.session.stop()
        harness.input.send(.escapePressed)
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.events.escapes == 0)
    }
}

/// The turn's written replies: every `.spoke`, in order.
private func replies(_ harness: Harness) -> [String] { harness.events.spoken }

@Suite("Simpler interface — stopped before finishing is a reply, not an error")
struct EarlyEndingRepliesTests {
    @Test("Executor route, spend limit: the limit sentence is the reply (spoken when replies are), no .failed; error and reply journaled")
    func spendLimit() async throws {
        let limits = halfDollar
        let meter = CostMeter()
        let actor = FakeActor { _, _ in
            meter.record(sonnetSpend(usd: 0.6))
            return .ok
        }
        let harness = Harness(
            mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #4", "press #4"]), limits: limits, costMeter: meter
        )
        await harness.run(Sample.modelUtterance)
        let sentence = Messages.limit(.spend, limits, performed: 1)
        #expect(harness.events.failures.isEmpty)
        #expect(replies(harness).last == sentence)
        #expect(await eventually { harness.speaker.spoken.contains(sentence) })
        #expect(harness.journal.records.first?.error == sentence)
        #expect(harness.journal.details.first??.reply == sentence)
        #expect(harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }

    @Test("Executor route, time limit while the request hangs: the sentence is the reply, no .failed")
    func timeLimitExecutor() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let executor = HangingExecutor(clock: clock, advancing: 310)
        let harness = Harness(mode: .act, executor: executor, clock: clock)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        let ended = await eventually(timeout: .seconds(3)) { executor.terminated.isOpen }
        if !ended { harness.session.cancel() }
        await turn.value
        _ = await harness.events.waitForTurns(1)
        let sentence = Messages.limit(.time, RunLimits(), performed: 0)
        #expect(harness.events.failures.isEmpty)
        #expect(replies(harness).last == sentence)
        #expect(harness.journal.records.first?.error == sentence)
        #expect(harness.journal.details.first??.reply == sentence)
    }

    @Test("Planner, time limit after one action: the sentence with «continua», ended limit:time, «continua» resumes")
    func timeLimitPlanner() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let hang = Latch()
        let planner = FakePlanner([
            .capture, .perform(PlannerSample.onSalva),
            .call {
                clock.withLock { $0 = $0.addingTimeInterval(310) }
                await hang.wait()
            },
        ], honoursStops: false)
        let harness = plannerHarness(planner: planner, clock: clock)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        let ended = await eventually(timeout: .seconds(3)) { planner.ended.isOpen }
        if !ended { hang.signal() }
        await turn.value
        _ = await harness.events.waitForTurns(1)
        let sentence = Messages.limit(.time, RunLimits(), performed: 1)
        #expect(sentence.contains("«continua»"))
        #expect(harness.events.failures.isEmpty)
        #expect(replies(harness).last == sentence)
        #expect(harness.journal.details.first??.ended == "limit:time")
        #expect(harness.session.continuesLastTurn("continua", now: clock.current))
    }

    @Test("Spend limit before a re-plan: the sentence is the reply, no .failed")
    func spendLimitBeforeReplan() async {
        let meter = CostMeter()
        let usage = Usage(model: "claude-haiku-5-5", inputTokens: 100_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)
        let limits = RunLimits(maxUSD: Pricing.usd(for: usage))
        let executor = FakeExecutor([[.usage(usage), .text("press #3")]], costMeter: meter)
        let harness = Harness(mode: .act, actor: FakeActor { _, _ in .staleTarget }, executor: executor, limits: limits, costMeter: meter)
        await harness.run(Sample.modelUtterance)
        let sentence = Messages.limit(.spend, limits, performed: 0)
        #expect(harness.events.failures.isEmpty)
        #expect(replies(harness).last == sentence)
        #expect(harness.journal.records.first?.error == sentence)
    }

    @Test("Planner, spend limit with a live line: the line is cleared, then the sentence; ended limit:spend")
    func liveLineCleared() async {
        let limits = halfDollar
        let meter = CostMeter()
        let planner = FakePlanner([
            .reply(["Sto ", "cercando"]), .perform(.scroll(.down, amount: 2)), .spend(sonnetSpend(usd: 0.6)),
            .perform(.scroll(.down, amount: 2)),
        ], meter: meter)
        let harness = plannerHarness(planner: planner, limits: limits, costMeter: meter)
        await harness.run(Sample.modelUtterance)
        let sentence = Messages.limit(.spend, limits, performed: 1)
        let tail = harness.events.all.compactMap { event -> String? in
            switch event {
            case .replyPartial(let text): return "partial:\(text)"
            case .spoke(let text): return "spoke:\(text)"
            default: return nil
            }
        }
        #expect(tail.suffix(3) == ["partial:Sto cercando", "partial:", "spoke:\(sentence)"])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.details.first??.ended == "limit:spend")
    }

    @Test("The owner stops the turn (stop word, double Esc, taking over): the reason is written, never spoken, never .failed")
    func ownerStops() async throws {
        for stop in ["voice", "escape", "activity"] {
            let actor = FakeActor(holdUntilReleased: true)
            let harness = Harness(mode: .act, actor: actor, spokenReplies: true)
            try harness.session.start(preparingVoice: false)
            let turn = Task { await harness.session.handle(utterance: "scorri giù") }
            await actor.entered.wait()
            let reason: String
            switch stop {
            case "voice":
                reason = Messages.stoppedByVoice
                await harness.session.handle(utterance: "stop")
            case "escape":
                reason = Messages.cancelled
                harness.input.send(.doubleEscape)
            default:
                reason = Messages.suspendedByUser
                harness.advance(seconds: 1)
                harness.input.send(.userActivity)
            }
            await turn.value
            _ = await harness.events.waitForTurns(1)
            actor.release?.signal()
            #expect(harness.events.failures.isEmpty, "\(stop)")
            #expect(replies(harness).contains(reason), "\(stop)")
            #expect(harness.journal.records.first?.error == reason, "\(stop)")
            try await Task.sleep(for: .milliseconds(20))
            #expect(!harness.speaker.spoken.contains(reason), "\(stop)")
        }
    }

    @Test("Real failures stay .failed: API error, no key, monthly cap, excluded app")
    func realFailures() async throws {
        let api = Harness(mode: .act, executor: FakeExecutor([[.fail(ClaudeError.unauthorized)]]))
        await api.run(Sample.modelUtterance)
        #expect(api.events.failures.count == 1)

        let noKey = Harness(mode: .act, executor: nil, modelUnavailableMessage: "Manca la chiave API.")
        await noKey.run(Sample.modelUtterance)
        #expect(noKey.events.failures == ["Manca la chiave API."])

        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 12, 15))
        let ledger = testLedger(directory, clock: clock)
        _ = ledger.add(1.00, capUSD: 1)
        let meter = CostMeter()
        let capped = Harness(
            mode: .act, executor: SpendingExecutor(meter: meter, usd: 0.10), costMeter: meter, clock: clock,
            monthlyLedger: ledger, monthlyCapUSD: 1
        )
        await capped.run(Sample.modelUtterance)
        #expect(capped.events.failures.count == 1)
        #expect(capped.events.spoken.isEmpty)

        // The month's cap crossed during a planner run: a refusal, not a limit of the turn.
        let usage = Usage(model: "claude-haiku-5-5", inputTokens: 100_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)
        let midDirectory = makeUsageDirectory()
        defer { removeUsageDirectory(midDirectory) }
        let midLedger = testLedger(midDirectory, clock: clock)
        _ = midLedger.add(0.999, capUSD: 1)
        let midMeter = CostMeter()
        let planner = FakePlanner([.spend(usage), .request, .perform(.scroll(.down, amount: 2))], meter: midMeter)
        let midRun = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            costMeter: midMeter, clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), monthlyLedger: midLedger, monthlyCapUSD: 1
        )
        await midRun.run(Sample.modelUtterance)
        #expect(midRun.actor.performed.isEmpty)
        #expect(midRun.events.failures.count == 1)
        #expect(!midRun.events.spoken.contains { $0.contains("per un compito") })

        let excluded = Harness(mode: .act, reader: FakeReader(Sample.snapshot(app: "1Password", bundleID: "com.1password.1password")),
                               executor: FakeExecutor(lines: ["press #4"]))
        await excluded.run(Sample.modelUtterance)
        #expect(excluded.events.failures == [Messages.excludedApp])
    }
}

@Suite("Simpler interface — ignored-sentence texts")
struct IgnoredReasonTextTests {
    @Test("Every reason has a short Italian text; the approval-like one never suggests that speech approves")
    func texts() {
        let reasons: [OpenMicIgnoreReason] = [.empty, .tooShort, .filler, .notARequest, .acknowledgement, .approvalLike]
        let texts = reasons.map(Messages.ignored)
        #expect(Set(texts).count == reasons.count)
        #expect(texts.allSatisfy { !$0.isEmpty && $0.count <= 60 })
        let approval = Messages.ignored(.approvalLike).lowercased()
        #expect(!["conferm", "approv", "autorizz", "consens"].contains { approval.contains($0) })
    }
}
