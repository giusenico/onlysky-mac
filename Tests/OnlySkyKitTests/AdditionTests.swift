// Words that only add something to the running task («E aprimi il calendario.») do not throw away the action that was held
// while they were said: it is done, with all its checks, and the words are taken right after. Everything else is as before.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let addition = "E aprimi il calendario."
private let correction = "OnlySky, no, clicca l'altro"
private let relaxed = SafetyGate(policy: SafetyPolicy(profile: .relaxed))

private func handler(_ planner: any VisionPlanning) -> PlannerEscalation {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

/// A session where words are accepted while an action is held for them. The hold starts with table read `holdAt` (counted from 0), as
/// if a partial had just come; its 2.5 s are when `words` are accepted.
private final class HeldTask: @unchecked Sendable {
    let harness: Harness
    let front = Locked(Sample.bundleID)

    init(
        _ words: [String], holdAt: Int = 1, planner: (any VisionPlanning)? = nil, executor: (any ActionLineStreaming)? = nil, elements: [UIElement] = PlannerSample.elements,
        confirm: Bool = false, gate: SafetyGate? = nil, frontAfterWords: String? = nil, outcome: @escaping @Sendable (Action) -> ActionOutcome = { _ in .ok }
    ) {
        let kept = Locked<Session?>(nil)
        let (said, front) = (Locked(false), front)
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        harness = Harness(
            mode: .act,
            reader: FakeReader { index in
                if index == holdAt, let session = kept.current {
                    session.shared.withLock { session.noteSpeechHold(segment: 1, addressed: true, now: clock.current, in: &$0) }
                }
                return PlannerSample.snapshot(app: front.current, bundleID: front.current, elements: elements)
            },
            actor: FakeActor(resolving: { action, _ in outcome(action) }), executor: executor, confirm: confirm, gate: gate,
            escalation: planner.map(handler), clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: false,
            onSleep: { milliseconds in
                guard milliseconds == 2_500, said.withLock({ said in defer { said = true }; return !said }) else { return }
                for text in words { #expect(kept.current?.queueInstruction(text) == true) }
                if let frontAfterWords { front.withLock { $0 = frontAfterWords } }
            }
        )
        kept.withLock { $0 = harness.session }
    }

    var performed: [Action] { harness.actor.performed }
    var records: [TurnRecord] { harness.journal.records }
}

@Suite("Words that only add something leave the held action right")
struct AdditionTests {
    @Test("Heard for real: the action goes on while they are said, and the planner takes them as soon as they are accepted")
    func heard() async throws {
        let (ready, go, heard) = (Latch(), Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .call { ready.signal(); await go.wait() }, .perform(PlannerSample.onSalva), .call { await heard.wait() }, .instructions], outcome: .done(summary: "Fatto.")
        )
        let bound = HeldSleeps(atLeast: 1_000)
        let rig = try await ListeningRig.make(
            [addition], judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: handler(planner),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), heldSleeps: bound
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { ready.isOpen })
        rig.listener.sayPartial("E aprimi il", segment: 1)
        #expect(await eventually { session.shared.withLock { $0.openMic.partial?.text } == "E aprimi il" })
        go.signal()
        #expect(await eventually { rig.harness.actor.performed == [PlannerSample.onSalva] })
        #expect(!bound.started.isOpen)
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [addition] })
        heard.signal()
        #expect(await finishes(turn))

        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(planner.results == [.performed(.ok)])
        #expect(planner.instructionBatches == [[addition]])
        let details = try #require(rig.harness.journal.details.first ?? nil)
        #expect(rig.harness.journal.records.first?.outcomes == ["ok"])
        #expect(details.outcomeReasons == [""])
        #expect((details.holds ?? 0) == 0)
        #expect(details.instructions.map(\.delivery) == [.planner])
    }

    @Test("Every one of them must be an addition", arguments: [
        ([addition], true), ([addition, "Poi chiudi Safari"], true), ([correction], false), ([addition, correction], false), ([correction, addition], false),
        (["Anche in inglese"], false), (["E non salvare"], false),
    ])
    func everyOne(words: [String], isDone: Bool) async {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .instructions], outcome: .done(summary: "Fatto."))
        let task = HeldTask(words, planner: planner)
        await task.harness.run(Sample.modelUtterance)
        #expect(task.performed == (isDone ? [PlannerSample.onSalva] : []))
        #expect(planner.results == [isDone ? .performed(.ok) : .ownerSpoke])
        #expect(planner.instructionBatches == [words])
    }

    @Test("The real planner: the call is done, and the words go back with its result")
    func realPlanner() async throws {
        let http = ScriptedHTTP([
            PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")]), PlannerSSE.calls([PlannerSSE.click("k1", x: 230, y: 215)]), PlannerSSE.done("Ok."),
        ])
        let task = HeldTask([addition], planner: ComputerUsePlanner(client: ClaudeClient(keyProvider: { "test-key" }, http: http, usage: CostMeter())))
        await task.harness.run(Sample.modelUtterance)
        #expect(task.performed == [PlannerSample.onSalva])
        #expect(http.sent.count == 3)
        let last = try #require(http.sentBodies.last)
        #expect(last.contains("The user spoke again while you were working"))
        #expect(last.contains("E aprimi il calendario."))
        #expect(!last.contains("not executed"))
        #expect(task.records.map(\.outcomes) == [["ok"]])
    }

    @Test("The action's own checks still come after the hold: a changed app, an excluded one, a confirmation refused")
    func checksStay() async {
        let steps: [FakePlanner.Step] = [.capture, .perform(PlannerSample.onSalva), .instructions]
        let changed = FakePlanner(steps, outcome: .done(summary: "Fatto."))
        let away = HeldTask([addition], planner: changed, frontAfterWords: "com.apple.mail")
        await away.harness.run(Sample.modelUtterance)
        #expect(away.performed.isEmpty)
        #expect(changed.results == [.performed(.staleTarget)])
        #expect(changed.instructionBatches == [[addition]])

        let vault = HeldTask([addition], planner: FakePlanner(steps), frontAfterWords: "com.1password.1password")
        await vault.harness.run(Sample.modelUtterance)
        #expect(vault.performed.isEmpty)
        #expect(vault.harness.events.failures == [Messages.excludedApp])

        let refused = FakePlanner([.capture, .perform(PlannerSample.onElimina), .instructions], outcome: .done(summary: "Fatto."))
        let asks = HeldTask([addition], planner: refused, confirm: false)
        await asks.harness.run(Sample.modelUtterance)
        #expect(asks.harness.confirmer.asked.count == 1)
        #expect(asks.performed.isEmpty)
        #expect(refused.instructionBatches == [[addition]])
    }

    @Test("After an approval any later words void it, an addition too: held or not", arguments: [true, false])
    func approvalIsVoid(held: Bool) async throws {
        let kept = Locked<Session?>(nil)
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let planner = FakePlanner([
            .capture, .confirmAt("Elimino il file", CGPoint(x: 130, y: 115)),
            .call {
                guard let session = kept.current else { return }
                if held { session.shared.withLock { session.noteSpeechHold(segment: 1, addressed: true, now: clock.current, in: &$0) } }
                _ = session.queueInstruction(addition)
            },
            .perform(PlannerSample.onElimina), .instructions,
        ], outcome: .done(summary: "Ok."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true, escalation: handler(planner), clock: clock,
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        kept.withLock { $0 = harness.session }
        await harness.run(Sample.modelUtterance)
        #expect(planner.confirmations == [.approved])
        #expect(planner.results == [.ownerSpoke])
        #expect(planner.instructionBatches == [[addition]])
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Said while the turn waits for the owner's hands: read before the action, as before")
    func hands() async throws {
        let (said, release) = (Locked(false), Latch())
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let screen = FakeScreen(clock: clock, hold: release)
        let kept = Locked<Session?>(nil)
        let planner = FakePlanner([.capture, .perform(.wait(ms: 5_000)), .perform(.open(app: "Firefox")), .instructions], outcome: .done(summary: "Fatto."))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), gate: relaxed, escalation: handler(planner), clock: clock,
            capturer: FakeCapturer(frame: PlannerSample.frame), screen: screen,
            onSleep: { _ in
                guard said.withLock({ said in defer { said = true }; return !said }) else { return }
                _ = kept.current?.queueInstruction(addition)
            }
        )
        kept.withLock { $0 = harness.session }
        let session = harness.session
        try session.start()
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { screen.waiting.isOpen })
        harness.input.send(.userActivity)
        #expect(await eventually { session.shared.withLock { ($0.ownerHands?.inputs ?? 0) > 0 } })
        release.signal()
        #expect(await finishes(turn))
        #expect(harness.actor.performed.isEmpty)
        #expect(planner.instructionBatches == [[addition]])
    }

    // MARK: - The routes with no planner of their own: the words are never lost

    @Test("Executor: the held line is done, the rest of its plan is not, and the same turn goes on with the planner and the words")
    func executor() async {
        let planner = FakePlanner([.instructions], outcome: .done(summary: "Ok."))
        let task = HeldTask([addition], holdAt: 0, planner: planner, executor: FakeExecutor(lines: ["press #1\n", "press #4\n"]), elements: Sample.elements)
        await task.harness.run(Sample.modelUtterance)
        #expect(task.performed == [.press(1)])
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance])
        #expect(planner.instructionBatches == [[addition]])
        #expect(task.records.count == 1)
    }

    @Test("Executor with no planner: the held line is done and the words are the next turn")
    func executorAlone() async {
        let task = HeldTask([addition], holdAt: 0, executor: FakeExecutor(lines: ["press #1\n", "press #4\n"]), elements: Sample.elements)
        await task.harness.run(Sample.modelUtterance)
        #expect(await task.harness.events.waitForTurns(2))
        #expect(task.performed.first == .press(1))
        #expect(!task.performed.contains(.press(4)))
        #expect(task.records.map(\.utterance) == [Sample.modelUtterance, addition])
        #expect(task.harness.journal.details.first??.instructions.map(\.delivery) == [.nextTurn])
    }

    @Test("An instant command: done, and the words are the next turn; a correction still stops it", arguments: [(addition, true), (correction, false)])
    func instant(words: String, isDone: Bool) async {
        let task = HeldTask([words], holdAt: 0, planner: FakePlanner([], outcome: .done(summary: "Ok.")))
        await task.harness.run("scorri giù")
        #expect(await task.harness.events.waitForTurns(2))
        #expect(task.performed.contains { if case .scroll = $0 { true } else { false } } == isDone)
        #expect(task.records.map(\.utterance) == ["scorri giù", words])
    }

    @Test("The action fails after the words were accepted: they are named, not dropped in silence")
    func failed() async {
        let task = HeldTask([addition], holdAt: 0, planner: FakePlanner([]), outcome: { _ in .failed("rotto") })
        await task.harness.run("scorri giù")
        #expect(task.performed.count == 1)
        #expect(task.records.count == 1)
        #expect(task.harness.events.spoken.last?.contains("aprimi il calendario") == true)
    }

    @Test("A web search goes on to its Return, and the words are the next turn; a correction still leaves it where it is", arguments: [(addition, true), (correction, false)])
    func webSearch(words: String, isDone: Bool) async {
        let kept = Locked<Session?>(nil)
        let (said, tab) = (Locked(false), Locked(false))
        let front = Locked("Mail")
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let newTab = Action.key(KeyChord(modifiers: [.cmd], key: "t"))
        let harness = Harness(
            mode: .act,
            reader: FakeReader { _ in
                let elements = tab.current ? AppsOnScreen.inAddressField : PlannerSample.elements
                return PlannerSample.snapshot(app: front.current, bundleID: "test.\(front.current.lowercased())", elements: elements)
            },
            actor: FakeActor(resolving: { action, _ in
                if case .open(let app) = action { front.withLock { $0 = app } }
                if action == newTab, let session = kept.current {
                    tab.withLock { $0 = true }
                    session.shared.withLock { session.noteSpeechHold(segment: 1, addressed: true, now: clock.current, in: &$0) }
                }
                return .ok
            }),
            gate: relaxed, escalation: handler(FakePlanner([], outcome: .done(summary: "Ecco."))), clock: clock,
            capturer: FakeCapturer(frame: PlannerSample.frame), spokenReplies: false,
            onSleep: { _ in
                guard tab.current, said.withLock({ said in defer { said = true }; return !said }) else { return }
                _ = kept.current?.queueInstruction(words)
            }
        )
        kept.withLock { $0 = harness.session }
        await harness.run("cerca su Google voli per Roma", advancingAfter: 0)
        #expect(await harness.events.waitForTurns(2))
        let typed: [Action] = [.type(element: nil, text: "voli per Roma"), .key(KeyChord(modifiers: [], key: "return"))]
        #expect(Array(harness.actor.performed.prefix(4)) == [.open(app: "Firefox"), newTab] + (isDone ? typed : []))
        #expect(harness.journal.records.map(\.utterance) == ["cerca su Google voli per Roma", words])
    }
}
