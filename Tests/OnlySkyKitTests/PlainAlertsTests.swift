// Timers, reminders and the other alerts that the Mac sets by itself (`Session+AlertWords`): no turn, no model, no cost. A sentence it is not sure
// of goes to the planner, as ever.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private func make(_ planner: FakePlanner = FakePlanner([]), _ desk: AlertDesk = AlertDesk(), mode: ExecutionMode = .act) throws -> Harness {
    let harness = Harness(
        mode: mode, reader: FakeReader(PlannerSample.snapshot()), actor: FakeActor(), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        capturer: FakeCapturer(frame: PlannerSample.frame), wiring: desk.wiring(), tuning: AlertDesk.quick
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

@Suite("Alerts with no model")
struct PlainAlertsTests {
    @Test("A timer: set at once, how long is left, and it rings")
    func timer() async throws {
        let planner = FakePlanner([])
        let harness = try make(planner)
        await harness.ask("timer di dieci minuti")
        #expect(harness.events.told.count == 1 && harness.events.told[0].hasPrefix("Timer di 10 minuti: finisce "))
        #expect(harness.session.alerts.map(\.text) == harness.events.told)
        harness.advance(seconds: 160)
        await harness.ask("quanto manca?")
        #expect(harness.events.told.last == "Al timer mancano 7 minuti e 20 secondi.")
        harness.advance(seconds: 441)
        #expect(await eventually { harness.events.told.last == "Timer di 10 minuti finito." })
        #expect(harness.session.alerts.isEmpty && planner.runs.isEmpty)
        #expect(harness.journal.records.map(\.route) == ["alert", "alert"] && harness.journal.records.flatMap(\.actions) == ["set_alert", "alert_fired time"])
        #expect(harness.journal.records.flatMap(\.outcomes) == ["ok: time, tell", "ok"] && harness.journal.records.allSatisfy { $0.costUSD == 0 })
    }

    @Test("A reminder says what it was for, in the owner's words")
    func reminder() async throws {
        let harness = try make()
        await harness.ask("fra un quarto d'ora ricordami di chiamare Anna")
        #expect(harness.events.told.last?.hasPrefix("Te lo ricordo ") == true && harness.events.told.last?.hasSuffix(": chiamare Anna.") == true)
        harness.advance(seconds: 901)
        #expect(await eventually { harness.events.told.last == "Promemoria: chiamare Anna." })
        #expect(await eventually { harness.speaker.spoken.last == "Promemoria: chiamare Anna." })
    }

    @Test("Woken at the next morning's seven, and the wake-up call can be taken back")
    func wake() async throws {
        let harness = try make()
        await harness.ask("svegliami alle sette")
        #expect(harness.events.told.last?.hasPrefix("Ti sveglio ") == true && harness.events.told.last?.contains("7:00") == true)
        await harness.ask("annulla la sveglia")
        #expect(harness.events.told.last == "Sveglia tolta." && harness.session.alerts.isEmpty)
    }

    @Test("A sound, with the listening off: nothing is set, and it says so")
    func soundUnheard() async throws {
        let harness = try make()
        await harness.ask("se suona il campanello dimmelo")
        #expect(harness.events.told == [Messages.soundAlertNeedsListening] && harness.session.alerts.isEmpty)
    }

    @Test("Several timers: each its own time, and one is stopped by what it is for")
    func severalTimers() async throws {
        let harness = try make()
        for said in ["timer di dieci minuti per la pasta", "timer di un'ora"] { await harness.ask(said) }
        await harness.ask("quanto manca?")
        #expect(harness.events.told.last == "1. Timer di 10 minuti per la pasta: 10 minuti; 2. Timer di 1 ora: 1 ora.")
        await harness.ask("ferma il timer")
        #expect(harness.events.told.last?.hasPrefix("Quale? ") == true && harness.session.alerts.count == 2)
        await harness.ask("ferma il timer della pasta")
        #expect(harness.events.told.last == "Timer di 10 minuti per la pasta tolto." && harness.session.alerts.count == 1)
        await harness.ask("ferma tutti i timer")
        #expect(harness.events.told.last == "Timer di 1 ora tolto." && harness.session.alerts.isEmpty)
    }

    @Test("With no timer, «quanto manca?» and «ferma il timer» are not about one")
    func noTimer() async throws {
        let session = try make().session
        #expect(session.alertWords("quanto manca?") == nil && session.alertWords("ferma il timer") == nil && session.alertWords("annulla la sveglia") == nil)
        await session.handle(utterance: "avvisami quando si chiude Mail")
        #expect(session.alerts.count == 1 && session.alertWords("quanto manca?") == nil)
        #expect(session.isAboutItself("timer di dieci minuti"))
    }

    @Test("What the Mac can see by itself: a download, an app; told, or done in the owner's words")
    func checks() async throws {
        let desk = AlertDesk()
        desk.downloads.withLock { $0 = ["film.mp4.crdownload"] }
        let planner = FakePlanner([])
        let harness = try make(planner, desk)
        await harness.ask("quando finisce il download avvisami")
        await harness.ask("quando si chiude mail apri Safari")
        #expect(harness.events.told == ["Ti avviso quando finisce il download.", "Quando si chiude Mail faccio quello che mi hai chiesto."])
        #expect(planner.runs.isEmpty && harness.session.alerts.count == 2)
        desk.downloads.withLock { $0 = ["film.mp4"] }
        #expect(await eventually { harness.events.told.last == "Il download è finito." })
        desk.quit(AlertDesk.mail)
        #expect(await harness.events.waitForTurns(1))
        #expect(harness.events.records.first?.utterance == "quando si chiude mail apri Safari" && harness.actor.performed == [.open(app: "Safari")])
    }

    @Test("An app that opens is known by its name on the disk; one open already counts the next time")
    func opens() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([]), desk)
        await harness.ask("avvisami quando si apre Zoom")
        await harness.ask("avvisami quando si apre Mail")
        #expect(harness.events.told == ["Ti avviso quando si apre Zoom.", "Ti avviso quando si apre Mail. Adesso è già aperta: aspetto la prossima volta."])
        desk.open(OpenApp(name: "Zoom", bundleID: "us.zoom.xos"))
        #expect(await eventually { harness.events.told.last == "Si è aperta l'app Zoom." })
        #expect(harness.session.alerts.count == 1)
    }

    @Test("What it cannot see by itself is the planner's: an app nobody knows, an excluded one, a closed Downloads folder, «Guida»")
    func forThePlanner() throws {
        let session = try make().session
        for said in ["avvisami quando si apre Pippo", "avvisami quando si chiude Zoom", "avvisami quando si chiude 1Password", "quando finisce il download avvisami", "avvisami quando risponde Marco"] {
            #expect(session.alertWords(said) == nil, "\(said)")
        }
        let guide = try make(mode: .dryRun).session
        #expect(guide.alertWords("quando si chiude Mail apri Safari") == nil && guide.alertWords("avvisami quando si chiude Mail") != nil)
    }

    @Test("Five at most: the sixth is refused by the Mac, with no model")
    func tooMany() async throws {
        let harness = try make()
        for minutes in 11...16 { await harness.ask("timer di \(minutes) minuti") }
        #expect(harness.session.alerts.count == 5 && harness.events.told.last?.hasPrefix("Ci sono già 5 avvisi") == true)
    }

    @Test("By voice: what is to be done then asks whom it was said to, like any order, but for a conversation with OnlySky or its name; a timer never does; a clap needs the listening")
    func byVoice() async throws {
        let judge = FakeJudge([.forAssistant])
        let planner = FakePlanner([])
        let rig = try await ListeningRig.make(
            ["quando batto le mani apri Safari", "timer di dieci minuti", "OnlySky, quando si chiude Mail apri Safari"], judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
        await rig.hear(0)
        #expect(await eventually { rig.listener.soundsAskedFor == ["clap"] })
        #expect(judge.calls.count == 1)
        await rig.hear(1)
        #expect(await eventually { rig.session.alerts.count == 2 })
        await rig.hear(2)
        #expect(await eventually { rig.session.alerts.count == 3 })
        #expect(judge.calls.count == 1 && planner.runs.isEmpty && rig.events.records.isEmpty)
        rig.listener.sound("clap")
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.harness.actor.performed == [.open(app: "Safari")])
        let typed = try make()
        await typed.ask("quando batto le mani apri Safari")
        #expect(typed.session.alerts.isEmpty && typed.events.told.last?.contains("ascolto") == true)
    }

    @Test("Said to somebody else in the room, an order for later is none", arguments: ["chiudi la porta tra cinque minuti", "spegni la luce alle otto", "chiama Marco alle otto", "close the door in five minutes"])
    func toAFriend(_ said: String) async throws {
        let rig = try await ListeningRig.make(
            [said], judge: FakeJudge([.notForAssistant]), mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: AlertDesk().wiring(), tuning: AlertDesk.quick
        )
        #expect(await rig.hearIgnored(0))
        #expect(rig.session.alerts.isEmpty && rig.events.told.isEmpty)
    }

    @Test("A time in the text to write leaves nothing behind: it is written now", arguments: [
        ("scrivi arrivo alle otto", "arrivo alle otto"), ("scrivi arrivo tra dieci minuti", "arrivo tra dieci minuti"), ("scrivi ci vediamo quando arrivi", "ci vediamo quando arrivi"), ("type I'll be there at eight", "I'll be there at eight"),
    ])
    func written(_ said: String, _ text: String) async throws {
        let planner = FakePlanner([.setAlert(PlannerAlert(.at(hour: 20, minute: 0), acts: true))])
        let harness = try make(planner)
        await harness.run(said)
        #expect(harness.actor.performed == [.type(element: nil, text: text)])
        #expect(harness.session.alerts.isEmpty && planner.runs.isEmpty)
    }

    @Test("In English")
    func english() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let harness = try make()
            await harness.ask("set a timer for ten minutes")
            #expect(harness.events.told.last?.hasPrefix("Timer for 10 minutes: it ends at ") == true)
            await harness.ask("how much time is left?")
            #expect(harness.events.told.last == "10 minutes left.")
            await harness.ask("cancel the timer")
            #expect(harness.events.told.last == "Timer for 10 minutes removed.")
            await harness.ask("remind me in half an hour to call Anna")
            #expect(harness.events.told.last?.hasSuffix(": call Anna.") == true)
            harness.advance(seconds: 1_801)
            #expect(await eventually { harness.events.told.last == "Reminder: call Anna." })
        }
    }
}
