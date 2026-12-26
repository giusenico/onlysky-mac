// The bar is told that a task stopped halfway waits for «continua» (`SessionEvent.taskPaused`), and that it waits no longer: every way a pause
// ends has its test here or, when it goes on by itself, in `HandsPauseTests`.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

extension EventLog {
    /// What the bar was told, in order: seconds left, or nil.
    var pauses: [TimeInterval?] {
        all.compactMap { event -> TimeInterval?? in
            if case .taskPaused(let left) = event { return .some(left) }
            return nil
        }
    }
}

@Suite("A paused task: told to the bar until something ends the pause")
struct PausedTaskEventTests {
    private let screen = SwitchingScreen()

    /// A planner's task that the spend limit stopped.
    private func stoppedByLimit() async -> Harness {
        let meter = CostMeter()
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva), .spend(sonnetSpend(usd: 0.6)), .perform(PlannerSample.onSalva)], meter: meter)
        let harness = plannerHarness(planner: planner, reader: screen.reader, limits: halfDollar, costMeter: meter)
        await harness.run(Sample.modelUtterance, advancingAfter: 0)
        #expect(harness.events.pauses == [600])
        harness.advance(seconds: 5)
        return harness
    }

    private func told(_ harness: Harness, _ expected: [TimeInterval?]) async -> Bool {
        await eventually { harness.events.pauses == expected }
    }

    @Test("A finished task says nothing, one that a limit stopped says so; «continua» ends it, and a new stop is a new pause")
    func continued() async {
        let harness = await stoppedByLimit()
        await harness.run("continua")
        #expect(harness.events.pauses == [600, nil, 600])
        let done = plannerHarness(planner: FakePlanner([.capture]), reader: screen.reader)
        await done.run(Sample.modelUtterance)
        #expect(done.events.pauses.isEmpty)
    }

    @Test("Another request ends it, one the Mac does by itself too")
    func anotherRequest() async {
        let harness = await stoppedByLimit()
        screen.show(.busy)
        await harness.run("scorri giù")
        #expect(harness.events.pauses == [600, nil])
        #expect(!harness.session.continuesLastTurn("continua", now: harness.clock.current))
    }

    @Test("«Ferma», the menu's stop, Esc, the double Esc and a rebuilt session end it", arguments: ["ferma", "menu", "esc", "esc esc", "settings"])
    func stopped(how: String) async throws {
        let harness = await stoppedByLimit()
        try harness.session.start()
        switch how {
        case "ferma": await harness.run("ferma")
        case "menu": harness.session.cancel()
        case "esc": harness.input.send(.escapePressed)
        case "esc esc": harness.input.send(.doubleEscape)
        default: harness.session.stopForSettingsChange()
        }
        #expect(await told(harness, [600, nil]), "\(how)")
    }

    @Test("An app OnlySky does not look at ends it: the session has forgotten the task")
    func excludedApp() async {
        let harness = await stoppedByLimit()
        screen.show(.excluded)
        await harness.run("scorri giù")
        #expect(harness.events.pauses == [600, nil])
    }

    @Test("Too old for «continua»: a chat after that does not bring it back; before, it does, with the time that is left")
    func chatted() {
        let harness = Harness()
        let session = harness.session
        let start = harness.clock.current
        session.rememberTurn(TurnNote(utterance: "a", route: "planner", actions: [], ending: .stopped("Limite"), stoppedByLimit: true, endedAt: start))
        session.rememberTurn(TurnNote(utterance: "che ore sono?", route: Session.talkRouteName, actions: [], ending: .done, stoppedByLimit: false, endedAt: start))
        #expect(session.shared.withLock { $0.memory.pausedTaskLeft(now: start.addingTimeInterval(90)) } == 510)
        #expect(session.shared.withLock { $0.memory.pausedTaskLeft(now: start.addingTimeInterval(601)) } == nil)
    }

    @Test("The double Esc on a running task stops it: nothing is left to go on with on the bar")
    func killed() async throws {
        let (started, never) = (Latch(), Latch())
        let harness = plannerHarness(planner: FakePlanner([.call { started.signal(); await never.wait() }]), reader: screen.reader)
        try harness.session.start()
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        harness.input.send(.escapePressed)
        harness.input.send(.doubleEscape)
        #expect(await harness.events.waitForTurns(1))
        never.signal()
        await turn.value
        #expect(harness.events.pauses.isEmpty)
    }
}
