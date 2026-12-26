// Continuous listening (no wake word): every sentence heard is a candidate command. A fake listener feeds
// sentences, a scripted transcriber names them, Core's real open-microphone filter sorts them, a fake
// addressee judge settles the doubtful ones.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("Continuous listening")
struct ContinuousListeningTests {
    // Sentences and what Core's filter says of them (with nobody waiting for an answer).
    static let command = "scorri giù"                                   // .command, instant
    static let noise = "Grazie a tutti"                                 // .ignore(.filler)
    static let chatter = "Pronto chi parla"                             // .ignore(.notARequest)
    static let doubtful = "vorrei il documento di ieri"                 // .unsure, executor
    static let doubtfulOnScreen = "premi Salva?"                        // .unsure, a label on screen
    static let likely = "Cerca un regalo su Amazon"                     // .likelyCommand, executor
    static let likelyOnScreen = "premi Salva"                           // .likelyCommand, a label on screen

    // MARK: - On and off

    @Test("On starts the listener (status starting → on); off releases the microphone; twice on starts once")
    func onAndOff() async throws {
        let rig = try await ListeningRig.make([Self.command])
        #expect(rig.session.isContinuousListening)
        #expect(rig.session.continuousListeningStatus == .on)
        try await rig.session.setContinuousListening(true)
        #expect(rig.listener.calls == [.start])

        try await rig.session.setContinuousListening(false)
        #expect(!rig.session.isContinuousListening)
        #expect(!rig.listener.isStarted)
        #expect(rig.listener.calls == [.start, .stop])
        #expect(await rig.events.waitUntil { _ in rig.events.listeningStatuses == [.starting, .on, .off] })
        #expect(rig.listener.prepareCount == 0)
    }

    @Test("Off and at once on again: the queued release runs first, so the new listening session survives")
    func offThenOnAtOnce() async throws {
        let rig = try await ListeningRig.make([Self.command])
        rig.session.turnOffContinuousListening(reason: nil)
        try await rig.session.setContinuousListening(true)
        #expect(rig.listener.calls == [.start, .stop, .start])
        #expect(rig.listener.isStarted)
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.session.continuousListeningStatus == .on)
        #expect(await rig.hearTurn(0))
    }

    @Test("Status and ignored lines for logs: Italian, the transcript never repeated")
    func eventLines() {
        #expect(SessionEventText.line(for: .continuousListening(.on), mode: .act) == "ascolto continuo: attivo")
        #expect(SessionEventText.line(for: .continuousListening(.off), mode: .act) == "ascolto continuo: spento")
        #expect(SessionEventText.line(for: .continuousListening(.starting), mode: .act) == "ascolto continuo: in avvio")
        #expect(SessionEventText.line(for: .continuousListening(.failed("x")), mode: .act) == "ascolto continuo: non attivo — x")
        #expect(SessionEventText.line(for: .ignoredSpeech("«segreto» — r"), mode: .act) == "ascolto continuo: frase ignorata")
        #expect(LiveComposition.continuousListeningDownloadDescription == VADContinuousListener.modelDownloadDescription)
    }

    @Test("Model not on disk: the listener's readable error is thrown, status .failed, nothing downloaded")
    func modelMissing() async throws {
        let listener = FakeListener(startError: ContinuousListeningError.modelNotDownloaded)
        let rig = try await ListeningRig.make([], listener: listener, switchOn: false)
        await #expect(throws: ContinuousListeningError.modelNotDownloaded) {
            try await rig.session.setContinuousListening(true)
        }
        let message = Messages.listeningNotStarted(ContinuousListeningError.modelNotDownloaded)
        #expect(message.contains("modello per l'ascolto continuo non scaricato"))
        #expect(rig.session.continuousListeningStatus == .failed(message))
        #expect(!rig.session.isContinuousListening)
        #expect(listener.prepareCount == 0)
        #expect(await rig.events.waitUntil { _ in rig.events.listeningStatuses == [.starting, .failed(message)] })
        // Off from .failed just clears it.
        try await rig.session.setContinuousListening(false)
        #expect(rig.session.continuousListeningStatus == .off)
    }

    @Test("No listener, or the voice not ready: a readable error and .failed, the microphone untouched")
    func unavailable() async throws {
        let harness = Harness()
        try harness.session.start()
        _ = await eventually { harness.session.voiceStatus == .ready }
        await #expect(throws: ContinuousListeningUnavailable(message: Messages.listeningUnavailable)) {
            try await harness.session.setContinuousListening(true)
        }
        #expect(harness.session.continuousListeningStatus == .failed(Messages.listeningUnavailable))

        // Voice still preparing (the session's voice was never prepared).
        let listener = FakeListener()
        let preparing = Harness(continuousListener: listener)
        await #expect(throws: ContinuousListeningUnavailable(message: Messages.listeningVoicePreparing)) {
            try await preparing.session.setContinuousListening(true)
        }
        #expect(listener.calls.isEmpty)
    }

    @Test("A stopped session ignores the switch")
    func afterStop() async throws {
        let rig = try await ListeningRig.make([], switchOn: false)
        rig.session.stop()
        try await rig.session.setContinuousListening(true)
        #expect(rig.listener.calls.isEmpty)
    }

    // MARK: - Sentences

    @Test("A command runs as a normal turn, journaled as the utterance (no judge asked)")
    func commandRuns() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make([Self.command], judge: judge)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.heard == [Self.command])
        #expect(rig.events.routes.map(\.name) == ["instant"])
        #expect(rig.harness.journal.records.map(\.utterance) == [Self.command])
        #expect(judge.calls.isEmpty)
        #expect(rig.events.ignoredSpeech.isEmpty)
    }

    @Test("Sentences are transcribed in order, one at a time")
    func inOrderOneAtATime() async throws {
        let hold = Latch()
        let rig = try await ListeningRig.make([Self.noise, Self.chatter, Self.noise], holds: [0: hold])
        rig.listener.hear(0)
        rig.listener.hear(1)
        rig.listener.hear(2)
        #expect(await eventually { rig.script.order == [0] })
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.script.order == [0])
        hold.signal()
        #expect(await rig.events.waitUntil { _ in rig.events.ignoredSpeech.count == 3 })
        #expect(rig.script.order == [0, 1, 2])
        #expect(rig.script.maxActive == 1)
        #expect(rig.events.ignoredSpeech == [
            Messages.ignoredSpeech(Self.noise, Messages.ignored(.filler)),
            Messages.ignoredSpeech(Self.chatter, Messages.ignored(.notARequest)),
            Messages.ignoredSpeech(Self.noise, Messages.ignored(.filler)),
        ])
    }

    @Test("More than 3 sentences waiting: the oldest waiting one is dropped")
    func backlogDropsOldest() async throws {
        let hold = Latch()
        let rig = try await ListeningRig.make(Array(repeating: Self.noise, count: 5), holds: [0: hold])
        rig.listener.hear(0)
        #expect(await eventually { rig.script.order == [0] })
        for index in 1...4 { rig.listener.hear(index) }
        let waiting = {
            rig.session.shared.withLock { $0.openMic.backlog.map { Int($0.segment.samples[0]) } }
        }
        #expect(await eventually { waiting() == [2, 3, 4] })
        hold.signal()
        #expect(await rig.events.waitUntil { _ in rig.events.ignoredSpeech.count == 4 })
        #expect(rig.script.order == [0, 2, 3, 4])
    }

    @Test("Ignored speech: shown on the HUD only (clipped to 80 + reason); no journal, no turn, no memory, no model")
    func ignoredStaysLocal() async throws {
        let long = "Ciao amore, ci vediamo domani alle otto davanti al cinema in centro, porta anche tua sorella"
        let judge = FakeJudge([.forAssistant])
        let executor = FakeExecutor(lines: ["done"])
        let rig = try await ListeningRig.make([long, Self.noise], judge: judge, executor: executor)
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearIgnored(1))

        let first = try #require(rig.events.ignoredSpeech.first)
        #expect(first == Messages.ignoredSpeech(long, Messages.ignored(.notARequest)))
        #expect(first.hasPrefix("«\(TurnMemory.clip(long, 80))» — "))
        #expect(TurnMemory.clip(long, 80).count == 80)
        #expect(rig.events.ignoredSpeech[1] == Messages.ignoredSpeech(Self.noise, Messages.ignored(.filler)))
        #expect(rig.harness.journal.records.isEmpty)
        #expect(rig.events.records.isEmpty)
        #expect(rig.events.heard.isEmpty)
        #expect(rig.session.memoryContext(now: rig.harness.clock.current) == nil)
        #expect(executor.calls == 0)
        #expect(judge.calls.isEmpty)
        // A log-like line never repeats the transcript.
        let line = SessionEventText.line(for: .ignoredSpeech(first), mode: .dryRun)
        #expect(!line.contains("amore"))
    }

    // MARK: - Doubtful sentences

    @Test("Unsure, but a label on screen takes it locally: runs without asking the judge")
    func unsureOnScreenRunsLocally() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make([Self.doubtfulOnScreen], judge: judge)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.routes.map(\.name) == ["element"])
        #expect(judge.calls.isEmpty)
    }

    @Test("Unsure: the judge decides, with the turn-memory note; only «for the assistant» runs")
    func unsureAsksTheJudge() async throws {
        for verdict in [AddresseeVerdict.forAssistant, .notForAssistant, .unknown] {
            let judge = FakeJudge([verdict])
            let rig = try await ListeningRig.make([Self.doubtful], judge: judge)
            await rig.harness.run(Self.command)
            await rig.hear(0)
            #expect(judge.calls.map(\.transcript) == [Self.doubtful])
            let note = try #require(judge.calls.first?.recentTurns)
            #expect(note.contains(Self.command))
            if verdict == .forAssistant {
                #expect(await rig.events.waitForTurns(2))
                #expect(rig.harness.journal.records.map(\.utterance) == [Self.command, Self.doubtful])
                #expect(rig.events.ignoredSpeech.isEmpty)
            } else {
                // Events reach the test on a task of their own.
                #expect(await eventually { !rig.events.ignoredSpeech.isEmpty })
                #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(Self.doubtful, Messages.ignoredNotSure)])
                #expect(rig.harness.journal.records.count == 1)
            }
        }
    }

    @Test("Unsure with no judge configured: ignored, it was not sure")
    func unsureWithoutJudge() async throws {
        let rig = try await ListeningRig.make([Self.doubtful])
        #expect(await rig.hearIgnored(0))
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(Self.doubtful, Messages.ignoredNotSure)])
        #expect(rig.events.records.isEmpty)
    }

    @Test("Likely command: a label on screen runs it locally; else only a clear «not for the assistant» drops it")
    func likelyCommand() async throws {
        let local = FakeJudge([.notForAssistant])
        let onScreen = try await ListeningRig.make([Self.likelyOnScreen], judge: local)
        #expect(await onScreen.hearTurn(0))
        #expect(onScreen.events.routes.map(\.name) == ["element"])
        #expect(local.calls.isEmpty)

        for verdict in [AddresseeVerdict.forAssistant, .unknown] {
            let judge = FakeJudge([verdict])
            let rig = try await ListeningRig.make([Self.likely], judge: judge)
            #expect(await rig.hearTurn(0))
            #expect(judge.calls.map(\.transcript) == [Self.likely])
            #expect(rig.harness.journal.records.map(\.utterance) == [Self.likely])
        }

        let refusing = FakeJudge([.notForAssistant])
        let refused = try await ListeningRig.make([Self.likely], judge: refusing)
        #expect(await refused.hearIgnored(0))
        #expect(refused.events.ignoredSpeech == [Messages.ignoredSpeech(Self.likely, Messages.ignoredNotSure)])
        #expect(refused.events.records.isEmpty)

        // No judge configured: as unknown, it runs.
        let unjudged = try await ListeningRig.make([Self.likely])
        #expect(await unjudged.hearTurn(0))
    }

    @Test("Rate guard: 20 judge calls per rolling minute, 12 for sentences that are no likely order; beyond, both are ignored")
    func rateGuard() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make(Array(repeating: Self.doubtful, count: 14) + Array(repeating: Self.likely, count: 9), judge: judge)
        for index in 0..<12 {
            #expect(await rig.hearIgnored(index))
            rig.harness.advance(seconds: 1)
        }
        #expect(judge.calls.count == 12)
        #expect(await rig.hearIgnored(12))
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(Self.doubtful, Messages.ignoredRateLimited))
        // The room has used up its share: the owner's likely orders are still judged.
        for index in 14..<22 {
            #expect(await rig.hearIgnored(index))
            #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(Self.likely, Messages.ignoredNotSure))
        }
        #expect(judge.calls.count == 20)
        // Over the whole guard a likely one is ignored too, not run.
        #expect(await rig.hearIgnored(22))
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(Self.likely, Messages.ignoredRateLimited))
        #expect(judge.calls.count == 20)
        #expect(rig.events.records.isEmpty)
        // A minute after the first call the guard lets one through again.
        rig.harness.advance(seconds: 49)
        #expect(await rig.hearIgnored(13))
        #expect(judge.calls.count == 21)
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(Self.doubtful, Messages.ignoredNotSure))
    }

    // MARK: - While a turn runs

    @Test("During a confirmation «conferma» is dropped as an approval (nothing spoken approves); with no judge a likely instruction is dropped; «stop» cancels it like today")
    func onlyStopWordsDuringATurn() async throws {
        let rig = try await ListeningRig.make(
            ["conferma", Self.command, "stop"], mode: .act, confirm: true, holdConfirmation: true
        )
        let turn = Task { await rig.session.handle(utterance: "clicca Invia") }
        await rig.harness.confirmer.entered.wait()

        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearIgnored(1))
        // While a turn runs a grammar command is only likely for the running task; with no judge it is dropped.
        #expect(rig.events.ignoredSpeech == [
            Messages.ignoredSpeech("conferma", Messages.ignoredDuringConfirmation),
            Messages.ignoredSpeech(Self.command, Messages.ignoredNotSure),
        ])
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.confirmer.asked.count == 1)
        #expect(rig.events.records.isEmpty)

        #expect(await rig.hearTurn(2))
        await turn.value
        #expect(await rig.events.waitForTurns(2))
        rig.harness.confirmer.release?.signal()
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.map(\.route) == ["element", "stop"])
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(rig.harness.journal.records.map(\.utterance) == ["clicca Invia", "stop"])
    }

    /// The panel says so (`ApprovalModel.sayStopText`).
    @Test("The words the panel gives withdraw it: the turn that asked is over, and a click that comes after them does nothing", arguments: ["ferma", "stop"])
    func stopUnderPanel(word: String) async throws {
        let rig = try await ListeningRig.make([word], mode: .act, confirm: true, holdConfirmation: true)
        let turn = Task { await rig.session.handle(utterance: "clicca Invia") }
        await rig.harness.confirmer.entered.wait()
        #expect(await rig.hearTurn(0))
        // Not answered: the turn does not wait for it.
        #expect(await finishes(turn))
        rig.harness.confirmer.release?.signal()
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("With only a background task running «annulla» is not Undo and not a stop: ignored; «stop» stops the task as today")
    func backgroundOnly() async throws {
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let rig = try await ListeningRig.make(
            ["annulla", "stop"], mode: .act,
            escalation: testEscalation(nil, runner: testRunner(launcher, tasksRoot: root))
        )
        await rig.harness.run(BackgroundTaskTests.request)
        #expect(rig.session.state == .background)
        #expect(await rig.hearIgnored(0))
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech("annulla", Messages.ignoredWhileRunning)])
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.events.records.count == 1)

        #expect(await rig.hearTurn(1))
        #expect(rig.harness.journal.records.contains { $0.route == "stop" })
        #expect(await rig.events.waitUntil { _ in rig.events.spoken.contains(Messages.backgroundCancelled) })
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("A turn that starts while the judge is thinking wins: the judged sentence is ignored, even if it was for OnlySky")
    func turnStartedDuringJudgement() async throws {
        let hold = Latch()
        let judge = FakeJudge([.forAssistant], hold: hold)
        let rig = try await ListeningRig.make([Self.doubtful], judge: judge, mode: .act, confirm: true, holdConfirmation: true)
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        let turn = Task { await rig.session.handle(utterance: "clicca Invia") }
        await rig.harness.confirmer.entered.wait()
        hold.signal()
        #expect(await rig.events.waitUntil { _ in rig.events.ignoredSpeech.count == 1 })
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(Self.doubtful, Messages.ignoredWhileRunning)])
        rig.session.cancel()
        await turn.value
        rig.harness.confirmer.release?.signal()
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.harness.journal.records.map(\.utterance) == ["clicca Invia"])
        #expect(rig.harness.actor.performed.isEmpty)
    }

    // MARK: - Its own voice

    @Test("Muted while OnlySky speaks and 300 ms after; its own words heard within 5 s are dropped")
    func muteAndOwnVoice() async throws {
        let question = "Quale documento?"
        let executor = FakeExecutor(lines: ["ask \"\(question)\""])
        let rig = try await ListeningRig.make([question, question], mode: .act, executor: executor)
        rig.harness.speaker.onSpeak.withLock { [listener = rig.listener] hook in
            hook = { listener.note(.spoke($0)) }
        }
        await rig.session.handle(utterance: Sample.modelUtterance)
        #expect(await rig.events.waitForTurns(1))
        #expect(await eventually { rig.listener.calls.contains(.mute(false)) })
        #expect(rig.listener.calls == [.start, .mute(true), .spoke(question), .mute(false)])
        #expect(rig.harness.sleeps.current.contains(300))

        // Within 5 s: its own question is not taken for the answer (it would be a command now).
        await rig.hear(0)
        #expect(rig.events.records.count == 1)
        #expect(rig.events.ignoredSpeech.isEmpty)

        // Later, the same words are the owner's.
        rig.harness.advance(seconds: 6)
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.journal.records.map(\.utterance) == [Sample.modelUtterance, question])
    }

    @Test("A long speech: its words stay OnlySky's own for 5 s after it ENDS, not after it starts")
    func ownVoiceAfterLongSpeech() async throws {
        let line = "Apro la posta adesso"
        let rig = try await ListeningRig.make([line])
        rig.harness.speaker.onSpeak.withLock { [harness = rig.harness] hook in
            hook = { _ in harness.advance(seconds: 4) }   // a 4 s speech
        }
        rig.session.say(line)
        #expect(await eventually { rig.listener.calls.contains(.mute(false)) })
        rig.harness.advance(seconds: 2.5)   // 6.8 s after it started, 2.8 s after it ended
        await rig.hear(0)
        #expect(rig.events.ignoredSpeech.isEmpty)
        #expect(rig.events.records.isEmpty)
    }

    @Test("Overlapping speech: muted before each, unmuted once, after the last one ends")
    func overlappingSpeech() async throws {
        let rig = try await ListeningRig.make([])
        rig.session.say("uno")
        rig.session.say("due")
        #expect(await eventually { rig.listener.calls.contains(.mute(false)) })
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.listener.calls == [.start, .mute(true), .mute(true), .mute(false)])
        #expect(rig.harness.speaker.spoken.sorted() == ["due", "uno"])
    }

    @Test("Not listening: speech mutes nothing, but still counts as OnlySky's own voice")
    func speechWhileOff() async throws {
        let rig = try await ListeningRig.make(["Apro la posta adesso"], switchOn: false)
        rig.session.say("Apro la posta adesso")
        #expect(await eventually { rig.harness.speaker.spoken == ["Apro la posta adesso"] })
        try await rig.session.setContinuousListening(true)
        await rig.hear(0)
        #expect(rig.events.ignoredSpeech.isEmpty)
        #expect(rig.events.records.isEmpty)
        #expect(!rig.listener.calls.contains(.mute(true)))
    }

    @Test("Right after OnlySky asked (within 60 s) any sentence is the answer; later it is judged again")
    func answerWindow() async throws {
        let answer = "quello di ieri"   // .unsure when nobody asked
        for (gap, answered) in [(30.0, true), (61.0, false)] {
            let judge = FakeJudge([.notForAssistant])
            let executor = FakeExecutor(lines: ["ask \"Quale documento?\""])
            let rig = try await ListeningRig.make([answer], judge: judge, mode: .act, executor: executor)
            await rig.session.handle(utterance: Sample.modelUtterance)
            #expect(await rig.events.waitForTurns(1))
            rig.harness.advance(seconds: gap)
            if answered {
                #expect(await rig.hearTurn(0))
                #expect(judge.calls.isEmpty)
                #expect(rig.events.routes.map(\.name) == ["executor", "planner"])
            } else {
                #expect(await rig.hearIgnored(0))
                #expect(judge.calls.map(\.transcript) == [answer])
            }
        }
    }

    // MARK: - Off

    @Test("«smetti di ascoltare» switches listening off and says so; no turn")
    func stopListeningPhrase() async throws {
        let rig = try await ListeningRig.make(["smetti di ascoltare"])
        await rig.hear(0)
        #expect(await eventually { rig.listener.calls == [.start, .stop] })
        #expect(!rig.session.isContinuousListening)
        #expect(await rig.events.waitUntil { _ in rig.events.spoken == [Messages.listeningOffBySpeech] })
        #expect(await eventually { rig.harness.speaker.spoken == [Messages.listeningOffBySpeech] })
        #expect(rig.events.listeningStatuses.last == .off)
        #expect(rig.events.records.isEmpty)
    }

    @Test("Double Escape stops the turn AND switches listening off; the HUD says so")
    func doubleEscape() async throws {
        let rig = try await ListeningRig.make([], mode: .act, confirm: true, holdConfirmation: true)
        let turn = Task { await rig.session.handle(utterance: "clicca Invia") }
        await rig.harness.confirmer.entered.wait()
        rig.harness.input.send(.doubleEscape)
        await turn.value
        rig.harness.confirmer.release?.signal()
        #expect(await eventually { rig.listener.calls == [.start, .stop] })
        #expect(!rig.session.isContinuousListening)
        #expect(await rig.events.waitUntil { _ in rig.events.skips.contains(Messages.listeningOffByEscape) })
        #expect(rig.events.listeningStatuses.last == .off)
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.journal.records.first?.error == Messages.cancelled)
    }

    @Test("Session.stop() switches listening off and releases the microphone")
    func sessionStop() async throws {
        let rig = try await ListeningRig.make([])
        rig.session.stop()
        #expect(await eventually { rig.listener.calls == [.start, .stop] })
        await rig.events.ended.wait()
        #expect(rig.events.listeningStatuses == [.starting, .on, .off])
    }

    @Test("The capture ends on its own and none of the quick tries takes it back: said once, still wanted; switched off, microphone released")
    func captureEnds() async throws {
        let rig = try await ListeningRig.make([Self.command])
        rig.listener.startError.withLock { $0 = ContinuousListeningError.modelNotReady }
        rig.listener.endOnItsOwn()
        #expect(await rig.events.waitUntil { _ in rig.events.voiceNotices == [Messages.listeningLost] })
        #expect(rig.events.listeningStatuses == [.starting, .on, .starting])
        #expect(!rig.session.isContinuousListening)
        let tries = SessionTiming.live.listeningRetryMs.map { _ in FakeListener.Call.start }
        #expect(await eventually { rig.listener.calls == [.start] + tries })
        try await rig.session.setContinuousListening(false)
        #expect(rig.listener.calls == [.start] + tries + [.stop])
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.listener.calls.count == tries.count + 2)
    }

    // MARK: - Push-to-talk

    @Test("Push-to-talk while listening: the microphone is handed over and back; the utterance skips the filter")
    func pushToTalk() async throws {
        let listener = FakeListener()
        let audioLog = Locked<[String]>([])
        let rig = try await ListeningRig.make([], pushToTalkText: Self.noise, listener: listener)
        let audio = rig.harness.audio
        listener.onCall.withLock { hook in
            hook = { call in
                if case .pushToTalk(let active) = call {
                    audioLog.withLock { $0.append("\(active) starts=\(audio.startCount) stops=\(audio.stopCount)") }
                }
            }
        }
        await rig.harness.speak()
        #expect(await rig.events.waitForTurns(1))
        // «Grazie a tutti» would be ignored by the open-microphone filter: the owner held the key.
        #expect(rig.harness.journal.records.map(\.utterance) == [Self.noise])
        #expect(await eventually { audioLog.current.count == 2 })
        #expect(audioLog.current == ["true starts=0 stops=0", "false starts=1 stops=1"])
        #expect(rig.session.isContinuousListening)
    }

    @Test("A push-to-talk tap released before the hand-over: microphone given back, nothing recorded")
    func pushToTalkTap() async throws {
        let rig = try await ListeningRig.make([])
        rig.harness.input.send(.talkDown)
        rig.harness.input.send(.talkUp)
        #expect(await eventually { rig.listener.calls.last == .pushToTalk(false) })
        #expect(await eventually { rig.harness.audio.startCount == rig.harness.audio.stopCount })
        #expect(await eventually { rig.session.state == .idle })
        #expect(rig.session.shared.withLock { $0.pushToTalkHold == nil && $0.capture == nil })
    }

    @Test("The key comes up just as the recording starts, after no recording was found to end: the microphone goes off all the same")
    func releasedAsItStarts() async throws {
        let rig = try await ListeningRig.make([])
        rig.session.beginListening()
        try #require(await eventually { rig.session.shared.withLock { $0.capture != nil } })
        rig.session.releasePushToTalkHold()
        rig.session.settleIdle()
        #expect(rig.session.shared.withLock { $0.pushToTalkHold == nil && $0.capture == nil })
        #expect(rig.harness.audio.startCount == 1 && rig.harness.audio.stopCount == 1)
        #expect(rig.session.state == .idle)
        #expect(await eventually { rig.listener.calls.last == .pushToTalk(false) })
    }

    @Test("Let go between taking the key and telling the listener: the microphone is not taken for a hold that is over, and it goes on hearing")
    func letGoAtOnce() async throws {
        let rig = try await ListeningRig.make(["apri Safari"])
        let hold = PushToTalkHold()
        rig.session.shared.withLock { $0.pushToTalkHold = hold }
        rig.session.releasePushToTalkHold()
        rig.session.takeMicrophone(for: hold, from: rig.listener, startedWhileRunning: false)
        await rig.session.listenerCalls.enqueue {}.value
        #expect(!rig.listener.calls.contains(.pushToTalk(true)))
        #expect(rig.listener.calls.last == .pushToTalk(false))
    }

    // MARK: - Spend

    @Test("The judge's spend reaches the monthly total when the sentence is ignored, and the admitted turn's own cost")
    func judgeSpend() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 12, 10))
        let meter = CostMeter()
        let ledger = testLedger(directory, clock: clock)
        let judge = FakeJudge([.notForAssistant, .forAssistant], meter: meter, usd: 0.01)
        let executor = SpendingExecutor(meter: meter, usd: 0.02)
        let rig = try await ListeningRig.make(
            [Self.doubtful, Self.doubtful], judge: judge, mode: .act, executor: executor, costMeter: meter, clock: clock,
            monthlyLedger: ledger
        )
        #expect(await rig.hearIgnored(0))
        #expect(abs(ledger.spend(capUSD: 50).spentUSD - 0.01) < 1e-9)
        #expect(rig.harness.journal.records.isEmpty)

        #expect(await rig.hearTurn(1))
        let record = try #require(rig.harness.journal.records.first)
        #expect(abs(record.costUSD - 0.03) < 1e-9)
        // Counted once: 0.01 (ignored) + 0.01 (admitting) + 0.02 (the turn).
        #expect(abs(ledger.spend(capUSD: 50).spentUSD - 0.04) < 1e-9)
    }

    @Test("Live wiring: the judge is on the scorer's metered client; its spend is counted once (usage not added again)")
    func liveJudgeOnMeteredClient() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 12, 10))
        let ledger = testLedger(directory, clock: clock)
        let http = ScriptedHTTP([PlannerSSE.done("no")])
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: "test-key-live-judge"), http: http, costMeter: meter)
        let judge = try #require(services.addresseeJudge)
        let rig = try await ListeningRig.make([Self.doubtful], judge: judge, costMeter: meter, clock: clock, monthlyLedger: ledger)
        #expect(await rig.hearIgnored(0))
        #expect(rig.events.ignoredSpeech == [Messages.ignoredSpeech(Self.doubtful, Messages.ignoredNotSure)])
        #expect(http.sent.count == 1)
        #expect(meter.totalUSD > 0)
        #expect(abs(ledger.spend(capUSD: 50).spentUSD - meter.totalUSD) < 1e-12)
        // No key: the judge is there all the same (building it reads nothing) and answers unknown without a request.
        let none = FakeSecrets(value: nil)
        let offline = FakeHTTP(status: 200, body: "")
        let without = try #require(LiveComposition.modelServices(secrets: none, http: offline, costMeter: CostMeter()).addresseeJudge)
        #expect(await without.judge(transcript: Self.doubtful, recentTurns: nil).verdict == .unknown)
        #expect(offline.sent.isEmpty)
        #expect(none.readCount == 0)
    }

    @Test("At the monthly cap the judge is not asked: unsure is ignored, a likely command runs (and its model route is refused)")
    func monthlyCapNoJudge() async throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 12, 10))
        let ledger = testLedger(directory, clock: clock)
        _ = ledger.add(1, capUSD: 1)
        let judge = FakeJudge([.forAssistant])
        let rig = try await ListeningRig.make(
            [Self.doubtful, Self.likely], judge: judge, executor: FakeExecutor(lines: ["done"]), clock: clock,
            monthlyLedger: ledger, monthlyCapUSD: 1
        )
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearTurn(1))
        #expect(judge.calls.isEmpty)
        #expect(rig.harness.journal.records.first?.error != nil)
    }

    // MARK: - Existing turn rules

    @Test("An excluded app in front: a heard command meets the same rule as a typed one; its labels are never matched")
    func excludedApp() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make(
            [Self.command, Self.doubtfulOnScreen], judge: judge,
            reader: FakeReader(ExcludedAppTests.excluded(Sample.elements))
        )
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.journal.records.first?.error == Messages.excludedApp)
        // «premi Salva?» would match a label: in an excluded app it goes to the judge instead.
        #expect(await rig.hearIgnored(1))
        #expect(judge.calls.map(\.transcript) == [Self.doubtfulOnScreen])
        #expect(rig.harness.actor.performed.isEmpty)
    }
}

@Suite("Continuous listening — bookkeeping")
struct OpenMicStateTests {
    static let now = Date(timeIntervalSince1970: 1_000_000)

    @Test("Own voice: same words, a piece of two words or more, or containing the line; only within the window")
    func ownVoice() {
        var state = OpenMicState()
        state.noteSpoken("Va bene, apro Safari.", now: Self.now, window: 5)
        #expect(state.isOwnVoice("va bene apro safari", now: Self.now))
        #expect(state.isOwnVoice("apro Safari", now: Self.now))
        #expect(state.isOwnVoice("ok va bene apro safari adesso", now: Self.now))
        #expect(!state.isOwnVoice("bene", now: Self.now))
        #expect(!state.isOwnVoice("apri la posta", now: Self.now))
        #expect(!state.isOwnVoice("apro Safari", now: Self.now.addingTimeInterval(5.1)))
        // The window runs from the end of the speech.
        state.extendSpoken("Va bene, apro Safari.", now: Self.now.addingTimeInterval(4), window: 5)
        #expect(state.isOwnVoice("apro Safari", now: Self.now.addingTimeInterval(8.9)))
    }

    @Test("Rate guard: 12 calls per rolling minute")
    func judgeCalls() {
        var state = OpenMicState()
        func take(_ seconds: Double) -> Bool {
            state.takeJudgeCall(now: Self.now.addingTimeInterval(seconds), limit: 12)
        }
        let first = (0..<12).map { take(Double($0)) }
        #expect(first == Array(repeating: true, count: 12))
        let later = [take(30), take(60), take(60.5)]
        #expect(later == [false, true, false])
    }

    @Test("Backlog: at most 3 waiting, oldest dropped; one processor")
    func backlog() {
        var state = OpenMicState()
        func item(_ index: Int) -> HeardSegment {
            HeardSegment(segment: SpeechSegment(samples: [Float(index)]), speechEnd: .now, heardAt: Self.now)
        }
        func index(_ heard: HeardSegment?) -> Int? { heard.map { Int($0.segment.samples[0]) } }
        let startsProcessor = state.enqueue(item(0), limit: 3)
        #expect(startsProcessor)
        let firstOut = index(state.next())
        #expect(firstOut == 0)
        let more = (1...4).map { state.enqueue(item($0), limit: 3) }
        #expect(more == [false, false, false, false])
        #expect(state.backlog.map { Int($0.segment.samples[0]) } == [2, 3, 4])
        let rest = [index(state.next()), index(state.next()), index(state.next()), index(state.next())]
        #expect(rest == [2, 3, 4, nil])
        #expect(!state.processing)
    }
}
