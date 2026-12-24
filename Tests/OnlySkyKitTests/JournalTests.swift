// One TurnRecord per turn, with clocks, outcomes, cost and redaction.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Journal")
struct JournalTests {
    @Test("One record per turn, equal to the finished event, with route, actions, outcomes and clocks")
    func oneRecordPerTurn() async {
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #3", "say \"fatto\""]))
        await harness.run("scorri giù")
        await harness.run(Sample.modelUtterance)

        let records = harness.journal.records
        #expect(records.count == 2)
        #expect(records == harness.events.records)
        #expect(records.map(\.route) == ["instant", "executor"])
        #expect(records[0].utterance == "scorri giù")
        #expect(records[0].actions == ["scroll down 3"])
        #expect(records[0].outcomes == ["ok"])
        #expect(records[1].actions == ["press #3", "say \"fatto\""])
        #expect(records[1].outcomes == ["ok", "ok"])
        for clock in ["routed", "executed", "settled"] {
            #expect(records[1].marks[clock] != nil, "missing clock \(clock)")
        }
        #expect(records[1].marks["firstLine"] != nil)
        // The first streamed element marks the first token; the first complete line comes at or after it.
        #expect(records[1].marks["firstToken"] != nil)
        if let token = records[1].marks["firstToken"], let line = records[1].marks["firstLine"] { #expect(token <= line) }
        #expect(records[0].marks["firstToken"] == nil)
        #expect(records.allSatisfy { $0.error == nil })
    }

    @Test("Typed text is redacted for a secure target and for denied actions")
    func redaction() async {
        let executor = FakeExecutor([
            [.text("type #2 \"hunter2\"")],
            [.text("type \"rm -rf ~/Documenti\"")],
        ])
        let harness = Harness(mode: .act, executor: executor)
        await harness.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)

        let records = harness.journal.records
        #expect(records.count == 2)
        #expect(records[0].actions == ["type #2 <redacted>"])
        #expect(records[1].actions == ["type <redacted>"])
        let all = records.flatMap { $0.actions + $0.outcomes + [$0.error ?? ""] }.joined(separator: " ")
        #expect(!all.contains("hunter2"))
        #expect(!all.contains("Documenti"))
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("Dry-run notes are journaled as outcomes")
    func dryRunOutcomes() async {
        let harness = Harness(mode: .dryRun)
        await harness.run("clicca Invia")

        let outcome = harness.journal.records.first?.outcomes.first ?? ""
        #expect(outcome.hasPrefix("dryRun"))
        #expect(outcome.contains("conferma"))
    }
}
