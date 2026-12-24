// Between a sentence's admission and its turn, chat beside the running task, voices in the room while a task runs.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private func makeRig(
    _ texts: [String], planner: FakePlanner = FakePlanner(outcome: .done(summary: "Fatto.")), judge: FakeJudge? = nil,
    responder: (any ConversationResponding)? = nil, tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
        capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder, tuning: tuning
    )
}

/// A planner whose first run stands at `started` until `go`.
private func standing(_ started: Latch, _ go: Latch, outcome: PlannerOutcome = .done(summary: "Fatto.")) -> FakePlanner {
    let count = Locked(0)
    return FakePlanner([.capture, .call {
        guard count.withLock({ $0 += 1; return $0 }) == 1 else { return }
        started.signal()
        await go.wait()
    }], outcome: outcome)
}

private extension EventLog {
    /// The forming line as sent to the bar, "" when it goes.
    var forming: [String] {
        all.compactMap { event in
            if case .partial(let text) = event { return text }
            return nil
        }
    }
}

private extension Session {
    var dispatched: Int { shared.withLock { $0.openMic.dispatched } }
    var holding: Bool { shared.withLock { $0.speechHold != nil } }

    func begin(_ utterance: String = Sample.modelUtterance) -> Task<Void, Never> {
        Task { await handle(utterance: utterance) }
    }
}

@Suite("Between a sentence's admission and its turn")
struct AdmittedSentenceTests {
    @Test("A stop after an instruction was claimed: it does not run", arguments: [true, false])
    func claimed(stopped: Bool) async throws {
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let session = try await makeRig([], planner: planner).session
        let claimed = try #require(session.shared.withLock { state in
            _ = state.instructions.add("cerca i voli", heardAt: session.timing.now(), owner: nil)
            return session.claimNextInstruction(&state)
        })
        if stopped { session.cancel() }
        session.runInstruction(claimed)
        #expect(await eventually { session.dispatched == 0 })
        #expect(planner.runs.count == (stopped ? 0 : 1))
        #expect(session.state == .idle)
    }

    @Test("«Ferma tutto» while a sentence is being judged: the verdict does not bring it back, and its line leaves the bar")
    func judged() async throws {
        let verdict = Latch()
        let judge = FakeJudge([.forAssistant], hold: verdict)
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let rig = try await makeRig(["Cerca un regalo per Marta"], planner: planner, judge: judge)
        rig.listener.sayPartial("Cerca un regalo per Marta", segment: 0)
        #expect(await eventually { rig.events.forming.last == "Cerca un regalo per Marta" })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        rig.session.cancel()
        verdict.signal()
        #expect(await eventually { rig.events.ignoredSpeech.first?.contains(Messages.ignoredOvertaken) == true })
        #expect(await eventually { rig.events.forming.last == "" && rig.session.dispatched == 0 })
        #expect(planner.runs.isEmpty && rig.events.heard.isEmpty)
        #expect(rig.session.state == .idle)
    }

    @Test("Accepted when the last turn is gone but its sentence is not counted out yet: it runs as soon as that is")
    func acceptedInTheGap() async throws {
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let session = try await makeRig([], planner: planner).session
        session.shared.withLock { $0.openMic.dispatched += 1 }
        #expect(session.queueInstruction("cerca i voli"))
        #expect(session.shared.withLock { $0.instructions.hasPending })
        session.endDispatch()
        #expect(await eventually { planner.runs.map(\.goal) == ["cerca i voli"] })
        #expect(await eventually { session.dispatched == 0 && session.shared.withLock { !$0.instructions.hasPending } })
    }
}

@Suite("Chat and the running task")
struct ChatAndTaskTests {
    @Test("A chat that ends after the task's question does not hide it", arguments: [true, false])
    func questionKept(chat: Bool) async throws {
        let (started, go, reply) = (Latch(), Latch(), Latch())
        let planner = standing(started, go, outcome: .ask("Dove vuoi cercare?"))
        let rig = try await makeRig(
            ["OnlySky, come stai?", "Amazon"], planner: planner, judge: FakeJudge([.notForAssistant]),
            responder: FakeResponder([.hold(reply), .text("Bene.")])
        )
        let turn = rig.session.begin()
        #expect(await eventually { started.isOpen })
        if chat { await rig.hear(0) }
        go.signal()
        #expect(await finishes(turn))
        reply.signal()
        if chat { #expect(await eventually { rig.session.shared.withLock { $0.memory.notes.last?.route } == Session.talkRouteName }) }
        #expect(await rig.hearTurn(1))
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, "Amazon"])
    }

    @Test("Chat during a chat turn is told of no running task; during a task it is", arguments: [true, false])
    func runningTask(chat: Bool) async throws {
        let (started, go) = (Latch(), Latch())
        let responder = FakeResponder([.hold(go), .text("Bene.")])
        let rig = try await makeRig(["OnlySky, e tu come stai?"], planner: standing(started, go), responder: responder)
        let turn = rig.session.begin(chat ? "Ciao, come va oggi?" : Sample.modelUtterance)
        #expect(await eventually { chat ? responder.calls.count == 1 : started.isOpen })
        await rig.hear(0)
        #expect(await eventually { responder.calls.count == (chat ? 2 : 1) })
        #expect(responder.calls.last?.context.runningTask == (chat ? nil : Sample.modelUtterance))
        go.signal()
        #expect(await finishes(turn))
    }

    /// Its stream ends with a cancellation nobody asked for.
    private struct VanishingResponder: ConversationResponding {
        func reply(to utterance: String, context: ConversationReplyContext) -> AsyncThrowingStream<ConversationReplyEvent, Error> {
            AsyncThrowingStream { $0.finish(throwing: CancellationError()) }
        }
    }

    @Test("B7: a reply cancelled by itself, with the turn still running, is a visible failure")
    func cancelledByItself() async throws {
        let rig = try await makeRig([], responder: VanishingResponder())
        await rig.harness.run("Ciao, come va oggi?")
        #expect(rig.events.failures == [ConversationReplyError.noText.message])
    }

    @Test("B7: the same beside a task")
    func cancelledByItselfBeside() async throws {
        let (started, go) = (Latch(), Latch())
        let rig = try await makeRig(["OnlySky, come stai?"], planner: standing(started, go), responder: VanishingResponder())
        let turn = rig.session.begin()
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.asides.last?.text == ConversationReplyError.noText.message })
        go.signal()
        #expect(await finishes(turn))
    }
}

@Suite("Voices in the room while a task runs")
struct RoomVoicesTests {
    /// Heard only because OnlySky has just replied.
    private static let remark = "Ieri ho visto un bel film"

    private func running(_ texts: [String], judge: FakeJudge, tuning: (@Sendable (inout SessionTiming) -> Void)? = nil) async throws -> (ListeningRig, Task<Void, Never>, Latch) {
        let (started, go) = (Latch(), Latch())
        let rig = try await makeRig(texts, planner: standing(started, go), judge: judge, tuning: tuning)
        let turn = rig.session.begin()
        #expect(await eventually { started.isOpen })
        rig.session.openConversationWindow()
        return (rig, turn, go)
    }

    @Test("A sentence that counts only for the conversation window does not hold the next action")
    func hold() async throws {
        let (rig, turn, go) = try await running([], judge: FakeJudge([.notForAssistant]))
        rig.listener.sayPartial(Self.remark, segment: 1)
        #expect(await eventually { rig.events.forming.last == Self.remark }) // it still shows
        #expect(!rig.session.holding)
        rig.listener.sayPartial("Cerca invece i treni", segment: 2)
        #expect(await eventually { rig.session.holding })
        go.signal()
        #expect(await finishes(turn))
    }

    @Test("Such sentences leave some of the judge's calls to the others")
    func judgeCalls() async throws {
        #expect(SessionTiming.live.conversationJudgeCallsPerMinute == 12)
        let judge = FakeJudge([.notForAssistant])
        let (rig, turn, go) = try await running([Self.remark, "Ieri ho mangiato una pizza", "Cerca anche i treni"], judge: judge) {
            $0.addresseeJudgeCallsPerMinute = 2
            $0.conversationJudgeCallsPerMinute = 1
        }
        for index in 0...2 { await rig.hear(index) }
        #expect(judge.calls.map(\.transcript) == [Self.remark, "Cerca anche i treni"])
        #expect(await eventually { rig.events.ignoredSpeech.contains { $0.contains(Messages.ignoredRateLimited) } })
        go.signal()
        #expect(await finishes(turn))
    }
}

@Suite("`.performed` is told right after the action")
struct PerformedEventTests {
    private func outcomes(_ harness: Harness) -> [ActionOutcome] {
        harness.events.all.compactMap { event in
            if case .performed(_, let outcome) = event { return outcome }
            return nil
        }
    }

    @Test("While the screen still settles; the next line and the record wait for it as before", arguments: ["press #3", "open \"Safari\""])
    func beforeTheSettle(line: String) async {
        let settled = Latch()
        let settler = FakeSettler(hold: settled)
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: [line, "press #4"]), settler: settler)
        let turn = harness.session.begin()
        #expect(await eventually { settler.waits == 1 })
        #expect(await eventually { outcomes(harness) == [.ok] })
        #expect(harness.actor.performed.count == 1 && harness.journal.records.isEmpty)
        settled.signal()
        #expect(await finishes(turn))
        #expect(await eventually { outcomes(harness) == [.ok, .ok] })
        #expect(harness.journal.records.first?.outcomes == ["ok", "ok"])
    }

    @Test("The planner's open is told once, only when its app is known to be in front or not", arguments: [true, false])
    func opened(inFront: Bool) async {
        let apps = TwoApps(apps: inFront ? ["Safari": TwoApps.safari] : [:])
        let settled = Latch()
        let settler = FakeSettler(hold: settled)
        let harness = Harness(
            mode: .act, reader: apps.reader, actor: apps.actor(),
            escalation: testEscalation(
                FakePlanner([.capture, .perform(.open(app: "Safari"))], outcome: .done(summary: "Fatto.")),
                runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())
            ),
            settler: settler, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = harness.session.begin()
        #expect(await eventually { settler.waits == 1 })
        #expect(outcomes(harness).isEmpty)
        settled.signal()
        #expect(await finishes(turn))
        #expect(await eventually { !outcomes(harness).isEmpty })
        #expect(outcomes(harness) == [inFront ? .ok : .failed(Messages.openedAppNotFrontmost("Safari"))])
    }
}
