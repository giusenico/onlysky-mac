// The alerts go over to the session that takes the place of another after a settings change (`Session+KeptAlerts`), but for what it may not do.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func make(_ desk: AlertDesk, mode: ExecutionMode = .act, excluded: Set<String> = [], clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)), judge: (any ScreenJudging)? = nil) throws -> Harness {
    var policy = SafetyPolicy()
    policy.excludedBundleIDs.formUnion(excluded)
    let harness = Harness(
        mode: mode, reader: FakeReader(PlannerSample.snapshot()), gate: SafetyGate(policy: policy),
        escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame),
        wiring: desk.wiring(judge: judge), tuning: AlertDesk.quick
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

@Suite("Alerts across a settings change")
struct KeptAlertsTests {
    /// Changes the settings: the alerts of `old` go over to `new`, as the app does it.
    private func change(_ old: Harness, to new: Harness) async {
        let work = old.session.handOver(to: new.session.mode)
        old.session.stopForSettingsChange()
        new.session.keep(work)
        await old.events.ended.wait()
    }

    @Test("They go on, with their own times, and nothing is said")
    func goOn() async throws {
        let desk = AlertDesk(), old = try make(desk)
        for said in ["timer di dieci minuti", "avvisami quando si chiude Mail", "quando si apre Zoom apri Safari"] { await old.ask(said) }
        let texts = old.session.alerts.map(\.text), said = old.events.told.count
        let new = try make(desk, clock: old.clock)
        await change(old, to: new)
        #expect(old.session.alerts.isEmpty && old.events.told.count == said)
        #expect(new.session.alerts.map(\.text) == texts && new.events.told.isEmpty)
        desk.quit(AlertDesk.mail)
        #expect(await eventually { new.events.told == ["L'app Mail si è chiusa."] })
        new.advance(seconds: 601)
        // Nobody has been there since: with the one before.
        #expect(await eventually { new.events.told.last == "L'app Mail si è chiusa. Timer di 10 minuti finito." })
        desk.open(OpenApp(name: "Zoom", bundleID: "us.zoom.xos"))
        #expect(await new.events.waitForTurns(1))
        // The numbers go on: none is given twice.
        await new.session.handle(utterance: "timer di un'ora")
        #expect(new.session.alerts.map(\.id) == [4])
    }

    @Test("In «Guida» the ones that act end, and an excluded app is not looked at any more: said")
    func forbidden() async throws {
        let desk = AlertDesk(), old = try make(desk)
        for said in ["quando si apre Zoom apri Safari", "avvisami quando si chiude Mail", "timer di dieci minuti"] { await old.ask(said) }
        let guide = try make(desk, mode: .dryRun, clock: old.clock)
        await change(old, to: guide)
        #expect(await eventually { guide.events.told == ["Con le nuove impostazioni non posso più aspettare questo: quando si apre Zoom apri Safari"] })
        #expect(guide.session.alerts.count == 2)
        let strict = try make(desk, excluded: [AlertDesk.mail.bundleID], clock: old.clock)
        await change(guide, to: strict)
        #expect(await eventually { strict.events.told.last?.contains("Mail") == true } && strict.session.alerts.count == 1)
    }

    @Test("Without them nothing changes hands")
    func none() async throws {
        let old = try make(AlertDesk())
        #expect(old.session.handOver(to: .act).alerts == nil)
    }
}
