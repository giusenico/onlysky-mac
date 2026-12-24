// Written replies, the safety profile, why and how long a turn waited, coordinate clicks judged on the live control under the
// point, the grace after a confirmation answer, the planner's own confirmation request and turns that end before the request is done.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// A planner session with the gate's profile chosen (and extra sensitive apps).
func visionHarness(
    mode: ExecutionMode = .act, planner: FakePlanner?, reader: FakeReader = FakeReader(PlannerSample.snapshot()),
    actor: FakeActor = FakeActor(), profile: SafetyProfile = .strict, sensitive: Set<String> = [], confirm: Bool = false,
    limits: RunLimits = RunLimits(), clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)),
    hold: Bool = false, escalation: (any SessionEscalationHandling)? = nil, spokenReplies: Bool = true,
    capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame), overlays: (any OverlayClearing)? = nil,
    overlayClearTimeoutMs: Int? = nil, costMeter: CostMeter = CostMeter()
) -> Harness {
    var policy = SafetyPolicy(profile: profile)
    policy.sensitiveBundleIDs.formUnion(sensitive)
    return Harness(
        mode: mode, reader: reader, actor: actor, confirm: confirm, gate: SafetyGate(policy: policy), limits: limits,
        escalation: escalation ?? testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        costMeter: costMeter, clock: clock, capturer: capturer, holdConfirmation: hold, spokenReplies: spokenReplies, overlays: overlays,
        overlayClearTimeoutMs: overlayClearTimeoutMs
    )
}

@Suite("Written replies")
struct WrittenRepliesTests {
    @Test("Written replies (the default): shown as .spoke, the speaker never called, nothing muted, no echo window")
    func writtenOnly() async throws {
        let question = "Quale documento?"
        let executor = FakeExecutor(lines: ["ask \"\(question)\""])
        let rig = try await ListeningRig.make([question], mode: .act, executor: executor, spokenReplies: false)
        await rig.session.handle(utterance: Sample.modelUtterance)
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.events.spoken == [question])
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.harness.speaker.spoken.isEmpty)
        #expect(!rig.listener.calls.contains(.mute(true)))
        #expect(!rig.harness.sleeps.current.contains(300))
        // Its own words heard at once are the owner's (here the answer to the question), not an echo.
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, question])
        // A stop interrupts no voice: the speaker is not even told to stop.
        await rig.session.handle(utterance: "stop")
        #expect(rig.harness.speaker.stopCount == 0)
    }

    @Test("Spoken replies on: the same reply is also spoken (and muted around, as before)")
    func spokenWhenOn() async throws {
        let executor = FakeExecutor(lines: ["say \"Fatto\""])
        let harness = Harness(mode: .act, executor: executor, spokenReplies: true)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken == ["Fatto"])
        #expect(await eventually { harness.speaker.spoken == ["Fatto"] })
    }

    @Test("A session built without the setting writes only (SessionDependencies.spokenReplies defaults to false)")
    func defaultIsWritten() {
        let deps = SessionDependencies(
            ui: FakeReader(Sample.snapshot()), actor: FakeActor(), settler: FakeSettler(), capturer: FakeCapturer(),
            transcriber: FakeTranscriber(), speaker: FakeSpeaker(), audio: FakeAudio(), input: FakeInput(),
            confirmer: FakeConfirmer(answer: false), executor: nil, journal: FakeJournal(), costMeter: CostMeter(), escalation: nil
        )
        #expect(deps.spokenReplies == false)
        #expect(SharedSettings().spokenReplies == false)
    }

    @Test("The planner's text streams live as .replyPartial (whole line so far); a new response clears it; the reply follows as .spoke")
    func partialReplies() async {
        let planner = FakePlanner(
            [.reply(["Apro ", "la ricerca"]), .perform(.scroll(.down, amount: 2)), .reply(["Ho ", "finito."])],
            outcome: .done(summary: "Ho finito."), ending: .replied, finalText: "Ho finito."
        )
        let harness = visionHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        let partials = harness.events.all.compactMap { event -> String? in
            if case .replyPartial(let text) = event { return text }
            return nil
        }
        #expect(partials == ["Apro ", "Apro la ricerca", "", "Ho ", "Ho finito."])
        #expect(harness.events.spoken.last == "Ho finito.")
        #expect(SessionEventText.line(for: .replyPartial("Ho"), mode: .act) == "scrivo: «Ho»")
    }
}

@Suite("Settings and profile")
struct SafetyProfileSettingsTests {
    private func defaults() -> (UserDefaults, String) {
        let name = "OnlySkyKitTests.live2.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test("Defaults: written replies, relaxed profile (threshold 0.85); stored values are read, wrong types ignored")
    func loads() {
        let (empty, emptyName) = defaults()
        defer { empty.removePersistentDomain(forName: emptyName) }
        let base = SharedSettings.load(from: empty)
        #expect(base.spokenReplies == false)
        #expect(base.safetyProfile == .relaxed)
        #expect(base.policy.profile == .relaxed)
        #expect(base.policy.riskThreshold == 0.85)
        #expect(base.effectiveLines == [
            "profilo di sicurezza: \(SharedSettings.describe(.relaxed))", "risposte: solo scritte sullo schermo",
        ])

        let (stored, storedName) = defaults()
        defer { stored.removePersistentDomain(forName: storedName) }
        stored.set(true, forKey: SharedSettings.Key.spokenReplies)
        stored.set("strict", forKey: SharedSettings.Key.safetyProfile)
        let chosen = SharedSettings.load(from: stored)
        #expect(chosen.spokenReplies && chosen.safetyProfile == .strict)
        #expect(chosen.policy.riskThreshold == 0.6)
        #expect(chosen.summary.contains("profilo di sicurezza scelto: strict"))
        #expect(chosen.summary.contains("risposte lette ad alta voce: sì"))

        let (wrong, wrongName) = defaults()
        defer { wrong.removePersistentDomain(forName: wrongName) }
        wrong.set(1, forKey: SharedSettings.Key.spokenReplies)
        wrong.set("prudente", forKey: SharedSettings.Key.safetyProfile)
        let ignored = SharedSettings.load(from: wrong)
        #expect(ignored.spokenReplies == false && ignored.safetyProfile == .relaxed && ignored.pickedUp.isEmpty)
    }

    @Test("The app's keys", arguments: [(SharedSettings.Key.spokenReplies, "replies.spoken"), (SharedSettings.Key.safetyProfile, "confirmations.profile")])
    func keys(_ pair: (String, String)) {
        #expect(pair.0 == pair.1)
    }

    @Test("Relaxed: an ordinary action runs without the decider; Kit never calls the scorer itself")
    func relaxedScoresNothing() async {
        let scorer = FakeScorer(risk: 0.99)
        var policy = SafetyPolicy(profile: .relaxed)
        policy.sensitiveBundleIDs = []
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #4"]), gate: SafetyGate(policy: policy, scorer: scorer))
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed == [.press(4)])
        #expect(scorer.received.isEmpty)
        #expect(harness.confirmer.asked.isEmpty)
    }

    @Test("Containers reach the gate nearest first (relaxed reads only the first)")
    func containersNearestFirst() {
        let table = Sample.snapshot(elements: [
            element(1, "AXButton", "Scheda prodotto", x: 0, y: 0, width: 400, height: 300),
            element(2, "AXLink", "Compra ora", x: 50, y: 50, width: 100, height: 40),
            element(3, "AXMenuItem", "Menu", x: 0, y: 0, width: 800, height: 600),
        ])
        let labels = TurnRun.containerLabels(for: .clickPoint(x: 60, y: 60), target: nil, in: table)
        #expect(labels == ["Compra ora", "Scheda prodotto", "Menu"])
    }

    @Test("The live actor is built with the policy's excluded apps plus OnlySky")
    func actorExclusions() {
        var policy = SafetyPolicy.default
        policy.excludedBundleIDs.insert("com.example.vault")
        let excluded = LiveComposition.actorExclusions(policy: policy)
        #expect(excluded.contains("com.example.vault"))
        #expect(excluded.contains(CaptureGuard.ownBundleID))
        #expect(excluded.isSuperset(of: SafetyPolicy.defaultExcludedBundleIDs))
    }
}

@Suite("The journal says why and how long")
struct JournalDetailsTests {
    @Test("An approved confirmation: Core's reason code, the reason, the wait (session clock) and the result, parallel to the actions")
    func approvedEntry() async throws {
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #4", "press #5"]), confirm: true, holdConfirmation: true)
        let turn = Task { await harness.run(Sample.modelUtterance) }
        await harness.confirmer.entered.wait()
        harness.advance(seconds: 2.5)
        harness.confirmer.release?.signal()
        await turn.value
        let details = try #require(harness.journal.details.first ?? nil)
        #expect(harness.journal.records.first?.actions.count == 2)
        #expect(details.confirmations.count == 2)
        #expect(details.confirmations[0] == nil)
        let entry = try #require(details.confirmations[1])
        #expect(entry.code == "sensitive_word")
        #expect(entry.reason.contains("invia"))
        #expect(entry.result == .approved)
        #expect(entry.waitMs == 2_500)
        #expect(details.confirmationWaitMs == 2_500)
        #expect(harness.journal.records.first?.marks[JournalDetails.confirmationWaitMark] == 2_500)
        #expect(details.ended == nil)
    }

    @Test("Denied and timed out")
    func deniedAndTimedOut() async throws {
        let denied = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]), confirm: false)
        await denied.run(Sample.modelUtterance)
        #expect(denied.journal.details.first??.confirmations.first??.result == .denied)

        let waiting = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]), confirm: true, holdConfirmation: true)
        let turn = Task { await waiting.run(Sample.modelUtterance) }
        await waiting.confirmer.entered.wait()
        waiting.advance(seconds: 121)
        _ = await waiting.events.waitForTurns(1)
        waiting.confirmer.release?.signal()
        await turn.value
        let entry = try #require(waiting.journal.details.first??.confirmations.first ?? nil)
        #expect(entry.result == .timeout)
        #expect(entry.waitMs >= 120_000)
    }

    @Test("Dry-run: what would have been asked")
    func dryRunEntry() async {
        let harness = Harness(mode: .dryRun, executor: FakeExecutor(lines: ["press #5"]))
        await harness.run(Sample.modelUtterance)
        #expect(harness.journal.details.first??.confirmations.first??.result == .dryRun)
    }

    @Test("The file: confirmations with nulls, the wait, the reply clipped to 300, ended; bench journal still reads it")
    func fileLine() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OnlySkyKitTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = TurnRecord(utterance: "cercami qualcosa", route: "planner", actions: ["click 780 97", "wait 3000"], outcomes: ["ok", "ok"])
        let journal = ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        journal.append(record, details: JournalDetails(
            outcomeReasons: ["", ""],
            confirmations: [JournalConfirmation(code: "sensitive_word", reason: "parola sensibile", waitMs: 1_200, result: .changedAfterApproval, changedAt: "platform")],
            confirmationWaitMs: 1_200, reply: String(repeating: "a", count: 400), ended: "stopped:no-reply"
        ))
        let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        let line = try #require(try String(contentsOf: file, encoding: .utf8).split(separator: "\n").first)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        let confirmations = try #require(object["confirmations"] as? [Any])
        #expect(confirmations.count == 2)
        #expect(confirmations[1] is NSNull)
        let first = try #require(confirmations[0] as? [String: Any])
        #expect(first["code"] as? String == "sensitive_word")
        #expect(first["result"] as? String == "changed-after-approval")
        #expect(first["changedAt"] as? String == "platform")
        #expect(first["waitMs"] as? Int == 1_200)
        #expect(object["confirmationWaitMs"] as? Int == 1_200)
        #expect((object["reply"] as? String)?.count == 300)
        #expect(object["ended"] as? String == "stopped:no-reply")
        let report = JournalReport.aggregate([String(line)])
        #expect(report.turns == 1 && report.malformedLines == 0)
    }
}

@Suite("The answer grace")
struct AnswerGraceTests {
    @Test("After a denied confirmation the answering key's release (≤ 400 ms) does not suspend the next action; later input does")
    func graceAfterDenial() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        // #1 «Elimina» asks (and is denied); the planner goes on with a scroll, which the actor holds.
        let planner = FakePlanner([.perform(.press(1)), .perform(.scroll(.down, amount: 2))])
        let harness = visionHarness(planner: planner, actor: actor, confirm: false)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()

        harness.input.send(.userActivity)   // Esc released, same instant as the answer
        try await Task.sleep(for: .milliseconds(150))
        #expect(!harness.events.spoken.contains(Messages.suspendedByUser))

        harness.advance(seconds: 0.5)
        harness.input.send(.userActivity)
        let suspended = await harness.events.waitUntil(timeout: .seconds(1)) { _ in harness.events.spoken.contains(Messages.suspendedByUser) }
        actor.release?.signal()
        await turn.value
        #expect(suspended)
        #expect(harness.journal.details.first??.ended == "suspended")
    }
}
