// Sentences said while OnlySky works, or right after its reply. What is said to OnlySky is heard for as long as its task lasts; the
// answer to what a reply asks or offers is taken however short it is; what cannot be answered during a task is answered after it;
// the microphone comes back when its device changes.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private func rig(
    _ texts: [String], planner: any VisionPlanning = FakePlanner(outcome: .done(summary: "Fatto.")), verdicts: [AddresseeVerdict] = [.forAssistant],
    responder: FakeResponder? = nil, reader: FakeReader = FakeReader(PlannerSample.snapshot()), confirm: Bool = false, holdConfirmation: Bool = false,
    listener: FakeListener = FakeListener()
) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge(verdicts)
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: reader, confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        holdConfirmation: holdConfirmation, listener: listener, spokenReplies: false,
        capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder
    )
    return (rig, judge)
}

/// A task that stands still between `started` and `go`.
private struct LongTask {
    let started = Latch()
    let go = Latch()

    func planner(outcome: PlannerOutcome = .done(summary: "Fatto tutto.")) -> FakePlanner {
        let (started, go) = (started, go)
        return FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: outcome)
    }

    func run(_ rig: ListeningRig) async -> Task<Void, Never> {
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        _ = await eventually { started.isOpen }
        return turn
    }
}

@Suite("Always heard — while a task runs")
struct HeardDuringTaskTests {
    /// Neither a request nor a correction by itself: it counts only for whoever is talking with OnlySky.
    static let remark = "vorrei il documento di ieri"
    static let likely = "cerca anche i voli di ritorno"

    @Test("Two minutes into its task OnlySky still hears whoever gave it: the judge decides, nothing is let go for the clock")
    func conversationLastsAsLongAsTheTask() async throws {
        let task = LongTask()
        let planner = task.planner()
        let (rig, judge) = try await rig([Self.remark], planner: planner)
        let turn = await task.run(rig)
        rig.harness.advance(seconds: 120)
        #expect(rig.session.openMicContext(now: rig.harness.clock.current).inConversation)
        await rig.hear(0)
        #expect(judge.calls.map(\.transcript) == [Self.remark])
        #expect(await eventually { rig.events.queued == [Self.remark] })
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches.first == [Self.remark])
    }

    @Test("People talking to each other: the task alone keeps no conversation open")
    func notWithPeopleTalking() async throws {
        let task = LongTask()
        let (rig, judge) = try await rig([Self.remark], planner: task.planner())
        let turn = await task.run(rig)
        rig.session.notePeopleTalking()
        #expect(await rig.hearIgnored(0))
        #expect(judge.calls.isEmpty)
        task.go.signal()
        #expect(await finishes(turn))
    }

    @Test("A likely instruction nobody could judge is taken, as at rest; not with people talking, nor with an approval panel up")
    func unjudgedIsTaken() async throws {
        let task = LongTask()
        let planner = task.planner()
        let (rig, _) = try await rig([Self.likely, Self.likely], planner: planner, verdicts: [.unknown])
        let turn = await task.run(rig)
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.likely] })
        rig.session.notePeopleTalking()
        #expect(await rig.hearIgnored(1))
        #expect(rig.events.queued == [Self.likely])
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches.first == [Self.likely])

        let (held, _) = try await self.held()
        let asking = Task { await held.session.handle(utterance: "clicca Invia") }
        #expect(await eventually { held.harness.confirmer.entered.isOpen })
        #expect(await held.hearIgnored(0))
        #expect(held.events.queued.isEmpty)
        held.session.cancel()
        held.harness.confirmer.release?.signal()
        #expect(await finishes(asking))
    }

    private func held() async throws -> (rig: ListeningRig, judge: FakeJudge) {
        try await rig([Self.likely], verdicts: [.unknown], reader: FakeReader(Sample.snapshot()), confirm: true, holdConfirmation: true)
    }

    @Test("A question that needs the Mac, asked during a task: said so, and answered by looking as soon as the task is over")
    func looksAfterTheTask() async throws {
        let task = LongTask()
        let planner = task.planner()
        let (rig, _) = try await rig(["Com'è andata?"], planner: planner, verdicts: [.conversation], responder: FakeResponder([.needsMac]))
        let turn = await task.run(rig)
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.last?.done == true })
        #expect(rig.events.asides.map(\.text) == [Messages.needsMacSoon])
        #expect(planner.runs.count == 1)
        task.go.signal()
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, "Com'è andata?"])
        // It only looks: the words never became an instruction.
        #expect(rig.events.queued.isEmpty)
    }

    @Test("The owner stops the task: the question goes with it")
    func stopDropsTheQuestion() async throws {
        let task = LongTask()
        let planner = task.planner()
        let (rig, _) = try await rig(["Com'è andata?"], planner: planner, verdicts: [.conversation], responder: FakeResponder([.needsMac]))
        let turn = await task.run(rig)
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.last?.done == true })
        rig.session.cancel()
        task.go.signal()
        #expect(await finishes(turn))
        try await Task.sleep(for: .milliseconds(30))
        #expect(planner.runs.count == 1)
    }

    @Test("With a background task running a sentence is heard as with none")
    func besideABackgroundTask() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let rig = try await ListeningRig.make(
            ["apri Safari"], mode: .act, escalation: testEscalation(nil, runner: testRunner(TestLauncher(), tasksRoot: root))
        )
        await rig.harness.run(BackgroundTaskTests.request)
        #expect(rig.session.state == .background)
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.actor.performed == [.open(app: "Safari")])
        #expect(rig.session.hasBackgroundTask)
        rig.session.cancelBackground()
    }

    @Test("The journal tells a no of the judge from its silence and from a sentence nobody was asked about")
    func codes() async throws {
        let (rig, _) = try await rig([Self.remark, Self.remark], verdicts: [.notForAssistant, .unknown])
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearIgnored(1))
        #expect(rig.session.takeLetGo() == ["judgedNo": 1, "unjudged": 1])
    }
}

@Suite("Always heard — the answer to a reply")
struct ReplyClosingTests {
    @Test("What a reply leaves open", arguments: [
        ("Ho fatto lo schema. Vuoi che aggiunga un titolo?", ReplyClosing.question),
        ("Quale foglio devo usare? Basta il titolo, o la cartella.", .question),
        ("Le ordino per data, o preferisci per nome?", .question),
        ("Grazie. Se vuoi un elenco più corto, senza le note, basta dirlo.", .offer),
        ("Ho chiuso il documento. Se intendevi soltanto la barra laterale, dimmelo.", .offer),
        ("Done. Let me know if you want a title.", .offer),
    ])
    func open(reply: String, closing: ReplyClosing) {
        #expect(ReplyClosing(of: reply) == closing)
    }

    @Test("Nothing left open: a quoted question is somebody else's", arguments: [
        "Ho inviato a Nadia su Telegram: «Buongiorno, hai finito? Domani vieni?».", "Ho aperto Safari.", "", "Fatto.",
        "Marta ti chiede: “firmi oggi?”", "Hai chiesto dove? L'ho trovato. È sulla scrivania. Ora è aperto.",
    ])
    func closed(reply: String) {
        #expect(ReplyClosing(of: reply) == nil)
    }

    private static let asking = "Ho fatto lo schema. Vuoi che aggiunga un titolo?"
    private static let offering = "Ho fatto lo schema. Se vuoi, aggiungo un titolo."

    @Test("«Sì» and the shortest answers to it are taken, with what they answer", arguments: [
        (asking, "Sì."), (asking, "Ok"), (asking, "Seconda"), (asking, "quello di ieri"), (offering, "Sì."), (offering, "Sì, grazie."), (offering, "Procedi pure"),
    ])
    func taken(reply: String, answer: String) async throws {
        let planner = FakePlanner(outcome: .done(summary: reply))
        let (rig, judge) = try await rig([answer], planner: planner, verdicts: [.notForAssistant])
        await rig.harness.run(Sample.modelUtterance, advancingAfter: 5)
        #expect(await rig.hearTurn(0))
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, answer])
        #expect(planner.contexts.last??.contains("aggiung") == true)
        #expect(judge.calls.isEmpty)
    }

    @Test("Not a no, a thank you, an «ok» to a mere offer, nor anything a minute later or while people talk", arguments: [
        (asking, "No, grazie.", 5.0, false), (asking, "Grazie", 5, false), (offering, "Ok", 5, false), (offering, "No.", 5, false),
        ("Ho fatto lo schema.", "Sì.", 5, false), (asking, "Sì.", 61, false), (asking, "Sì.", 5, true),
    ])
    func dropped(reply: String, answer: String, after seconds: Double, talking: Bool) async throws {
        let planner = FakePlanner(outcome: .done(summary: reply))
        let (rig, _) = try await rig([answer], planner: planner, verdicts: [.notForAssistant])
        await rig.harness.run(Sample.modelUtterance, advancingAfter: seconds)
        if talking { rig.session.notePeopleTalking() }
        #expect(await rig.hearIgnored(0))
        #expect(planner.runs.count == 1)
    }

    @Test("A command said instead of an answer keeps its own fast route")
    func commandInstead() async throws {
        let planner = FakePlanner(outcome: .done(summary: Self.asking))
        let (rig, _) = try await rig(["apri Safari"], planner: planner)
        await rig.harness.run(Sample.modelUtterance, advancingAfter: 5)
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.journal.records.last?.route == "instant")
        #expect(planner.runs.count == 1)
    }

    @Test("A question asked in talk is answered in talk")
    func talk() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Dal planner."))
        let responder = FakeResponder([.text("Bene! Vuoi sentire una barzelletta?")], [.text("Eccola.")])
        let (rig, _) = try await rig(["OnlySky, come stai?", "Sì."], planner: planner, responder: responder)
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        #expect(responder.calls.map(\.utterance) == ["OnlySky, come stai?", "Sì."])
        #expect(planner.runs.isEmpty)
    }

    @Test("The note of a long reply keeps what it ends by asking")
    func longReply() {
        let reply = String(repeating: "Ho sistemato un altro pezzo dello schema. ", count: 12) + "Vuoi che aggiunga un titolo?"
        let note = TurnNote(
            utterance: "a", route: "planner", actions: [], ending: .done, stoppedByLimit: false, endedAt: Date(), reply: reply,
            closing: ReplyClosing(of: reply)
        )
        #expect(note.reply?.hasSuffix("Vuoi che aggiunga un titolo?") == true)
        #expect((note.reply?.count ?? 0) <= TurnMemory.maxReplyLength)
    }
}

@Suite("Always heard — the microphone comes back")
struct MicrophoneComesBackTests {
    @Test("The device changes and the capture ends: taken back by itself, and the next sentence is heard")
    func comesBack() async throws {
        let (rig, _) = try await rig(["apri Safari", "apri Safari"])
        #expect(await rig.hearTurn(0))
        rig.listener.endOnItsOwn()
        #expect(await eventually { rig.listener.isStarted })
        #expect(rig.session.isContinuousListening)
        // The new stream is read too.
        #expect(await rig.hearTurn(1))
        #expect(!rig.events.listeningStatuses.contains(.failed(Messages.listeningEnded)))
    }

    @Test("Not at the first try: the owner sees that it is coming back, then that it is on")
    func later() async throws {
        let (rig, _) = try await rig(["apri Safari"])
        rig.listener.startError.withLock { $0 = ContinuousListeningError.modelNotReady }
        let tries = Locked(0)
        let listener = rig.listener
        listener.onCall.withLock { hook in
            hook = { call in
                guard call == .start else { return }
                tries.withLock { $0 += 1 }
                if tries.current == 3 { listener.startError.withLock { $0 = nil } }
            }
        }
        listener.endOnItsOwn()
        #expect(await eventually { listener.isStarted })
        #expect(await rig.events.waitUntil { _ in rig.events.listeningStatuses == [.starting, .on, .starting, .on] })
        #expect(await rig.hearTurn(0))
    }

    @Test("A capture that keeps ending at once: the owner is told, and it is tried only now and then")
    func flapping() async throws {
        let (rig, _) = try await rig([])
        for _ in SessionTiming.live.listeningRetryMs {
            rig.listener.endOnItsOwn()
            #expect(await eventually { rig.listener.isStarted })
        }
        rig.listener.endOnItsOwn()
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.listeningLost] })
        #expect(rig.events.listeningStatuses == [.starting, .on, .starting])
    }

    @Test("Switched off while it is coming back: it stays off")
    func offMeanwhile() async throws {
        let sleeps = HeldSleeps(atLeast: 1)
        let rig = try await ListeningRig.make(["apri Safari"], mode: .act, heldSleeps: sleeps)
        rig.listener.endOnItsOwn()
        try await rig.session.setContinuousListening(false)
        #expect(rig.events.listeningStatuses.last == .off)
        #expect(!rig.listener.isStarted)
    }
}

@Suite("Always heard — the whole sentence")
struct WholeSentenceTests {
    @Test("A question is over only when its last word leans on nothing", arguments: [
        ("Quando arriva il treno?", true), ("Che ore sono?", true), ("Quando quando arriva il treno che?", false), ("Mi apri la chat di?", false),
        ("Che ore?", false), ("Quando arriva il treno", false),
    ])
    func finishedQuestion(text: String, finished: Bool) {
        #expect(Session.isFinishedQuestion(text) == finished)
    }
}
