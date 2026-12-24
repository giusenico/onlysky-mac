// How elements of the executor stream become lines: each element is exactly one line.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Executor line feeder")
struct ExecutorLineFeederTests {
    private func actions(_ results: [Result<Action, ActionParseError>]) -> [Action] {
        results.compactMap { try? $0.get() }
    }

    @Test("An element is one complete line")
    func elementIsLine() {
        var feeder = ExecutorLineFeeder()
        #expect(actions(feeder.feed("press #1")) == [.press(1)])
        #expect(actions(feeder.feed("say \"ok\"")) == [.say("ok")])
        #expect(feeder.finishCleanly().isEmpty)
    }

    @Test("Two elements never join into one line")
    func elementsNeverJoin() {
        var feeder = ExecutorLineFeeder()
        #expect(actions(feeder.feed("press #1")) == [.press(1)])
        let second = feeder.feed("2")
        #expect(second.count == 1)
        if case .failure = second.first {} else { Issue.record("«2» alone must be an invalid line") }
        #expect(feeder.finishCleanly().isEmpty)
    }

    @Test("An element with an embedded line break is still exactly one (invalid) line")
    func embeddedBreakIsOneLine() {
        var feeder = ExecutorLineFeeder()
        let results = feeder.feed("press #1\npress #2")
        #expect(results.count == 1)
        #expect(actions(results).isEmpty)
        #expect(feeder.finishCleanly().isEmpty)
    }

    @Test("Invalid lines come back as failures")
    func invalidLines() {
        var feeder = ExecutorLineFeeder()
        let results = feeder.feed("Here is the plan:")
        #expect(results.count == 1)
        if case .failure = results.first {} else { Issue.record("expected a failure") }
        #expect(actions(feeder.feed("press #3")) == [.press(3)])
    }
}
