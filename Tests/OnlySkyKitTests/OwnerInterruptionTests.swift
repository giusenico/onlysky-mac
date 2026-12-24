// The owner's words reach a running planner at once — they end a wait, take the place of a
// model request in flight, void an approval nothing used — and `tell_user` writes beside the running turn.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let addressed = "OnlySky, cerca anche i voli di ritorno"

/// An act-mode session listening to `texts`, whose planner is `planner`.
private func rig(
    _ texts: [String] = [addressed], planner: any VisionPlanning, heldSleeps: HeldSleeps? = nil, confirm: Bool = false,
    holdConfirmation: Bool = false, meter: CostMeter = CostMeter()
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: meter,
        holdConfirmation: holdConfirmation, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame),
        heldSleeps: heldSleeps
    )
}

private func start(_ rig: ListeningRig) -> Task<Void, Never> {
    let session = rig.session
    return Task { await session.handle(utterance: Sample.modelUtterance) }
}

private extension Session {
    var waitingForWords: Int { shared.withLock { $0.instructionWaiters.count } }
}

@Suite("The owner's words interrupt a wait or a model request")
struct OwnerInterruptionTests {
    @Test("Real planner: a wait of 5 s ends as soon as words are accepted; the next request carries them; the turn goes on")
    func realPlannerWait() async throws {
        let held = HeldSleeps(atLeast: 5_000)
        let http = ScriptedHTTP([
            PlannerSSE.calls([PlannerSSE.wait("w1", seconds: 5)]),
            PlannerSSE.done("Ho cercato anche il ritorno."),
        ])
        let meter = CostMeter()
        let rig = try await rig(planner: scriptedPlanner(http, meter: meter), heldSleeps: held, meter: meter)
        let turn = start(rig)
        #expect(await eventually { held.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        held.release()

        #expect(held.cancelled == 1)
        #expect(http.sent.count == 2)
        #expect(http.sentBodies.last?.contains("voli di ritorno") == true)
        #expect(await eventually { rig.events.spoken.last == "Ho cercato anche il ritorno." })
        let record = rig.harness.journal.records.first
        #expect(record?.error == nil)
        #expect(record?.outcomes == ["ok"])
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.planner])
        #expect(rig.harness.journal.details.first??.waitsCut == 1)
        #expect(rig.harness.journal.details.first??.firstWordsMs != nil)
        #expect(rig.session.waitingForWords == 0)
    }

    @Test("Real planner: a request in flight is dropped and sent again with the words")
    func realPlannerRequest() async throws {
        let hold = Latch()
        let http = ScriptedHTTP([PlannerSSE.done("Vecchia."), PlannerSSE.done("Nuova.")], holds: [0: hold])
        let meter = CostMeter()
        let rig = try await rig(planner: scriptedPlanner(http, meter: meter), meter: meter)
        let turn = start(rig)
        #expect(await eventually { http.sent.count == 1 })
        await rig.hear(0)
        #expect(await finishes(turn))
        hold.signal()

        #expect(http.sent.count == 2)
        #expect(http.sentBodies.last?.contains("voli di ritorno") == true)
        #expect(await eventually { rig.events.spoken.last == "Nuova." })
        #expect(rig.harness.journal.records.first?.error == nil)
        #expect(rig.session.waitingForWords == 0)
    }

    @Test("The words are taken while the wait is still in progress; the cut wait is performed ok and the next action runs")
    func takenDuringWait() async throws {
        let held = HeldSleeps(atLeast: 4_000)
        let planner = FakePlanner([.capture, .racedWait(4_000), .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let rig = try await rig(planner: planner, heldSleeps: held)
        let turn = start(rig)
        #expect(await eventually { held.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        held.release()

        #expect(planner.instructionBatches == [[addressed]])
        #expect(planner.results == [.performed(.ok), .performed(.ok)])
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(await eventually { rig.events.spoken.last == "Fatto." })
        #expect(rig.harness.journal.records.first?.error == nil)
    }

    @Test("A stop during a wait still ends the turn", arguments: ["ferma", "annulla"])
    func stopDuringWait(word: String) async throws {
        let held = HeldSleeps(atLeast: 4_000)
        let planner = FakePlanner([.capture, .racedWait(4_000), .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let rig = try await rig([word], planner: planner, heldSleeps: held)
        let turn = start(rig)
        #expect(await eventually { held.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        held.release()

        #expect(rig.harness.actor.performed.isEmpty)
        #expect(!rig.events.spoken.contains("Fatto."))
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(rig.session.waitingForWords == 0)
    }

    @Test("Executor route: Kit's own wait ends too when words are accepted")
    func executorWait() async throws {
        let held = HeldSleeps(atLeast: 5_000)
        let executor = FakeExecutor(lines: ["wait 5000"])
        let rig = try await ListeningRig.make(
            [addressed], mode: .act, executor: executor,
            escalation: testEscalation(FakePlanner([], outcome: .done(summary: "Ok.")), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), heldSleeps: held
        )
        let turn = start(rig)
        #expect(await eventually { held.started.isOpen })
        await rig.hear(0)
        #expect(await finishes(turn))
        held.release()
        #expect(held.cancelled == 1)
        // What was said becomes the next turn.
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, addressed])
        #expect(rig.session.waitingForWords == 0)
    }
}

@Suite("An approval nothing used, and new words")
struct ApprovalVoidedByWordsTests {
    private static let elimina = CGPoint(x: 130, y: 115)

    @Test("Words delivered after the approval: the click asks again, with its own panel")
    func voided() async throws {
        let approved = Latch()
        let go = Latch()
        let planner = FakePlanner([
            .capture, .confirmAt("Elimino il file", Self.elimina), .call { approved.signal(); await go.wait() },
            .instructions, .perform(PlannerSample.onElimina),
        ])
        let rig = try await rig(planner: planner, confirm: true)
        let turn = start(rig)
        #expect(await eventually { approved.isOpen })
        await rig.hear(0)
        go.signal()
        #expect(await finishes(turn))

        #expect(planner.instructionBatches == [[addressed]])
        #expect(rig.harness.confirmer.asked.count == 2)
    }

    @Test("No words: a wait in between does not use the approval up; the click is not asked twice")
    func keptAcrossWait() async throws {
        let planner = FakePlanner([
            .capture, .confirmAt("Elimino il file", Self.elimina), .instructions, .perform(.wait(ms: 500)), .perform(PlannerSample.onElimina),
        ])
        let rig = try await rig(planner: planner, confirm: true)
        #expect(await finishes(start(rig)))
        #expect(planner.instructionBatches == [[]])
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.harness.actor.performed == [PlannerSample.onElimina])
    }

    @Test("While the panel is up nothing is taken and nobody is woken; once it is answered the words are")
    func panelUp() async throws {
        let woken = Latch()
        let kept = Locked<(any PlannerHost)?>(nil)
        let planner = FakePlanner([.capture, .confirmAt("Elimino il file", Self.elimina), .instructions])
        let rig = try await rig(planner: planner, confirm: false, holdConfirmation: true)
        let turn = start(rig)
        #expect(await eventually { rig.harness.confirmer.entered.isOpen })
        kept.withLock { $0 = planner.host }
        let host = try #require(kept.current)
        let watch = Task { await host.waitForInstruction(); woken.signal() }
        await rig.hear(0)
        #expect(await eventually { rig.events.queued == [addressed] })
        #expect(await host.pendingInstructions() == [])
        #expect(!woken.isOpen)
        #expect(rig.harness.confirmer.asked.count == 1)
        rig.harness.confirmer.release?.signal()
        #expect(await finishes(watch))
        #expect(await finishes(turn))
        // Never approved by the words.
        #expect(planner.confirmations == [.denied])
        #expect(planner.instructionBatches == [[addressed]])
    }
}

@Suite("Waiting for words")
struct WaitForInstructionTests {
    @Test("Returns at once when words already wait, on acceptance, and on cancellation; leaves nothing behind")
    func wakes() async throws {
        let started = Latch()
        let go = Latch()
        let planner = FakePlanner([.capture, .call { started.signal(); await go.wait() }])
        let rig = try await rig(planner: planner)
        let turn = start(rig)
        #expect(await eventually { started.isOpen })
        let host = try #require(planner.host)

        let cancelled = Task { await host.waitForInstruction() }
        #expect(await eventually { rig.session.waitingForWords == 1 })
        cancelled.cancel()
        #expect(await finishes(cancelled))
        #expect(rig.session.waitingForWords == 0)

        let first = Task { await host.waitForInstruction() }
        #expect(await eventually { rig.session.waitingForWords == 1 })
        await rig.hear(0)
        #expect(await finishes(first))
        #expect(await finishes(Task { await host.waitForInstruction() }))
        #expect(await host.pendingInstructions() == [addressed])
        #expect(rig.session.waitingForWords == 0)

        go.signal()
        #expect(await finishes(turn))
    }

    @Test("Words only wake the turn they are for: after the run the host takes nothing")
    func inertAfterRun() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Fatto."))
        let rig = try await rig(planner: planner)
        #expect(await finishes(start(rig)))
        let host = try #require(planner.host)
        #expect(await host.pendingInstructions() == [])
    }
}

@Suite("tell_user, and the live text of a dropped response")
struct TellTests {
    @Test("tell: shown at once as a reply beside the task, never as the turn's reply; the turn goes on")
    func tell() async throws {
        let planner = FakePlanner(
            [.capture, .reply(["Sto cercando"]), .tell("Sono le dieci. sk-ant-api03-abcdefghijklmnopqrstuvwxyz"), .perform(PlannerSample.onSalva)],
            outcome: .done(summary: "Fatto.")
        )
        let rig = try await rig(planner: planner)
        #expect(await finishes(start(rig)))
        #expect(await rig.events.waitForTurns(1))
        let told = rig.events.all.compactMap { event -> String? in
            if case .aside(let text, done: true) = event { return text }
            return nil
        }
        #expect(told.count == 1)
        #expect(told.first?.hasPrefix("Sono le dieci.") == true)
        #expect(told.first?.contains("sk-ant") == false)
        #expect(!rig.events.spoken.contains { $0.contains("Sono le dieci") })
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
        #expect(rig.harness.journal.details.first??.reply == "Fatto.")
        // The live line of the running turn is not touched by it.
        let index = try #require(rig.events.all.firstIndex { if case .aside = $0 { return true } else { return false } })
        #expect(rig.events.all[..<index].last == .replyPartial("Sto cercando"))
    }

    @Test("Real planner: tell_user reaches the owner and the run goes on")
    func realPlannerTell() async throws {
        let http = ScriptedHTTP([PlannerSSE.calls([PlannerSSE.tell("t1", "Ci sto lavorando.")]), PlannerSSE.done("Fatto.")])
        let meter = CostMeter()
        let rig = try await rig(planner: scriptedPlanner(http, meter: meter), meter: meter)
        #expect(await finishes(start(rig)))
        #expect(await eventually { rig.events.all.contains(.aside("Ci sto lavorando.", done: true)) })
        #expect(await eventually { rig.events.spoken.last == "Fatto." })
    }

    @Test("A new response clears the live text of the one before it, dropped or not")
    func liveTextCleared() async throws {
        let planner = FakePlanner([.reply(["Vec", "chia"]), .reply(["Nuova"])], outcome: .done(summary: "Nuova"))
        let rig = try await rig(planner: planner)
        #expect(await finishes(start(rig)))
        #expect(await rig.events.waitForTurns(1))
        let live = rig.events.all.compactMap { event -> String? in
            if case .replyPartial(let text) = event { return text }
            return nil
        }
        #expect(live.starts(with: ["Vec", "Vecchia", "", "Nuova"]))
    }
}
