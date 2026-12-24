// Edge cases of words said while a task runs.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// How the block with the owner's words opens (`PlannerPrompt.ownerUpdate`).
private let ownerUpdate = "The user spoke again while you were working"
private let toParis = "OnlySky, lascia stare, cerca invece i voli per Parigi"
private let newTab = Action.key(KeyChord(modifiers: [.cmd], key: "t"))
private let cheapest = "OnlySky, e prendi quello più economico"

private func makeRig(
    _ texts: [String], judge: FakeJudge? = nil, planner: (any VisionPlanning)?, reader: FakeReader? = nil,
    executor: (any ActionLineStreaming)? = nil, actor: FakeActor = FakeActor(), confirm: Bool = true, holdConfirmation: Bool = false,
    secureInput: SecureInputProbe = SecureInputProbe { false }, clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)),
    meter: CostMeter = CostMeter(), limits: RunLimits = RunLimits(), responder: FakeResponder? = nil, heldSleeps: HeldSleeps? = nil,
    tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: judge, mode: .act,
        // The executor route needs more elements than the planner's table has.
        reader: reader ?? FakeReader(executor == nil ? PlannerSample.snapshot() : Sample.snapshot()), executor: executor, actor: actor, confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: meter, clock: clock,
        holdConfirmation: holdConfirmation, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), limits: limits,
        heldSleeps: heldSleeps, responder: responder, secureInput: secureInput, tuning: tuning
    )
}

private extension Session {
    var goal: String? { shared.withLock { $0.runningGoal } }
}

@Suite("The ending of a replaced turn touches nothing of the new one")
struct ReplacedTurnEndingTests {
    @Test("Words for the new turn, said while the old one is still ending, reach it")
    func wordsForTheNewTurn() async throws {
        let (stubborn, second) = (Latch(), Latch())
        let started = Locked(0)
        let planner = FakePlanner([.capture, .call {
            // The first run does not end when it is cancelled.
            if started.withLock({ $0 += 1; return $0 }) == 1 { await Task.detached { await stubborn.wait() }.value } else { await second.wait() }
        }, .instructions], outcome: .done(summary: "Fatto."))
        let rig = try await makeRig([toParis, cheapest], planner: planner)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.current == 1 })
        await rig.hear(0)
        #expect(await eventually { session.goal?.contains("Parigi") == true })
        await rig.hear(1)
        #expect(await eventually { rig.events.queued == [cheapest] })
        stubborn.signal()
        #expect(await eventually { started.current == 2 })
        second.signal()
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.instructionBatches == [[cheapest]])
        #expect(rig.events.records.count == 2)
    }

    @Test("Words the old planner took and nobody answered do not come back for the new turn")
    func undelivered() async throws {
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")], holds: [0: Latch(), 1: Latch()])
        let meter = CostMeter()
        let rig = try await makeRig([cheapest, toParis], planner: scriptedPlanner(http, meter: meter), meter: meter)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { http.sent.count == 1 })
        await rig.hear(0)
        #expect(await eventually { http.sent.count == 2 })
        #expect(http.sentBodies[1].contains(ownerUpdate))
        await rig.hear(1)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(http.sent.count == 3)
        #expect(http.sentBodies.last?.contains(ownerUpdate) == false)
        #expect(session.shared.withLock { !$0.instructions.hasPending })
    }
}

/// Why no verdict came on a sentence.
private enum NoVerdict: String, CaseIterable, Sendable {
    case unknown, noJudge, rateGuard
}

@Suite("The task was dropped: only a clear no stops what follows")
struct NothingLostAfterAStopTests {
    private func rig(_ text: String, planner: FakePlanner, verdict: AddresseeVerdict = .unknown, why: NoVerdict = .unknown) async throws -> (ListeningRig, FakeJudge) {
        let judge = FakeJudge([verdict])
        let rig = try await makeRig(
            [text], judge: why == .noJudge ? nil : judge, planner: planner, responder: FakeResponder([.text("Mah.")]),
            tuning: { if why == .rateGuard { $0.addresseeJudgeCallsPerMinute = 0 } }
        )
        return (rig, judge)
    }

    /// A task the sentence's first words stop while it is being spoken.
    private func stopTask(_ rig: ListeningRig, by opening: String, started: Latch) async {
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        rig.listener.sayPartial(opening, segment: 1)
        #expect(await finishes(turn))
    }

    private func planner(_ started: Latch) -> FakePlanner {
        let count = Locked(0)
        return FakePlanner([.capture, .call {
            guard count.withLock({ $0 += 1; return $0 }) == 1 else { return }
            started.signal()
            await Latch().wait()
        }], outcome: .done(summary: "Ecco."))
    }

    @Test("What the grammar takes runs at once, without the judge", arguments: ["Lascia stare", "Fermati", "Stop"])
    func instant(opening: String) async throws {
        let started = Latch()
        let planner = planner(started)
        let (rig, judge) = try await rig("\(opening), apri Spotify.", planner: planner, verdict: .notForAssistant)
        await stopTask(rig, by: "\(opening).", started: started)
        rig.listener.hear(0)
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.actor.performed == [.open(app: "Spotify")])
        #expect(judge.calls.isEmpty)
        #expect(rig.events.ignoredSpeech.isEmpty)
    }

    @Test("What it does not take runs without a verdict too", arguments: NoVerdict.allCases)
    fileprivate func noVerdict(why: NoVerdict) async throws {
        let started = Latch()
        let planner = planner(started)
        let (rig, judge) = try await rig("Lascia stare, cerca invece i voli per Parigi", planner: planner, why: why)
        await stopTask(rig, by: "Lascia stare", started: started)
        rig.listener.hear(0)
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.last?.goal == "cerca invece i voli per Parigi")
        #expect(judge.calls.count == (why == .unknown ? 1 : 0))
        #expect(rig.events.ignoredSpeech.isEmpty)
    }

    @Test("A clear «not for the assistant» or «talk» does stop it", arguments: [AddresseeVerdict.notForAssistant, .conversation])
    func clearNo(verdict: AddresseeVerdict) async throws {
        let started = Latch()
        let planner = planner(started)
        let (rig, _) = try await rig("Lascia stare, cerca invece i voli per Parigi", planner: planner, verdict: verdict)
        await stopTask(rig, by: "Lascia stare", started: started)
        #expect(await rig.hearIgnored(0))
        #expect(planner.runs.count == 1)
    }

    @Test("Heard whole while the task runs, with no verdict: the new request takes its place", arguments: NoVerdict.allCases)
    fileprivate func heardWhole(why: NoVerdict) async throws {
        let started = Latch()
        let planner = planner(started)
        let (rig, _) = try await rig("Lascia stare, cerca invece i voli per Parigi", planner: planner, why: why)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.last?.goal == "cerca invece i voli per Parigi")
        #expect(rig.harness.journal.details.first??.ended == "changed")
    }

    @Test("Other words with no verdict: an instruction for the task, as at rest; over the rate guard they are dropped", arguments: NoVerdict.allCases)
    fileprivate func otherWords(why: NoVerdict) async throws {
        let started = Latch()
        let (rig, _) = try await rig("cerca anche i voli di ritorno", planner: planner(started), why: why)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == (why == .rateGuard ? [] : ["cerca anche i voli di ritorno"]) })
        #expect(await eventually { rig.events.ignoredSpeech.map { $0.contains(Messages.ignoredRateLimited) } == (why == .rateGuard ? [true] : []) })
        session.cancel()
        #expect(await finishes(turn))
    }
}

/// The real planner's transport, its first response in two parts: the second one, from the end of the message on, waits
/// for `gate`.
private final class SplitHTTP: HTTPStreaming, @unchecked Sendable {
    private let bodies: [String]
    private let gate: Latch
    private let requests = Locked<[URLRequest]>([])

    init(_ bodies: [String], gate: Latch) {
        (self.bodies, self.gate) = (bodies, gate)
    }

    var sentBodies: [String] { requests.current.map { String(data: $0.httpBody ?? Data(), encoding: .utf8) ?? "" } }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let index = requests.withLock { $0.append(request); return $0.count - 1 }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: ["content-type": "text/event-stream"]
        )!
        let (body, gate) = (bodies[min(index, bodies.count - 1)], gate)
        return (response, AsyncThrowingStream { continuation in
            Task {
                let end = index == 0 ? body.range(of: "event: message_delta")!.lowerBound : body.startIndex
                continuation.yield(Data(body[..<end].utf8))
                if index == 0 { await gate.wait() }
                continuation.yield(Data(body[end...].utf8))
                continuation.finish()
            }
        })
    }
}

@Suite("What OnlySky had already answered stays")
struct FirstReplyTests {
    private static let words = "OnlySky, cerca anche i voli di ritorno"
    private static let firstBlocks = ["Il volo", " costa 80 euro."]
    private static let first = firstBlocks.joined()

    @Test("Words after a finished reply: it is written for good before the line is cleared, and remembered with the second")
    func lateWords() async throws {
        let gate = Latch()
        let http = SplitHTTP([PlannerSSE.done(Self.firstBlocks), PlannerSSE.done("Il ritorno è alle 18.")], gate: gate)
        let meter = CostMeter()
        let planner = ComputerUsePlanner(client: ClaudeClient(keyProvider: { "test-key" }, http: http, usage: meter))
        let rig = try await makeRig([Self.words], planner: planner, meter: meter)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.events.liveReplies.last == Self.first })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.words] })
        gate.signal()
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(1))

        #expect(http.sentBodies.count == 2)
        #expect(rig.events.asides.map(\.text) == [Self.first])
        #expect(rig.events.spoken.last == "Il ritorno è alle 18.")
        let events = rig.events.all
        let kept = events.firstIndex { if case .aside(Self.first, done: true) = $0 { true } else { false } }
        let cleared = events.lastIndex { if case .replyPartial("") = $0 { true } else { false } }
        #expect(try #require(kept) < #require(cleared))
        let note = try #require(session.memoryContext(now: rig.harness.clock.current))
        #expect(note.contains("risposta di OnlySky: «\(Self.first) Il ritorno è alle 18.»"))
    }

    @Test("The reply is what was just told: remembered once")
    func toldIsTheReply() async throws {
        let planner = FakePlanner([.tell("È una buona velocità.")], outcome: .done(summary: "È una buona velocità."))
        let rig = try await makeRig([], planner: planner)
        await rig.harness.run(Sample.modelUtterance)
        let note = try #require(rig.session.memoryContext(now: rig.harness.clock.current))
        #expect(note.contains("risposta di OnlySky: «È una buona velocità.»"))
    }

    @Test("Said aloud once too", arguments: ["È una buona velocità.", "Altro."])
    func saidOnce(reply: String) async throws {
        let planner = FakePlanner([.tell("È una buona velocità.")], outcome: .done(summary: reply))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: true
        )
        await harness.run(Sample.modelUtterance)
        let expected: Set = ["È una buona velocità.", reply]
        // Each is said in a task of its own: the order is the synthesizer's queue's.
        #expect(await eventually { expected.isSubset(of: harness.speaker.spoken) })
        #expect(harness.speaker.spoken.count { expected.contains($0) } == expected.count)
    }

    @Test("Many sentences told: the newest ones stay in the note, the reply whole", arguments: [
        (["Uno.", "Due."], "Tre.", "Uno. Due. Tre."),
        ([String(repeating: "a", count: 400), "Due."], "Tre.", String(repeating: "a", count: 289) + "… Due. Tre."),
        (["Uno."], String(repeating: "b", count: 290), String(repeating: "b", count: 290)),
        (["Uno."], nil, "Uno."), ([], nil, nil),
    ] as [([String], String?, String?)])
    func noteText(told: [String], reply: String?, expected: String?) {
        #expect(TurnMemory.reply(told: told, reply: reply) == expected)
    }
}

/// An executor whose stream stays open after `lines` until its reader goes away.
private final class OpenExecutor: ActionLineStreaming, @unchecked Sendable {
    private let first: [String]
    private let calls = Locked(0)
    /// Kept, or the stream would end.
    private let streams = Locked<[AsyncThrowingStream<String, Error>.Continuation]>([])
    /// Signalled when the reader goes away before the stream's end.
    let cancelled = Latch()

    init(_ lines: [String]) { first = lines }

    var callCount: Int { calls.current }

    func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error> {
        calls.withLock { $0 += 1 }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: String.self, throwing: Error.self)
        continuation.onTermination = { [cancelled] in if case .cancelled = $0 { cancelled.signal() } }
        for line in first { continuation.yield(line) }
        streams.withLock { $0.append(continuation) }
        return stream
    }

}

@Suite("Words during the executor's plan: the same turn goes on with the planner")
struct ExecutorHandOverTests {
    private static let words = "OnlySky, scrivi anche a Marco"

    private func start(_ rig: ListeningRig) -> Task<Void, Never> {
        Task { [session = rig.session] in await session.handle(utterance: Sample.modelUtterance) }
    }

    @Test("While the model is still writing: its request is cancelled at once, and the planner has the request, what was done and the words")
    func whileStreaming() async throws {
        let executor = OpenExecutor(["press #1\n"])
        let planner = FakePlanner([.instructions, .capture, .perform(newTab), .instructions], outcome: .done(summary: "Fatto."))
        let actor = FakeActor()
        let rig = try await makeRig([Self.words], planner: planner, executor: executor, actor: actor)
        let turn = start(rig)
        #expect(await eventually { actor.performed.count == 1 })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(1))

        #expect(executor.cancelled.isOpen && executor.callCount == 1)
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance])
        #expect(planner.instructionBatches == [[Self.words], []])
        #expect(planner.alreadyDone == ["clic su «Avanti»"])
        #expect(actor.performed.count == 2)
        // One turn: one record, one reply, the words in it.
        let record = try #require(rig.harness.journal.records.first)
        #expect(rig.harness.journal.records.count == 1 && record.route == Route.executor.name && record.error == nil)
        #expect(record.actions.count == 2)
        let details = try #require(rig.harness.journal.details.first ?? nil)
        #expect(details.ended == "done" && details.instructions.map(\.delivery) == [.planner])
        #expect(rig.session.shared.withLock { !$0.instructions.hasPending })
        #expect(rig.events.failures.isEmpty)
    }

    @Test("During an action: it is never cut; the lines after it are not run")
    func duringAnAction() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let executor = FakeExecutor(lines: ["press #1\n", "press #4\n", "done\n"])
        let planner = FakePlanner([.instructions], outcome: .done(summary: "Fatto."))
        let rig = try await makeRig([Self.words], planner: planner, executor: executor, actor: actor)
        let turn = start(rig)
        #expect(await eventually { actor.entered.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.words] })
        #expect(planner.runs.isEmpty)
        actor.release?.signal()
        #expect(await finishes(turn))
        #expect(actor.performed.count == 1)
        #expect(planner.instructionBatches == [[Self.words]])
        #expect(rig.harness.journal.records.count == 1)
    }

    @Test("One budget: the spend of the plan counts for the planner, and the time since the owner's last words", arguments: ["spend", "time"])
    func oneBudget(limit: String) async throws {
        let meter = CostMeter()
        let executor = OpenExecutor(["press #1\n", "press #4\n"])
        let actor = FakeActor()
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let planner = FakePlanner([
            .call { if limit == "time" { clock.withLock { $0.addTimeInterval(61) } } }, .request, .perform(newTab), .request,
        ], outcome: .done(summary: "Fatto."))
        let rig = try await makeRig(
            [Self.words], planner: planner, executor: executor, actor: actor, clock: clock, meter: meter,
            limits: RunLimits(maxSeconds: 60, maxUSD: 0.5)
        )
        let turn = start(rig)
        #expect(await eventually { actor.performed.count == 2 })
        // The words that come after half a minute start the time again.
        if limit == "time" { clock.withLock { $0.addTimeInterval(30) } }
        if limit == "spend" { meter.record(Usage(model: "claude-opus-5-6", inputTokens: 1_000_000, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0)) }
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(1))
        #expect(actor.performed.count == 2)
        #expect(rig.harness.journal.details.first??.ended == "limit:\(limit)")
        #expect(rig.harness.journal.records.count == 1)
    }

    @Test("An excluded app in front, or secure input on, at the hand-over: nothing is captured", arguments: [true, false])
    func checksKept(secure: Bool) async throws {
        let changed = Locked(false)
        let reader = FakeReader { _ in
            changed.current && !secure ? Sample.snapshot(app: "1Password", bundleID: "com.1password.1password") : Sample.snapshot()
        }
        let executor = OpenExecutor(["press #1\n"])
        let actor = FakeActor()
        let planner = FakePlanner([.instructions, .capture], outcome: .done(summary: "Fatto."))
        let rig = try await makeRig([Self.words], planner: planner, reader: reader, executor: executor, actor: actor, secureInput: SecureInputProbe { changed.current && secure })
        let turn = start(rig)
        #expect(await eventually { actor.performed.count == 1 })
        changed.withLock { $0 = true }
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(1))
        #expect(executor.cancelled.isOpen)
        #expect(rig.harness.capturer.captures == 0)
        #expect(planner.runs.isEmpty)
        #expect(rig.harness.journal.records.first?.error != nil)
    }

    @Test("A stop while the words are waiting ends the turn: no planner")
    func stopWins() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let planner = FakePlanner(outcome: .done(summary: "Fatto."))
        let rig = try await makeRig([Self.words, "Stop"], planner: planner, executor: OpenExecutor(["press #1\n"]), actor: actor)
        let turn = start(rig)
        #expect(await eventually { actor.entered.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [Self.words] })
        await rig.hear(1)
        actor.release?.signal()
        #expect(await finishes(turn))
        #expect(planner.runs.isEmpty)
        #expect(rig.session.shared.withLock { !$0.instructions.hasPending })
    }

    @Test("Without a planner the turn ends there and the words are the next one, as before")
    func noPlanner() async throws {
        let actor = FakeActor()
        let executor = OpenExecutor(["press #1\n"])
        let rig = try await makeRig([Self.words], planner: nil, executor: executor, actor: actor)
        let turn = start(rig)
        #expect(await eventually { actor.performed.count == 1 })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.journal.records.first?.error == nil)
        #expect(rig.harness.journal.details.first??.ended == "instruction")
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.nextTurn])
    }
}

@Suite("A new request under an approval panel waits for the app to come back")
struct RequestUnderAPanelTests {
    private static let own = Sample.snapshot(app: "OnlySky", bundleID: CaptureGuard.ownBundleID, elements: PlannerSample.elements)

    /// A turn stands at an approval panel; from `panelReads` on, the next so many reads still find OnlySky in front.
    private func rigUnderPanel(
        _ texts: [String], reads: Int
    ) async throws -> (rig: ListeningRig, planner: FakePlanner, turn: Task<Void, Never>, ownReads: Locked<Int>) {
        let ownReads = Locked(0)
        let reader = FakeReader { _ in
            ownReads.withLock { left in
                guard left > 0 else { return PlannerSample.snapshot() }
                left -= 1
                return Self.own
            }
        }
        let planner = FakePlanner([.capture, .confirm("Invio la mail")], outcome: .done(summary: "Fatto."))
        let rig = try await makeRig(texts, planner: planner, reader: reader, holdConfirmation: true)
        let turn = Task { [session = rig.session] in await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        ownReads.withLock { $0 = reads }
        return (rig, planner, turn, ownReads)
    }

    @Test("The new request runs on the app that comes back, never «app esclusa»", arguments: [toParis, "OnlySky, lascia stare, apri Spotify"])
    func comesBack(change: String) async throws {
        let (rig, planner, turn, ownReads) = try await rigUnderPanel([change], reads: 2)
        await rig.hear(0)
        #expect(await finishes(turn))
        rig.harness.confirmer.release?.signal() // for the panel of the second run
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.events.failures.isEmpty)
        #expect(ownReads.current == 0)
        #expect(rig.harness.journal.records.map(\.error) == [nil, nil])
        if change == toParis {
            #expect(planner.runs.count == 2)
            // The session still remembers the first task.
            #expect(planner.contexts.last??.contains(Sample.modelUtterance) == true)
        } else {
            #expect(rig.harness.actor.performed == [.open(app: "Spotify")])
        }
    }

    @Test("The same when the sentence's first words had already stopped the task")
    func afterItsStop() async throws {
        let (rig, planner, turn, _) = try await rigUnderPanel(["Lascia stare, cerca i voli per Parigi"], reads: 2)
        rig.listener.sayPartial("Lascia stare", segment: 1)
        #expect(await finishes(turn))
        rig.harness.confirmer.release?.signal()
        await rig.hear(0)
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.events.failures.isEmpty)
        #expect(planner.runs.count == 2)
    }

    @Test("Push-to-talk: the table read as the key went down, with the panel still there, is not used")
    func pushToTalk() async throws {
        let (rig, _, turn, _) = try await rigUnderPanel([], reads: 1)
        await rig.harness.speak()
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.events.failures.isEmpty)
        #expect(rig.harness.actor.performed.count == 1)
    }

    @Test("Not back within the bound of a confirmation: said as such, and nothing is forgotten")
    func neverBack() async throws {
        let (rig, planner, turn, _) = try await rigUnderPanel([toParis], reads: .max)
        let slept = rig.harness.sleeps.current.count
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.events.failures == [Messages.notBackAfterPanel(Sample.appName)])
        #expect(rig.harness.sleeps.current.dropFirst(slept).reduce(0, +) == rig.session.timing.refocusTimeoutMs)
        #expect(planner.runs.count == 1)
        #expect(rig.session.memoryContext(now: rig.harness.clock.current)?.contains(Sample.modelUtterance) == true)
    }

    @Test("With no panel before it, OnlySky in front is an excluded app as always")
    func withoutAPanel() async throws {
        let rig = try await makeRig([], planner: FakePlanner(), reader: FakeReader(Self.own))
        await rig.harness.run(Sample.modelUtterance)
        #expect(rig.events.failures == [Messages.excludedApp])
    }
}
