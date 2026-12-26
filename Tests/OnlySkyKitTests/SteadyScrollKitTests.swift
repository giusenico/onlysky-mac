// «Continua a scorrere»: a turn that goes on by itself until something ends it, and listens meanwhile.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let first = Action.scroll(.down, amount: 1)

@Suite("A scroll that goes on by itself")
struct SteadyScrollKitTests {
    /// Each stretch takes its time on the session's clock; from the `holdFrom`th on they wait for `go`.
    private func actor(_ clock: Locked<Date>, holdFrom: Int = .max, held: Latch = Latch(), go: Latch = Latch(), outcome: @escaping @Sendable (Int) -> ActionOutcome = { _ in .ok }) -> FakeActor {
        let actor = FakeActor()
        actor.steady.withLock { $0 = { index, ms in
            if index >= holdFrom {
                held.signal()
                await go.wait()
            }
            clock.withLock { $0 = $0.addingTimeInterval(Double(ms) / 1_000) }
            return outcome(index)
        } }
        return actor
    }

    private func rig(_ texts: [String], actor: FakeActor, clock: Locked<Date>, screen: FakeScreen? = nil, verdict: AddresseeVerdict = .notForAssistant) async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let judge = FakeJudge([verdict])
        let rig = try await ListeningRig.make(texts, judge: judge, mode: .act, actor: actor, clock: clock, spokenReplies: false, screen: screen)
        return (rig, judge)
    }

    @Test("Two minutes at most, then it ends as if nothing had happened; so many stretches at most, if the clock stands still", arguments: [true, false])
    func limit(_ clockMoves: Bool) async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let actor = actor(clockMoves ? clock : Locked(clock.current))
        let (rig, _) = try await rig([], actor: actor, clock: clock)
        await rig.session.handle(utterance: "continua a scorrere")
        #expect(actor.performed == [first])
        let stretches = actor.steadyCalls.current
        #expect((200...300).contains(stretches.count) && stretches.allSatisfy { $0.direction == .down && $0.pointsPerSecond == stretches[0].pointsPerSecond })
        #expect(rig.events.failures.isEmpty && !rig.session.isScrollingSteadily)
    }

    @Test("While it goes on it listens: slower, faster and up are for it, with no judge and not for the pointer")
    func changes() async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), (held, go) = (Latch(), Latch())
        let actor = actor(clock, holdFrom: 2, held: held, go: go)
        defer { go.signal() }
        let (rig, judge) = try await rig(["Scroll until I say stop.", "Più piano.", "Vai più piano.", "Torna su."], actor: actor, clock: clock)
        rig.listener.hear(0)
        try #require(await eventually { held.isOpen })
        let usual = try #require(actor.steadyCalls.current.first).pointsPerSecond
        for index in 1...3 { await rig.hear(index) }
        go.signal()
        #expect(await eventually { actor.steadyCalls.current.last.map { $0.direction == .up && $0.pointsPerSecond < usual } == true })
        #expect(judge.calls.isEmpty && !rig.events.all.contains { if case .pace = $0 { true } else { false } })
        #expect(rig.events.queued.isEmpty && rig.events.records.isEmpty || rig.events.records.count == 1)
    }

    @Test("«Basta», typed or said, stops it at once", arguments: [true, false])
    func stops(_ typed: Bool) async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), (held, go) = (Latch(), Latch())
        let actor = actor(clock, holdFrom: 1, held: held, go: go)
        defer { go.signal() }
        let (rig, _) = try await rig(["Scorri lentamente.", "Basta."], actor: actor, clock: clock)
        rig.listener.hear(0)
        try #require(await eventually { held.isOpen })
        if typed { Task { [session = rig.session] in await session.handle(utterance: "fermati") } } else { rig.listener.hear(1) }
        #expect(await rig.events.waitForTurns(2))
        #expect(actor.steadyCalls.current.count == 2 && !rig.session.isScrollingSteadily)
    }

    @Test("«Continua» after it was stopped: on, in the same way and at the same pace, without a judge", arguments: [("Fermati.", "Continua."), ("Stop.", "Continue."), ("Aspetta.", "Continua.")])
    func goesOn(_ stop: String, _ word: String) async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), (held, go) = (Latch(), Latch())
        let actor = actor(clock, holdFrom: 1, held: held, go: go) { $0 >= 5 ? .staleTarget : .ok }
        defer { go.signal() }
        let (rig, judge) = try await rig(["Scorri su lentamente.", stop, word], actor: actor, clock: clock)
        rig.listener.hear(0)
        try #require(await eventually { held.isOpen })
        #expect(rig.session.changesSteadyScroll("più piano"))
        let turn = try #require(rig.session.shared.withLock { $0.turn })
        rig.listener.hear(1)
        try #require(await eventually { turn.isCancelled })
        go.signal()
        try #require(await eventually { !rig.session.isScrollingSteadily && rig.session.state == .idle })
        let before = actor.steadyCalls.current.count
        await rig.hear(2)
        #expect(await eventually { actor.steadyCalls.current.count > before && !rig.session.isScrollingSteadily && rig.session.state == .idle })
        let after = actor.steadyCalls.current[before...]
        #expect(after.allSatisfy { $0.direction == .up && $0.pointsPerSecond < actor.steadyCalls.current[0].pointsPerSecond })
        #expect(judge.calls.isEmpty && rig.events.failures.isEmpty)
    }

    @Test("Not when something else came in between, nor after twenty seconds, nor after a double Esc", arguments: ["alza il volume", nil, "esc"])
    func goesOnNoMore(_ between: String?) async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), (held, go) = (Latch(), Latch())
        let actor = actor(clock, holdFrom: 1, held: held, go: go)
        defer { go.signal() }
        let (rig, _) = try await rig([], actor: actor, clock: clock)
        let session = rig.session
        let scroll = Task { await session.handle(utterance: "continua a scorrere") }
        try #require(await eventually { held.isOpen })
        let turn = try #require(session.shared.withLock { $0.turn })
        let stop = Task { if between == "esc" { session.receive(.doubleEscape) } else { await session.handle(utterance: "basta") } }
        try #require(await eventually { turn.isCancelled })
        go.signal()
        #expect(await finishes(scroll))
        #expect(await finishes(stop))
        if let between, between != "esc" { await session.handle(utterance: between) } else if between == nil { clock.withLock { $0 = $0.addingTimeInterval(21) } }
        let before = actor.steadyCalls.current.count
        #expect(session.repeats("continua", now: clock.current) == nil)
        await session.handle(utterance: "continua")
        #expect(actor.steadyCalls.current.count == before)
    }

    /// What the order does said by itself.
    private func alone(_ order: String) async -> [Action] {
        let harness = Harness(mode: .act)
        await harness.run(order)
        return harness.actor.performed
    }

    @Test("«Basta, torna su»: it stops, and the order is done; said, with its first word heard before or not, and typed", arguments: [
        ("Basta, torna su.", "torna su"), ("Fermati e torna su.", "torna su"), ("Basta. Torna su.", "torna su"), ("Ferma, vai su.", "vai su"), ("Ok basta, torna all'inizio.", "torna all'inizio"),
        ("Stop, go back up.", "go back up"), ("Stop. Scroll up.", "scroll up"), ("Basta, apri Safari.", "apri Safari"),
    ], ["partial", "final", "typed"])
    func stopsAndDoes(_ sentence: (whole: String, order: String), _ way: String) async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), (held, go) = (Latch(), Latch())
        let actor = actor(clock, holdFrom: 1, held: held, go: go)
        defer { go.signal() }
        let (rig, _) = try await rig([sentence.whole], actor: actor, clock: clock, verdict: .forAssistant)
        let session = rig.session
        let scroll = Task { await session.handle(utterance: "continua a scorrere") }
        try #require(await eventually { held.isOpen })
        let expected = await alone(sentence.order)
        try #require(!expected.isEmpty)
        let turn = try #require(session.shared.withLock { $0.turn })
        switch way {
        case "typed": Task { await session.handle(utterance: sentence.whole) }
        case "partial":
            let word = sentence.whole.split(whereSeparator: { ",.".contains($0) })[0].components(separatedBy: " e ")[0]
            #expect(await rig.sayPartial(word, segment: 0))
            try #require(await eventually { turn.isCancelled })
            go.signal()
            #expect(await finishes(scroll))
            rig.listener.hear(0)
        default: rig.listener.hear(0)
        }
        try #require(await eventually { turn.isCancelled })
        go.signal()
        #expect(await eventually { actor.performed == [first] + expected }, "\(actor.performed)")
        #expect(!session.isScrollingSteadily && rig.events.failures.isEmpty)
    }

    @Test("The same said to a running task: it is dropped, and the order is done", arguments: [("Basta, torna su.", "torna su"), ("Stop, go back up.", "go back up")])
    func dropsATask(_ sentence: (whole: String, order: String)) async throws {
        let (entered, release) = (Latch(), Latch())
        defer { release.signal() }
        let planner = FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Fatto."))
        let rig = try await ListeningRig.make(
            [sentence.whole], judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let task = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        try #require(await eventually { entered.isOpen })
        let turn = try #require(rig.session.shared.withLock { $0.turn })
        rig.listener.hear(0)
        #expect(await eventually { turn.isCancelled })
        release.signal()
        #expect(await finishes(task))
        let expected = await alone(sentence.order)
        #expect(await eventually { rig.harness.actor.performed == expected }, "\(rig.harness.actor.performed)")
    }

    @Test("Anything else asked ends it and is done")
    func another() async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), (held, go) = (Latch(), Latch())
        let actor = actor(clock, holdFrom: 1, held: held, go: go)
        defer { go.signal() }
        let (rig, _) = try await rig(["Scorri finché non ti fermo.", "Apri Safari."], actor: actor, clock: clock, verdict: .forAssistant)
        rig.listener.hear(0)
        try #require(await eventually { held.isOpen })
        await rig.hear(1)
        go.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(actor.performed == [first, .open(app: "Safari")])
        #expect(actor.steadyCalls.current.count == 2)
    }

    @Test("Another app in front, or the end of the page: over, without a word")
    func ends() async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let away = actor(clock) { $0 == 3 ? .staleTarget : .ok }
        let (rig, _) = try await rig(["Scorri finché non ti fermo."], actor: away, clock: clock)
        #expect(await rig.hearTurn(0))
        #expect(away.steadyCalls.current.count == 4 && rig.events.failures.isEmpty && rig.events.spoken.isEmpty)

        let bottom = actor(clock)
        let (page, _) = try await self.rig(["Scorri finché non ti fermo."], actor: bottom, clock: clock, screen: FakeScreen(clock: clock, takesMs: 0, change: .unchanged))
        #expect(await page.hearTurn(0))
        #expect(bottom.steadyCalls.current.count == 20 && page.events.failures.isEmpty)
    }

    @Test("A password field takes the keyboard: it stops and says so")
    func secure() async throws {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let actor = actor(clock) { $0 == 2 ? .failed(SecureInputProbe.refusalMessage) : .ok }
        let (rig, _) = try await rig(["Scorri finché non ti fermo."], actor: actor, clock: clock)
        #expect(await rig.hearTurn(0))
        #expect(actor.steadyCalls.current.count == 3 && rig.events.spoken == [Messages.secureInputOn])
    }

    @Test("A dry run shows one step")
    func dryRun() async {
        let harness = Harness(mode: .dryRun)
        await harness.run("continua a scorrere")
        #expect(harness.events.willPerform == [first] && harness.actor.steadyCalls.current.isEmpty)
    }
}
