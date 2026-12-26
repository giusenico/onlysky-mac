// «Quanta batteria ho?», «che ore sono?»: said at once from the Mac.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func handler(_ planner: FakePlanner) -> PlannerEscalation { testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())) }

@Suite("What the Mac answers by itself, with no model")
struct MacAnswerTests {
    private static let rome: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        return calendar
    }()
    private static func facts(_ battery: MacBattery?) -> MacFacts { MacFacts(calendar: { rome }, battery: { battery }) }
    private static let charged = MacBattery(percent: 62, isPluggedIn: false, isCharging: false)

    @Test("Time and day, in the language of the interface")
    func clock() {
        // 12 March 2027, 04:05 and 13:05 in Rome.
        let (night, day) = (Date(timeIntervalSince1970: 1_804_820_700), Date(timeIntervalSince1970: 1_804_853_100))
        let (italian, english) = (Locale(identifier: "it_IT"), Locale(identifier: "en_US"))
        #expect(Messages.time(night, in: Self.rome, locale: italian) == "Sono le 4:05.")
        #expect(Messages.time(day, in: Self.rome, locale: italian) == "Sono le 13:05.")
        #expect(Messages.time(night.addingTimeInterval(-3 * 3_600), in: Self.rome, locale: italian) == "È l'1:05.")
        #expect(Messages.day(day, in: Self.rome, locale: italian) == "Oggi è venerdì 12 marzo 2027.")
        AppLanguage.$forced.withValue(.english) {
            #expect(Messages.time(day, in: Self.rome, locale: english).replacingOccurrences(of: "\u{202F}", with: " ") == "It’s 1:05 PM.")
            #expect(Messages.day(day, in: Self.rome, locale: english) == "Today is Friday, March 12, 2027.")
        }
    }

    @Test("At rest: said, remembered as talk, nothing asked of a model or read on the screen", arguments: [
        ("Quanta batteria ho?", "La batteria è al 62%."), ("È in carica?", "No, il Mac non è in carica: la batteria è al 62%."), ("How much battery do I have?", "La batteria è al 62%."),
    ])
    func atRest(_ said: String, _ answer: String) async {
        let responder = FakeResponder([.text("Bene.")])
        let planner = FakePlanner([], outcome: .done(summary: "Fatto."))
        let harness = Harness(mode: .act, escalation: handler(planner), responder: responder, wiring: { $0.macFacts = Self.facts(Self.charged) })
        await harness.run(said)
        #expect(harness.events.spoken == [answer])
        #expect(planner.runs.isEmpty && responder.calls.isEmpty && harness.actor.performed.isEmpty)
        #expect(harness.journal.records.map(\.route) == [Session.talkRouteName])
    }

    @Test("Every way a Mac can be charged")
    func battery() {
        #expect(Messages.battery(MacBattery(percent: 62, isPluggedIn: true, isCharging: true)) == "La batteria è al 62%, in carica.")
        #expect(Messages.battery(MacBattery(percent: 100, isPluggedIn: true, isCharging: false)) == "La batteria è al 100%, collegata alla corrente.")
        #expect(Messages.charging(MacBattery(percent: 62, isPluggedIn: true, isCharging: true)) == "Sì, il Mac è in carica: la batteria è al 62%.")
        #expect(Messages.charging(MacBattery(percent: 80, isPluggedIn: true, isCharging: false)).contains("non sta caricando"))
        #expect(Messages.battery(MacBattery(percent: nil, isPluggedIn: true, isCharging: false)) == Messages.charging(MacBattery(percent: nil, isPluggedIn: true, isCharging: false)))
    }

    @Test("Beside a task, which goes on and is told nothing")
    func beside() async throws {
        let (started, go) = (Latch(), Latch())
        defer { go.signal() }
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let harness = Harness(mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: handler(planner), capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { $0.macFacts = Self.facts(Self.charged) })
        let task = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        try #require(await eventually { started.isOpen })
        await harness.session.handle(utterance: "Quanta batteria ho?")
        #expect(await eventually { harness.events.asides.last?.text == "La batteria è al 62%." })
        #expect(harness.events.queued.isEmpty)
        go.signal()
        #expect(await finishes(task))
    }

    @Test("A Mac that does not say goes the usual way")
    func unknown() async {
        let planner = FakePlanner([], outcome: .done(summary: "Fatto."))
        let harness = Harness(mode: .act, escalation: handler(planner), wiring: { $0.macFacts = Self.facts(nil) })
        await harness.run("Quanta batteria ho?")
        #expect(planner.runs.count == 1)
    }
}
