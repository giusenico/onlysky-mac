// «solo io». Only the owner's voice starts anything; the owner is never locked out (stop words from anybody, the talk
// key, typed words, the switch by hand), and no voice at all answers a confirmation.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private let command = "Apri Safari."
private let doubtful = "Chissà se mi trovi un volo per Parigi"
private let onlyMe = "Ascolta solo me."
private let everybody = "Ascolta tutti."

/// A task whose planner stands at `started` until `go`.
private struct Standing {
    let started = Latch()
    let go = Latch()

    func planner(_ steps: [FakePlanner.Step] = []) -> FakePlanner {
        let (started, go) = (started, go)
        return FakePlanner([.call { started.signal(); await go.wait() }, .instructions] + steps, outcome: .done(summary: "Fatto."))
    }
}

private struct Made {
    let rig: ListeningRig
    let judge: FakeJudge
    let voices: FakeVoices

    var onlyOwner: Bool { rig.session.voiceState.onlyOwner }
    var talking: Bool { rig.session.peopleTalking(now: rig.harness.clock.current) }
    var utterances: [String] { rig.harness.journal.records.map(\.utterance) }

    /// Hears `index` and waits for one more line on the bar about whose voice it is.
    func hearNotice(_ index: Int) async -> Bool {
        let before = rig.events.voiceNotices.count
        rig.listener.hear(index)
        return await eventually { rig.events.voiceNotices.count > before }
    }

    func startTask() -> Task<Void, Never> {
        let session = rig.session
        return Task { await session.handle(utterance: Sample.modelUtterance) }
    }
}

private func make(
    _ texts: [String], _ script: [FakeVoices.Voice] = [.owner], voices: FakeVoices? = nil, onlyOwner: Bool = true, verdicts: [AddresseeVerdict] = [.forAssistant],
    judged: Bool = true, planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco.")), reader: FakeReader? = nil, actor: FakeActor? = nil,
    executor: (any ActionLineStreaming)? = nil, holdConfirmation: Bool = false, responder: FakeResponder? = FakeResponder([.text("Bene.")]),
    pushToTalkText: String = "scorri giù"
) async throws -> Made {
    let voices = voices ?? FakeVoices(script)
    let judge = FakeJudge(verdicts)
    let mac = AppsOnScreen()
    let rig = try await ListeningRig.make(
        texts, judge: judged ? judge : nil, mode: .act, reader: reader ?? mac.reader, executor: executor, actor: actor ?? mac.actor, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), holdConfirmation: holdConfirmation,
        pushToTalkText: pushToTalkText, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder, voices: voices
    )
    if onlyOwner { #expect(rig.session.setOnlyOwner(true)) }
    return Made(rig: rig, judge: judge, voices: voices)
}

@Suite("Only the owner may command")
struct OnlyOwnerTests {
    @Test("The owner's voice goes on as ever")
    func owner() async throws {
        let made = try await make([command, doubtful])
        #expect(await made.rig.hearTurn(0))
        #expect(await made.rig.hearTurn(1))
        #expect(made.utterances == [command, doubtful])
        #expect(made.rig.harness.journal.details.map { $0?.speaker } == ["owner", "owner"])
        #expect(made.rig.events.voiceNotices.isEmpty)
    }

    @Test("Somebody else's is refused and said on the bar: not run, sent, journaled, remembered nor repeated; it counts as people talking", arguments: [
        command, doubtful, "OnlySky, apri Safari", "Che ore sono?", "Mi ha detto Marco che domani arriva il pacco.",
    ])
    func someoneElse(sentence: String) async throws {
        let made = try await make([sentence], [.other(1)])
        #expect(await made.hearNotice(0))
        #expect(made.rig.events.voiceNotices == [Messages.refusedOtherVoice])
        #expect(Messages.refusedOtherVoice.hasPrefix("Ignorato: ora ascolto solo te."))
        #expect(Messages.refusedOtherVoice.hasSuffix("oppure usa il tasto per parlare."))
        #expect(await eventually { made.rig.session.shared.withLock { !$0.openMic.processing } })
        #expect(made.judge.calls.isEmpty && made.utterances.isEmpty && made.rig.harness.actor.performed.isEmpty)
        #expect(made.rig.events.ignoredSpeech.isEmpty && made.rig.events.heard.isEmpty)
        #expect(made.rig.session.memoryContext(now: made.rig.harness.clock.current) == nil)
        #expect(made.talking)
    }

    @Test("Not sure: only what leans to the owner, at most 20 s after a sentence surely theirs", arguments: [
        (true, 20.0, true), (true, 20.5, false), (false, 1, false),
    ])
    func notSure(leans: Bool, after seconds: Double, runs: Bool) async throws {
        let made = try await make(["Apri Safari.", "Apri Mail."], [.owner, .unsure(leansToOwner: leans)])
        #expect(await made.rig.hearTurn(0))
        // The turn moved the clock: the second sentence is said `seconds` after the first.
        made.rig.harness.clock.withLock { $0 = made.rig.session.shared.withLock { $0.openMic.voices.ownerAt! }.addingTimeInterval(seconds) }
        if runs {
            #expect(await made.rig.hearTurn(1))
            #expect(made.rig.events.voiceNotices.isEmpty)
        } else {
            #expect(await made.hearNotice(1))
            #expect(made.rig.events.voiceNotices == [Messages.refusedUnsureVoice])
            #expect(made.utterances == ["Apri Safari."])
            #expect(made.talking)
        }
    }

    @Test("Never without a sentence surely the owner's before, and one that only leans does not count as that")
    func leaningIsNotSure() async throws {
        let lean = FakeVoices.Voice.unsure(leansToOwner: true)
        let made = try await make(["Apri Safari.", "Apri Mail.", "Apri Note.", "Apri Musica."], [lean, .owner, lean, lean])
        #expect(await made.hearNotice(0))
        #expect(await made.rig.hearTurn(1))
        let start = try #require(made.rig.session.shared.withLock { $0.openMic.voices.ownerAt })
        made.rig.harness.clock.withLock { $0 = start.addingTimeInterval(15) }
        #expect(await made.rig.hearTurn(2))
        made.rig.harness.clock.withLock { $0 = start.addingTimeInterval(25) }
        #expect(await made.hearNotice(3))
        #expect(made.utterances == ["Apri Mail.", "Apri Note."])
        #expect(Messages.refusedUnsureVoice == "Non sono sicuro che sia tu: ripeti con una frase più lunga, oppure usa il tasto per parlare.")
    }

    @Test("The voice is not there in time: refused as not sure; come late, it vouches for the next sentence")
    func late() async throws {
        let hold = Latch()
        let made = try await make(["Apri Safari.", "Apri Mail."], voices: FakeVoices([.owner, .unsure(leansToOwner: true)], holds: [0: hold]))
        #expect(await made.hearNotice(0))
        #expect(made.rig.events.voiceNotices == [Messages.refusedUnsureVoice])
        #expect(made.rig.harness.sleeps.current.filter { $0 == SessionTiming.live.speakerSinceHeardMs }.count == 1)
        hold.signal()
        #expect(await eventually { made.rig.session.shared.withLock { $0.openMic.voices.ownerAt != nil } })
        #expect(await made.rig.hearTurn(1))
        #expect(made.utterances == ["Apri Mail."])
    }

    // MARK: - Before everything else

    @Test("While a task runs: no instruction, no «fatto», no pause, no other task", arguments: [
        "OnlySky, anche in inglese", "Aspetta un attimo.", "fatto", "OnlySky, che tempo fa a Roma?", "OnlySky, no aspetta, chiudi quella",
    ])
    func whileATaskRuns(sentence: String) async throws {
        let task = Standing()
        let planner = task.planner()
        let made = try await make([sentence], [.other(1)], planner: planner)
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        #expect(await made.hearNotice(0))
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches.flatMap { $0 }.isEmpty)
        #expect(made.utterances == [Sample.modelUtterance])
        #expect(made.rig.harness.journal.records.first?.error == nil)
        #expect(made.rig.events.queued.isEmpty && made.rig.events.asides.isEmpty && made.judge.calls.isEmpty)
    }

    @Test("No answer to OnlySky's offer or question, no «smetti di ascoltare»", arguments: ["Sì.", "Smetti di ascoltare."])
    func answers(sentence: String) async throws {
        let planner = FakePlanner([], outcome: .done(summary: "È una pagina."))
        let made = try await make(
            ["OnlySky, chissà cosa c'è in questa pagina", sentence], [.owner, .other(1)], verdicts: [.conversation], planner: planner, responder: FakeResponder([.needsMac])
        )
        #expect(await made.rig.hearTurn(0))
        let turns = made.utterances.count
        #expect(await made.hearNotice(1))
        #expect(made.utterances.count == turns)
        #expect(made.rig.session.isContinuousListening)
    }

    // MARK: - Never locked out

    @Test("With OnlySky's name in front a stop word is a stop when everybody may command too", arguments: [
        "OnlySky, fermati.", "Ehi OnlySky, basta!", "OnlySky, annulla.",
    ])
    func stopByName(sentence: String) async throws {
        let task = Standing()
        let made = try await make([sentence], [.other(1)], onlyOwner: false, planner: task.planner())
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        made.rig.listener.hear(0)
        let stopped = await finishes(turn)
        #expect(stopped)
        #expect(made.rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(made.rig.events.queued.isEmpty && made.judge.calls.isEmpty)
        task.go.signal()
    }

    @Test("Stop words from anybody: while a task runs, from a partial, and with nothing running", arguments: [
        FakeVoices.Voice.other(1), .unsure(leansToOwner: false),
    ])
    func stopWords(voice: FakeVoices.Voice) async throws {
        for (text, partial) in [("Fermati.", false), ("Fermati.", true), ("OnlySky, fermati.", false)] {
            let task = Standing()
            let made = try await make([text], [voice], planner: task.planner())
            let turn = made.startTask()
            #expect(await eventually { task.started.isOpen })
            if partial {
                made.rig.listener.sayPartial("Fermati", segment: 1)
            } else {
                made.rig.listener.hear(0)
            }
            #expect(await finishes(turn))
            #expect(await made.rig.events.waitForTurns(1))
            if partial { await made.rig.hear(0) }
            #expect(made.rig.events.voiceNotices.isEmpty)
            #expect(made.rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
            #expect(!made.rig.harness.sleeps.current.contains(80)) // at once
            task.go.signal()
        }
        let idle = try await make(["Fermati."], [voice])
        await idle.rig.hear(0)
        #expect(idle.rig.events.voiceNotices.isEmpty)
    }

    @Test("«Lascia stare, apri Spotify» from somebody else: the task stops, the rest is refused", arguments: [false, true])
    func afterTheStop(partial: Bool) async throws {
        let task = Standing()
        let made = try await make(["Lascia stare, apri Spotify."], [.other(1)], planner: task.planner())
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        if partial {
            made.rig.listener.sayPartial("Lascia stare", segment: 1)
            #expect(await finishes(turn))
        }
        #expect(await made.hearNotice(0))
        #expect(await finishes(turn))
        #expect(await eventually { made.rig.session.state == .idle })
        #expect(made.rig.events.voiceNotices == [Messages.refusedOtherVoice])
        #expect(made.rig.harness.actor.performed.isEmpty)
        #expect(made.rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(!made.utterances.contains { $0.contains("Spotify") })
        task.go.signal()
    }

    @Test("The same words from the owner: the task gives way", arguments: [false, true])
    func ownersChange(partial: Bool) async throws {
        let task = Standing()
        let made = try await make(["Lascia stare, apri Spotify."], planner: task.planner())
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        if partial {
            made.rig.listener.sayPartial("Lascia stare", segment: 1)
            #expect(await finishes(turn))
        }
        made.rig.listener.hear(0)
        #expect(await finishes(turn))
        #expect(await made.rig.events.waitForTurns(2))
        #expect(made.rig.harness.actor.performed == [.open(app: "Spotify")])
        #expect(made.rig.harness.journal.details.last??.speaker == "owner")
        task.go.signal()
    }

    @Test("The talk key and typed words are the owner's")
    func byHand() async throws {
        let made = try await make([], [.other(1)])
        await made.rig.harness.run("scorri giù")
        await made.rig.harness.speak()
        #expect(await made.rig.events.waitForTurns(2))
        #expect(made.voices.identified.isEmpty)
        #expect(made.rig.harness.actor.performed.count == 2)
    }

    @Test("Off by hand always works, whatever is left of the voice")
    func offByHand() async throws {
        let made = try await make([command, "Apri Mail."], [.other(1)])
        #expect(made.rig.session.setOnlyOwner(false))
        #expect(!made.onlyOwner)
        #expect(await made.rig.hearTurn(0))
        #expect(made.rig.session.setOnlyOwner(true))
        made.voices.state.withLock { ($0.isVoiceLearned, $0.isModelOnDisk) = (false, false) }
        #expect(made.rig.session.setOnlyOwner(false))
        #expect(!made.onlyOwner)
        #expect(made.rig.events.voiceNotices.isEmpty)
        let none = Harness()
        #expect(none.session.setOnlyOwner(false))
    }

    @Test("It stays on when the voice, its model or both are gone: nobody is heard, the bar says why, and the way out is by hand", arguments: [
        (false, true), (true, false),
    ])
    func gone(voice: Bool, model: Bool) async throws {
        let made = try await make([command, "Fermati.", "Apri Mail."], [.other(1)])
        made.voices.state.withLock { ($0.isVoiceLearned, $0.isModelOnDisk, $0.isReady) = (voice, model, model) }
        #expect(await made.hearNotice(0))
        #expect(made.onlyOwner)
        #expect(made.rig.events.voiceNotices == [Messages.onlyOwnerGone])
        #expect(made.rig.events.voiceStates.last == OwnerVoiceState(isModelOnDisk: model, isVoiceLearned: voice, onlyOwner: true))
        #expect(made.rig.harness.journal.records.isEmpty)
        #expect(made.rig.session.setOnlyOwner(false))
        #expect(await made.rig.hearTurn(2))
    }

    @Test("And when the recogniser fails three times in a row, not when it cannot tell: said once")
    func broken() async throws {
        let texts = Array(repeating: command, count: 6)
        let (vague, broken) = (FakeVoices.Voice.fails(SpeakerRecognizerError.tooLittleSpeech), FakeVoices.Voice.fails(FakeError(message: "rotto")))
        let made = try await make(texts, [broken, broken, vague, broken, broken, broken])
        for index in 0..<6 { #expect(await made.hearNotice(index)) }
        #expect(await eventually { made.rig.events.voiceNotices.contains(Messages.onlyOwnerGone) })
        #expect(made.rig.events.voiceNotices.filter { $0 == Messages.onlyOwnerGone }.count == 1)
        #expect(made.onlyOwner && made.rig.harness.journal.records.isEmpty)
    }

    @Test("While the model is loading: refused, with the way out, and no sign of people talking; one that does not load is tried again", arguments: [true, false])
    func loading(loads: Bool) async throws {
        let hold = Latch()
        let voices = FakeVoices([.owner], prepareHold: hold) { state in
            state.isReady = false
            if !loads { state.prepareFailure = FakeError(message: "rotto") }
        }
        let made = try await make([command, "Apri Mail."], voices: voices)
        #expect(await made.hearNotice(0))
        #expect(made.rig.events.voiceNotices == [Messages.refusedVoiceLoading])
        #expect(!made.talking)
        #expect(voices.state.current.prepares == 1)
        hold.signal()
        if loads {
            #expect(await eventually { voices.isReady })
            #expect(await made.rig.hearTurn(1))
        } else {
            #expect(await eventually { made.rig.events.voiceNotices.last == Messages.onlyOwnerGone })
            #expect(await made.hearNotice(1))
            #expect(await eventually { voices.state.current.prepares == 2 })
        }
        #expect(made.onlyOwner)
    }

    @Test("OnlySky's own voice heard back is no stranger's: nothing on the bar")
    func ownVoice() async throws {
        let made = try await make([doubtful], [.other(1)])
        let now = made.rig.harness.clock.current
        made.rig.session.shared.withLock { $0.openMic.noteSpoken(doubtful, now: now, window: 5) }
        await made.rig.hear(0)
        #expect(made.rig.events.voiceNotices.isEmpty)
        #expect(!made.talking)
    }

    // MARK: - Confirmations

    @Test("No voice approves, denies or closes a confirmation, whoever it is, with «solo io» on or off", arguments: [true, false])
    func confirmations(onlyOwner: Bool) async throws {
        let texts = ["Sì.", "Confermo.", "Ok, procedi.", "No.", everybody]
        for voice in [FakeVoices.Voice.owner, .other(1), .unsure(leansToOwner: true)] {
            let made = try await make(texts, [voice], onlyOwner: onlyOwner, verdicts: [.unknown], reader: FakeReader(Sample.snapshot()), actor: FakeActor(), holdConfirmation: true)
            let turn = Task { await made.rig.session.handle(utterance: "clicca Invia") }
            await made.rig.harness.confirmer.entered.wait()
            for index in texts.indices { await made.rig.hear(index) }
            #expect(made.rig.session.isConfirmationPending)
            #expect(made.rig.events.records.isEmpty)
            #expect(made.rig.harness.actor.performed.isEmpty)
            #expect(made.rig.harness.confirmer.asked.count == 1)
            // The hands still answer it.
            made.rig.harness.confirmer.release?.signal()
            #expect(await finishes(turn))
            #expect(made.rig.harness.actor.performed.count == 1)
        }
    }
}

@Suite("The switch")
struct SpeakerModeSwitchTests {
    @Test("Without a voice learned, or its model, it cannot be turned on; put back at launch it is on all the same, and says that nobody is heard")
    func cannot() async throws {
        let noVoice = Harness(speakerIdentifier: FakeVoices { $0.isVoiceLearned = false })
        #expect(!noVoice.session.setOnlyOwner(true))
        #expect(await eventually { noVoice.events.voiceNotices == [Messages.learnVoiceFirst] })
        #expect(Messages.learnVoiceFirst == "Prima devo imparare la tua voce: Impostazioni › Voce.")
        #expect(noVoice.events.voiceStates.isEmpty)
        let noModel = Harness(speakerIdentifier: FakeVoices { ($0.isModelOnDisk, $0.isReady) = (false, false) })
        #expect(!noModel.session.setOnlyOwner(true))
        #expect(await eventually { noModel.events.voiceNotices == [Messages.voiceModelFirst] })
        let nothing = Harness()
        #expect(!nothing.session.setOnlyOwner(true))
        #expect(!nothing.session.voiceState.onlyOwner)

        let launched = Harness(speakerIdentifier: FakeVoices { $0.isVoiceLearned = false })
        #expect(launched.session.setOnlyOwner(true, restoring: true))
        #expect(await eventually { launched.events.voiceStates.count == 1 })
        #expect(launched.events.voiceNotices == [Messages.onlyOwnerGone])
        #expect(launched.events.voiceStates == [OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: false, onlyOwner: true)])
    }

    @Test("By hand: the state and its event, no line; the same again says nothing")
    func byHand() async throws {
        let harness = Harness(speakerIdentifier: FakeVoices())
        #expect(harness.session.voiceState == OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: false))
        #expect(harness.session.setOnlyOwner(true, restoring: true))
        #expect(harness.session.setOnlyOwner(true))
        #expect(harness.session.voiceState.onlyOwner)
        #expect(harness.session.setOnlyOwner(false))
        #expect(harness.session.setOnlyOwner(false))
        #expect(await eventually { harness.events.voiceStates.count == 2 })
        #expect(harness.events.voiceStates.map(\.onlyOwner) == [true, false])
        #expect(harness.events.voiceNotices.isEmpty)
    }

    @Test("The voice forgotten: off, said, and the file's owner told", arguments: [true, false])
    func forgotten(onlyOwner: Bool) async throws {
        let voices = FakeVoices()
        let harness = Harness(speakerIdentifier: voices)
        if onlyOwner { harness.session.setOnlyOwner(true) }
        try harness.session.forgetVoice()
        #expect(voices.state.current.forgets == 1)
        #expect(harness.session.voiceState == OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: false, onlyOwner: false))
        #expect(await eventually { harness.events.voiceStates.last?.isVoiceLearned == false })
        #expect(harness.events.voiceNotices == (onlyOwner ? [Messages.onlyOwnerForgotten] : []))
        #expect(!harness.session.setOnlyOwner(true))
    }

    @Test("The model: loaded at the start only with a voice learned; downloaded only when asked")
    func model() async throws {
        for (learned, onDisk, prepares) in [(true, true, 1), (false, true, 0), (true, false, 0)] {
            let voices = FakeVoices { ($0.isVoiceLearned, $0.isModelOnDisk, $0.isReady) = (learned, onDisk, false) }
            let harness = Harness(speakerIdentifier: voices)
            try harness.session.start()
            #expect(await eventually { harness.session.voiceStatus == .ready })
            #expect(await eventually { voices.isReady == (prepares == 1) })
            #expect(voices.state.current.prepares == prepares)
            #expect(voices.state.current.downloads == 0)
        }
        let voices = FakeVoices { ($0.isVoiceLearned, $0.isModelOnDisk, $0.isReady) = (false, false, false) }
        let harness = Harness(speakerIdentifier: voices)
        let steps = Locked<[Double]>([])
        try await harness.session.downloadVoiceModel { step in steps.withLock { $0.append(step) } }
        #expect(steps.current == [0.5, 1])
        #expect(voices.state.current.downloads == 1)
        #expect(await eventually { harness.events.voiceStates == [OwnerVoiceState(isModelOnDisk: true)] })
        await #expect(throws: VoiceRecognitionUnavailable.self) { try await Harness().session.downloadVoiceModel() }
    }

    // MARK: - By voice

    /// How the sentence was said: whether it needs the judge to know whom it was for.
    enum Said: CaseIterable { case byName, inConversation, judgedYes, judgedTalk }

    @Test("The owner's voice, for OnlySky: switched, said on the bar, never journaled nor a turn", arguments: Said.allCases, [true, false])
    func byVoice(said: Said, on: Bool) async throws {
        let sentence = on ? "ascolta solo me" : "ascolta tutti"
        let made = try await make(
            [said == .byName ? "OnlySky, \(sentence)" : sentence], onlyOwner: !on, verdicts: [said == .judgedTalk ? .conversation : .forAssistant]
        )
        if said == .inConversation { made.rig.session.openConversationWindow() }
        #expect(await made.hearNotice(0))
        #expect(made.onlyOwner == on)
        #expect(made.rig.events.voiceNotices == [on ? "Da ora ascolto solo te." : "Da ora ascolto tutti."])
        #expect(made.rig.events.voiceStates.last?.onlyOwner == on)
        let asked = said == .judgedYes || said == .judgedTalk
        #expect(made.judge.calls.map(\.speaker) == (asked ? [.owner] : []))
        #expect(made.utterances.isEmpty && made.rig.events.heard.isEmpty && made.rig.events.ignoredSpeech.isEmpty)
        #expect(made.rig.harness.actor.performed.isEmpty)
    }

    @Test("Nobody could say whom it was for: only the stricter way; the other is said how to do by hand", arguments: [true, false], [true, false])
    func noAnswer(on: Bool, judged: Bool) async throws {
        let made = try await make([on ? onlyMe : everybody], onlyOwner: !on, verdicts: [.unknown], judged: judged)
        #expect(await made.hearNotice(0))
        #expect(made.onlyOwner)
        #expect(made.rig.events.voiceNotices == [on ? Messages.onlyOwnerOn : Messages.speakerModeByHand])
    }

    @Test("Said to somebody else: ignored like any such sentence, with no line about the voice, whosever it is", arguments: [FakeVoices.Voice.owner, .other(1), .unsure(leansToOwner: true)])
    func toSomebodyElse(voice: FakeVoices.Voice) async throws {
        let made = try await make([onlyMe], [voice], onlyOwner: false, verdicts: [.notForAssistant])
        #expect(await made.rig.hearIgnored(0))
        #expect(!made.onlyOwner)
        #expect(made.rig.events.voiceNotices.isEmpty)
        // The owner may be thinking aloud: one sentence of theirs is no conversation yet.
        if case .other = voice { #expect(made.talking) } else { #expect(!made.talking) }
        #expect(made.utterances.isEmpty)
    }

    @Test("An open conversation is not enough while people are talking: the judge is asked")
    func peopleTalking() async throws {
        let made = try await make([everybody], verdicts: [.notForAssistant])
        made.rig.session.openConversationWindow()
        made.rig.session.notePeopleTalking()
        #expect(await made.rig.hearIgnored(0))
        #expect(made.judge.calls.map(\.peopleTalking) == [true])
        #expect(made.onlyOwner)
    }

    @Test("A voice not surely the owner's switches nothing, and is told how to do it by hand only where the owner's would have", arguments: [
        FakeVoices.Voice.other(1), .unsure(leansToOwner: true), .unsure(leansToOwner: false),
    ])
    func notTheOwner(voice: FakeVoices.Voice) async throws {
        for (texts, verdict, line) in [
            (["OnlySky, ascolta solo me"], AddresseeVerdict.notForAssistant, true), ([onlyMe], .forAssistant, true), ([onlyMe], .unknown, true),
            (["Ascolta anche gli altri."], .unknown, false),
        ] {
            let made = try await make(texts, [voice], onlyOwner: false, verdicts: [verdict])
            await made.rig.hear(0)
            #expect(await eventually { made.rig.events.voiceNotices.count + made.rig.events.ignoredSpeech.count == 1 })
            #expect(made.rig.events.voiceNotices == (line ? [Messages.speakerModeNotSure] : []))
            #expect(!made.onlyOwner)
            #expect(made.utterances.isEmpty)
        }
        #expect(Messages.speakerModeNotSure == "Non sono sicuro che sia tu: puoi farlo dal menu di OnlySky.")
    }

    @Test("With «solo io» on, the check comes first: another voice is only refused, one that leans to the owner is told how")
    func checkedFirst() async throws {
        let made = try await make(["OnlySky, ascolta tutti", command, "OnlySky, ascolta tutti"], [.other(1), .owner, .unsure(leansToOwner: true)])
        #expect(await made.hearNotice(0))
        #expect(await made.rig.hearTurn(1))
        #expect(await made.hearNotice(2))
        #expect(made.rig.events.voiceNotices == [Messages.refusedOtherVoice, Messages.speakerModeNotSure])
        #expect(made.onlyOwner)
    }

    @Test("With no voice learned the words say what is missing, only when they are for OnlySky; everybody is heard already")
    func notLearned() async throws {
        for (text, verdict, notices) in [
            ("OnlySky, ascolta solo me", AddresseeVerdict.unknown, [Messages.learnVoiceFirst]), (onlyMe, .forAssistant, [Messages.learnVoiceFirst]),
            (onlyMe, .notForAssistant, []), ("OnlySky, ascolta tutti", .unknown, [Messages.onlyOwnerOff]),
        ] {
            let made = try await make([text], voices: FakeVoices { $0.isVoiceLearned = false }, onlyOwner: false, verdicts: [verdict])
            await made.rig.hear(0)
            #expect(await eventually { made.rig.events.voiceNotices.count + made.rig.events.ignoredSpeech.count == 1 })
            #expect(made.rig.events.voiceNotices == notices)
            #expect(made.judge.calls.allSatisfy { $0.speaker == nil })
        }
        let noModel = try await make(["OnlySky, ascolta solo me"], voices: FakeVoices { ($0.isModelOnDisk, $0.isReady) = (false, false) }, onlyOwner: false)
        #expect(await noModel.hearNotice(0))
        #expect(noModel.rig.events.voiceNotices == [Messages.voiceModelFirst])
    }

    @Test("Asked within the judge's limits: over them it counts as no answer")
    func limits() async throws {
        let made = try await make([everybody])
        let now = made.rig.harness.clock.current
        made.rig.session.shared.withLock { state in for _ in 0..<20 { _ = state.openMic.takeJudgeCall(now: now, limit: 20) } }
        #expect(await made.hearNotice(0))
        #expect(made.judge.calls.isEmpty)
        #expect(made.onlyOwner)
        #expect(made.rig.events.voiceNotices == [Messages.speakerModeByHand])
    }

    @Test("While a task runs: it goes on untouched, and the words are no instruction for it", arguments: [true, false])
    func whileATaskRuns(byName: Bool) async throws {
        let task = Standing()
        let planner = task.planner()
        let made = try await make([byName ? "OnlySky, ascolta solo me" : onlyMe], onlyOwner: false, planner: planner)
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        #expect(await made.hearNotice(0))
        #expect(made.onlyOwner)
        #expect(made.rig.events.records.isEmpty)
        task.go.signal()
        #expect(await finishes(turn))
        #expect(planner.instructionBatches.flatMap { $0 }.isEmpty)
        #expect(made.rig.events.queued.isEmpty && made.rig.events.asides.isEmpty)
        #expect(made.rig.harness.journal.records.map(\.error) == [nil])
        #expect(made.utterances == [Sample.modelUtterance])
    }

    @Test("After a stop word taken from its own partial: the stop stays, and the final switches as ever", arguments: [
        (FakeVoices.Voice.owner, true), (.other(1), false),
    ])
    func afterAStop(voice: FakeVoices.Voice, switches: Bool) async throws {
        let task = Standing()
        let made = try await make(["OnlySky, smettila di ascoltare gli altri."], [voice], onlyOwner: false, planner: task.planner())
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        made.rig.listener.sayPartial("Smettila", segment: 1)
        #expect(await finishes(turn))
        #expect(await made.hearNotice(0))
        #expect(made.onlyOwner == switches)
        #expect(made.rig.events.voiceNotices == [switches ? Messages.onlyOwnerOn : Messages.speakerModeNotSure])
        #expect(made.rig.harness.journal.records.map(\.error) == [Messages.stoppedByVoice])
        #expect(made.rig.session.isContinuousListening)
        task.go.signal()
    }

    @Test("A stop word in front stops the task, whoever says it and also as a final; the switch keeps its own rule", arguments: [
        ("Basta, ascolta solo me.", false), ("Fermati e rispondi solo a me.", false), ("OnlySky, fermati, ascolta tutti.", true),
    ], [FakeVoices.Voice.owner, .other(1)])
    func stopInFront(said: (text: String, onlyOwner: Bool), voice: FakeVoices.Voice) async throws {
        for partial in [false, true] {
            let task = Standing()
            let made = try await make([said.text], [voice], onlyOwner: said.onlyOwner, planner: task.planner())
            let turn = made.startTask()
            #expect(await eventually { task.started.isOpen })
            if partial {
                made.rig.listener.sayPartial("Fermati", segment: 1)
                #expect(await finishes(turn))
            }
            #expect(await made.hearNotice(0))
            #expect(await finishes(turn))
            #expect(await eventually { made.rig.session.state == .idle })
            let isOwner = if case .owner = voice { true } else { false }
            #expect(made.onlyOwner == (isOwner ? !said.onlyOwner : said.onlyOwner))
            let refused = said.onlyOwner ? Messages.refusedOtherVoice : Messages.speakerModeNotSure
            let switched = said.onlyOwner ? Messages.onlyOwnerOff : Messages.onlyOwnerOn
            #expect(made.rig.events.voiceNotices == [isOwner ? switched : refused])
            #expect(made.rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
            // Of the sentence only the stop word may be a turn, never what follows it.
            #expect(!made.utterances.contains { $0.contains("me") || $0.contains("tutti") })
            #expect(made.rig.harness.actor.performed.isEmpty)
            task.go.signal()
        }
    }

    @Test("Typed with a stop word in front: the task stops, then the switch")
    func typedStopInFront() async throws {
        let task = Standing()
        let made = try await make([], onlyOwner: false, planner: task.planner())
        let turn = made.startTask()
        #expect(await eventually { task.started.isOpen })
        await made.rig.session.handle(utterance: "Basta, ascolta solo me")
        #expect(await finishes(turn))
        #expect(made.onlyOwner)
        #expect(made.rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        task.go.signal()
    }

    @Test("On a page with a button of that name the words are the switch, never a click")
    func neverALabel() async throws {
        let button = UIElement(
            id: 1, role: "AXButton", label: "Ascolta tutti", value: nil, frame: CGRect(x: 10, y: 10, width: 80, height: 20), enabled: true, focused: false, secure: false
        )
        let page = Sample.snapshot(elements: [button])
        let made = try await make([everybody], verdicts: [.forAssistant], reader: FakeReader(page), actor: FakeActor())
        #expect(await made.hearNotice(0))
        #expect(!made.onlyOwner)
        #expect(made.rig.harness.actor.performed.isEmpty && made.utterances.isEmpty)
    }

    @Test("Typed, or with the talk key: the owner's, at once, nothing asked and no turn", arguments: [true, false])
    func byHandInWords(typed: Bool) async throws {
        let made = try await make([], onlyOwner: false, verdicts: [.notForAssistant], pushToTalkText: onlyMe)
        if typed { await made.rig.session.handle(utterance: onlyMe) } else { await made.rig.harness.speak() }
        #expect(await eventually { made.onlyOwner })
        #expect(await eventually { made.rig.events.voiceNotices == [Messages.onlyOwnerOn] })
        #expect(await eventually { made.rig.session.state == .idle })
        #expect(made.utterances.isEmpty && made.judge.calls.isEmpty && made.voices.identified.isEmpty)
    }

    @Test("With no recogniser the words are what they were: a sentence like any other")
    func noRecogniser() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make([onlyMe], judge: judge)
        #expect(await rig.hearIgnored(0))
        #expect(judge.calls.map(\.transcript) == [onlyMe])
        #expect(rig.events.voiceNotices.isEmpty)
    }

    @Test("A switch by hand while the judge is asked is the one that stays")
    func byHandMeanwhile() async throws {
        let hold = Latch()
        let judge = FakeJudge([.forAssistant], hold: hold)
        let rig = try await ListeningRig.make([onlyMe], judge: judge, voices: FakeVoices())
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        rig.session.setOnlyOwner(true)
        rig.session.setOnlyOwner(false)
        hold.signal()
        #expect(await eventually { rig.session.shared.withLock { !$0.openMic.processing } })
        #expect(!rig.session.voiceState.onlyOwner)
        #expect(rig.events.voiceNotices.isEmpty)
    }
}
