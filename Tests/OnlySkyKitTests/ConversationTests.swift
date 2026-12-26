// Conversation and mid-task instructions (Kit side): questions and chat answered by the planner on every input
// path, the screen sent with the first planner request, answers as outcomes, the session's memory of what was
// said, the conversation window after a reply, and what the open microphone does with speech while a turn runs
// (pause, instructions queued for the running task, dropped speech). Nothing spoken touches a confirmation.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

extension EventLog {
    /// `.instructionQueued` texts, in order.
    var queued: [String] {
        all.compactMap { event in
            if case .instructionQueued(let text) = event { return text }
            return nil
        }
    }

    var partials: [String] {
        all.compactMap { event in
            if case .replyPartial(let text) = event { return text }
            return nil
        }
    }
}

/// Waits for `latch` at most 3 s: a regression fails the test instead of hanging the run.
private func opened(_ latch: Latch) async -> Bool {
    await eventually { latch.isOpen }
}

/// A turn started in the background. `end` waits for it at most 3 s, then opens the given latches and the held
/// panel and waits at most 3 s more, so a regression fails the test instead of hanging the run.
private final class BackgroundTurn: @unchecked Sendable {
    let done = Latch()
    private var task: Task<Void, Never>?

    init(_ body: @escaping @Sendable () async -> Void) {
        let done = done
        task = Task {
            await body()
            done.signal()
        }
    }

    @discardableResult
    func end(unblocking latches: Latch..., confirmer: FakeConfirmer? = nil) async -> Bool {
        let ended = await eventually { done.isOpen }
        if !ended {
            latches.forEach { $0.signal() }
            confirmer?.release?.signal()
        }
        if let task { _ = await finishes(task) }
        return ended
    }
}

/// Run k is planner k's (the last one for the runs after).
private final class PlannersInTurn: VisionPlanning, @unchecked Sendable {
    let planners: [FakePlanner]
    private let count = Locked(0)

    init(_ planners: [FakePlanner]) {
        self.planners = planners
    }

    func runReport(
        goal: String, host: any PlannerHost, startEscalated: Bool, context: String?, alreadyDone: String?,
        observation: PlannerObservation?, mode: PlannerMode
    ) async -> PlannerReport {
        let index = count.withLock { value -> Int in
            defer { value += 1 }
            return min(value, planners.count - 1)
        }
        return await planners[index].runReport(
            goal: goal, host: host, startEscalated: startEscalated, context: context, alreadyDone: alreadyDone, observation: observation,
            mode: mode
        )
    }
}

/// A listening session in act mode whose planner is `planner`; written replies (the owner's setting).
private func conversationRig(
    _ texts: [String], planner: any VisionPlanning, judge: FakeJudge? = nil,
    reader: FakeReader = FakeReader(PlannerSample.snapshot()), executor: (any ActionLineStreaming)? = nil,
    confirm: Bool = false, holdConfirmation: Bool = false, pushToTalkText: String = "scorri giù", switchOn: Bool = true
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: reader, executor: executor, confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        holdConfirmation: holdConfirmation, pushToTalkText: pushToTalkText, switchOn: switchOn, spokenReplies: false,
        capturer: FakeCapturer(frame: PlannerSample.frame)
    )
}

// MARK: - Questions go to the planner

@Suite("Conversation — questions and chat go to the planner")
struct QuestionRoutingTests {
    @Test("Questions, explanations and chat ask for an answer; commands, even phrased as questions, do not", arguments: [
        ("Che ore sono?", true),
        ("cosa c'è scritto qui", true),
        ("Il file è stato salvato?", true),
        ("OnlySky, che ore sono?", true),
        ("Spiegami questo errore", true),
        ("per favore riassumi la pagina", true),
        ("traducilo in inglese", true),
        ("dimmi cosa vedi", true),
        ("Explain this error", true),
        ("tell me what this says", true),
        ("Grazie mille", true),
        ("ieri ho visto un bel sito", true),
        ("OnlySky, ieri ho visto un bel sito", true),
        ("che ore sono", true),
        ("perché non funziona", true),
        ("scusa, dove sono i download", true),
        ("sai che ore sono", true),
        ("apri la mail e dimmi chi ha scritto", true),
        ("Che", false),
        ("Cerca come fare la pizza", false),
        ("scrivi ciao nel campo Nome", false),
        ("clicca Salva", false),
        ("premi Salva?", false),
        ("Cerca un regalo su Amazon", false),
        ("Puoi aprire la mail?", false),
        ("scorri giù", false),
        ("apri Safari", false),
        ("compila il modulo con i miei dati", false),
        ("vorrei il documento di ieri", false),
        ("", false),
    ])
    func asksForAnswer(utterance: String, expected: Bool) {
        #expect(Conversation.asksForAnswer(utterance) == expected)
    }

    private func harness(_ planner: FakePlanner, executor: FakeExecutor, transcriber: FakeTranscriber = FakeTranscriber()) -> Harness {
        Harness(
            mode: .act, reader: FakeReader(Sample.snapshot()), executor: executor, transcriber: transcriber,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: false
        )
    }

    @Test("Typed: a question goes to the planner, never to the executor, and its answer is the turn's last line")
    func typedQuestion() async {
        let planner = FakePlanner(outcome: .done(summary: "Sono le dieci."))
        let executor = FakeExecutor(lines: ["say \"no\""])
        let harness = harness(planner, executor: executor)
        await harness.run("Che ore sono?")

        #expect(Router().route("Che ore sono?", snapshot: Sample.snapshot()) == .executor)
        #expect(harness.events.routes == [.planner])
        #expect(planner.runs.map(\.goal) == ["Che ore sono?"])
        #expect(harness.events.spoken.last == "Sono le dieci.")
        #expect(harness.journal.records.first?.route == "planner")
    }

    @Test("Commands keep their routes: instant, element, executor")
    func commandsKeepRoutes() async {
        let planner = FakePlanner(outcome: .done(summary: "no"))
        let harness = harness(planner, executor: FakeExecutor(lines: ["scroll down 3"]))
        await harness.run("scorri giù")
        await harness.run("clicca Salva")
        await harness.run("Cerca un regalo su Amazon")

        #expect(harness.events.routes.map(\.name) == ["instant", "element", "executor"])
        #expect(planner.runs.isEmpty)
    }

    @Test("Push-to-talk: a question goes to the planner")
    func pushToTalkQuestion() async {
        let planner = FakePlanner(outcome: .done(summary: "Sono le dieci."))
        let harness = harness(planner, executor: FakeExecutor(lines: ["say \"no\""]), transcriber: FakeTranscriber(text: "Spiegami questo errore"))
        try? harness.session.start()
        _ = await eventually { harness.session.voiceStatus == .ready }
        await harness.speak()
        #expect(await harness.events.waitForTurns(1))

        #expect(harness.events.routes == [.planner])
        #expect(planner.runs.map(\.goal) == ["Spiegami questo errore"])
    }

    @Test("Open microphone: a question goes to the planner, not to the executor")
    func openMicQuestion() async throws {
        let planner = FakePlanner(outcome: .done(summary: "C'è un modulo da compilare."))
        let rig = try await conversationRig(
            ["OnlySky, cosa c'è sullo schermo?"], planner: planner, reader: FakeReader(Sample.snapshot()),
            executor: FakeExecutor(lines: ["say \"no\""])
        )
        #expect(await rig.hearTurn(0))

        #expect(rig.events.routes == [.planner])
        #expect(rig.events.spoken.last == "C'è un modulo da compilare.")
    }

    @Test("«continua» after a limit with no action performed resumes in the planner (the limit line says so)")
    func continueAfterZeroActionLimit() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let planner = FakePlanner([.capture, .call { clock.withLock { $0 = $0.addingTimeInterval(310) } }, .capture])
        let harness = plannerHarness(planner: planner, reader: FakeReader(Sample.snapshot()), clock: clock)
        await harness.session.handle(utterance: "Che cosa c'è da fare qui?")
        _ = await harness.events.waitForTurns(1)
        #expect(harness.events.spoken.last == "Il tempo per un compito è finito (5 minuti): mi fermo, nessuna azione eseguita. Di' «continua» per riprendere.")
        await harness.run("continua")

        #expect(Router().route("continua", snapshot: Sample.snapshot()) != .planner)
        #expect(harness.events.routes == [.planner, .planner])
        #expect(planner.runs.last?.goal == "continua")
    }
}

// MARK: - The screen with the first request

@Suite("Conversation — the screen sent with the first planner request")
struct PlannerObservationTests {
    @Test("The first request carries the frame and the table as text; a secure value never appears")
    func observationCarriesFrameAndText() async throws {
        let password = element(5, "AXSecureTextField", "Password", x: 300, y: 150, width: 200, height: 24, value: "hunter2", secure: true)
        let name = element(6, "AXTextField", "Nome", x: 300, y: 200, width: 200, height: 24, value: "Mario")
        let table = PlannerSample.snapshot(elements: PlannerSample.elements + [password, name])
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Vedo un modulo."))
        let harness = plannerHarness(planner: planner, reader: FakeReader(table), capturer: capturer, plannerObservations: true)
        await harness.run("cosa vedi?")

        let observation = try #require(planner.observations.first ?? nil)
        #expect(observation.frame.jpeg == PlannerSample.frame.jpeg)
        let text = try #require(observation.screenText)
        #expect(text.hasPrefix("App: «TextEdit» — finestra: «Documento»"))
        #expect(text.contains("- pulsante «Elimina»"))
        #expect(text.contains("- campo di testo «Cerca» (attivo)"))
        #expect(text.contains("- campo di testo «Nome»: «Mario»"))
        #expect(text.contains("- campo di testo «Password»"))
        #expect(!text.contains("hunter2"))
        #expect(capturer.captures == 1)
        #expect(harness.events.spoken == [plannerStart, "Vedo un modulo."])
    }

    @Test("Turned off (the composition's switch): no observation, no capture before the planner asks")
    func offByDependency() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Ok."))
        let harness = plannerHarness(planner: planner, capturer: capturer)
        await harness.run("cosa vedi?")

        #expect(planner.observations.count == 1)
        #expect(planner.observations.first.map { $0 == nil } == true)
        #expect(capturer.captures == 0)
    }

    @Test("An excluded app on the fresh read: nothing captured, the planner never runs, the turn says why")
    func excludedAppOnFreshRead() async {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: PlannerSample.elements)
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Ok."))
        let harness = plannerHarness(
            planner: planner, reader: FakeReader(sequence: [PlannerSample.snapshot(), excluded]), capturer: capturer,
            plannerObservations: true
        )
        await harness.run("cosa vedi?")

        #expect(capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.journal.records.first?.error != nil)
        #expect(harness.events.spoken.last != "Ok.")
    }

    @Test("A failed capture: the run starts without an observation (its own screenshot reports the failure)")
    func failedCapture() async {
        let planner = FakePlanner(outcome: .done(summary: "Ok."))
        let harness = plannerHarness(planner: planner, capturer: FakeCapturer(), plannerObservations: true)
        await harness.run("cosa vedi?")

        #expect(planner.runs.count == 1)
        #expect(planner.observations.first.map { $0 == nil } == true)
        #expect(harness.events.spoken.last == "Ok.")
    }

    @Test("Rejected by the API: journaled once, and no observation for the rest of the session")
    func rejectedObservation() async {
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner(outcome: .done(summary: "Ok."), observationRejection: "image exceeds the size limit")
        let harness = plannerHarness(planner: planner, capturer: capturer, plannerObservations: true)
        await harness.run("cosa vedi?")
        await harness.run("e adesso?")

        #expect(planner.observations.count == 2)
        #expect(planner.observations.first.map { $0 != nil } == true)
        #expect(planner.observations.last.map { $0 == nil } == true)
        #expect(capturer.captures == 1)
        #expect(harness.journal.details.map { $0?.observationRejected } == ["image exceeds the size limit", nil])
    }

    @Test("The text: app and window first, one line per readable element, items clipped, nothing readable → nil")
    func observationText() {
        let long = String(repeating: "x", count: 300)
        let table = Sample.snapshot(elements: [
            element(1, "AXButton", long, x: 0, y: 0, width: 10, height: 10),
            element(2, "AXGroup", "", x: 0, y: 0, width: 10, height: 10),
            element(3, "AXButton", "Invia", x: 0, y: 0, width: 10, height: 10, enabled: false),
        ])
        let text = ObservationText.render(table) ?? ""
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 3)
        #expect(lines[1] == "- pulsante «\(String(repeating: "x", count: 199))…»")
        #expect(lines[2] == "- pulsante «Invia» (disattivato)")
        #expect(ObservationText.render(UISnapshot(appName: "", bundleID: "x", windowTitle: nil, elements: [], takenAt: Date())) == nil)
        let many = Sample.snapshot(elements: (1...200).map { element($0, "AXButton", "Voce \($0) " + String(repeating: "y", count: 40), x: 0, y: 0, width: 1, height: 1) })
        #expect((ObservationText.render(many)?.count ?? 0) <= ObservationText.maxLength)
    }
}

// MARK: - Answers

@Suite("Conversation — answers are the outcome")
struct PureAnswerTests {
    @Test("A pure answer is journaled as such, shown whole up to 1000 characters, never with «nothing done» wording")
    func pureAnswer() async throws {
        let answer = (1...101).map { "parola\($0)" }.joined(separator: " ")
        #expect(answer.count > 900 && answer.count < 1_000)
        let planner = FakePlanner(outcome: .done(summary: answer))
        let harness = plannerHarness(planner: planner)
        await harness.run("Mi spieghi cosa c'è in questa pagina?")

        #expect(harness.events.spoken.last == answer)
        let details = try #require(harness.journal.details.first ?? nil)
        #expect(details.pureAnswer)
        #expect(harness.journal.records.first?.error == nil)
        #expect(!harness.events.spoken.contains { $0.contains("nessuna azione") })
        let clipped = Messages.plannerDone(String(repeating: "a", count: 1_200))
        #expect(clipped == String(repeating: "a", count: Messages.maxReplyLength) + "…")
    }

    @Test("A run that acted is not a pure answer")
    func actedIsNotPure() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Salvato."))
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)

        let details = try #require(harness.journal.details.first ?? nil)
        #expect(!details.pureAnswer)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
    }

    @Test("The journal line: pureAnswer, instructions and observationRejected only when present; the reply clipped to 300")
    func journalKeys() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OnlySkyKitTests-journal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        let record = ReasonedJournalTests.record
        journal.append(record, details: JournalDetails(reply: String(repeating: "r", count: 900)))
        journal.append(record, details: JournalDetails(
            pureAnswer: true,
            instructions: [JournalInstruction(text: String(repeating: "i", count: 700), at: Date(timeIntervalSince1970: 0), delivery: .nextTurn)],
            observationRejected: "rifiutata"
        ))
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let lines = try files.flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }
        #expect(lines.count == 2)
        let plain = try #require(JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any])
        #expect(plain["pureAnswer"] == nil && plain["instructions"] == nil && plain["observationRejected"] == nil)
        #expect((plain["reply"] as? String)?.count == JournalDetails.maxReplyLength)
        let full = try #require(JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
        #expect(full["pureAnswer"] as? Bool == true)
        #expect(full["observationRejected"] as? String == "rifiutata")
        let instructions = try #require(full["instructions"] as? [[String: Any]])
        #expect(instructions.count == 1)
        #expect((instructions.first?["text"] as? String)?.count == InstructionQueue.maxLength)
        #expect(instructions.first?["delivery"] as? String == "next-turn")
        #expect(instructions.first?["at"] as? String == "1970-01-01T00:00:00Z")
    }
}

// MARK: - Memory

@Suite("Conversation — the session remembers what was said")
struct ConversationMemoryTests {
    @Test("The next turn's note has OnlySky's reply (clipped to 300), not «Fatto.»")
    func replyInNote() async throws {
        let long = String(repeating: "lungo ", count: 80)
        let planner = FakePlanner(outcome: .done(summary: "Sono le dieci. " + long))
        let harness = plannerHarness(planner: planner)
        await harness.run("Che ore sono?")
        await harness.run("e a Tokyo?")

        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("Turno 1 di 1"))
        #expect(context.contains("risposta di OnlySky: «Sono le dieci. lungo"))
        let replyLine = try #require(context.split(separator: "\n").first { $0.hasPrefix("risposta di OnlySky") })
        #expect(replyLine.count <= "risposta di OnlySky: «»".count + TurnMemory.maxReplyLength)
    }

    @Test("At most 8 turns are kept")
    func eightTurns() {
        #expect(TurnMemory.maxTurns == 8)
        #expect(TurnMemory.maxReplyLength == 300)
    }
}

// MARK: - The conversation window

@Suite("Conversation — the window after a reply")
struct ConversationWindowTests {
    @Test("After a reply follow-ups are heard for 45 s; listening off ends the window")
    func windowLastsAndEnds() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Sono le dieci."))
        let rig = try await conversationRig([], planner: planner)
        #expect(!rig.session.inConversation(now: rig.harness.clock.current))
        await rig.harness.run("Che ore sono?", advancingAfter: 0)

        #expect(rig.session.openMicContext(now: rig.harness.clock.current).inConversation)
        rig.harness.advance(seconds: 44)
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
        rig.harness.advance(seconds: 2)
        #expect(!rig.session.inConversation(now: rig.harness.clock.current))
        #expect(SessionTiming.live.conversationWindowMs == 45_000)

        await rig.harness.run("Che ore sono?", advancingAfter: 0)
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
        try await rig.session.setContinuousListening(false)
        #expect(!rig.session.inConversation(now: rig.harness.clock.current))

        await rig.harness.run("Che ore sono?", advancingAfter: 0)
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
        rig.session.stop()
        #expect(!rig.session.inConversation(now: rig.harness.clock.current))
    }

    @Test("The kill switch ends the window (also with the microphone already off)")
    func killSwitchEndsWindow() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Sono le dieci."))
        let rig = try await conversationRig([], planner: planner, switchOn: false)
        await rig.harness.run("Che ore sono?", advancingAfter: 0)
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
        rig.harness.input.send(.doubleEscape)

        #expect(await eventually { !rig.session.inConversation(now: rig.harness.clock.current) })
    }

    @Test("In the window «perché?» is admitted (the judge decides) and runs as a turn")
    func followUpAdmitted() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Perché è tardi."))
        let judge = FakeJudge([.forAssistant])
        let rig = try await conversationRig(["perché?", "perché?"], planner: planner, judge: judge)
        #expect(await rig.hearIgnored(0))
        #expect(judge.calls.isEmpty)
        await rig.harness.run("Che ore sono?", advancingAfter: 1)
        #expect(await rig.hearTurn(1))

        #expect(judge.calls.map(\.transcript) == ["perché?"])
        #expect(planner.runs.map(\.goal) == ["Che ore sono?", "perché?"])
    }

    @Test("A reply opens the window, unless the owner then stopped the turn")
    func noWindowAfterStop() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Ok."))
        let executor = FakeExecutor([[.text("say \"Ecco il modulo\""), .text("press #5")], [.text("say \"Ecco il modulo\"")]])
        let rig = try await conversationRig(
            [], planner: planner, reader: FakeReader(Sample.snapshot()), executor: executor, confirm: true, holdConfirmation: true
        )
        let turn = BackgroundTurn { await rig.session.handle(utterance: "Cerca un regalo su Amazon") }
        #expect(await opened(rig.harness.confirmer.entered))
        #expect(rig.events.spoken.contains("Ecco il modulo"))
        rig.session.cancel()
        #expect(await turn.end(confirmer: rig.harness.confirmer))
        #expect(!rig.session.inConversation(now: rig.harness.clock.current))

        await rig.harness.run("Cerca un regalo su Amazon", advancingAfter: 0)
        #expect(rig.harness.journal.records.last?.route == "executor")
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
    }

    @Test("awaitingAnswer is never true while a confirmation is pending: «sì» stays an approval, dropped; the panel stays up")
    func noAwaitingAnswerDuringConfirmation() async throws {
        // OnlySky asks; the answer's turn asks for a confirmation while the question is still recent.
        let planner = PlannersInTurn([
            FakePlanner(outcome: .ask("Quale file?")),
            FakePlanner([.capture, .perform(PlannerSample.onElimina)], outcome: .done(summary: "Eliminato.")),
        ])
        let rig = try await conversationRig(["sì"], planner: planner, confirm: true, holdConfirmation: true)
        await rig.harness.run(Sample.modelUtterance, advancingAfter: 1)
        #expect(rig.session.openMicContext(now: rig.harness.clock.current).awaitingAnswer)

        let turn = BackgroundTurn { await rig.session.handle(utterance: "quello di ieri") }
        #expect(await opened(rig.harness.confirmer.entered))
        let context = rig.session.openMicContext(now: rig.harness.clock.current)
        #expect(!context.awaitingAnswer)
        #expect(rig.session.isConfirmationPending)
        #expect(await rig.hearIgnored(0))
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech("sì", Messages.ignoredDuringConfirmation))
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.harness.actor.performed.isEmpty)

        rig.harness.confirmer.release?.signal()
        #expect(await turn.end(confirmer: rig.harness.confirmer))
        #expect(!rig.session.isConfirmationPending)
        #expect(rig.harness.actor.performed.count == 1)
    }
}

// MARK: - Speech while a turn runs

@Suite("Conversation — speech while a turn runs")
struct SpeechWhileRunningTests {
    static let named = "OnlySky, cerca anche i voli di ritorno"          // .command while running (named)
    static let likely = "cerca anche i voli di ritorno"                  // .likelyCommand while running
    static let unsure = "vorrei il documento di ieri"                    // .unsure

    /// A planner that waits after starting, then asks for instructions twice.
    private static func waitingPlanner(_ started: Latch, _ go: Latch, outcome: PlannerOutcome = .done(summary: "Fatto tutto.")) -> FakePlanner {
        FakePlanner([.call { started.signal(); await go.wait() }, .instructions, .instructions], outcome: outcome)
    }

    @Test("A named command is queued, shown as «Aggiunto», delivered once to the planner and journaled with the turn")
    func commandDeliveredOnce() async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let rig = try await conversationRig([Self.named], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.named] })
        #expect(SessionEventText.line(for: .instructionQueued("x"), mode: .act) == "aggiunto: «x»")
        go.signal()
        #expect(await turn.end(unblocking: go))
        try await Task.sleep(for: .milliseconds(30))

        #expect(planner.instructionBatches == [[Self.named], []])
        #expect(rig.harness.journal.records.count == 1)
        let instructions = try #require(rig.harness.journal.details.first ?? nil).instructions
        #expect(instructions.map(\.text) == [Self.named])
        #expect(instructions.map(\.delivery) == [.planner])
        #expect(rig.events.ignoredSpeech.isEmpty)

        await rig.harness.run("e poi?")
        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("istruzioni durante il turno: «\(Self.named)»"))
    }

    @Test("A likely instruction asks the judge, told the running task: «for OnlySky» queues it")
    func likelyJudgedYes() async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let judge = FakeJudge([.forAssistant])
        let rig = try await conversationRig([Self.likely], planner: planner, judge: judge)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        go.signal()
        #expect(await turn.end(unblocking: go))

        #expect(judge.calls.map(\.transcript) == [Self.likely])
        let note = try #require(judge.calls.first?.recentTurns)
        #expect(note.contains("Turno in corso"))
        #expect(note.contains(Sample.modelUtterance))
        #expect(planner.instructionBatches.first == [Self.likely])
    }

    @Test("A likely instruction is dropped on «not for OnlySky» — never stored", arguments: [AddresseeVerdict.notForAssistant])
    func likelyDropped(verdict: AddresseeVerdict) async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let rig = try await conversationRig([Self.likely], planner: planner, judge: FakeJudge([verdict]))
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        #expect(await rig.hearIgnored(0))
        go.signal()
        #expect(await turn.end(unblocking: go))

        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(Self.likely, Messages.ignoredNotSure)])
        #expect(rig.events.queued.isEmpty)
        #expect(planner.instructionBatches == [[], []])
        #expect(rig.harness.journal.details.first??.instructions.isEmpty == true)
        #expect(rig.harness.journal.records.allSatisfy { !$0.utterance.contains("voli") })
    }

    @Test("Unsure speech while people talk, and approvals, are dropped while a turn runs, without asking the judge")
    func unsureDropped() async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let judge = FakeJudge([.forAssistant, .forAssistant])
        let rig = try await conversationRig([Self.unsure, "ok procedi"], planner: planner, judge: judge)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        rig.session.notePeopleTalking()
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearIgnored(1))
        go.signal()
        #expect(await turn.end(unblocking: go))

        #expect(judge.calls.isEmpty)
        #expect(rig.events.ignoredSpeech == [
            Messages.ignoredSpeech(Self.unsure, Messages.ignoredNotSure),
            Messages.ignoredSpeech("ok procedi", Messages.ignored(.approvalLike)),
        ])
        #expect(planner.instructionBatches == [[], []])
    }

    @Test("«aspetta» pauses the turn like an owner stop: written only, resumable with «continua», queue emptied")
    func pause() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let rig = try await ListeningRig.make(
            [Self.named, "aspetta"], mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: true, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.named] })
        await rig.hear(1)
        #expect(await turn.end(unblocking: never))
        try await Task.sleep(for: .milliseconds(30))

        #expect(rig.events.spoken.last == Messages.pausedByVoice)
        #expect(!rig.harness.speaker.spoken.contains(Messages.pausedByVoice))
        #expect(rig.harness.journal.records.count == 1)
        #expect(rig.harness.journal.records.first?.error == Messages.pausedByVoice)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
        #expect(rig.session.continuesLastTurn("continua", now: rig.harness.clock.current))
        #expect(planner.runs.count == 1)
    }

    @Test("While the panel is up: instructions wait (none delivered), «aspetta» is dropped, the panel stays; after the answer they are delivered")
    func heldDuringConfirmation() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina), .instructions], outcome: .done(summary: "Ok."))
        let rig = try await conversationRig([Self.named, "aspetta"], planner: planner, confirm: true, holdConfirmation: true)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(rig.harness.confirmer.entered))
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.named] })
        let control = try #require(rig.session.shared.withLock { $0.turn })
        #expect(rig.session.takeInstructions(for: control).isEmpty)
        #expect(await rig.hearIgnored(1))
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech("aspetta", Messages.ignoredDuringConfirmation)])
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(!control.isCancelled)

        rig.harness.confirmer.release?.signal()
        #expect(await turn.end(confirmer: rig.harness.confirmer))
        #expect(planner.instructionBatches == [[Self.named]])
        #expect(rig.harness.actor.performed == [PlannerSample.onElimina])
    }

    @Test("A route that cannot take instructions: the instruction becomes the next turn, routed to the planner")
    func nonPlannerRouteBecomesNextTurn() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Cerco i voli."))
        let rig = try await conversationRig(
            [Self.named], planner: planner, reader: FakeReader(Sample.snapshot()), executor: FakeExecutor(lines: ["say \"no\""]),
            confirm: true, holdConfirmation: true
        )
        let turn = BackgroundTurn { await rig.session.handle(utterance: "clicca Invia") }
        #expect(await opened(rig.harness.confirmer.entered))
        await rig.hear(0)
        rig.harness.confirmer.release?.signal()
        #expect(await turn.end(confirmer: rig.harness.confirmer))

        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.journal.records.map(\.route) == ["element", "planner"])
        #expect(rig.harness.journal.records.map(\.utterance) == ["clicca Invia", Self.named])
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.nextTurn])
        #expect(rig.harness.journal.details.last??.instructions.isEmpty == true)
        #expect(planner.runs.map(\.goal) == [Self.named])
        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("«clicca Invia»"))
    }

    @Test("The turn ends before taking it: the instruction becomes the next turn")
    func endsBeforeDelivery() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Ok."))
        let rig = try await conversationRig([Self.named], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        go.signal()
        #expect(await turn.end(unblocking: go))

        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, Self.named])
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.nextTurn])
    }

    @Test("At most 5 instructions wait, each clipped to 500 characters; a 6th is dropped as ignored speech")
    func bounded() async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let long = "OnlySky, scrivi " + String(repeating: "a", count: 600)
        let texts = [long] + (2...6).map { "OnlySky, aggiungi anche la voce \($0)" }
        let rig = try await conversationRig(texts, planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        for index in 0..<5 { await rig.hear(index) }
        #expect(await rig.hearIgnored(5))
        go.signal()
        #expect(await turn.end(unblocking: go))

        #expect(rig.events.queued.count == 5)
        #expect(rig.events.queued.first?.count == InstructionQueue.maxLength)
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(texts[5], Messages.ignoredQueueFull)])
        #expect(planner.instructionBatches.first?.count == 5)
        #expect(planner.instructionBatches.first?.first?.hasSuffix("…") == true)
    }

    @Test("The kill switch empties the queue: nothing is passed on")
    func killSwitchEmpties() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let rig = try await conversationRig([Self.named], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        rig.harness.input.send(.doubleEscape)
        #expect(await turn.end(unblocking: never))
        try await Task.sleep(for: .milliseconds(50))

        #expect(rig.harness.journal.records.count == 1)
        #expect(planner.runs.count == 1)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("A stop word empties the queue")
    func stopWordEmpties() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let rig = try await conversationRig([Self.named, "stop"], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        #expect(await rig.hearTurn(1))
        #expect(await turn.end(unblocking: never))
        try await Task.sleep(for: .milliseconds(50))

        #expect(rig.harness.journal.records.map(\.route) == ["planner", "stop"])
        #expect(planner.runs.count == 1)
        let details = rig.harness.journal.records.firstIndex { $0.route == "planner" }.flatMap { rig.harness.journal.details[$0] }
        #expect(details?.instructions.map(\.delivery) == [.discarded])
    }

    @Test("The owner taking over empties the queue")
    func takeoverEmpties() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .call { started.signal(); await never.wait() }])
        let rig = try await conversationRig([Self.named], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        rig.harness.advance(seconds: 10)
        rig.harness.input.send(.userActivity)
        #expect(await turn.end(unblocking: never))
        try await Task.sleep(for: .milliseconds(50))

        #expect(rig.harness.journal.records.count == 1)
        #expect(planner.runs.count == 1)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("A typed command that drops the running turn replaces it, and drops its instructions")
    func typedReplaces() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let rig = try await conversationRig([Self.named], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        await rig.session.handle(utterance: "lascia stare, scorri giù")
        #expect(await turn.end(unblocking: never))
        #expect(await rig.events.waitForTurns(2))

        #expect(rig.harness.journal.records.map(\.utterance).sorted() == [Sample.modelUtterance, "scorri giù"].sorted())
        #expect(planner.runs.count == 1)
        let index = try #require(rig.harness.journal.records.firstIndex { $0.utterance == Sample.modelUtterance })
        #expect(rig.harness.journal.details[index]?.instructions.map(\.delivery) == [.discarded])
    }

    @Test("Push-to-talk keeps today's behaviour: the talk key stops the running turn and drops its instructions")
    func pushToTalkBargeIn() async throws {
        let started = Latch()
        let never = Latch()
        let planner = FakePlanner([.call { started.signal(); await never.wait() }])
        let rig = try await conversationRig([Self.named], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.named] })
        await rig.harness.speak()
        #expect(await turn.end(unblocking: never))
        #expect(await rig.events.waitForTurns(2))
        try await Task.sleep(for: .milliseconds(50))

        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, "scorri giù"])
        #expect(rig.harness.journal.records.first?.error == Messages.bargeIn)
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
        #expect(planner.runs.count == 1)
    }

    @Test("Ignored speech leaves no trace in the journal or the memory")
    func ignoredLeavesNoTrace() async throws {
        let started = Latch()
        let go = Latch()
        let planner = Self.waitingPlanner(started, go)
        let rig = try await conversationRig([Self.unsure], planner: planner)
        let turn = BackgroundTurn { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await opened(started))
        #expect(await rig.hearIgnored(0))
        go.signal()
        #expect(await turn.end(unblocking: go))
        await rig.harness.run("e poi?")

        let journaled = rig.harness.journal.records.map { "\($0)" }.joined() + rig.harness.journal.details.map { "\(String(describing: $0))" }.joined()
        #expect(!journaled.contains("documento di ieri"))
        #expect(!(planner.contexts.last??.contains("documento di ieri") ?? false))
    }
}

// MARK: - A second reply in one run

@Suite("Conversation — a second reply after one was shown")
struct ExtraReplyRoundTests {
    @Test("The live line restarts cleanly for a second reply; exactly one final line")
    func secondReply() async {
        let planner = FakePlanner(
            [.reply(["Prima"]), .instructions, .reply(["Seconda"])], outcome: .done(summary: "Seconda"),
            ending: .replied, finalText: "Seconda"
        )
        let harness = plannerHarness(planner: planner)
        await harness.run("Che ore sono?")

        #expect(harness.events.partials == ["Prima", "", "Seconda"])
        #expect(harness.events.spoken == [plannerStart, "Seconda"])
    }
}
