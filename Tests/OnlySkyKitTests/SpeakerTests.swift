// Whose voice a sentence is, while everybody may command. It tells a conversation between people from words for OnlySky,
// and the judge who spoke; it refuses nobody and delays nothing. With no voice learned nothing changes.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private let command = "Apri Safari."
/// A command said in a sentence of its own that no grammar takes: the judge is asked.
private let doubtful = "Chissà se mi trovi un volo per Parigi"
private let chat = "Mi ha detto Marco che domani arriva il pacco."

private func rig(
    _ texts: [String], voices: (any SpeakerIdentifying)?, verdicts: [AddresseeVerdict] = [.forAssistant], judged: Bool = true, planner: FakePlanner? = nil,
    heldSleeps: HeldSleeps? = nil, responder: FakeResponder? = FakeResponder([.text("Bene.")]), pushToTalkText: String = "scorri giù"
) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge(verdicts)
    let mac = AppsOnScreen()
    let planner = planner ?? FakePlanner([], outcome: .done(summary: "Ecco."))
    let rig = try await ListeningRig.make(
        texts, judge: judged ? judge : nil, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: pushToTalkText,
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), heldSleeps: heldSleeps, responder: responder, voices: voices
    )
    return (rig, judge)
}

private func speakers(_ rig: ListeningRig) -> [String?] { rig.harness.journal.details.map { $0?.speaker } }
private func talking(_ rig: ListeningRig) -> Bool { rig.session.peopleTalking(now: rig.harness.clock.current) }

/// Two sentences, each in a voice; the judge cannot settle the doubtful ones, which alone say nothing.
private struct TwoVoices: Sendable {
    let voices: [FakeVoices.Voice]
    let texts: [String]
    var secondsApart = 10.0
    let peopleTalk: Bool

    static let cases: [TwoVoices] = [
        TwoVoices(voices: [.owner, .other(1)], texts: [doubtful, doubtful], peopleTalk: true),
        TwoVoices(voices: [.other(1), .other(2)], texts: [doubtful, doubtful], peopleTalk: true),
        TwoVoices(voices: [.other(1), .owner], texts: [command, doubtful], peopleTalk: true),
        TwoVoices(voices: [.owner, .other(1)], texts: [doubtful, command], peopleTalk: true),
        TwoVoices(voices: [.owner, .other(1)], texts: [command, "Apri Mail."], peopleTalk: false),
        // One voice, or not surely two.
        TwoVoices(voices: [.owner, .owner], texts: [doubtful, doubtful], peopleTalk: false),
        TwoVoices(voices: [.other(1), .other(1)], texts: [doubtful, doubtful], peopleTalk: false),
        TwoVoices(voices: [.owner, .unsure(leansToOwner: false)], texts: [doubtful, doubtful], peopleTalk: false),
        TwoVoices(voices: [.owner, .other(1)], texts: [doubtful, doubtful], secondsApart: 46, peopleTalk: false),
        // With its name it was for OnlySky, whatever became of it.
        TwoVoices(voices: [.other(1), .owner], texts: [command, "OnlySky, che bella giornata oggi"], peopleTalk: false),
    ]
}

@Suite("Whose voice it is, everybody may command")
struct SpeakerTests {
    @Test("No recogniser, no voice learned, no model: the same journal, the same requests to the judge, no wait", arguments: [
        nil, FakeVoices { $0.isVoiceLearned = false }, FakeVoices { ($0.isModelOnDisk, $0.isReady) = (false, false) },
        FakeVoices { ($0.isReady, $0.prepareFailure) = (false, FakeError(message: "rotto")) },
    ])
    func nothingChanges(voices: FakeVoices?) async throws {
        let (rig, judge) = try await rig([command, chat, doubtful], voices: voices)
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearIgnored(1))
        #expect(await rig.hearTurn(2))
        #expect(voices?.identified ?? [] == [])
        #expect(speakers(rig) == [nil, nil])
        #expect(judge.calls.map(\.speaker) == [nil])
        #expect(judge.calls.map(\.peopleTalking) == [true])
        #expect(!rig.harness.sleeps.current.contains { $0 <= 80 && $0 > 0 })
        #expect(rig.harness.journal.records.map(\.utterance) == [command, doubtful])
        #expect(rig.events.voiceNotices.isEmpty && rig.events.voiceStates.isEmpty)
        #expect(rig.session.shared.withLock { $0.openMic.voices.sentences.isEmpty })
    }

    @Test("Whoever says a plain command, it runs; the journal holds the label and nothing else")
    func everybodyCommands() async throws {
        let voices = FakeVoices([.owner, .other(1), .unsure(leansToOwner: true), .fails(SpeakerRecognizerError.tooLittleSpeech)])
        let (rig, judge) = try await rig(["Apri Safari.", "Apri Mail.", "Apri Note.", "Apri Musica."], voices: voices)
        for index in 0..<4 { #expect(await rig.hearTurn(index)) }
        #expect(voices.identified == [0, 1, 2, 3])
        #expect(speakers(rig) == ["owner", "other", "unsure", "unsure"])
        #expect(judge.calls.isEmpty)
        #expect(rig.harness.actor.performed.count == 4)
        #expect(rig.events.voiceNotices.isEmpty)
        #expect(!talking(rig)) // all of them were for OnlySky
    }

    @Test("The judge is told who spoke", arguments: [
        (FakeVoices.Voice.owner, SpeakerFact.owner), (.other(1), .someoneElse), (.unsure(leansToOwner: true), .unsure),
        (.fails(SpeakerRecognizerError.noVoiceFound), .unsure),
    ])
    func judgeIsTold(voice: FakeVoices.Voice, fact: SpeakerFact) async throws {
        let (rig, judge) = try await rig([doubtful], voices: FakeVoices([voice]))
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.map(\.speaker) == [fact])
        #expect(!rig.harness.sleeps.current.contains(80)) // known before the text
    }

    @Test("Said while a task runs too, and with the words that take its place")
    func whileRunning() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Ok."))
        let (rig, judge) = try await rig(["Lascia stare, cerca invece i voli per Parigi"], voices: FakeVoices([.other(1)]), planner: planner)
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        #expect(judge.calls.first?.speaker == .someoneElse)
        go.signal()
        #expect(await finishes(turn))
        #expect(await rig.events.waitForTurns(2))
        #expect(speakers(rig) == [nil, "other"])
    }

    // MARK: - No delay

    @Test("Never there: the judge is asked once the wait is over, as «not sure»; a plain command does not wait at all")
    func neverThere() async throws {
        let holds = [0: Latch(), 1: Latch()]
        let (rig, judge) = try await rig([command, doubtful], voices: FakeVoices([.owner], holds: holds))
        #expect(await rig.hearTurn(0))
        #expect(!rig.harness.sleeps.current.contains(SessionTiming.live.speakerSinceHeardMs))
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.sleeps.current.filter { $0 == SessionTiming.live.speakerSinceHeardMs }.count == 1)
        #expect(judge.calls.map(\.speaker) == [.unsure])
        #expect(speakers(rig) == ["unsure", "unsure"])
        holds.values.forEach { $0.signal() }
    }

    @Test("There during the wait: it counts, and the wait ends")
    func duringTheWait() async throws {
        let (hold, sleeps) = (Latch(), HeldSleeps(atLeast: 80))
        let (rig, judge) = try await rig([doubtful], voices: FakeVoices([.other(1)], holds: [0: hold]), heldSleeps: sleeps)
        rig.listener.hear(0)
        await sleeps.started.wait()
        #expect(judge.calls.isEmpty)
        hold.signal()
        #expect(await eventually { judge.calls.count == 1 })
        #expect(judge.calls.first?.speaker == .someoneElse)
        sleeps.release()
    }

    @Test("Late: «not sure» for its own sentence for good, but it counts for the voices of the last 45 s and for the owner's 20 s")
    func late() async throws {
        let hold = Latch()
        let (rig, judge) = try await rig([doubtful, doubtful], voices: FakeVoices([.owner, .other(1)], holds: [0: hold]), verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        #expect(judge.calls.map(\.speaker) == [.unsure])
        #expect(!rig.session.shared.withLock { $0.openMic.voices.followsOwner(rig.harness.clock.current, within: 20) })
        hold.signal()
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.voices.followsOwner(rig.harness.clock.current, within: 20) } })
        #expect(!talking(rig))
        // Another voice, and neither was for OnlySky.
        #expect(await rig.hearIgnored(1))
        #expect(talking(rig))
        #expect(judge.calls.map(\.speaker) == [.unsure, .someoneElse])
    }

    @Test("The wait is counted from the text: what already passed is taken off, and after the limit there is none")
    func countedFromTheText() async {
        let clock = Locked(Date(timeIntervalSince1970: 0))
        let sleeps = Locked<[Int]>([])
        var timing = SessionTiming.live
        timing.now = { clock.current }
        timing.sleep = { ms in sleeps.withLock { $0.append(ms) } }
        func sentence(textRead: Bool = true) -> SentenceSpeaker {
            clock.withLock { $0 = Date(timeIntervalSince1970: 0) }
            let speaker = SentenceSpeaker(id: 0, heardAt: clock.current, generation: 1, limitMs: timing.speakerWaitMs)
            speaker.textRead(at: clock.current)
            return speaker
        }
        func pass(_ ms: Double) { clock.withLock { $0 = $0.addingTimeInterval(ms / 1_000) } }

        #expect(timing.speakerWaitMs == 80)
        let waited = sentence()
        pass(50)
        #expect(await waited.verdict(timing: timing) == .unsure(leansToOwner: false))
        #expect(sleeps.current == [30])
        waited.resolve(.owner, at: clock.current)
        #expect(waited.verdict == .unsure(leansToOwner: false)) // it went on without it
        #expect(waited.label == "unsure" && waited.isKnown)

        let over = sentence()
        pass(80)
        #expect(await over.verdict(timing: timing) == .unsure(leansToOwner: false))
        #expect(sleeps.current == [30])

        // Nobody waited: in time or not is still told by the clock.
        let (inTime, tooLate) = (sentence(), sentence())
        pass(80)
        inTime.resolve(.other, at: clock.current)
        pass(1)
        tooLate.resolve(.other, at: clock.current)
        #expect((inTime.label, tooLate.label) == ("other", "unsure"))
        #expect(await inTime.verdict(timing: timing) == .other)
        #expect(sleeps.current == [30])
    }

    @Test("A text that is there at once leaves the voice the time a transcription took: whichever of the two waits is longer")
    func countedFromTheEndOfTheSentence() async {
        let clock = Locked(Date(timeIntervalSince1970: 0))
        let sleeps = Locked<[Int]>([])
        var timing = SessionTiming.live
        timing.now = { clock.current }
        timing.sleep = { ms in sleeps.withLock { $0.append(ms) } }
        #expect(timing.speakerSinceHeardMs == 250)
        // The text's delay after the end of the sentence, and the wait left then.
        for (textAfter, left) in [(0.0, 250), (0.1, 150), (0.17, 80), (0.6, 80)] {
            let heardAt = clock.current
            let speaker = SentenceSpeaker(
                id: 0, heardAt: heardAt, generation: 1, limitMs: timing.speakerWaitMs, sinceHeardMs: timing.speakerSinceHeardMs
            )
            clock.withLock { $0 = heardAt.addingTimeInterval(textAfter) }
            speaker.textRead(at: clock.current)
            #expect(await speaker.verdict(timing: timing) == .unsure(leansToOwner: false))
            #expect(sleeps.current.last == left)
        }
    }

    @Test("Never for partials, for typed words nor for the talk key")
    func onlyFinishedSentencesOfTheOpenMicrophone() async throws {
        let voices = FakeVoices([.other(1)])
        let (rig, _) = try await rig([command], voices: voices)
        #expect(await rig.sayPartial("Apri", segment: 1))
        await rig.harness.run("scorri giù")
        await rig.harness.speak()
        #expect(await rig.events.waitForTurns(2))
        #expect(voices.identified.isEmpty)
        #expect(speakers(rig) == [nil, nil])
        #expect(await rig.hearTurn(0))
        #expect(voices.identified == [0])
    }

    // MARK: - People talking

    @Test("Two voices within 45 s say that people are talking, unless both spoke to OnlySky", arguments: TwoVoices.cases)
    fileprivate func twoVoices(_ said: TwoVoices) async throws {
        let (rig, _) = try await rig(said.texts, voices: FakeVoices(said.voices), verdicts: [.unknown])
        await rig.hear(0)
        #expect(await eventually { rig.session.state == .idle })
        #expect(!talking(rig))
        rig.harness.advance(seconds: said.secondsApart)
        await rig.hear(1)
        #expect(await eventually { rig.session.state == .idle })
        #expect(talking(rig) == said.peopleTalk)
    }

    @Test("The judge knows it for the second sentence when the first was not for OnlySky, and it lasts 45 s from the later one")
    func knownAtOnce() async throws {
        let (rig, judge) = try await rig([doubtful, doubtful], voices: FakeVoices([.owner, .other(1)]), verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        rig.harness.advance(seconds: 30)
        #expect(await rig.hearIgnored(1))
        #expect(judge.calls.map(\.peopleTalking) == [false, true])
        rig.harness.advance(seconds: 44)
        #expect(talking(rig))
        rig.harness.advance(seconds: 2)
        #expect(!talking(rig))
    }

    @Test("OnlySky's name and the talk key end it, and the voices before no longer count", arguments: [true, false])
    func ended(byName: Bool) async throws {
        let texts = [doubtful, "OnlySky, apri Safari", doubtful]
        let (rig, _) = try await rig(texts, voices: FakeVoices([.other(1), .owner, .owner]), verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        if byName {
            #expect(await rig.hearTurn(1))
        } else {
            await rig.harness.speak()
            #expect(await rig.events.waitForTurns(1))
        }
        #expect(await rig.hearIgnored(2))
        #expect(!talking(rig))
    }

    @Test("What OnlySky itself says is nobody's voice")
    func ownVoice() async throws {
        let (rig, _) = try await rig([doubtful, doubtful], voices: FakeVoices([.owner, .other(1)]), verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        let now = rig.harness.clock.current
        rig.session.shared.withLock { $0.openMic.noteSpoken(doubtful, now: now, window: 5) }
        await rig.hear(1)
        #expect(!talking(rig))
        #expect(rig.session.shared.withLock { $0.openMic.voices.sentences.count } == 1)
        #expect(rig.events.ignoredSpeech.count == 1)
    }

    // MARK: - What is kept

    @Test("Prints of other voices: at most eight, for a minute, gone with listening")
    func prints() async throws {
        let (rig, _) = try await rig(Array(repeating: doubtful, count: 10), voices: FakeVoices((0..<10).map { .other($0) }), verdicts: [.unknown])
        func kept() -> [Int] { rig.session.shared.withLock { $0.openMic.voices.sentences.map(\.id) } }
        for index in 0..<10 { #expect(await rig.hearIgnored(index)) }
        #expect(await eventually { kept() == Array(2..<10) })
        // Nobody says anything more: they go all the same, before they are a minute old.
        rig.harness.advance(seconds: 58)
        try await Task.sleep(for: .milliseconds(20))
        #expect(kept().count == 8)
        rig.harness.advance(seconds: 2)
        #expect(await eventually { kept().isEmpty })
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.voicePruner == nil } })

        let (off, _) = try await self.rigWithOneOther()
        try await off.session.setContinuousListening(false)
        #expect(off.session.shared.withLock { $0.openMic.voices.sentences.isEmpty && $0.openMic.voicePruner == nil && $0.openMic.current == nil })
    }

    private func rigWithOneOther() async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let made = try await rig([doubtful], voices: FakeVoices([.other(1)]), verdicts: [.unknown])
        #expect(await made.rig.hearIgnored(0))
        #expect(made.rig.session.shared.withLock { $0.openMic.voices.holdsPrints && $0.openMic.voicePruner != nil })
        return made
    }

    @Test("A print that comes when listening is off again is thrown away")
    func afterListening() async throws {
        let hold = Latch()
        let (rig, _) = try await rig([doubtful], voices: FakeVoices([.other(1)], holds: [0: hold]), verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        try await rig.session.setContinuousListening(false)
        try await rig.session.setContinuousListening(true)
        hold.signal()
        try await Task.sleep(for: .milliseconds(20))
        #expect(rig.session.shared.withLock { $0.openMic.voices.sentences.isEmpty })
        #expect(!talking(rig))
    }

    @Test("No event, record or line about a sentence ever shows a print or the owner's data")
    func nothingLeaks() async throws {
        let (rig, _) = try await rig([command, doubtful], voices: FakeVoices([.other(1)]))
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        let line = ReasonedJournalLine(record: rig.harness.journal.records[0], outcomeReasons: [], speaker: "other")
        let keys = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(line)) as? [String: Any])
        #expect(keys["speaker"] as? String == "other")
        #expect(!keys.keys.contains { $0.lowercased().contains("voice") || $0.lowercased().contains("print") })
        let plain = ReasonedJournalLine(record: rig.harness.journal.records[0], outcomeReasons: [])
        #expect(try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any] != nil)
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("speaker"))
        #expect(!"\(HeardVoice(verdict: .owner, print: FakeVoices.print(3), speechSeconds: 2.5))".contains("1.0"))
    }

    // MARK: - Why it was not recognised

    private static func heard(_ verdict: SpeakerVerdict, _ similarity: Float?, seconds: Double) -> FakeVoices.Voice {
        .heard(HeardVoice(verdict: verdict, print: FakeVoices.print(0), speechSeconds: seconds, similarity: similarity))
    }

    @Test("The journal has the numbers behind the label: how like the learned voice, and how much speech; absent when not known")
    func numbersInTheJournal() async throws {
        let voices = FakeVoices([
            Self.heard(.unsure(leansToOwner: true), 0.6249, seconds: 4.26), Self.heard(.owner, 0.915, seconds: 2),
            Self.heard(.other, nil, seconds: 3.04), Self.heard(.other, .nan, seconds: .infinity), .fails(SpeakerRecognizerError.tooLittleSpeech),
        ])
        let (rig, _) = try await rig(["Apri Safari.", "Apri Mail.", "Apri Note.", "Apri Musica.", "Apri Foto."], voices: voices)
        for index in 0..<5 { #expect(await rig.hearTurn(index)) }
        let details = rig.harness.journal.details.compactMap { $0 }
        #expect(details.map(\.speaker) == ["unsure", "owner", "other", "other", "unsure"])
        #expect(details.map(\.speakerScore) == [0.62, 0.92, nil, nil, nil])
        #expect(details.map(\.speakerSeconds) == [4.3, 2, 3, nil, nil])
        #expect(details.map(\.speakerLate) == [false, false, false, false, false])
    }

    @Test("Late: the journal says so, with the numbers if they came before the turn ended", arguments: [true, false])
    func lateInTheJournal(comes: Bool) async throws {
        let hold = Latch()
        let session = Locked<Session?>(nil)
        let known: @Sendable () -> Bool = { session.current?.shared.withLock { $0.openMic.voices.sentences.first?.voice != nil } ?? false }
        let planner = FakePlanner([.call { if comes { hold.signal(); _ = await eventually(known); try? await Task.sleep(for: .milliseconds(20)) } }], outcome: .done(summary: "Ecco."))
        let voices = FakeVoices([Self.heard(.owner, 0.8, seconds: 5)], holds: [0: hold])
        let (rig, _) = try await rig([doubtful], voices: voices, planner: planner)
        session.withLock { $0 = rig.session }
        #expect(await rig.hearTurn(0))
        let details = try #require(rig.harness.journal.details.first ?? nil)
        #expect(details.speaker == "unsure")
        #expect(details.speakerLate)
        #expect(details.speakerScore == (comes ? 0.8 : nil))
        #expect(details.speakerSeconds == (comes ? 5 : nil))
        hold.signal()
        session.withLock { $0 = nil }
    }

    @Test("Words written beside a task have the numbers too")
    func numbersBesideATask() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Ok."))
        let voices = FakeVoices([Self.heard(.unsure(leansToOwner: true), 0.5, seconds: 1.5)])
        let (rig, _) = try await rig(["OnlySky, come stai?"], voices: voices, planner: planner)
        let turn = Task { await rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        rig.listener.hear(0)
        #expect(await eventually { rig.harness.journal.records.count == 1 })
        let details = try #require(rig.harness.journal.details.first ?? nil)
        #expect((details.speaker, details.speakerScore, details.speakerSeconds) == ("unsure", 0.5, 1.5))
        go.signal()
        #expect(await finishes(turn))
    }

    @Test("In the file: three keys, plain numbers, none of them when nothing is known")
    func numbersInTheFile() throws {
        let directory = ReasonedJournalTests.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = ReasonedJSONLJournal(directory: directory)
        journal.append(ReasonedJournalTests.record, details: JournalDetails(speaker: "unsure", speakerScore: 0.62, speakerSeconds: 4.3, speakerLate: true))
        journal.append(ReasonedJournalTests.record, details: JournalDetails(speaker: "unsure"))
        journal.append(ReasonedJournalTests.record, details: JournalDetails(speaker: "owner", speakerScore: .nan, speakerSeconds: .infinity))
        let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        #expect(journal.writeFailures == 0)
        #expect(lines.count == 3)
        #expect(lines.first?.contains(#""speaker":"unsure","speakerLate":true,"speakerScore":0.62,"speakerSeconds":4.3"#) == true)
        #expect(lines.dropFirst().allSatisfy { !$0.contains("speakerScore") && !$0.contains("speakerSeconds") && !$0.contains("speakerLate") })
    }

    // MARK: - The owner's voice spares the judge

    private static let order = "Avvialo pure."

    @Test("In a conversation, a clear order surely in the owner's voice runs with no judge; any other voice, or none, is judged as before", arguments: [
        (FakeVoices.Voice?.some(.owner), true), (.some(.unsure(leansToOwner: true)), false), (.some(.other(1)), false),
        (.some(.fails(SpeakerRecognizerError.tooLittleSpeech)), false), (nil, false),
    ])
    func ownersOrder(voice: FakeVoices.Voice?, spared: Bool) async throws {
        let (rig, judge) = try await rig([Self.order], voices: voice.map { FakeVoices([$0]) })
        rig.session.openConversationWindow()
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.count == (spared ? 0 : 1))
        #expect(rig.harness.journal.records.map(\.utterance) == [Self.order])
    }

    @Test("Only in a conversation, only for a clear order, and never for what sends, buys or deletes", arguments: [
        (order, false), ("Chissà se mi trovi un volo per Parigi", true), ("Cancella tutto", true),
    ])
    func ownersOtherWords(text: String, inConversation: Bool) async throws {
        let (rig, judge) = try await rig([text], voices: FakeVoices([.owner]))
        if inConversation { rig.session.openConversationWindow() }
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.count == 1)
    }

    @Test("The owner's voice that comes during the 80 ms spares the judge too")
    func ownersVoiceIsWaitedFor() async throws {
        // It comes during the wait.
        let (hold, sleeps) = (Latch(), HeldSleeps(atLeast: 80))
        let (rig, judge) = try await rig([Self.order], voices: FakeVoices([.owner], holds: [0: hold]), heldSleeps: sleeps)
        rig.session.openConversationWindow()
        rig.listener.hear(0)
        await sleeps.started.wait()
        #expect(rig.harness.journal.records.isEmpty)
        hold.signal()
        #expect(await rig.events.waitForTurns(1))
        #expect(judge.calls.isEmpty)
        sleeps.release()
    }

    @Test("The owner's voice never there: one wait, then the judge as before; commands whoever says them wait for nothing")
    func ownersVoiceNeverThere() async throws {
        let holds = [0: Latch(), 1: Latch(), 2: Latch()]
        let (late, asked) = try await rig([Self.order, command, "Chiudi Apple Music"], voices: FakeVoices([.owner], holds: holds))
        late.session.openConversationWindow()
        #expect(await late.hearTurn(0))
        #expect(late.harness.sleeps.current.filter { $0 == SessionTiming.live.speakerSinceHeardMs }.count == 1)
        #expect(asked.calls.map(\.speaker) == [.unsure])
        late.session.openConversationWindow()
        #expect(await late.hearTurn(1))
        late.session.openConversationWindow()
        #expect(await late.hearTurn(2))
        #expect(late.harness.sleeps.current.filter { $0 == SessionTiming.live.speakerSinceHeardMs }.count == 1)
        #expect(asked.calls.count == 1)
        holds.values.forEach { $0.signal() }
    }

    @Test("A stop while the voice is waited for drops the order")
    func stoppedWhileWaiting() async throws {
        let (hold, sleeps) = (Latch(), HeldSleeps(atLeast: 80))
        let (rig, judge) = try await rig([Self.order], voices: FakeVoices([.owner], holds: [0: hold]), heldSleeps: sleeps)
        rig.session.openConversationWindow()
        rig.listener.hear(0)
        await sleeps.started.wait()
        rig.session.cancel()
        hold.signal()
        #expect(await eventually { rig.session.shared.withLock { !$0.openMic.processing && $0.openMic.dispatched == 0 } })
        #expect(rig.harness.journal.records.isEmpty)
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(judge.calls.isEmpty)
        sleeps.release()
    }
}
