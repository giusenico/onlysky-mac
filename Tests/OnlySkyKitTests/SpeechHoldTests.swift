// While a sentence that looks addressed to OnlySky is being spoken, the task waits before its
// next action. Time is the session clock: a held sleep stands for the 2.5 s bound.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let said = "OnlySky, no, clicca l'altro"

private struct Scene {
    let rig: ListeningRig
    let planner: FakePlanner
    let judge: FakeJudge
    let bound: HeldSleeps
    let ready: Latch
    let go: Latch
    let turn: Task<Void, Never>

    var actor: FakeActor { rig.harness.actor }

    /// The hold's own wait is on.
    func held() async -> Bool { await eventually { bound.started.isOpen } }
}

/// A task that stands before its click until `go`; the hold's bound lasts until `bound` is released.
private func scene(
    _ texts: [String] = [said], verdict: AddresseeVerdict = .forAssistant, judgeHold: Latch? = nil, steps: [FakePlanner.Step] = [],
    actor: FakeActor = FakeActor(), limits: RunLimits = RunLimits()
) async throws -> Scene {
    let (ready, go) = (Latch(), Latch())
    let planner = FakePlanner(
        [.capture, .call { ready.signal(); await go.wait() }, .perform(PlannerSample.onSalva), .instructions] + steps,
        outcome: .done(summary: "Fatto.")
    )
    let judge = FakeJudge([verdict], hold: judgeHold)
    let bound = HeldSleeps(atLeast: 1_000)
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), limits: limits, heldSleeps: bound
    )
    let session = rig.session
    let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
    #expect(await eventually { ready.isOpen })
    return Scene(rig: rig, planner: planner, judge: judge, bound: bound, ready: ready, go: go, turn: turn)
}

private extension Session {
    var holdsForSpeech: Bool { shared.withLock { $0.speechHold != nil } }
}

@Suite("The task waits while the owner is speaking to it")
struct SpeechHoldTests {
    @Test("Words accepted during the hold come first: the held action is not performed, the planner is told and takes them")
    func accepted() async throws {
        let scene = try await scene()
        scene.rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        scene.go.signal()
        #expect(await scene.held())
        #expect(scene.actor.performed.isEmpty)
        await scene.rig.hear(0)
        #expect(await finishes(scene.turn))

        #expect(scene.actor.performed.isEmpty)
        #expect(scene.planner.results == [.ownerSpoke])
        #expect(scene.planner.instructionBatches == [[said]])
        #expect(await eventually { scene.rig.events.spoken.last == "Fatto." })
        let journal = scene.rig.harness.journal
        #expect(journal.records.first?.error == nil)
        #expect(journal.records.first?.outcomes == ["skipped"])
        #expect(!scene.rig.session.holdsForSpeech)
    }

    @Test("Words that turn out not to be for OnlySky: the action runs as soon as they are dropped, and leave no trace")
    func dropped() async throws {
        let verdict = Latch()
        let scene = try await scene(["no, apri la porta"], verdict: .notForAssistant, judgeHold: verdict)
        scene.rig.listener.sayPartial("no, apri la", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        scene.go.signal()
        #expect(await scene.held())
        // Held while it is judged too.
        scene.rig.listener.hear(0)
        #expect(await eventually { scene.judge.calls.count == 1 })
        #expect(scene.actor.performed.isEmpty)
        verdict.signal()
        #expect(await finishes(scene.turn))
        #expect(scene.actor.performed == [PlannerSample.onSalva])
        #expect(scene.planner.instructionBatches == [[]])
        #expect(scene.rig.harness.journal.details.first??.instructions.isEmpty == true)
    }

    @Test("A sentence dropped by the listener lets the task go on at once")
    func discarded() async throws {
        let scene = try await scene()
        scene.rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        scene.go.signal()
        #expect(await scene.held())
        scene.rig.listener.discardPartial(segment: 1)
        #expect(await finishes(scene.turn))
        #expect(scene.actor.performed == [PlannerSample.onSalva])
    }

    @Test("At most 2.5 s after the last partial")
    func bounded() async throws {
        let scene = try await scene()
        scene.rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        scene.go.signal()
        #expect(await scene.held())
        #expect(scene.rig.harness.sleeps.current.contains(2_500))
        scene.bound.release()
        #expect(await finishes(scene.turn))
        #expect(scene.actor.performed == [PlannerSample.onSalva])
        #expect(!scene.rig.session.holdsForSpeech)
    }

    @Test("The work goes on while the owner speaks, unless the words may correct it", arguments: ["OnlySky, apri le foto", "Cerca un regalo per", "e poi cerca anche i treni"])
    func goesOnWhileSpeaking(partial: String) async throws {
        let scene = try await scene()
        scene.rig.listener.sayPartial(partial, segment: 1)
        #expect(await eventually { scene.rig.session.shared.withLock { $0.openMic.partial?.text } == partial })
        scene.go.signal()
        #expect(await eventually { scene.actor.performed == [PlannerSample.onSalva] })
        #expect(await finishes(scene.turn))
        #expect(!scene.bound.started.isOpen)
    }

    @Test("Speech that does not look addressed holds nothing; nor does a sentence that stops looking so", arguments: [
        ["e allora lui mi ha detto di no"], ["OnlySky, no, clicca", "e allora lui mi ha detto di no"],
    ])
    func notAddressed(partials: [String]) async throws {
        let scene = try await scene()
        for partial in partials { scene.rig.listener.sayPartial(partial, segment: 1) }
        #expect(await eventually { scene.rig.session.shared.withLock { $0.openMic.partial?.text } == partials.last })
        scene.go.signal()
        #expect(await finishes(scene.turn))
        #expect(scene.actor.performed == [PlannerSample.onSalva])
        #expect(!scene.bound.started.isOpen)
    }

    @Test("A stop during the hold ends the turn at once", arguments: ["partial", "escape", "mouse"])
    func stopped(by means: String) async throws {
        let scene = try await scene()
        scene.rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        scene.go.signal()
        #expect(await scene.held())
        switch means {
        case "partial": scene.rig.listener.sayPartial("ferma", segment: 2)
        case "escape": scene.rig.harness.input.send(.doubleEscape)
        default: scene.rig.session.cancel()
        }
        #expect(await finishes(scene.turn))
        #expect(scene.actor.performed.isEmpty)
        #expect(scene.rig.harness.journal.records.first?.error != nil)
    }

    @Test("Never inside an action: the one in progress goes on, the next one waits")
    func insideAction() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let scene = try await scene(steps: [.perform(PlannerSample.onElimina)], actor: actor)
        scene.go.signal()
        #expect(await eventually { actor.entered.isOpen })
        scene.rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        actor.release?.signal()
        #expect(await scene.held())
        #expect(await eventually { scene.rig.events.performed.count == 1 })
        #expect(scene.actor.performed == [PlannerSample.onSalva])
        scene.rig.listener.discardPartial(segment: 1)
        #expect(await finishes(scene.turn))
    }

    @Test("The time held is not the turn's time")
    func turnTime() async throws {
        let scene = try await scene(limits: RunLimits(maxSeconds: 60))
        scene.rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { scene.rig.session.holdsForSpeech })
        scene.go.signal()
        #expect(await scene.held())
        scene.rig.harness.advance(seconds: 100)
        try await Task.sleep(for: .milliseconds(30))
        scene.rig.listener.discardPartial(segment: 1)
        #expect(await finishes(scene.turn))
        #expect(scene.actor.performed == [PlannerSample.onSalva])
        #expect(scene.rig.harness.journal.records.first?.error == nil)
        #expect(scene.rig.harness.journal.details.first??.holds == 1)
        #expect(scene.rig.harness.journal.details.first??.holdMs == 100_000)
    }

    @Test("A confirmation is asked, answered and followed by its action while the owner speaks")
    func confirmation() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onElimina)], outcome: .done(summary: "Fatto."))
        let bound = HeldSleeps(atLeast: 1_000)
        let rig = try await ListeningRig.make(
            [said], mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            holdConfirmation: true, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), heldSleeps: bound
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { session.holdsForSpeech })
        rig.harness.confirmer.release?.signal()
        #expect(await finishes(turn))
        #expect(rig.harness.actor.performed == [PlannerSample.onElimina])
        #expect(!bound.started.isOpen)
    }

    @Test("Executor route: the held action gives way, and the turn goes on with the planner and the words")
    func executorRoute() async throws {
        let actor = FakeActor(holdUntilReleased: true)
        let planner = FakePlanner([.instructions], outcome: .done(summary: "Ok."))
        let bound = HeldSleeps(atLeast: 1_000)
        let rig = try await ListeningRig.make(
            [said], mode: .act, executor: FakeExecutor(lines: ["press #1\n", "press #4\n"]), actor: actor,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), heldSleeps: bound
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { actor.entered.isOpen })
        rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { session.holdsForSpeech })
        actor.release?.signal()
        #expect(await eventually { bound.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(1))
        #expect(actor.performed.count == 1)
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance])
        #expect(planner.instructionBatches == [[said]])
    }
}

@Suite("An approval on both sides, with the real planner")
struct ApprovalSidesTests {
    private static let approval = #"{"summary":"Elimino il file","coordinate":[130,115]}"#
    private static let look = PlannerSSE.calls([PlannerSSE.Call(id: "s1", name: "screenshot", input: "{}")])

    private func rig(_ http: ScriptedHTTP, models: PlannerModels = .init(), holdConfirmation: Bool, bound: HeldSleeps? = nil) async throws -> ListeningRig {
        let meter = CostMeter()
        let planner = ComputerUsePlanner(client: ClaudeClient(keyProvider: { "test-key" }, http: http, usage: meter), models: models)
        return try await ListeningRig.make(
            [said], mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: meter,
            holdConfirmation: holdConfirmation, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), heldSleeps: bound
        )
    }

    @Test("The action the owner had just approved is held by their words: not performed, and the model is told that the approval is void")
    func held() async throws {
        let http = ScriptedHTTP([
            Self.look,
            PlannerSSE.calls([
                PlannerSSE.Call(id: "c1", name: "request_confirmation", input: Self.approval, toolset: nil), PlannerSSE.click("k1", x: 130, y: 115),
            ]),
            PlannerSSE.done("Ok."),
        ])
        let bound = HeldSleeps(atLeast: 1_000)
        let rig = try await rig(http, holdConfirmation: true, bound: bound)
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        rig.listener.sayPartial("OnlySky, no, clicca", segment: 1)
        #expect(await eventually { session.shared.withLock { $0.speechHold != nil } })
        rig.harness.confirmer.release?.signal()
        #expect(await eventually { bound.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))

        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.confirmer.asked.count == 1)
        let last = try #require(http.sentBodies.last)
        #expect(http.sent.count == 3)
        #expect(last.contains("la conferma non vale più"))
        #expect(!last.contains("procedi con l'azione descritta"))
        #expect(last.contains("The user spoke again while you were working"))
        #expect(!last.contains("Azione non riuscita"))
        #expect(rig.harness.journal.records.first?.error == nil)
    }

    @Test("Words accepted after the approval and not taken yet: Kit does not perform the approved action")
    func wordsWaiting() async throws {
        let (approved, go) = (Latch(), Latch())
        let planner = FakePlanner([
            .capture, .confirmAt("Elimino il file", CGPoint(x: 130, y: 115)), .call { approved.signal(); await go.wait() },
            .perform(PlannerSample.onElimina), .instructions,
        ], outcome: .done(summary: "Ok."))
        let rig = try await ListeningRig.make(
            [said], mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let session = rig.session
        let turn = Task { await session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { approved.isOpen })
        await rig.hear(0)
        go.signal()
        #expect(await finishes(turn))
        #expect(planner.confirmations == [.approved])
        #expect(planner.results == [.ownerSpoke])
        #expect(planner.instructionBatches == [[said]])
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("After the escalation the old approval covers nothing: the owner is asked again")
    func escalation() async throws {
        let http = ScriptedHTTP([
            Self.look, PlannerSSE.calls([PlannerSSE.Call(id: "c1", name: "request_confirmation", input: Self.approval, toolset: nil)]),
            Self.look, PlannerSSE.calls([PlannerSSE.click("k1", x: 130, y: 115)]), PlannerSSE.done("Ok."),
        ])
        let rig = try await rig(http, models: PlannerModels(escalateAfterSteps: 1), holdConfirmation: false)
        await rig.harness.run(Sample.modelUtterance)
        #expect(rig.harness.actor.performed == [PlannerSample.onElimina])
        #expect(rig.harness.confirmer.asked.count == 2)
    }
}
