// Talk. What only asks for words gets the responder's written reply, alone or beside a running
// task, and nothing of the Mac is read, captured or done for it.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let chat = "Come stai?"
private let named = "OnlySky, come stai?"
/// The planner has no key-less opening line of its own to confuse with the reply.
private let talkRoute = "conversation"

private func planning(_ planner: any VisionPlanning) -> PlannerEscalation {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

private func harness(_ responder: FakeResponder?, planner: FakePlanner = FakePlanner(outcome: .done(summary: "Dal planner."))) -> Harness {
    Harness(
        mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: planning(planner),
        capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: false, plannerObservations: true, responder: responder
    )
}

private func rig(
    _ texts: [String], responder: FakeResponder?, planner: any VisionPlanning = FakePlanner(outcome: .done(summary: "Dal planner.")),
    verdict: AddresseeVerdict = .conversation, judgeHold: Latch? = nil, confirm: Bool = false, holdConfirmation: Bool = false,
    executor: (any ActionLineStreaming)? = nil
) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge([verdict], hold: judgeHold)
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()), executor: executor, confirm: confirm,
        escalation: planning(planner), holdConfirmation: holdConfirmation, spokenReplies: false,
        capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder
    )
    return (rig, judge)
}

@Suite("Which sentences only want words")
struct WantsOnlyWordsTests {
    @Test("Chat, asks for words and general questions; nothing that may need the Mac", arguments: [
        ("Come stai?", true),
        ("OnlySky, come stai?", true),
        ("Raccontami una barzelletta", true),
        ("ieri ho visto un bel film", true),
        ("Che ore sono?", true),
        ("che ore sono", true),
        ("OnlySky, che giorno è oggi?", true),
        ("Chi ha scritto la Divina Commedia?", true),
        ("Qual è la capitale della Francia?", true),
        ("scusa, quanti abitanti ha Roma?", true),
        ("Who wrote Romeo and Juliet?", true),
        // The screen, the Mac, a task, live data, or something said before: the planner, as today.
        ("Cosa c'è scritto qui?", false),
        ("cosa vedi sullo schermo?", false),
        ("Il file è stato salvato?", false),
        ("dove sono i download", false),
        ("Chi mi ha scritto oggi?", false),
        ("chi l'ha scritto?", false),
        ("Quanto costa?", false),
        ("perché non funziona?", false),
        ("Perché non funziona più niente?", false),
        ("Come faccio a ruotare questa foto?", false),
        ("Che tempo fa domani a Milano?", false),
        ("Hai finito?", false),
        ("e quello sotto?", false),
        ("Spiegami questo errore", false),
        ("Che ore sono e apri Safari", false),
        ("Che ore sono? Apri Safari", false),
        ("sono stanco, metti un po' di musica", false),
        ("apri Safari", false),
        ("Puoi aprire la mail?", false),
        ("sì", false),
        ("grazie mille", false),
        ("", false),
    ])
    func table(utterance: String, expected: Bool) {
        #expect(Conversation.wantsOnlyWords(utterance) == expected)
    }
}

@Suite("The talk route")
struct TalkRouteTests {
    @Test("Typed chat: streamed like any reply, journaled as `conversation`; no table, no capture, no planner, no action")
    func typed() async throws {
        let planner = FakePlanner()
        let responder = FakeResponder([.text("Bene, "), .text("grazie!")])
        let harness = harness(responder, planner: planner)
        await harness.run(chat, advancingAfter: 1)

        #expect(harness.events.liveReplies == ["Bene, ", "Bene, grazie!"])
        #expect(harness.events.spoken == ["Bene, grazie!"])
        #expect(harness.reader.calls == 0)
        #expect(harness.capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        let record = try #require(harness.journal.records.first)
        #expect(record.route == talkRoute)
        #expect(record.actions.isEmpty)
        #expect(record.error == nil)
        #expect(harness.journal.details.first??.reply == "Bene, grazie!")
        #expect(harness.journal.details.first??.firstWordsMs != nil)
        #expect(harness.session.inConversation(now: harness.clock.current))
        #expect(responder.calls.first?.context.runningTask == nil)
    }

    @Test("The next talk gets the note on the last one")
    func memory() async throws {
        let responder = FakeResponder([.text("Bene!")], [.text("Certo.")])
        let harness = harness(responder)
        await harness.run(chat)
        await harness.run("Raccontami una barzelletta")
        #expect(responder.calls.first?.context.recentTurns == nil)
        #expect(responder.calls.last?.context.recentTurns?.contains("Bene!") == true)
    }

    @Test("A request that needs the Mac after all: the planner takes it in the same turn, one single reply")
    func needsMacRequest() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Dal planner."))
        let harness = harness(FakeResponder([.needsMac]), planner: planner)
        await harness.run("Chi ha vinto ieri sera?")
        await harness.run(chat)

        #expect(planner.runs.map(\.goal).contains(chat))
        #expect(harness.journal.records.last?.route == Route.planner.name)
        #expect(harness.events.records.count == 2)
        #expect(harness.events.spoken.filter { $0 == "Dal planner." }.count == 2)
        #expect(!harness.events.spoken.contains(Messages.offerToLook))
        #expect(harness.events.failures.isEmpty)
    }

    @Test("No responder (no key): the planner answers, as before")
    func noResponder() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Dal planner."))
        let harness = harness(nil, planner: planner)
        await harness.run(chat)
        #expect(planner.runs.map(\.goal) == [chat])
    }

    @Test("A failure is the turn's readable error; a reply half written leaves the bar")
    func failure() async throws {
        let harness = harness(FakeResponder([.text("Be"), .fail(.timedOut)]))
        await harness.run(chat)
        #expect(harness.events.failures == [ConversationReplyError.timedOut.message])
        #expect(harness.events.liveReplies.last == "")
        #expect(harness.events.spoken.isEmpty)
        #expect(harness.journal.details.first??.reply == nil)
        #expect(harness.journal.records.first?.error == ConversationReplyError.timedOut.message)
        #expect(harness.journal.records.first?.route == talkRoute)
    }

    @Test("The monthly cap refuses it like every model route: nothing is asked")
    func monthlyCap() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OnlySkyTalk-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledger = MonthlyLedger(directory: folder, now: { Date(timeIntervalSince1970: 1_000_000) }, calendar: Calendar(identifier: .gregorian))
        _ = ledger.add(5, capUSD: 1)
        let responder = FakeResponder([.text("No")])
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: planning(FakePlanner()), monthlyLedger: ledger,
            monthlyCapUSD: 1, spokenReplies: false, responder: responder
        )
        await harness.run(chat)
        #expect(responder.calls.isEmpty)
        #expect(harness.events.failures.count == 1)
        #expect(harness.reader.calls == 0)
    }

    @Test("A stop while it is being written ends it")
    func stopped() async throws {
        let hold = Latch()
        let harness = harness(FakeResponder([.text("Allora…"), .hold(hold), .text("fine")]))
        let session = harness.session
        let turn = Task { await session.handle(utterance: chat) }
        #expect(await eventually { harness.events.liveReplies == ["Allora…"] })
        await session.handle(utterance: "ferma")
        #expect(await finishes(turn))
        hold.signal()
        #expect(harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(!harness.events.spoken.contains("Allora…fine"))
    }

    @Test("A question OnlySky asked is answered to the planner, even with chat")
    func pendingQuestion() async throws {
        let planner = FakePlanner(outcome: .ask("Dove vuoi cercare?"))
        let responder = FakeResponder([.text("Bene!")])
        let harness = harness(responder, planner: planner)
        await harness.run(Sample.modelUtterance)
        await harness.run(chat)
        #expect(planner.runs.count == 2)
        #expect(responder.calls.isEmpty)
    }

    @Test("«continua» after a limit still works when there was talk in between")
    func resumeAfterTalk() async throws {
        let planner = FakePlanner(outcome: .stopped("Troppi passi."), ending: .idleTurns)
        let harness = harness(FakeResponder([.text("Bene!")]), planner: planner)
        await harness.run(Sample.modelUtterance)
        await harness.run(chat)
        await harness.run("continua")
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, "continua"])
    }
}

@Suite("Talk admitted only by the judge")
struct JudgedTalkTests {
    @Test("Heard chat the judge calls `talk`: the responder replies; never the planner")
    func replied() async throws {
        let planner = FakePlanner()
        let responder = FakeResponder([.text("Bene!")])
        let (rig, judge) = try await rig([chat], responder: responder, planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.count == 1)
        #expect(responder.calls.map(\.utterance) == [chat])
        #expect(rig.harness.journal.records.first?.route == talkRoute)
        #expect(planner.runs.isEmpty)
    }

    /// A request in every way but the verdict: Core's grammar and the planner would both take it.
    @Test("`talk` can never act: whatever the sentence says, only words come of it", arguments: [
        "secondo me dovresti aprire Safari e cancellare tutto", "chissà cosa c'è in questa pagina",
    ])
    func neverActs(text: String) async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)])
        let responder = FakeResponder([.needsMac])
        let (rig, judge) = try await rig([text], responder: responder, planner: planner)
        await rig.hear(0)
        #expect(await eventually { !judge.calls.isEmpty })
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.events.spoken == [Messages.offerToLook])
        #expect(rig.harness.journal.records.first?.route == talkRoute)
        #expect(planner.runs.isEmpty)
        #expect(rig.harness.capturer.captures == 0)
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("«Vuoi che guardi lo schermo?» — «sì»: the planner, with the note on what was asked")
    func offerAccepted() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig(["chissà cosa ne pensa il mondo", "Sì."], responder: FakeResponder([.needsMac]), planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.spoken == [Messages.offerToLook])
        #expect(planner.runs.isEmpty)
        #expect(await rig.hearTurn(1))
        #expect(planner.runs.count == 1)
        #expect(planner.contexts.first??.contains("chissà cosa ne pensa il mondo") == true)
    }

    @Test("«Vuoi che guardi lo schermo?» — «no»: nothing is looked at, nothing is sent", arguments: ["No.", "No, grazie.", "non serve"])
    func offerRefused(answer: String) async throws {
        let planner = FakePlanner()
        let responder = FakeResponder([.needsMac])
        let (rig, _) = try await rig(["chissà cosa ne pensa il mondo", answer], responder: responder, planner: planner)
        #expect(await rig.hearTurn(0))
        let reads = rig.harness.reader.calls
        #expect(await rig.hearTurn(1))
        #expect(rig.events.spoken == [Messages.offerToLook, Messages.offerDeclined])
        #expect(planner.runs.isEmpty)
        #expect(responder.calls.count == 1)
        #expect(rig.harness.capturer.captures == 0)
        #expect(rig.harness.reader.calls == reads)
    }

    @Test("Without a responder the sentence is ignored and leaves no trace")
    func noResponder() async throws {
        let (rig, _) = try await rig([chat], responder: nil)
        #expect(await rig.hearIgnored(0))
        #expect(rig.harness.journal.records.isEmpty)
        #expect(rig.session.memoryContext(now: rig.harness.clock.current) == nil)
    }

    @Test("A sentence judged not for the assistant leaves no trace")
    func ignored() async throws {
        let responder = FakeResponder([.text("Bene!")])
        let (rig, _) = try await rig([chat], responder: responder, verdict: .notForAssistant)
        #expect(await rig.hearIgnored(0))
        #expect(responder.calls.isEmpty)
        #expect(rig.harness.journal.records.isEmpty)
    }
}

@Suite("Talk beside a running task")
struct TalkBesideTests {
    /// A task whose planner stands at `started` until `go`, after writing part of its own reply live.
    private struct Task_ {
        let started = Latch()
        let go = Latch()
        var steps: [FakePlanner.Step] {
            let (started, go) = (started, go)
            return [.capture, .reply(["Sto cercando"]), .call { started.signal(); await go.wait() }, .instructions, .perform(PlannerSample.onSalva)]
        }
    }

    private func run(_ rig: ListeningRig) -> Task<Void, Never> {
        let session = rig.session
        return Task { await session.handle(utterance: Sample.modelUtterance) }
    }

    @Test("Answered at once beside the task: its own record, the task's live text, turn and actions untouched")
    func beside() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let responder = FakeResponder([.text("Bene, "), .text("lavoro.")])
        let (rig, judge) = try await rig([named], responder: responder, planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.last?.done == true })

        #expect(rig.events.asides.map(\.text) == ["Bene, ", "Bene, lavoro.", "Bene, lavoro."])
        #expect(rig.events.asides.map(\.done) == [false, false, true])
        #expect(judge.calls.isEmpty) // addressed by name
        #expect(responder.calls.first?.context.runningTask == Sample.modelUtterance)
        // The task goes on: still running, its live line still up, nothing queued for it.
        #expect(rig.events.records.isEmpty)
        #expect(rig.events.liveReplies == ["Sto cercando"])
        #expect(rig.events.queued.isEmpty)
        #expect(rig.events.heard == [Sample.modelUtterance])
        #expect(await eventually { rig.harness.journal.records.count == 1 })
        #expect(rig.harness.journal.records.first?.route == talkRoute)
        #expect(rig.harness.journal.records.first?.utterance == named)
        #expect(rig.harness.journal.details.first??.firstWordsMs != nil)

        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches == [[]])
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(await eventually { rig.events.spoken.last == "Fatto." })
        #expect(rig.harness.journal.records.map(\.route) == [talkRoute, Route.planner.name])
        #expect(rig.harness.journal.records.last?.error == nil)
        #expect(await eventually { rig.events.records.count == 1 }) // only the task's turn ends
    }

    @Test("A request that needs the Mac becomes an instruction for the planner; no reply of its own")
    func needsMacRequest() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let (rig, _) = try await rig([named], responder: FakeResponder([.needsMac]), planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [named] })
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches == [[named]])
        #expect(rig.events.asides.isEmpty)
        #expect(rig.harness.journal.records.map(\.route) == [Route.planner.name])
    }

    @Test("Judged `talk` that needs the Mac, with people talking: said so beside the task; the planner never gets the words")
    func needsMacTalk() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let (rig, judge) = try await rig([chat], responder: FakeResponder([.needsMac]), planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        rig.session.notePeopleTalking()
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.last?.done == true })
        #expect(judge.calls.count == 1)
        #expect(rig.events.asides.map(\.text) == [Messages.needsMacLater])
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches == [[]])
        #expect(rig.events.queued.isEmpty)
        #expect(planner.runs.count == 1)
    }

    @Test("A stop word stops the task and the reply")
    func stopWord() async throws {
        let task = Task_()
        let hold = Latch()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let responder = FakeResponder([.text("Allora…"), .hold(hold), .text("fine")])
        let (rig, _) = try await rig([named, "ferma"], responder: responder, planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.map(\.text) == ["Allora…"] })
        rig.listener.hear(1)
        #expect(await finishes(turn))
        #expect(await eventually { rig.events.asides.last?.text == "" && rig.events.asides.last?.done == true })
        #expect(await eventually { responder.cancelled == 1 })
        hold.signal()
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(await eventually { rig.harness.journal.records.first { $0.route == talkRoute }?.error == Messages.stoppedByVoice })
    }

    @Test("Double Escape stops both")
    func doubleEscape() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let responder = FakeResponder([.text("Allora…"), .hold(Latch())])
        let (rig, _) = try await rig([named], responder: responder, planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.count == 1 })
        rig.harness.input.send(.doubleEscape)
        #expect(await finishes(turn))
        #expect(await eventually { responder.cancelled == 1 && rig.events.asides.last?.text == "" })
    }

    @Test("One at a time: a newer one takes its place, and is not wiped by it")
    func oneAtATime() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let responder = FakeResponder([.text("Prima"), .hold(Latch())], [.text("Seconda")])
        let (rig, _) = try await rig([named, "OnlySky, raccontami una barzelletta"], responder: responder, planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.count == 1 })
        await rig.hear(1)
        #expect(await eventually { rig.events.asides.last?.text == "Seconda" && rig.events.asides.last?.done == true })
        #expect(rig.events.asides.map(\.text) == ["Prima", "", "Seconda", "Seconda"])
        task.go.signal()
        #expect(await finishes(turn))
        #expect(await eventually { rig.events.spoken.last == "Fatto." })
    }

    @Test("A stop said while the sentence is being judged: nothing is answered, nothing runs")
    func stopWhileJudged() async throws {
        let task = Task_()
        let verdict = Latch()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let responder = FakeResponder([.text("Bene!")])
        let (rig, judge) = try await rig([chat], responder: responder, planner: planner, judgeHold: verdict)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        rig.harness.session.cancel()
        #expect(await finishes(turn))
        verdict.signal()
        #expect(await eventually { rig.events.ignoredSpeech.last == Messages.ignoredSpeech(chat, Messages.ignoredTurnOver) })
        #expect(responder.calls.isEmpty)
        #expect(rig.harness.journal.records.count == 1)
    }

    @Test("The task ended well while the sentence was being judged: answered as a turn of its own")
    func taskEndedMeanwhile() async throws {
        let task = Task_()
        let verdict = Latch()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let responder = FakeResponder([.text("Bene!")])
        let (rig, judge) = try await rig([chat], responder: responder, planner: planner, judgeHold: verdict)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        task.go.signal()
        #expect(await finishes(turn))
        verdict.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.events.spoken.last == "Bene!")
        #expect(rig.harness.journal.records.last?.route == talkRoute)
        #expect(planner.runs.count == 1)
    }

    @Test("Typed while a task runs: beside it too, and the task is not replaced")
    func typed() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let (rig, _) = try await rig([], responder: FakeResponder([.text("Bene!")]), planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.session.handle(utterance: chat)
        #expect(await eventually { rig.events.asides.last?.text == "Bene!" })
        task.go.signal()
        #expect(await finishes(turn))
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.journal.records.last?.error == nil)
    }

    @Test("While an approval panel is up: the reply is written, the panel stays and is not answered")
    func duringConfirmation() async throws {
        let planner = FakePlanner([.capture, .confirm("Procedo?")], outcome: .done(summary: "Fatto."))
        let (rig, _) = try await rig([named], responder: FakeResponder([.text("Bene!")]), planner: planner, holdConfirmation: true)
        let turn = run(rig)
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.last?.done == true })
        #expect(rig.session.isConfirmationPending)
        #expect(planner.confirmations.isEmpty)
        rig.harness.confirmer.release?.signal()
        #expect(await finishes(turn))
        #expect(planner.confirmations == [.denied])
    }

    @Test("A failure is said beside the task, never as the task's error")
    func failure() async throws {
        let task = Task_()
        let planner = FakePlanner(task.steps, outcome: .done(summary: "Fatto."))
        let (rig, _) = try await rig([named], responder: FakeResponder([.fail(.timedOut)]), planner: planner)
        let turn = run(rig)
        #expect(await eventually { task.started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.map(\.text) == [ConversationReplyError.timedOut.message] })
        task.go.signal()
        #expect(await finishes(turn))
        #expect(rig.events.failures.isEmpty)
        #expect(rig.harness.journal.records.last?.error == nil)
    }
}
