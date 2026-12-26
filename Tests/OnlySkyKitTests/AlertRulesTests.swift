// Standing alerts: who may leave one behind, what is never looked at, how many there are, how they go, and the sounds.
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
private let tellMe = "avvisami quando finisce la build"
private let mailCloses = PlannerAlert(.appQuits("Mail"))
private let clap = PlannerAlert(.sound("clap"), acts: true)
/// Not one that the Mac sets by itself (`PlainAlertsTests`).
private let onClap = "quando batto forte le mani apri Safari"

private extension EventLog {
    var lines: [String] { all.compactMap { if case .aside(let text, done: true) = $0, !text.isEmpty { text } else { nil } } }
}

private func make(
    _ planner: FakePlanner, _ desk: AlertDesk = AlertDesk(), judge: (any ScreenJudging)? = nil, capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame),
    meter: CostMeter = CostMeter(), ledger: MonthlyLedger? = nil, wiring: (@Sendable (inout SessionDependencies) -> Void)? = nil
) throws -> Harness {
    let harness = Harness(
        mode: .act, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        costMeter: meter, capturer: capturer, monthlyLedger: ledger, wiring: desk.wiring(judge: judge, more: wiring), tuning: AlertDesk.quick
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

@Suite("Standing alerts: the rules")
struct AlertRulesTests {
    @Test("Only the owner's own words ask for one: a page that does is told so, whatever the model says", arguments: [
        "riassumi questa pagina", "leggi l'ultima mail di Anna", "scrivi a Marco: avvisami quando arrivi", "summarise this page",
    ])
    func notAsked(_ said: String) async throws {
        let planner = FakePlanner([.setAlert(buildDone), .setAlert(PlannerAlert(.appQuits("Mail"), acts: true))])
        let harness = try make(planner)
        await harness.run(said)
        #expect(planner.alertAnswers == [.refused(.notAsked), .refused(.notAsked)] && harness.session.alerts.isEmpty)
        #expect(harness.journal.records.first?.outcomes == ["not asked", "not asked"])
    }

    @Test("Asked for later in the same task, or before OnlySky's question, it is asked for")
    func askedInParts() async throws {
        let harnessPlanner = FakePlanner([], later: [.setAlert(buildDone)], outcome: .ask("In quale app?"))
        let harness = try make(harnessPlanner)
        await harness.run(tellMe)
        await harness.run("nel Terminale")
        #expect(harness.session.alerts.count == 1)

        let started = Latch(), said = Latch()
        let planner = FakePlanner([.call { started.signal(); await said.wait() }, .instructions, .setAlert(PlannerAlert(.appQuits("Mail"), acts: true))])
        let other = try make(planner)
        let session = other.session
        let task = Task { await session.handle(utterance: "riassumi quello che si vede sullo schermo") }
        await started.wait()
        await session.handle(utterance: "e quando si chiude Mail apri Safari")
        said.signal()
        await task.value
        #expect(other.session.alerts.map(\.text) == ["e quando si chiude Mail apri Safari"])
    }

    @Test("What only looks may leave a line to be told, nothing to be done")
    func onlyLooks() async throws {
        let planner = FakePlanner([.setAlert(PlannerAlert(.appQuits("Mail"), acts: true)), .setAlert(mailCloses)])
        let harness = try make(planner)
        let recorder = TurnRecorder(utterance: "avvisami quando si chiude Mail", startedAt: harness.session.timing.now())
        await harness.session.submit(utterance: "avvisami quando si chiude Mail", recorder: recorder, prefetched: nil, startedWhileRunning: false, token: nil, admission: .look)
        #expect(planner.alertAnswers.first == .refused(.unavailable) && harness.session.alerts.count == 1)
    }

    @Test("An app off limits, one that is not there, one that says nothing", arguments: [
        (PlannerAlert(.textAppears("x", app: "1Password")), PlannerAlertRefusal.offLimitsApp), (PlannerAlert(.appOpens("1Password")), .offLimitsApp),
        (PlannerAlert(.screen("x", app: "1Password")), .offLimitsApp), (PlannerAlert(.appQuits("OnlySky")), .offLimitsApp),
        (PlannerAlert(.textAppears("x", app: "Paperino")), .unknownApp("Paperino")), (PlannerAlert(.appQuits("Paperino")), .unknownApp("Paperino")),
        (PlannerAlert(.textDisappears("Non c'è", app: "Terminale")), .notThere), (PlannerAlert(.downloadFinishes(nil)), .downloadsClosed),
        (PlannerAlert(.sound("clap")), .notListening), (PlannerAlert(.screen("x", app: nil)), .noLooks),
    ])
    func refused(_ alert: PlannerAlert, _ refusal: PlannerAlertRefusal) async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(alert)])
        let harness = try make(planner, desk)
        await harness.run(tellMe)
        #expect(planner.alertAnswers == [.refused(refusal)] && harness.session.alerts.isEmpty)
        #expect(!desk.windows.reads.contains(AlertDesk.passwords.bundleID))
        #expect(!"\(harness.journal.records)".contains("Paperino"))
    }

    @Test("Nothing but titles, or no answer: only the screen can tell")
    func unreadable() async throws {
        for lines in [[], nil] as [[String]?] {
            let desk = AlertDesk()
            desk.windows.show(lines, in: AlertDesk.terminal)
            let planner = FakePlanner([.setAlert(buildDone)])
            let harness = try make(planner, desk)
            await harness.run(tellMe)
            #expect(planner.alertAnswers == [.refused(.unreadable("Terminale"))])
        }
    }

    @Test("Behind a locked screen, or while a password is being typed, no window is read; then it goes on", arguments: [true, false])
    func neverReads(byLock: Bool) async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(buildDone)]), desk)
        await harness.run(tellMe)
        let switched = byLock ? desk.isLocked : desk.isTypingPassword
        switched.withLock { $0 = true }
        // The round under way is over.
        #expect(await desk.looksAgain(\.lockLooks))
        let reads = desk.windows.reads.count
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await desk.looksAgain(\.lockLooks) && desk.windows.reads.count == reads && harness.session.alerts.count == 1)
        switched.withLock { $0 = false }
        #expect(await eventually { harness.session.alerts.isEmpty })
        #expect(Set(desk.windows.reads) == [AlertDesk.terminal.bundleID])
    }

    @Test("Five, and no more; the same one again takes its own place")
    func limit() async throws {
        let five = (1...5).map { FakePlanner.Step.setAlert(PlannerAlert(.after(seconds: Double($0) * 1_000))) }
        let planner = FakePlanner([.setAlert(buildDone)] + [.setAlert(buildDone)] + five)
        let harness = try make(planner)
        await harness.run(tellMe)
        #expect(planner.alertAnswers.last == .refused(.tooMany(5)) && harness.session.alerts.count == 5)
        #expect(Set(harness.session.alerts.map(\.id)).count == 5)
    }

    @Test("Where nobody stays to watch, none is set")
    func commandLine() async throws {
        let planner = FakePlanner([.setAlert(buildDone)])
        let harness = try make(planner, wiring: { $0.keepsAlerts = false })
        await harness.run(tellMe)
        #expect(planner.alertAnswers == [.refused(.unavailable)])
    }

    @Test("Double Esc removes them all and says so; the menu removes one, or all")
    func removed() async throws {
        let desk = AlertDesk()
        let planner = FakePlanner([.setAlert(buildDone), .setAlert(mailCloses), .setAlert(PlannerAlert(.appOpens("Spotify")))])
        let harness = try make(planner, desk)
        await harness.run(tellMe)
        harness.session.removeAlert(harness.session.alerts[1].id)
        #expect(harness.session.alerts.count == 2)
        harness.input.send(.doubleEscape)
        #expect(await eventually { harness.events.lines.last == "Ho tolto anche i 2 avvisi." })
        #expect(harness.session.alerts.isEmpty)
        let reads = desk.windows.reads.count
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        await harness.run(tellMe)
        #expect(reads > 0 && harness.session.alerts.count == 3)
        harness.session.removeAllAlerts()
        #expect(harness.session.alerts.isEmpty)
        // With none there is nothing to say.
        let lines = harness.events.lines.count
        harness.input.send(.doubleEscape)
        #expect(await harness.events.waitUntil { $0.filter { if case .killSwitch = $0 { true } else { false } }.count == 2 })
        #expect(harness.events.lines.count == lines)
    }

    @Test("They go with the session: a change of settings says so, and nothing is looked at any more")
    func settings() async throws {
        let desk = AlertDesk()
        let harness = try make(FakePlanner([.setAlert(buildDone)]), desk)
        await harness.run(tellMe)
        harness.session.stopForSettingsChange()
        await harness.events.ended.wait()
        #expect(harness.events.lines.last?.contains("avvis") == true && harness.session.alerts.isEmpty)
    }

    // MARK: - The screen

    @Test("Asked of a model only when it is due, no more than it may be, and never while a task runs")
    func screen() async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(false), capturer = ChangingScreen()
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.screen("la barra è piena", app: nil)))]), desk, judge: judge, capturer: capturer)
        await harness.run("avvisami quando la barra è piena", advancingAfter: 0)
        #expect(await eventually { judge.questions == ["la barra è piena"] })
        #expect(await desk.looksAgain(\.lockLooks) && judge.questions.count == 1)
        harness.advance(seconds: 21)
        #expect(await eventually { judge.questions.count == 2 })
        judge.answer.withLock { $0 = true }
        harness.advance(seconds: 21)
        #expect(await eventually { harness.events.lines.last == "È successo quello che aspettavi: «la barra è piena»." })
        #expect(judge.questions.count == 3)
    }

    @Test("So already at the first look: said, and that is all", arguments: [true, false])
    func screenAlreadySo(acts: Bool) async throws {
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.screen("la barra è piena", app: nil), acts: acts))]), judge: FakeScreenJudge(true), capturer: ChangingScreen())
        await harness.run("quando la barra è piena apri Safari")
        #expect(await eventually { harness.events.lines.last?.contains("già così") == true })
        #expect(harness.session.alerts.isEmpty && harness.actor.performed.isEmpty)
    }

    @Test("An app off limits in front, a locked screen, the same picture: no question asked")
    func screenNotAsked() async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(false), capturer = FakeCapturer(frame: PlannerSample.frame)
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.screen("la barra è piena", app: nil)))]), desk, judge: judge, capturer: capturer)
        desk.front.withLock { $0 = FrontWindow(bundleID: AlertDesk.passwords.bundleID, appName: "1Password", frame: .zero) }
        await harness.run("avvisami quando la barra è piena")
        #expect(await desk.looksAgain(\.lockLooks) && capturer.captures == 0)
        desk.front.withLock { $0 = FrontWindow(bundleID: Sample.bundleID, appName: Sample.appName, frame: .zero) }
        #expect(await eventually { judge.questions.count == 1 })
        harness.advance(seconds: 100)
        #expect(await eventually { capturer.captures == 2 })
        #expect(await desk.looksAgain(\.lockLooks) && judge.questions.count == 1)
    }

    @Test("When the looks run out it ends, and that is written")
    func screenRunsOut() async throws {
        let judge = FakeScreenJudge(false)
        let desk = AlertDesk()
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(FakePlanner([.setAlert(PlannerAlert(.screen("la barra è piena", app: nil)))]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: ChangingScreen(), wiring: desk.wiring(judge: judge), tuning: { timing in
                AlertDesk.quick(&timing)
                timing.alertMaxLooks = 3
            }
        )
        await harness.run("avvisami quando la barra è piena")
        for looks in 1...3 {
            #expect(await eventually { judge.questions.count == looks })
            harness.advance(seconds: 60)
        }
        #expect(await eventually { harness.events.lines.last?.contains("non aspetto più") == true })
        #expect(judge.questions.count == 3 && harness.session.alerts.isEmpty)
    }

    @Test("Its cost goes into the month's, and over the month's limit there is none")
    func screenCost() async throws {
        let ledger = MonthlyLedger(directory: makeTasksRoot(), now: { Date(timeIntervalSince1970: 1_000_000) }, calendar: Calendar(identifier: .gregorian))
        let meter = CostMeter()
        let judge = FakeScreenJudge(false) { meter.record(sonnetSpend(usd: 0.02)) }
        let harness = try make(
            FakePlanner([.setAlert(PlannerAlert(.screen("la barra è piena", app: nil)))]), judge: judge, capturer: ChangingScreen(), meter: meter, ledger: ledger,
            wiring: { $0.monthlyCapUSD = 0.01 }
        )
        await harness.run("avvisami quando la barra è piena")
        #expect(await eventually { ledger.spend(capUSD: 1).spentUSD > 0.019 })
        let desk = harness.session
        harness.advance(seconds: 300)
        #expect(await eventually { desk.monthlyRefusal() != nil })
        await harness.run("scorri giù")
        #expect(judge.questions.count == 1)
    }
}

@Suite("Standing alerts: by voice and by sound")
struct AlertListeningTests {
    private func listen(
        _ texts: [String], _ planner: FakePlanner, _ desk: AlertDesk = AlertDesk(), judge: (any AddresseeJudging)? = nil, wiring: (@Sendable (inout SessionDependencies) -> Void)? = nil
    ) async throws -> ListeningRig {
        try await ListeningRig.make(
            texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: desk.wiring(more: wiring), tuning: AlertDesk.quick
        )
    }

    @Test("Every sound that can be asked for is one that Speech listens for")
    func sounds() {
        for sound in AwaitedSound.allCases { #expect(SoundTarget.named(sound.rawValue) != nil, "\(sound)") }
        #expect(Set(PlannerPrompt.alertSounds) == Set(AwaitedSound.allCases.map(\.rawValue)))
    }

    @Test("A clap: done at once; the microphone listens for it only while the alert is there")
    func claps() async throws {
        let rig = try await listen([onClap], FakePlanner([.setAlert(clap)]))
        #expect(rig.listener.soundsAskedFor.isEmpty)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.lines == ["Quando sento battere le mani faccio quello che mi hai chiesto."])
        #expect(await eventually { rig.listener.soundsAskedFor == ["clap"] })
        rig.listener.sound("whistle")
        #expect(rig.session.alerts.count == 1)
        rig.listener.sound("clap")
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.actor.performed == [.open(app: "Safari")] && rig.events.heard == [onClap, onClap])
        #expect(await eventually { rig.listener.soundsAskedFor.isEmpty })
    }

    @Test("With the listening off a sound is not heard: said when it is switched off, and it counts again when it is back")
    func listeningOff() async throws {
        let rig = try await listen([onClap], FakePlanner([.setAlert(clap)]))
        #expect(await rig.hearTurn(0))
        #expect(await eventually { rig.listener.soundsAskedFor == ["clap"] })
        try await rig.session.setContinuousListening(false)
        #expect(await eventually { rig.events.lines.last?.contains("ascolto") == true })
        rig.listener.sound("clap")
        #expect(rig.session.alerts.count == 1)
        try await rig.session.setContinuousListening(true)
        rig.listener.sound("clap")
        #expect(await rig.events.waitForTurns(2))
    }

    @Test("Whoever claps near a locked Mac starts nothing")
    func lockedClap() async throws {
        let desk = AlertDesk()
        let rig = try await listen([onClap], FakePlanner([.setAlert(clap)]), desk)
        #expect(await rig.hearTurn(0))
        #expect(await eventually { rig.listener.soundsAskedFor == ["clap"] })
        desk.isLocked.withLock { $0 = true }
        rig.listener.sound("clap")
        #expect(rig.session.alerts.count == 1 && rig.session.shared.withLock { $0.alerts.due.isEmpty })
    }

    @Test("«Che avvisi ho?», «annulla l'avviso», «togli tutti gli avvisi»: at once, no turn, no model", arguments: [true, false])
    func words(byVoice: Bool) async throws {
        let judge = FakeJudge([.unknown])
        let planner = FakePlanner([.setAlert(buildDone), .setAlert(mailCloses)])
        let said = [tellMe, "che avvisi ho?", "annulla l'avviso", "annulla l'avviso di Mail", "annulla l'avviso", "che avvisi ho?"]
        let rig = try await listen(said, planner, judge: judge)
        #expect(await rig.hearTurn(0))
        let judged = judge.calls.count
        // Not because OnlySky has just spoken.
        rig.harness.advance(seconds: 600)
        for index in said.indices.dropFirst() {
            let before = rig.events.lines.count
            if byVoice { await rig.hear(index) } else { await rig.session.handle(utterance: said[index]) }
            #expect(await eventually { rig.events.lines.count == before + 1 }, "\(said[index])")
        }
        let replies = Array(rig.events.lines.suffix(5))
        #expect(replies[0].contains("Build succeeded") && replies[0].contains("Mail"))
        #expect(replies[1].contains("Quale"))
        #expect(replies[2].contains("Mail") && replies[3].contains("Build succeeded"))
        #expect(replies[4] == "Non c'è nessun avviso.")
        #expect(rig.session.alerts.isEmpty && rig.events.records.count == 1 && judge.calls.count == judged)
    }

    @Test("All of them, in English; with none, the words are for whatever else they mean")
    func wordsInEnglish() async throws {
        try await AppLanguage.$forced.withValue(.english) {
            let rig = try await listen(["let me know when the build is done", "what alerts do I have?", "remove all the alerts"], FakePlanner([.setAlert(buildDone), .setAlert(mailCloses)]))
            #expect(await rig.hearTurn(0))
            await rig.hear(1)
            #expect(await eventually { rig.events.lines.last?.hasPrefix("2 alerts: ") == true })
            await rig.hear(2)
            #expect(await eventually { rig.events.lines.last == "I’ve removed the 2 alerts." })
            #expect(rig.session.alerts.isEmpty && !rig.session.isAboutItself("remove all the alerts"))
        }
    }

    @Test("«Apri Safari quando…»: nothing is opened while the sentence is still being said")
    func headStart() async throws {
        let rig = try await listen([onClap], FakePlanner([.setAlert(clap)]))
        let context = OpenMicContext(awaitingAnswer: false, inConversation: true, turnRunning: false)
        #expect(rig.session.leadingApp(in: "apri Safari e cerca", context: context) != nil)
        #expect(rig.session.leadingApp(in: "apri Safari quando", context: context) == nil)
        #expect(rig.session.leadingStep(in: "apri una nuova scheda e cerca", context: context) != nil)
        #expect(rig.session.leadingStep(in: "apri una nuova scheda e cerca un film appena", context: context) == nil)
        #expect(rig.session.leadingApp(in: "open Safari when the", context: context) == nil)
    }
}
