// Dry-run: show where it would act, never act, never ask, never wait.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Dry-run")
struct DryRunTests {
    @Test("Zero perform, zero confirm, zero settle waits and zero sleeps across all routes")
    func nothingActs() async {
        let executor = FakeExecutor(lines: [
            "press #5", "wait 300", "key cmd+q", "type \"ciao\"", "click 30 25", "scroll down 2", "say \"fatto\"", "press #3", "done",
        ])
        let harness = Harness(mode: .dryRun, executor: executor, confirm: true)

        await harness.run("scorri giù")
        await harness.run("apri Safari")
        await harness.run("clicca Invia")
        await harness.run("clicca Salva")
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.settler.waits == 0)
        #expect(harness.sleeps.current.isEmpty)
        #expect(harness.reader.calls == 5)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.count == 5)
        // The executor's whole stream is processed.
        #expect(harness.events.willPerform.contains(.press(3)))
        #expect(harness.events.all.contains(.spoke("fatto")))
    }

    @Test("Verdict confirm → willPerform followed by skipped('Guida: richiederebbe conferma — …')")
    func confirmVerdict() async {
        let harness = Harness(mode: .dryRun, confirm: true)
        await harness.run("clicca Invia")

        let events = harness.events.all
        let will = events.firstIndex(of: .willPerform(.press(5), frame: Sample.snapshot().element(5)?.frame))
        let skip = events.firstIndex { if case .skipped(let text) = $0 { return text.hasPrefix("Guida: richiederebbe conferma — ") } else { return false } }
        #expect(will != nil)
        #expect(skip != nil)
        if let will, let skip { #expect(will + 1 == skip) }
        #expect(harness.confirmer.asked.isEmpty)
    }

    @Test("Verdict allow → willPerform only")
    func allowVerdict() async {
        let harness = Harness(mode: .dryRun)
        await harness.run("clicca Salva")

        #expect(harness.events.willPerform == [.press(3)])
        #expect(harness.events.skips.isEmpty)
        #expect(harness.journal.records.first?.outcomes == ["dryRun"])
    }

    @Test("Verdict deny → denied, never willPerform")
    func denyVerdict() async {
        let executor = FakeExecutor(lines: ["type #2 \"segreto\"", "press #3"])
        let harness = Harness(mode: .dryRun, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.denials.map(\.0) == [.type(element: 2, text: "segreto")])
        #expect(harness.events.willPerform.isEmpty)
    }
}
