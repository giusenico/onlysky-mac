// Whom the owner is talking to. After a sentence that was not for OnlySky people are probably talking to
// each other: for 45 s nothing is taken for a follow-up of OnlySky's, and only a clear yes of the judge admits what is doubtful.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// Not a request, with no conversation open.
private let chat = "Mi ha detto Marco che domani arriva il pacco."
private let toAFriend = "E l'hai montato tu?"

@Suite("Whom the owner is talking to")
struct PeopleTalkingTests {
    private func rig(
        _ texts: [String], verdicts: [AddresseeVerdict] = [.notForAssistant], judged: Bool = true, planner: FakePlanner = FakePlanner([], outcome: .done(summary: "Ecco.")),
        responder: FakeResponder? = FakeResponder([.text("Bene.")]), monthlyCapUSD: Double? = nil, ledger: MonthlyLedger? = nil, pushToTalkText: String = "scorri giù"
    ) async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let judge = FakeJudge(verdicts)
        let mac = AppsOnScreen()
        let rig = try await ListeningRig.make(
            texts, judge: judged ? judge : nil, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), monthlyLedger: ledger, monthlyCapUSD: monthlyCapUSD,
            pushToTalkText: pushToTalkText, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder
        )
        return (rig, judge)
    }

    private func talking(_ rig: ListeningRig) -> Bool { rig.session.peopleTalking(now: rig.harness.clock.current) }
    private func openConversation(_ rig: ListeningRig) { rig.session.openConversationWindow() }

    @Test("The command for OnlySky runs, the friend's question gets no answer, the next command runs")
    func fromThoughtToOrder() async throws {
        let responder = FakeResponder([.text("No, non l'ho montato io.")])
        let texts = [chat, trailingFirefox, toAFriend, "Ciao, mi apri le mappe?"]
        let (rig, judge) = try await rig(texts, verdicts: [.forAssistant, .notForAssistant], responder: responder)
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.actor.performed == [.open(app: "Firefox"), .key(KeyChord(modifiers: [.cmd], key: "n"))])
        // As if OnlySky had replied, which is when the question got an answer.
        openConversation(rig)
        #expect(await rig.hearIgnored(2))
        #expect(responder.calls.isEmpty)
        #expect(await rig.hearTurn(3))
        #expect(rig.harness.actor.performed.last == .open(app: "Maps"))
        #expect(judge.calls.map(\.transcript) == [trailingFirefox, toAFriend])
        #expect(judge.calls.map(\.peopleTalking) == [true, true])
        // Nothing of what was not for OnlySky is kept.
        #expect(rig.harness.journal.records.map(\.utterance) == [trailingFirefox, "Ciao, mi apri le mappe?"])
        let note = rig.session.memoryContext(now: rig.harness.clock.current) ?? ""
        #expect(!note.contains("montato") && !note.contains("Marco"))
        #expect(!judge.calls.contains { $0.recentTurns?.contains("Marco") == true })
    }

    @Test("What says that people are talking, and what does not", arguments: [
        (chat, [AddresseeVerdict.unknown], true), ("Chissà dove ho messo le chiavi di casa mia ieri", [.notForAssistant], true),
        (toAFriend, [.notForAssistant], true), (toAFriend, [.unknown], false), ("Domani.", [.unknown], false), ("Grazie a tutti", [.unknown], false),
        ("Sì.", [.unknown], false), ("Apri Safari.", [.unknown], false),
    ])
    func noted(sentence: String, verdicts: [AddresseeVerdict], expected: Bool) async throws {
        let (rig, _) = try await rig([sentence], verdicts: verdicts)
        await rig.hear(0)
        #expect(await eventually { rig.session.state == .idle })
        #expect(talking(rig) == expected)
    }

    @Test("Not noted for a sentence dropped for a limit, nor for an acknowledgement in conversation")
    func notNoted() async throws {
        let (rig, _) = try await rig(["Grazie.", toAFriend], verdicts: [.unknown])
        openConversation(rig)
        #expect(await rig.hearIgnored(0))
        #expect(!talking(rig))
        let now = rig.harness.clock.current
        rig.session.shared.withLock { state in
            for _ in 0..<100 { _ = state.openMic.takeJudgeCall(now: now, limit: 100) }
        }
        #expect(await rig.hearIgnored(1))
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(toAFriend, Messages.ignoredRateLimited))
        #expect(!talking(rig))
    }

    @Test("45 s from the last one, then as before")
    func runsOut() async throws {
        let (rig, judge) = try await rig([chat, chat, toAFriend, toAFriend], verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        rig.harness.advance(seconds: 30)
        #expect(await rig.hearIgnored(1))
        rig.harness.advance(seconds: 44)
        openConversation(rig)
        #expect(talking(rig))
        #expect(!rig.session.openMicContext(now: rig.harness.clock.current).inConversation)
        // Nobody could say: dropped.
        #expect(await rig.hearIgnored(2))
        rig.harness.advance(seconds: 1)
        #expect(!talking(rig))
        #expect(rig.session.openMicContext(now: rig.harness.clock.current).inConversation)
        // The same sentence, in conversation: likely, so it runs.
        #expect(await rig.hearTurn(3))
        #expect(judge.calls.map(\.peopleTalking) == [true, false])
    }

    @Test("OnlySky's name in a sentence ends it at once", arguments: ["OnlySky, come stai?", "Senti Only Sky, raccontami una barzelletta"])
    func name(sentence: String) async throws {
        let (rig, judge) = try await rig([chat, sentence], verdicts: [.forAssistant])
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearTurn(1))
        #expect(!talking(rig))
        #expect(judge.calls.allSatisfy { !$0.peopleTalking })
        // The reply opens the conversation as always.
        #expect(rig.session.openMicContext(now: rig.harness.clock.current).inConversation)
    }

    @Test("So does the talk key; listening off forgets it too")
    func talkKeyAndOff() async throws {
        let (rig, _) = try await rig([chat, chat])
        #expect(await rig.hearIgnored(0))
        // Right Option held to type «@»: not talking.
        rig.harness.input.send(.talkDown)
        #expect(await eventually { rig.session.state == .listening })
        rig.harness.input.send(.talkCancelled)
        #expect(await eventually { rig.session.state == .idle })
        #expect(talking(rig))
        await rig.harness.speak()
        #expect(await rig.events.waitForTurns(1))
        #expect(!talking(rig))

        #expect(await rig.hearIgnored(1))
        #expect(talking(rig))
        try await rig.session.setContinuousListening(false)
        #expect(!talking(rig))
        try await rig.session.setContinuousListening(true)
        #expect(!talking(rig))
    }

    @Test("A likely sentence nobody could judge is dropped: unknown, no judge, the monthly cap", arguments: ["unknown", "no judge", "cap"])
    func doubt(kind: String) async throws {
        let order = "cerca voli per Roma"
        let ledger = MonthlyLedger(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("people-\(UUID().uuidString)"),
            now: { Date(timeIntervalSince1970: 1_000_000) }, calendar: Calendar(identifier: .gregorian)
        )
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig(
            [chat, order], verdicts: [.unknown], judged: kind != "no judge", planner: planner, monthlyCapUSD: kind == "cap" ? 0 : nil, ledger: kind == "cap" ? ledger : nil
        )
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearIgnored(1))
        #expect(rig.events.ignoredSpeech.last == Messages.ignoredSpeech(order, Messages.ignoredNotSure))
        #expect(planner.runs.isEmpty && rig.events.records.isEmpty)
        // Doubt is not a no.
        rig.harness.advance(seconds: 46)
        #expect(!talking(rig))
    }

    @Test("With a yes it runs, and a talk gets its answer, which opens the conversation", arguments: [AddresseeVerdict.forAssistant, .conversation])
    func admitted(verdict: AddresseeVerdict) async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let responder = FakeResponder([.text("Bene.")])
        let (rig, judge) = try await rig([chat, "cerca voli per Roma"], verdicts: [verdict], planner: planner, responder: responder)
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearTurn(1))
        #expect(judge.calls.map(\.peopleTalking) == [true])
        #expect(planner.runs.count == (verdict == .forAssistant ? 1 : 0))
        #expect(responder.calls.count == (verdict == .conversation ? 1 : 0))
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
    }

    @Test("What keeps its rules: plain commands, stop words, the answer to OnlySky's own question")
    func unchanged() async throws {
        let planner = FakePlanner([], outcome: .ask("Dove vuoi cercare?"))
        let (rig, judge) = try await rig([chat, "Scorri giù.", chat, "Amazon."], planner: planner)
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.actor.performed.count == 1)

        // The question comes first, then people talk.
        await rig.harness.run("sistema le finestre di lavoro")
        rig.session.notePeopleTalking()
        #expect(talking(rig))
        #expect(await rig.hearTurn(3))
        #expect(planner.runs.map(\.goal).last == "Amazon.")
        #expect(judge.calls.isEmpty)
    }

    @Test("Long after OnlySky's last answer an order that is not plain is judged, not run at once")
    func orderIsJudged() async throws {
        let order = "ora apri un attimo Safari"
        let (rig, judge) = try await rig([order, chat, order, order], verdicts: [.notForAssistant, .forAssistant])
        openConversation(rig)
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.isEmpty)
        rig.harness.advance(seconds: 100)
        rig.session.notePeopleTalking()
        #expect(await rig.hearIgnored(2))
        #expect(await rig.hearTurn(3))
        #expect(judge.calls.map(\.peopleTalking) == [true, true])
        #expect(rig.harness.actor.performed == [.open(app: "Safari"), .open(app: "Safari")])
    }

    @Test("While a task runs the rules stay, the judge is told")
    func whileRunning() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Ecco."))
        let (rig, judge) = try await rig(["cerca anche i treni", "cerca anche gli hotel"], verdicts: [.notForAssistant, .forAssistant], planner: planner)
        let turn = Task { await rig.harness.run("trova i voli per Roma e mettili in una tabella") }
        #expect(await eventually { started.isOpen })
        #expect(await rig.hearIgnored(0))
        #expect(talking(rig))
        await rig.hear(1)
        #expect(await eventually { rig.events.queued.count == 1 })
        go.signal()
        await turn.value
        #expect(judge.calls.map(\.peopleTalking) == [false, true])
        #expect(planner.instructionBatches.first?.count == 1)
    }

    @Test("Only the date is kept")
    func onlyTheDate() async throws {
        let (rig, _) = try await rig([chat])
        #expect(await rig.hearIgnored(0))
        #expect(rig.harness.journal.records.isEmpty)
        #expect(rig.session.memoryContext(now: rig.harness.clock.current) == nil)
        let state = rig.session.shared.withLock { "\($0.openMic)" }
        #expect(!state.contains("Marco") && !state.contains("pacco"))
    }
}
