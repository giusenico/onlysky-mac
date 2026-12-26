// Guide mode («Guida», K2): in dry-run a planner turn runs the planner in `PlannerMode.guide`. OnlySky looks,
// points (`.guidancePoint`), waits for the owner's own step (`.guidanceWaiting`) and never acts. Every wait in
// these tests is bounded: a turn that does not end within 3 s is cancelled and the test fails.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// A dry-run session whose planner is `planner`, with the input monitor started (the owner's clicks and keys).
func guideHarness(
    _ planner: FakePlanner, mode: ExecutionMode = .dryRun, reader: FakeReader = FakeReader(PlannerSample.snapshot()),
    executor: (any ActionLineStreaming)? = nil, limits: RunLimits = RunLimits(), settler: FakeSettler = FakeSettler(),
    capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame),
    runner: any BackgroundTaskRunning = testRunner(TestLauncher(), tasksRoot: makeTasksRoot()),
    secureInput: SecureInputProbe = SecureInputProbe { false }, preparingVoice: Bool = false,
    tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) throws -> Harness {
    let harness = Harness(
        mode: mode, reader: reader, executor: executor, limits: limits, escalation: testEscalation(planner, runner: runner),
        capturer: capturer, secureInput: secureInput, settlerOverride: settler, tuning: tuning
    )
    try harness.session.start(preparingVoice: preparingVoice)
    return harness
}

/// Starts a turn in the background: the test drives the guided wait meanwhile.
func beginTurn(_ harness: Harness, _ utterance: String = Sample.modelUtterance) -> Task<Void, Never> {
    Task { await harness.session.handle(utterance: utterance) }
}

/// `turn` has finished, waited for at most `seconds` of real time. A turn still running then (a regression, e.g.
/// a wait that ignores cancellation) fails the test instead of hanging the run: the session is cancelled and the
/// turn is left behind.
func turnFinished(_ turn: Task<Void, Never>, _ harness: Harness, seconds: Double = 3) async -> Bool {
    let finished = await finishes(turn, within: seconds)
    if !finished { harness.session.cancel() }
    return finished
}

/// The `count`-th wait for the owner has begun (bounded).
func guidanceWaiting(_ harness: Harness, _ count: Int = 1) async -> Bool {
    await harness.events.waitUntil { events in events.filter { $0 == .guidanceWaiting(true) }.count >= count }
}

/// `turns` turns have finished (bounded); otherwise the session is cancelled, so nothing is left hanging.
func turnsEnded(_ harness: Harness, _ turns: Int = 1) async -> Bool {
    guard await harness.events.waitForTurns(turns) else {
        harness.session.cancel()
        return false
    }
    return true
}

/// The session has taken in the owner's click or key sent at the current session time.
func activitySeen(_ harness: Harness) async -> Bool {
    let now = harness.clock.current
    return await eventually {
        harness.session.shared.withLock { $0.guidedRun?.waiter.lastActivity } == now
    }
}

/// The owner clicks once, now.
func ownerClicks(_ harness: Harness) async -> Bool {
    harness.input.send(.userActivity)
    return await activitySeen(harness)
}

extension EventLog {
    /// The guide-mode events, in order.
    var guidance: [SessionEvent] {
        all.filter { event in
            switch event {
            case .guidancePoint, .guidanceCleared, .guidanceWaiting: return true
            default: return false
            }
        }
    }
}

private let here = CGPoint(x: 400, y: 300)
private let quietSeconds = Double(SessionTiming.live.guidanceQuietMs) / 1_000

// MARK: - The mode

@Suite("Guida — in dry-run the planner shows how and never acts")
struct GuidanceModeTests {
    @Test("Dry-run: a planner turn runs the planner in guide mode (it looks: a screenshot); act mode is unchanged")
    func guideInDryRun() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Apri il menu File."))
        let harness = try guideHarness(planner)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.planner])
        #expect(planner.modes == [.guide])
        #expect(harness.capturer.captures == 1)
        #expect(harness.events.spoken == [Messages.guidanceStarting, "Apri il menu File."])
        #expect(harness.events.skips.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.journal.details.first??.ended == "done")

        let actPlanner = FakePlanner([.capture], outcome: .done(summary: "Fatto."))
        let act = try guideHarness(actPlanner, mode: .act)
        await act.run(Sample.modelUtterance)
        #expect(actPlanner.modes == [.act])
        #expect(act.events.spoken.first == plannerStart)
    }

    @Test("Dry-run: the executor's «escalate» hands over to the planner in guide mode too")
    func escalationGuides() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Clicca Salva."))
        let harness = try guideHarness(planner, reader: FakeReader(Sample.snapshot()), executor: FakeExecutor(lines: ["escalate"]))
        await harness.run(Sample.modelUtterance)

        #expect(planner.modes == [.guide])
        #expect(harness.events.spoken.last == "Clicca Salva.")
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Dry-run: an instant command keeps «farei»; a background task is only described, never launched")
    func otherRoutesUnchanged() async throws {
        let planner = FakePlanner([.capture])
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = try guideHarness(planner, runner: testRunner(launcher, tasksRoot: root))
        await harness.run("scorri giù")
        await harness.run("in background riordina i download")

        #expect(planner.runs.isEmpty)
        #expect(harness.events.willPerform == [.scroll(.down, amount: 3)])
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.skips == ["Guida: avvierei un compito in background: riordina i download"])
        #expect(launcher.requests.isEmpty)
        #expect(harness.capturer.captures == 0)
    }

    @Test("A guide run never performs: even an action the planner hands over only becomes «farei»")
    func neverPerforms() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco."))
        let harness = try guideHarness(planner)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.journal.records.first?.outcomes.allSatisfy { $0.hasPrefix("dryRun") } == true)
    }
}

// MARK: - The mark

@Suite("Guida — the mark")
struct GuidanceMarkTests {
    @Test("Each point becomes .guidancePoint (global points, the note cleaned); the run's end clears the mark once")
    func pointsAndClear() async throws {
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca\nqui"), .point(CGPoint(x: 520, y: 310), "Poi qui")],
            outcome: .done(summary: "Fatto così.")
        )
        let harness = try guideHarness(planner)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.guidance == [
            .guidancePoint(point: here, note: "Clicca qui"),
            .guidancePoint(point: CGPoint(x: 520, y: 310), note: "Poi qui"),
            .guidanceCleared,
        ])
        let all = harness.events.all
        let cleared = try #require(all.firstIndex(of: .guidanceCleared))
        let finished = try #require(all.firstIndex { if case .finished = $0 { true } else { false } })
        #expect(cleared < finished)
    }

    @Test("A note is plain text: control characters become spaces, at most 200 characters")
    func noteCleaned() async throws {
        let long = String(repeating: "a", count: 300)
        let planner = FakePlanner([.capture, .point(here, "Clicca\u{07}qui"), .point(here, long)], outcome: .done(summary: "Ok."))
        let harness = try guideHarness(planner)
        await harness.run(Sample.modelUtterance)

        let notes = harness.events.guidance.compactMap { event -> String? in
            if case .guidancePoint(_, let note) = event { return note }
            return nil
        }
        #expect(notes.first == "Clicca qui")
        #expect(notes.last?.count == 200)
    }

    @Test("A run that showed no mark clears nothing")
    func noMarkNoClear() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Sono le dieci."))
        let harness = try guideHarness(planner)
        await harness.run("che ore sono?")
        #expect(harness.events.guidance.isEmpty)
    }

    @Test("Stopped while the mark is up: the wait says it ended, then the mark is cleared")
    func clearedWhenStopped() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture])
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        harness.session.cancel()
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.stopped])
        #expect(harness.events.guidance == [
            .guidancePoint(point: here, note: "Clicca qui"), .guidanceWaiting(true), .guidanceWaiting(false), .guidanceCleared,
        ])
        #expect(harness.capturer.captures == 1)
    }

    @Test("The model never sees its own mark: every screenshot comes from the one capturer that leaves OnlySky out")
    func ownWindowsLeftOut() async throws {
        // The live capturer (and the settler built from it) leaves OnlySky's windows out of every frame.
        #expect(LiveComposition.makeCapturer(policy: .default).excludedBundleIDs.contains(CaptureGuard.ownBundleID))
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .capture], outcome: .done(summary: "Ok."))
        let harness = try guideHarness(planner)
        await harness.run(Sample.modelUtterance)
        // Guide screenshots go through the session's capturer, as in act mode: nothing else captures.
        #expect(harness.capturer.captures == 2)
    }
}

// MARK: - The wait

@Suite("Guida — waiting for the owner's step")
struct GuidanceWaitTests {
    @Test("A click or key, then a quiet moment and a settled screen: .acted, and the planner looks again")
    func actedAfterQuiet() async throws {
        let settler = FakeSettler()
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Bene."))
        let harness = try guideHarness(planner, settler: settler)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        try? await Task.sleep(for: .milliseconds(40))
        // The quiet moment is measured on the session clock, which has not moved.
        #expect(planner.waits.isEmpty)
        #expect(settler.waits == 0)

        harness.advance(seconds: quietSeconds + 0.05)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.acted])
        #expect(settler.waits == 1)
        #expect(harness.capturer.captures == 2)
        #expect(harness.events.guidance.filter { if case .guidanceWaiting = $0 { true } else { false } }
            == [.guidanceWaiting(true), .guidanceWaiting(false)])
    }

    @Test("More clicks keep the step going: the quiet moment restarts, but not beyond the cap from the first one")
    func quietRestartsAndIsCapped() async throws {
        let planner = FakePlanner([.capture, .point(here, "Scrivi qui"), .waitForUser], outcome: .done(summary: "Bene."))
        let harness = try guideHarness(planner, tuning: { $0.guidanceActingMaxMs = 2_000 })
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        for _ in 0..<3 {
            harness.advance(seconds: 0.5)
            #expect(await ownerClicks(harness))
            try? await Task.sleep(for: .milliseconds(20))
            #expect(planner.waits.isEmpty)
        }
        // 2.1 s after the first click, 0.6 s after the last one: the cap decides.
        harness.advance(seconds: 0.6)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.acted])
    }

    @Test("Each wait starts afresh: the clicks of the last step never count for the next one")
    func eachWaitAfresh() async throws {
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .point(here, "Ora qui"), .waitForUser], outcome: .done(summary: "Ok.")
        )
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: quietSeconds + 0.05)
        #expect(await guidanceWaiting(harness, 2))
        // The first step's clicks are well past the quiet moment: they must not end the second wait.
        try? await Task.sleep(for: .milliseconds(40))
        #expect(planner.waits == [.acted])
        harness.advance(seconds: 46)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.acted, .timedOut])
    }

    @Test("The talk key alone no longer ends the wait (a push-to-talk «fatto» is the step): a hold cancelled by typing leaves it waiting")
    func talkKeyKeepsWait() async throws {
        // What the owner says decides, once transcribed
        // (`StopAndTakeoverTests`: «fatto» is the step, another command replaces the guide).
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Mi fermo qui."))
        let harness = try guideHarness(planner, preparingVoice: true)
        #expect(await eventually { harness.session.voiceStatus == .ready })
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        harness.input.send(.talkDown)
        #expect(await eventually { harness.session.state == .listening })
        harness.input.send(.talkCancelled)
        #expect(await eventually { harness.session.state == .thinking })
        #expect(planner.waits.isEmpty)
        harness.advance(seconds: 46)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.timedOut])
        #expect(harness.journal.records.first?.error == nil)
    }

    @Test("Nothing for 45 s: .timedOut (the planner then says where it stopped)")
    func timesOut() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser], outcome: .done(summary: "Mi fermo qui."))
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        harness.advance(seconds: 44)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(planner.waits.isEmpty)
        harness.advance(seconds: 1.5)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.timedOut])
        #expect(harness.events.spoken.last == "Mi fermo qui.")
    }

    @Test("Two steps not done in a row: the guide ends with a written reply (never an error) and «continua» resumes")
    func twoTimeouts() async throws {
        let reason = "Mi sono fermato: ho aspettato due volte, e il passo che ti mostravo non è ancora fatto."
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .waitForUser], outcome: .stopped(reason))
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        harness.advance(seconds: 46)
        #expect(await guidanceWaiting(harness, 2))
        harness.advance(seconds: 46)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.timedOut, .timedOut])
        #expect(harness.events.spoken.last == Messages.guidanceEndedEarly(reason))
        #expect(!harness.events.all.contains { if case .failed = $0 { true } else { false } })
        #expect(harness.journal.details.first??.ended == "stopped")
        #expect(harness.journal.details.first??.guidanceWaitMs == 92_000)
        #expect(harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }

    @Test("Act mode: the same planner stop is still reported as before (a visible error)")
    func actStopUnchanged() async throws {
        let planner = FakePlanner([.capture], outcome: .stopped("Fermato."))
        let harness = try guideHarness(planner, mode: .act)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.all.contains(.failed("Fermato.")))
    }

    @Test("The kill switch, a cancel and a new typed command end the wait: .stopped, and the wait says it ended")
    func stops() async throws {
        for stop in ["kill", "cancel", "command"] {
            let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture])
            let harness = try guideHarness(planner)
            let turn = beginTurn(harness)
            #expect(await guidanceWaiting(harness))
            switch stop {
            case "kill": harness.input.send(.doubleEscape)
            case "cancel": harness.session.cancel()
            default: _ = beginTurn(harness, "lascia stare, scorri giù")
            }
            #expect(await turnsEnded(harness, stop == "command" ? 2 : 1))
            #expect(await turnFinished(turn, harness))
            #expect(planner.waits == [.stopped], "\(stop)")
            #expect(harness.events.guidance.contains(.guidanceWaiting(false)), "\(stop)")
            #expect(harness.capturer.captures == 1, "\(stop)")
            #expect(harness.journal.details.first??.ended == (stop == "command" ? "changed" : "stopped"), "\(stop)")
        }
    }
}

// MARK: - The owner's hands

@Suite("Guida — the owner's hands are expected")
struct GuidanceTakeoverTests {
    @Test("Clicks and keys during a guided run never suspend it, while the model thinks or while it waits")
    func neverSuspends() async throws {
        let thinking = Latch()
        let resume = Latch()
        // A step the planner hands over in guide mode only becomes «farei», but it leaves the session `.acting`:
        // there, outside a guided run, the owner's hands would suspend the turn.
        let planner = FakePlanner(
            [.capture, .perform(PlannerSample.onSalva), .call { thinking.signal(); await resume.wait() },
             .point(here, "Clicca qui"), .waitForUser, .capture],
            outcome: .done(summary: "Bene.")
        )
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        defer { resume.signal() }
        #expect(await eventually { thinking.isOpen })
        #expect(harness.session.state == .acting)
        harness.input.send(.userActivity)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(harness.session.shared.withLock { $0.turn?.cancelReason } == nil)
        resume.signal()

        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: quietSeconds + 0.05)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.acted])
        #expect(harness.events.records.first?.error == nil)
        #expect(harness.journal.details.first??.ended == "done")
        #expect(!harness.events.spoken.contains(Messages.suspendedByUser))
    }
}

// MARK: - Limits

@Suite("Guida — limits")
struct GuidanceLimitTests {
    @Test("Time spent waiting for the owner does not count toward the turn's time limit")
    func waitNotCounted() async throws {
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .request, .capture], outcome: .done(summary: "Ottimo.")
        )
        let harness = try guideHarness(planner, limits: RunLimits(maxSeconds: 10, maxUSD: 0.5))
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        harness.advance(seconds: 30)
        #expect(await ownerClicks(harness))
        harness.advance(seconds: quietSeconds + 0.05)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.acted])
        #expect(harness.events.spoken.last == "Ottimo.")
        #expect(harness.journal.details.first??.ended == "done")
    }

    @Test("A whole guided run stops at its hard cap, with a written reply and the «continua» hint")
    func hardCap() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture])
        let harness = try guideHarness(planner, tuning: { $0.guidanceRunMaxMs = 5_000 })
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        harness.advance(seconds: 6)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.stopped])
        #expect(harness.events.spoken.last == Messages.guidanceRunCap(seconds: 5))
        // Said like the time limit: aloud too when replies are spoken (an owner's stop is written only).
        #expect(await eventually { harness.speaker.spoken.contains(Messages.guidanceRunCap(seconds: 5)) })
        #expect(Messages.guidanceRunCap(seconds: 5).contains("«continua»"))
        #expect(harness.journal.details.first??.ended == "limit:guide-time")
        #expect(harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }

    @Test("The guided cap in words: minutes when whole, seconds otherwise")
    func capWords() {
        #expect(Messages.guidanceRunCap(seconds: 600) == "Guida: dopo 10 minuti mi fermo qui. Di' «continua» per riprendere.")
        #expect(Messages.guidanceRunCap(seconds: 90) == "Guida: dopo 90 secondi mi fermo qui. Di' «continua» per riprendere.")
        #expect(SessionTiming.live.guidanceRunMaxMs == 600_000)
        #expect(SessionTiming.live.guidanceWaitTimeoutMs == 45_000)
    }
}

// MARK: - Speech

@Suite("Guida — the open microphone")
struct GuidanceSpeechTests {
    private func rig(_ texts: [String], planner: FakePlanner) async throws -> ListeningRig {
        try await ListeningRig.make(
            texts, mode: .dryRun, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
    }

    @Test("«ok, fatto» while OnlySky waits: .acted at once; never queued as an instruction")
    func doneByVoice() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Bene."))
        let rig = try await rig(["ok, fatto"], planner: planner)
        let turn = beginTurn(rig.harness)
        #expect(await guidanceWaiting(rig.harness))
        rig.listener.hear(0)
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))

        #expect(planner.waits == [.acted])
        #expect(!rig.events.all.contains { if case .instructionQueued = $0 { true } else { false } })
        #expect(rig.events.ignoredSpeech.isEmpty)
    }

    @Test("«ferma» while OnlySky waits stops the guided run: stop words come first")
    func stopByVoice() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture])
        let rig = try await rig(["ferma"], planner: planner)
        let turn = beginTurn(rig.harness)
        #expect(await guidanceWaiting(rig.harness))
        rig.listener.hear(0)
        #expect(await turnsEnded(rig.harness, 2))
        #expect(await turnFinished(turn, rig.harness))

        #expect(planner.waits == [.stopped])
        #expect(rig.events.routes.last == .stop)
    }

    @Test("The words that end a wait", arguments: [
        ("fatto", true), ("Fatto.", true), ("ok fatto", true), ("Ok, fatto!", true), ("okay fatto", true),
        ("ho fatto", true), ("avanti", true), ("vai avanti", true), ("done", true), ("OnlySky, fatto", true),
        ("fatto il bucato?", false), ("avanti e indietro", false), ("non ho fatto", false), ("ok", false), ("", false),
    ])
    func doneWords(text: String, done: Bool) {
        #expect(GuidancePhrases.isDone(text) == done)
    }
}

// MARK: - Names and journal

@Suite("Guida — names and journal")
struct GuidanceNamingTests {
    @Test("Owner-facing texts say «Guida», never «dry-run»; the journal's values stay as they are")
    func texts() async {
        #expect(SessionEventText.line(for: .willPerform(.scroll(.down, amount: 3), frame: nil), mode: .dryRun)
            == "farei (Guida): scorro giù di 3")
        let texts = [
            Messages.dryRunConfirmation("serve un clic"), Messages.backgroundDryRun("riordina"),
            Messages.dryRunPlannerConfirmation("invio"), Messages.guidanceStarting, Messages.guidanceRunCap(seconds: 600),
        ]
        for text in texts {
            #expect(text.hasPrefix("Guida"), "\(text)")
            #expect(!text.lowercased().contains("dry-run"), "\(text)")
        }
        let harness = Harness(mode: .dryRun)
        await harness.run("scorri giù")
        #expect(harness.journal.records.first?.outcomes == ["dryRun"])
    }

    @Test("A guided run is journaled: guided, the marks shown, the time spent waiting; act turns have none")
    func journal() async throws {
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .point(here, "Ora qui"), .capture], outcome: .done(summary: "Ok.")
        )
        let harness = try guideHarness(planner)
        let turn = beginTurn(harness)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: 2)
        #expect(await turnsEnded(harness))
        #expect(await turnFinished(turn, harness))

        let details = try #require(harness.journal.details.first ?? nil)
        #expect(details.guided)
        #expect(details.pointsShown == 2)
        #expect(details.guidanceWaitMs == 2_000)
        #expect(details.ended == "done")

        let actPlanner = FakePlanner([.capture], outcome: .done(summary: "Ok."))
        let act = try guideHarness(actPlanner, mode: .act)
        await act.run(Sample.modelUtterance)
        let actDetails = try #require(act.journal.details.first ?? nil)
        #expect(!actDetails.guided)
        #expect(actDetails.pointsShown == 0)
        #expect(actDetails.guidanceWaitMs == 0)
    }

    @Test("The journal line carries guided, pointsShown and guidanceWaitMs only for a guided run")
    func journalLine() throws {
        let lines = try journalLines([
            JournalDetails(guided: true, pointsShown: 2, guidanceWaitMs: 1_500), JournalDetails(),
        ])
        #expect(lines[0]["guided"] as? Bool == true)
        #expect(lines[0]["pointsShown"] as? Int == 2)
        #expect(lines[0]["guidanceWaitMs"] as? Int == 1_500)
        #expect(lines[1]["guided"] == nil && lines[1]["pointsShown"] == nil && lines[1]["guidanceWaitMs"] == nil)
    }
}

/// The lines `ReasonedJSONLJournal` writes for one record with each of `details`, parsed.
func journalLines(_ details: [JournalDetails]) throws -> [[String: Any]] {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("OnlySkyKitTests-journal-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let journal = ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
    for detail in details { journal.append(ReasonedJournalTests.record, details: detail) }
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    let lines = try files.flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }
    return try lines.map { try #require(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
}
