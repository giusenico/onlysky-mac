// The executor route: streamed lines, invalid output, stream errors, stale targets and re-planning.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Executor route")
struct ExecutorRouteTests {
    @Test("press #3, fly, press #999, done → one action performed, two skipped")
    func mixedOutput() async {
        let executor = FakeExecutor(lines: ["press #3", "fly", "press #999", "done"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.all.contains(.routed(.executor)))
        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.events.skips.count == 2)
        #expect(harness.events.skips.contains { $0.contains("fly") })
        #expect(harness.events.skips.contains(Messages.missingElement(999)))
        #expect(harness.events.failures.isEmpty)
        #expect(executor.turns.first?.utterance == Sample.modelUtterance)
        #expect(executor.turns.first?.snapshot == Sample.snapshot())
    }

    @Test("Executor throws .unauthorized after the first line: that action stays performed and journaled, turn failed")
    func unauthorizedAfterFirstLine() async {
        let executor = FakeExecutor([[.text("press #3"), .fail(ClaudeError.unauthorized)]])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        let record = harness.journal.records.first
        #expect(record?.actions == ["press #3"])
        #expect(record?.outcomes == ["ok"])
        #expect(record?.error == Messages.keyRejected)
        #expect(harness.events.failures.contains(Messages.keyRejected))
    }

    @Test("Stream throws: lines already yielded stay executed, nothing else runs")
    func throwAfterLines() async {
        let executor = FakeExecutor([[.text("press #3"), .fail(ClaudeError.malformedStream), .text("press #4")]])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.events.failures.count == 1)
    }

    @Test("Elements never join: «press #1» then «2» can never become press #12")
    func splitElementsNeverJoin() async {
        let executor = FakeExecutor(lines: ["press #1", "2"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(1)])
        #expect(!harness.actor.performed.contains(.press(12)))
        #expect(harness.events.skips.count == 1)
    }

    @Test("An element with an embedded line break is one invalid line, not split: it began with a verb, so the plan ends")
    func embeddedLineBreakIsOneLine() async {
        let executor = FakeExecutor([[.text("press #3\npress #4")]])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.failures == [Messages.planInterrupted])
    }

    @Test("Complete lines without a newline (as HaikuExecutor yields them) are separate actions")
    func linesWithoutNewline() async {
        let executor = FakeExecutor(lines: ["press #3", "press #4"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3), .press(4)])
    }

    @Test("staleTarget twice → exactly two attempts, then stop")
    func staleTwice() async {
        let executor = FakeExecutor(lines: ["press #3", "press #4"])
        let actor = FakeActor { _, _ in .staleTarget }
        let harness = Harness(mode: .act, actor: actor, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3), .press(3)])
        #expect(executor.calls == 2)
        #expect(harness.events.failures.count == 1)
        #expect(harness.journal.records.first?.outcomes == ["staleTarget", "staleTarget"])
    }

    @Test("staleTarget re-plans exactly once with a fresh snapshot and the actions done so far")
    func staleReplansOnce() async {
        let executor = FakeExecutor(lines: ["press #3"])
        let actor = FakeActor { _, index in index == 0 ? .staleTarget : .ok }
        let fresh = Sample.snapshot(takenAt: 2_000)
        let reader = FakeReader(sequence: [Sample.snapshot(), fresh])
        let harness = Harness(mode: .act, reader: reader, actor: actor, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3), .press(3)])
        #expect(executor.calls == 2)
        #expect(executor.turns.last?.snapshot == fresh)
        #expect(executor.turns.last?.recentActions.first?.contains("press #3") == true)
        #expect(actor.snapshots.last == fresh)
        #expect(harness.events.failures.isEmpty)
    }

    @Test(".failed stops the remaining lines and does not re-plan")
    func failedStops() async {
        let executor = FakeExecutor(lines: ["press #3", "press #4", "press #8"])
        let actor = FakeActor { _, _ in .failed("clic non riuscito su #3") }
        let harness = Harness(mode: .act, actor: actor, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3)])
        #expect(executor.calls == 1)
        #expect(harness.events.failures.count == 1)
        #expect(harness.journal.records.first?.outcomes == ["failed: clic non riuscito su #3"])
    }

    @Test("A .failed uncertain press is never retried or re-planned")
    func uncertainPressNeverRetried() async {
        let executor = FakeExecutor(lines: ["press #3", "press #4"])
        let actor = FakeActor { _, _ in
            .failed("esito incerto: non ripetere (l'app non ha risposto ad AXPress, il comando potrebbe essere stato eseguito)")
        }
        let harness = Harness(mode: .act, actor: actor, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(3)])
        #expect(executor.calls == 1)
    }

    @Test("A later #N that no longer matches role and label in the fresh snapshot is stale: no perform, one re-plan")
    func laterLineReResolved() async {
        let changed = Sample.snapshot(replacing: element(4, "AXButton", "Elimina", x: 190, y: 10, width: 80, height: 30), takenAt: 2_000)
        let reader = FakeReader(sequence: [Sample.snapshot(), changed])
        let executor = FakeExecutor([[.text("press #3"), .text("press #4")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(executor.calls == 2)
        #expect(executor.turns.last?.snapshot == changed)
    }

    @Test("A later #N that still matches is performed against the fresh snapshot")
    func laterLineUsesFreshSnapshot() async {
        let fresh = Sample.snapshot(takenAt: 2_000)
        let reader = FakeReader(sequence: [Sample.snapshot(), fresh])
        let executor = FakeExecutor(lines: ["press #3", "press #4"])
        let harness = Harness(mode: .act, reader: reader, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3), .press(4)])
        #expect(harness.actor.snapshots.last == fresh)
    }

    @Test("ask speaks and ends the turn; later lines are not executed")
    func askEndsTurn() async {
        let executor = FakeExecutor(lines: ["ask \"quale file?\"", "press #3"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.all.contains(.spoke("quale file?")))
        #expect(harness.actor.performed.isEmpty)
        #expect(await eventually { harness.speaker.spoken == ["quale file?"] })
    }

    @Test("say is spoken without waiting and the plan continues")
    func sayContinues() async {
        let executor = FakeExecutor(lines: ["say \"ok\"", "press #3"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.all.contains(.spoke("ok")))
        #expect(harness.actor.performed == [.press(3)])
        #expect(await eventually { harness.speaker.spoken == ["ok"] })
    }

    @Test("wait sleeps in act, capped at 5000 ms")
    func waitIsCapped() async {
        let executor = FakeExecutor(lines: ["wait 9000", "wait 300"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.sleeps.current == [5_000, 300])
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("escalate without a planner hook ends with 'serve il planner'")
    func escalateWithoutPlanner() async {
        let executor = FakeExecutor(lines: ["escalate", "press #3"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures.first?.contains("serve il planner") == true)
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("A network error ends the turn with a readable Italian message")
    func networkError() async {
        let executor = FakeExecutor([[.fail(ClaudeError.transport("connessione persa"))]])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures.first?.contains("rete") == true)
        #expect(harness.journal.records.first?.error != nil)
    }
}

@Suite("Executor lines that do not parse")
struct ExecutorParseTests {
    @Test("A raw line break inside a quoted type: the broken line ends the plan; its continuation never runs")
    func brokenTypeEndsPlan() async {
        // The model wrote `type "ciao` + newline + `press #5"`: the second line would parse as a press.
        let executor = FakeExecutor(lines: ["press #3", "type \"ciao", "press #5\"", "press #4"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.events.failures == [Messages.planInterrupted])
        #expect(Messages.planInterrupted == "Mi fermo: un passo non era valido. Prova a dirlo in un altro modo.")
        let record = harness.journal.records.first
        #expect(record?.error == Messages.planInterrupted)
        #expect(record?.actions == ["press #3"])
        let line = String(decoding: (try? JSONEncoder().encode(record)) ?? Data(), as: UTF8.self)
        #expect(!line.contains("ciao"))
    }

    @Test("Over-long type text (more than 2000 characters) ends the plan too")
    func overLongTypeEndsPlan() async {
        let long = String(repeating: "a", count: ActionParser.maxTypeLength + 1)
        let executor = FakeExecutor(lines: ["type \"\(long)\"", "press #4"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.failures == [Messages.planInterrupted])
    }

    @Test("Prose (no DSL verb) is skipped as before and the plan goes on")
    func proseSkipped() async {
        let executor = FakeExecutor(lines: ["Ecco cosa farò:", "press #3", "Poi torno indietro.", "press #4"])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3), .press(4)])
        #expect(harness.events.failures.isEmpty)
        #expect(harness.events.skips.count == 2)
    }
}
