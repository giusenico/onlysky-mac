// Standing alerts (`Session+Alerts`): «quando … avvisami», «quando … fai …». Set by the planner in a turn that asked for it, watched by the
// session after that turn, and carried out in the owner's own words. The Mac here is `AlertDesk`; the clock is the test's.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
@testable import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private let buildDone = PlannerAlert(.textAppears("Build succeeded", app: "Terminale"))
private let actOnBuild = PlannerAlert(.textAppears("Build succeeded", app: "Terminale"), acts: true)
private let tellMe = "avvisami quando finisce la build"

private extension EventLog {
    /// What was written beside the tasks, or with none.
    var lines: [String] { all.compactMap { if case .aside(let text, done: true) = $0, !text.isEmpty { text } else { nil } } }
}

private extension FakeJournal {
    var actions: [String] { records.flatMap(\.actions) }
    /// What happened to `action`, each time.
    func outcomes(of action: String) -> [String] { records.flatMap { record in zip(record.actions, record.outcomes).filter { $0.0 == action }.map(\.1) } }
}

private func make(
    _ planner: FakePlanner, _ desk: AlertDesk = AlertDesk(), mode: ExecutionMode = .act, actor: FakeActor = FakeActor(), confirm: Bool = false,
    judge: (any ScreenJudging)? = nil, capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame), reader: FakeReader = FakeReader(PlannerSample.snapshot()),
    meter: CostMeter = CostMeter(), wiring: (@Sendable (inout SessionDependencies) -> Void)? = nil, tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) throws -> Harness {
    let harness = Harness(
        mode: mode, reader: reader, actor: actor, confirm: confirm,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: meter, capturer: capturer,
        wiring: desk.wiring(judge: judge, more: wiring), tuning: { timing in
            AlertDesk.quick(&timing)
            tuning?(&timing)
        }
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

@Suite("Standing alerts: told")
struct AlertTellingTests {
    @Test("Set in one line, watched after the turn, told once in the Mac's own words, and gone")
    func tells() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(buildDone)])
        let harness = try make(planner, desk)
        await harness.run(tellMe)
        let set = "Ti avviso quando in Terminale compare «Build succeeded»."
        #expect(planner.alertAnswers == [.set(line: set, isAlreadySo: false)])
        #expect(harness.events.lines == [set])
        #expect(await eventually { harness.speaker.spoken == [Messages.plannerStarting, set] })
        #expect(harness.session.alerts.map(\.text) == [set])
        #expect(await desk.looksAgain() && harness.events.lines == [set])

        desk.windows.show(["Compilazione in corso", "** Build succeeded **"], in: AlertDesk.terminal)
        let told = "In Terminale è comparso «Build succeeded»."
        #expect(await eventually { harness.events.lines == [set, told] && harness.speaker.spoken.suffix(2) == [set, told] })
        #expect(harness.session.alerts.isEmpty && harness.events.records.count == 1 && planner.runs.count == 1)
        // Nothing is left looking.
        let looks = desk.windows.reads.count
        desk.windows.show([], in: AlertDesk.terminal)
        await harness.run("scorri giù")
        #expect(desk.windows.reads.count == looks)
    }

    @Test("The journal has the kinds, never what was waited for")
    func journal() async throws {
        let desk = AlertDesk()
        let requests = RequestLog()
        let harness = try make(FakePlanner([.setAlert(buildDone)]), desk, wiring: { $0.requestLog = requests })
        await harness.run(tellMe)
        // Another task's, whose line is not written yet.
        requests.add(RequestReport(model: "x"))
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.journal.records.count == 2 })
        #expect(harness.journal.details.last??.requests.isEmpty == true)
        #expect(harness.journal.actions == ["set_alert", "alert_fired text_appears"])
        #expect(harness.journal.outcomes(of: "set_alert") == ["ok: text_appears, tell"])
        #expect(harness.journal.records.last?.route == "alert")
        #expect(!"\(harness.journal.records)\(harness.journal.details)".contains("è comparso"))
    }

    @Test("What happened is known to the next turn, and no question or task left open is lost to it")
    func remembered() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(buildDone)], later: [])
        let harness = try make(planner, desk)
        await harness.run(tellMe)
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.events.lines.count == 2 })
        await harness.run("riassumi quello che si vede sullo schermo")
        #expect(planner.contexts.last??.contains("In Terminale è comparso «Build succeeded»") == true)
    }

    @Test("Already so when it was set: the owner is told when it happens again, not at once")
    func alreadySo() async throws {
        let desk = AlertDesk()
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        let planner = FakePlanner([.setAlert(buildDone)], outcome: .done(summary: "La build è già finita: ti avviso alla prossima."))
        let harness = try make(planner, desk)
        await harness.run(tellMe)
        guard case .set(_, isAlreadySo: true) = planner.alertAnswers.first else { Issue.record("\(planner.alertAnswers)"); return }
        #expect(await desk.looksAgain() && harness.session.alerts.count == 1)
        desk.windows.show(["Build succeeded", "Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.session.alerts.isEmpty })
    }

    @Test("A page that redraws itself loses its text for one look: nothing has gone away")
    func flicker() async throws {
        let desk = AlertDesk()
        let reads = Locked(0)
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.textDisappears("Compilazione in corso", app: "Terminale")))]), desk, wiring: { deps in
            deps.appWindows = Redrawing(desk.windows, reads)
        })
        await harness.run(tellMe)
        #expect(await eventually { reads.current > 12 } && harness.session.alerts.count == 1)
        reads.withLock { $0 = -1 }
        #expect(await eventually { harness.events.lines.last == "In Terminale non c'è più «Compilazione in corso»." })
    }

    /// Every other look finds nothing; all of them once the count is below zero.
    private final class Redrawing: AppWindowsReading {
        let windows: FakeAppWindows
        let reads: Locked<Int>
        init(_ windows: FakeAppWindows, _ reads: Locked<Int>) { (self.windows, self.reads) = (windows, reads) }
        func read(_ bundleID: String) async -> [AppWindowText]? {
            let isGone = reads.withLock { count -> Bool in
                guard count >= 0 else { return true }
                count += 1
                return count % 2 == 0
            }
            return isGone ? [] : await windows.read(bundleID)
        }
    }

    @Test("The text of an app that closes has gone with it")
    func closedApp() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.textDisappears("Compilazione in corso", app: "Terminale")))]), desk)
        await harness.run(tellMe)
        // No answer, and still running: nothing is known.
        desk.windows.show(nil, in: AlertDesk.terminal)
        #expect(await desk.looksAgain() && harness.session.alerts.count == 1)
        desk.quit(AlertDesk.terminal)
        #expect(await eventually { harness.session.alerts.isEmpty })
    }

    @Test("Two alerts at once: one line, and each is gone")
    func twoAtOnce() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.appQuits("Mail"))), .setAlert(PlannerAlert(.appOpens("Spotify")))]), desk)
        await harness.run("avvisami quando si chiude Mail e quando si apre Spotify")
        #expect(harness.session.alerts.count == 2)
        desk.apps.withLock { apps in
            apps.removeAll { $0 == AlertDesk.mail }
            apps.append(OpenApp(name: "Spotify", bundleID: "com.spotify.client"))
        }
        #expect(await eventually { harness.session.alerts.isEmpty })
        #expect(await eventually { harness.events.lines.suffix(2).joined(separator: " ").contains("L'app Mail si è chiusa.") })
        #expect(harness.events.lines.joined().contains("Si è aperta l'app Spotify."))
        #expect(harness.journal.actions.filter { $0.hasPrefix("alert_fired") }.sorted() == ["alert_fired app_opens", "alert_fired app_quits"])
    }

    @Test("A download that ends")
    func download() async throws {
        let desk = AlertDesk()
        desk.downloads.withLock { $0 = ["vecchio.pdf", "film.mp4.crdownload"] }
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.downloadFinishes(nil)))]), desk)
        await harness.run("quando finisce il download avvisami")
        #expect(await desk.looksAgain(\.downloadLooks) && harness.session.alerts.count == 1)
        desk.downloads.withLock { $0 = ["vecchio.pdf", "film.mp4"] }
        #expect(await eventually { harness.events.lines.last == "Il download è finito." })
    }

    @Test("At a time: with the owner's own words, however long the Mac slept")
    func time() async throws {
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.after(seconds: 600)))]))
        await harness.run("ricordami di chiamare Anna fra dieci minuti, se non richiama")
        harness.advance(seconds: 580)
        #expect(harness.session.alerts.count == 1)
        harness.advance(seconds: 20_000)
        #expect(await eventually { harness.events.lines.last?.contains("«ricordami di chiamare Anna fra dieci minuti, se non richiama»") == true })
    }

    @Test("Hours later, still nothing: it ends, and that is written")
    func expiry() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(buildDone)]), desk)
        await harness.run(tellMe)
        harness.advance(seconds: 3 * 3_600)
        #expect(await desk.looksAgain() && harness.session.alerts.count == 1)
        harness.advance(seconds: 3_600)
        #expect(await eventually { harness.session.alerts.isEmpty })
        #expect(await eventually { harness.events.lines.last?.contains("non aspetto più") == true })
        #expect(!harness.speaker.spoken.joined().contains("non aspetto più"))
    }

    @Test("Told while the screen is locked: said at once, written when it can be read")
    func locked() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.appQuits("Mail")))]), desk)
        await harness.run("avvisami quando si chiude Mail")
        desk.isLocked.withLock { $0 = true }
        desk.quit(AlertDesk.mail)
        #expect(await eventually { harness.speaker.spoken.last == "L'app Mail si è chiusa." })
        #expect(await desk.looksAgain(\.lockLooks) && harness.events.lines.count == 1)
        desk.isLocked.withLock { $0 = false }
        #expect(await eventually { harness.events.lines.last == "L'app Mail si è chiusa." })
    }

    @Test("In English")
    func english() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let desk = AlertDesk()
            let planner = FakePlanner([.setAlert(buildDone)])
            let harness = try make(planner, desk)
            await harness.run("let me know when the build is done")
            #expect(harness.events.lines == ["I’ll tell you when “Build succeeded” appears in Terminale."])
            desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
            #expect(await eventually { harness.events.lines.last == "“Build succeeded” has appeared in Terminale." })
        }
    }
}

@Suite("Standing alerts: carried out")
struct AlertActingTests {
    @Test("The owner's own sentence starts the turn, with the note that it has happened; nothing the model wrote")
    func acts() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(actOnBuild)], later: [.perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let harness = try make(planner, desk)
        let said = "quando finisce la build salva il documento e poi mandalo in stampa"
        await harness.run(said)
        #expect(harness.events.lines == ["Quando in Terminale compare «Build succeeded» faccio quello che mi hai chiesto."])
        #expect(harness.actor.performed.isEmpty && harness.session.alerts.map(\.text) == [said])
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await harness.events.waitForTurns(2))
        #expect(planner.runs.map(\.goal) == [said, said])
        #expect(planner.alreadyDone.last??.contains("è appena successo") == true)
        #expect(planner.alreadyDone.last??.contains("Build succeeded") == false)
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(harness.journal.records.last?.actions.first == "alert_fired text_appears" && harness.journal.outcomes(of: "set_alert") == ["ok: text_appears, act"])
        // Once, then it is gone.
        desk.windows.show(["Build succeeded", "Build succeeded"], in: AlertDesk.terminal)
        await harness.run("scorri giù")
        #expect(planner.runs.count == 2 && harness.session.alerts.isEmpty)
    }

    @Test("What the Mac can do by itself is done at once, with no model", arguments: [
        ("quando finisce la build apri Safari", AppLanguage.italian), ("when the build ends open Safari", .english),
    ])
    func instant(_ said: String, _ language: AppLanguage) async throws {
        try await AppLanguage.$forced.withValue(language) {
            let desk = AlertDesk()
            let planner = FakePlanner([.setAlert(actOnBuild)])
            let harness = try make(planner, desk)
            await harness.run(said)
            // Nothing of it was for then, although it ends with an order.
            #expect(harness.events.routes == [.planner] && harness.actor.performed.isEmpty)
            desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
            #expect(await harness.events.waitForTurns(2))
            guard case .open(let app)? = harness.actor.performed.first else { Issue.record("\(harness.actor.performed)"); return }
            #expect(app.lowercased() == "safari" && planner.runs.count == 1)
        }
    }

    @Test("What asks for a click still asks: having asked for it earlier approves nothing")
    func stillAsks() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(actOnBuild)], later: [.perform(PlannerSample.onElimina)])
        let harness = try make(planner, desk)
        await harness.run("quando finisce la build vai avanti con la pulizia")
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await harness.events.waitForTurns(2))
        #expect(harness.confirmer.asked.count == 1 && harness.actor.performed.isEmpty)
    }

    @Test("Behind a running task it waits for its turn")
    func queues() async throws {
        let desk = AlertDesk()
        let (started, release) = (Latch(), Latch())
        let planner = FakePlanner([.setAlert(actOnBuild)], later: [.call { started.signal(); await release.wait() }])
        let harness = try make(planner, desk)
        await harness.run("quando finisce la build apri Safari")
        let session = harness.session
        let task = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await started.wait()
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.session.alerts.isEmpty })
        #expect(await desk.looksAgain(\.lockLooks) && harness.events.records.count == 1)
        release.signal()
        await task.value
        #expect(await harness.events.waitForTurns(3))
        #expect(harness.actor.performed == [.open(app: "Safari")])
    }

    @Test("While the owner is using the mouse it waits for them to be done")
    func ownersHands() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(actOnBuild)]), desk)
        await harness.run("quando finisce la build apri Safari")
        harness.input.send(.userActivity)
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.lastInput } != nil })
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await desk.looksAgain(\.lockLooks) && harness.actor.performed.isEmpty)
        harness.advance(seconds: 2)
        #expect(await eventually { harness.actor.performed.count == 1 })
    }

    @Test("On a locked Mac nothing is done; too late, that is said")
    func locked() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.appQuits("Mail"), acts: true))]), desk)
        await harness.run("quando si chiude Mail apri Safari")
        desk.isLocked.withLock { $0 = true }
        desk.quit(AlertDesk.mail)
        #expect(await eventually { harness.session.alerts.isEmpty })
        #expect(await desk.looksAgain(\.lockLooks) && harness.actor.performed.isEmpty)
        harness.advance(seconds: 3_600)
        #expect(await eventually { harness.session.shared.withLock { $0.alerts.due.isEmpty } })
        desk.isLocked.withLock { $0 = false }
        #expect(await eventually { harness.events.lines.last?.contains("non ho potuto") == true })
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("«Basta» and the stop button drop what was waiting its turn, not what has yet to happen", arguments: [true, false])
    func stops(byWord: Bool) async throws {
        let desk = AlertDesk()
        let (started, release) = (Latch(), Latch())
        let planner = FakePlanner([.setAlert(actOnBuild), .setAlert(PlannerAlert(.appQuits("Mail")))], later: [.call { started.signal(); await release.wait() }])
        let harness = try make(planner, desk)
        await harness.run("quando finisce la build apri Safari, e avvisami quando si chiude Mail")
        let session = harness.session
        let task = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await started.wait()
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.session.alerts.count == 1 })
        if byWord { await session.handle(utterance: "basta") } else { session.cancel() }
        release.signal()
        await task.value
        #expect(harness.session.shared.withLock { $0.alerts.due.isEmpty })
        #expect(await desk.looksAgain() && harness.actor.performed.isEmpty && harness.session.alerts.count == 1)
    }

    @Test("In an app that is off limits only an app is opened")
    func excludedInFront() async throws {
        let desk = AlertDesk()
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), Sample.snapshot(app: "1Password", bundleID: "com.1password.1password")])
        let planner = FakePlanner([.setAlert(actOnBuild)], later: [.perform(PlannerSample.onSalva)])
        let harness = try make(planner, desk, reader: reader)
        await harness.run("quando finisce la build salva tutto e chiudi le finestre")
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await harness.events.waitForTurns(2))
        #expect(planner.runs.count == 1 && harness.actor.performed.isEmpty && harness.events.failures.count == 1)
    }

    @Test("What an alert leads to leaves no other that acts; it may tell")
    func nested() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(actOnBuild)], later: [
            .setAlert(PlannerAlert(.appQuits("Mail"), acts: true)), .setAlert(PlannerAlert(.appQuits("Mail"))),
        ])
        let harness = try make(planner, desk)
        await harness.run("quando finisce la build manda in stampa il documento e avvisami quando ha finito")
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await harness.events.waitForTurns(2))
        #expect(planner.alertAnswers[1] == .refused(.nested))
        guard case .set = planner.alertAnswers[2] else { Issue.record("\(planner.alertAnswers)"); return }
    }

    @Test("«Continua» after what an alert led to leaves none that acts either")
    func nestedAfterStop() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(actOnBuild)], later: [.setAlert(PlannerAlert(.appQuits("Mail"), acts: true))], outcome: .ask("Quale stampante?"))
        let harness = try make(planner, desk)
        await harness.run("quando finisce la build manda in stampa il documento")
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await harness.events.waitForTurns(2))
        await harness.run("quella dell'ufficio")
        #expect(Array(planner.alertAnswers.dropFirst()) == [.refused(.nested), .refused(.nested)])
    }
}
