// Instant commands and label matches: no model involved.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Instant and element routes")
struct InstantRouteTests {
    @Test("'scorri giù' in dry-run: routed(.instant), willPerform(.scroll), no perform")
    func scrollDownDryRun() async {
        let harness = Harness(mode: .dryRun)
        await harness.run("scorri giù")

        let events = harness.events.all
        #expect(events.contains(.heard("scorri giù")))
        #expect(events.contains(.routed(.instant([.scroll(.down, amount: 3)]))))
        #expect(events.contains(.willPerform(.scroll(.down, amount: 3), frame: nil)))
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.performed.isEmpty)
    }

    @Test("'scorri giù' in act: exactly one perform, then a settle wait and performed(.ok)")
    func scrollDownAct() async {
        let harness = Harness(mode: .act)
        await harness.run("scorri giù")

        #expect(harness.actor.performed == [.scroll(.down, amount: 3)])
        #expect(harness.actor.snapshots.first??.bundleID == Sample.bundleID)
        #expect(harness.settler.waits == 1)
        #expect(harness.events.all.contains(.performed(.scroll(.down, amount: 3), .ok)))
        #expect(harness.events.failures.isEmpty)
    }

    @Test("No API key: 'apri Safari' still works")
    func openSafariWithoutKey() async {
        let harness = Harness(mode: .act, executor: nil)
        await harness.run("apri Safari")

        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("No API key: a route that needs the model fails with a readable message; label matches still work")
    func modelRouteWithoutKey() async {
        let harness = Harness(mode: .act, executor: nil)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.all.contains(.routed(.executor)))
        let failure = harness.events.failures.first ?? ""
        #expect(failure.contains("chiave"))
        #expect(failure.contains("onlysky key set"))
        #expect(harness.actor.performed.isEmpty)

        await harness.run("clicca Salva")
        #expect(harness.actor.performed == [.press(3)])
    }

    @Test("Element route: the matched element is pressed against the turn snapshot")
    func elementRoute() async {
        let harness = Harness(mode: .act)
        await harness.run("clicca Salva")

        #expect(harness.events.all.contains { if case .routed(.element(let match)) = $0 { return match.element.id == 3 } else { return false } })
        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.events.all.contains(.willPerform(.press(3), frame: CGRect(x: 100, y: 10, width: 80, height: 30))))
    }

    @Test("Snapshot failure in act: open still works; input actions and element routes end with a readable failure")
    func snapshotFailure() async {
        let reader = FakeReader(error: PlatformError.permissionMissing(.accessibility))
        let harness = Harness(mode: .act, reader: reader, executor: FakeExecutor(lines: ["press #3"]))

        await harness.run("apri Safari")
        #expect(harness.actor.performed == [.open(app: "Safari")])
        #expect(harness.actor.snapshots == [nil])
        #expect(harness.events.failures.isEmpty)

        // An input action on a stand-in snapshot would go to whatever app is in front, unchecked.
        await harness.run("scorri giù")
        #expect(harness.actor.performed.count == 1)
        #expect(harness.events.failures.last?.contains("Accessibilità") == true)
        #expect(harness.events.failures.last?.contains("«scorro giù di 3»") == true)

        await harness.run("clicca Salva")
        #expect(harness.actor.performed.count == 1)
        let failure = harness.events.failures.last ?? ""
        #expect(failure.contains("Accessibilità"))
        #expect(failure.contains("apri Safari"))
    }

    @Test("Snapshot failure in dry-run: instant input commands are still shown")
    func snapshotFailureDryRun() async {
        let harness = Harness(mode: .dryRun, reader: FakeReader(error: PlatformError.permissionMissing(.accessibility)))
        await harness.run("scorri giù")

        #expect(harness.events.willPerform == [.scroll(.down, amount: 3)])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("'annulla' while idle is Undo (cmd+z)")
    func undoWhenIdle() async {
        let harness = Harness(mode: .act)
        await harness.run("annulla")

        #expect(harness.events.all.contains(.routed(.instant([.key(KeyChord(modifiers: [.cmd], key: "z"))]))))
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [.cmd], key: "z"))])
    }

    @Test("A stop phrase while idle stops the speaker and acts on nothing")
    func stopWhenIdle() async {
        let harness = Harness(mode: .act)
        await harness.run("fermati")

        #expect(harness.events.all.contains(.routed(.stop)))
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.speaker.stopCount >= 1)
        #expect(harness.journal.records.map(\.route) == ["stop"])
    }

    @Test("Background route without a planner hook ends with 'serve il planner'")
    func backgroundWithoutPlanner() async {
        let harness = Harness(mode: .act)
        await harness.run("in background riordina i download")

        #expect(harness.events.all.contains(.routed(.background("riordina i download"))))
        #expect(harness.events.failures.first?.contains("serve il planner") == true)
    }
}
