// «Vuoi che guardi lo schermo?» is answered by a plain yes or no only, and the yes only ever looks; a remark no judge could judge is
// only talk.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// Heard with nothing running, judged `talk`; the responder says the Mac is needed.
private let chat = "chissà cosa c'è in questa pagina"

/// Every way of acting on the Mac.
private let everyAction: [Action] = [
    PlannerSample.onSalva, .press(4), .clickElement(4), .key(KeyChord(modifiers: [], key: "return")), .type(element: nil, text: "ciao"),
    .scroll(.down, amount: 3), .open(app: "Spotify"), .movePointer(x: 230, y: 215),
    .pointerClick(x: 230, y: 215, button: .right, count: 1, modifiers: []),
    .drag(fromX: 130, fromY: 115, toX: 230, toY: 215, modifiers: []),
    .stroke(points: [StrokePoint(x: 130, y: 115), StrokePoint(x: 230, y: 215)], holdMs: 0, smooth: false, modifiers: []),
    .holdKey(KeyChord(modifiers: [], key: "right"), ms: 500),
]

private func rig(
    _ texts: [String], verdicts: [AddresseeVerdict] = [.conversation, .notForAssistant], judged: Bool = true,
    planner: any VisionPlanning, responder: FakeResponder? = FakeResponder([.needsMac]),
    reader: FakeReader = FakeReader(PlannerSample.snapshot()), limits: RunLimits = RunLimits(), pushToTalkText: String = "sì"
) async throws -> (rig: ListeningRig, judge: FakeJudge) {
    let judge = FakeJudge(verdicts)
    let rig = try await ListeningRig.make(
        texts, judge: judged ? judge : nil, mode: .act, reader: reader, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        pushToTalkText: pushToTalkText, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), limits: limits,
        responder: responder
    )
    return (rig, judge)
}

@Suite("Who answers «Vuoi che guardi lo schermo?»")
struct OfferAnswerTests {
    @Test("Only a plain yes, whole, the name allowed", arguments: [
        ("Sì.", true), ("sì guarda", true), ("Guarda!", true), ("guarda pure", true), ("ok", true), ("Va bene.", true),
        ("certo", true), ("dai", true), ("Sì, grazie.", true), ("OnlySky, sì", true), ("sì, OnlySky", true), ("yes please", true),
        ("Sì, ma prima apri Safari", false), ("guarda che bello", false), ("guarda la tele", false), ("ok procedi", false),
        ("sì, elimina tutto", false), ("grazie", false), ("OnlySky", false), ("no", false), ("Passami il sale.", false), ("", false),
    ])
    func plainYes(utterance: String, expected: Bool) {
        #expect(Conversation.isPlainYes(utterance) == expected)
    }

    @Test("What else is said in the room is judged as if nothing had been asked", arguments: [
        "Passami il sale.", "Marco, hai visto le chiavi?", "Il presidente ha dichiarato che il governo andrà avanti.",
        "guarda che bello", "sì, elimina tutto",
    ])
    func room(sentence: String) async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let (rig, _) = try await rig([chat, sentence], planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.spoken == [Messages.offerToLook])
        let context = rig.session.openMicContext(now: rig.harness.clock.current)
        #expect(!context.awaitingAnswer)
        #expect(!context.inConversation)

        #expect(await rig.hearIgnored(1))
        #expect(planner.runs.isEmpty)
        #expect(rig.harness.capturer.captures == 0)
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.events.records.count == 1)
    }

    @Test("The yes runs the sentence the offer was about, which only looks: nothing is done, no panel appears", arguments: [
        "Sì.", "sì guarda", "OnlySky, va bene",
    ])
    func looksOnly(yes: String) async throws {
        let planner = FakePlanner(
            [.capture] + everyAction.map(FakePlanner.Step.perform)
                + [.confirm("Procedo?"), .confirmAt("Premo Salva?", CGPoint(x: 230, y: 215)), .perform(PlannerSample.onSalva),
                   .zoom(CGRect(x: 0, y: 0, width: 100, height: 100)), .perform(.wait(ms: 200)), .tell("Un attimo.")],
            outcome: .done(summary: "È una pagina di ricette.")
        )
        let (rig, _) = try await rig([chat, yes], planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))

        #expect(planner.runs.map(\.goal) == [chat])
        #expect(planner.contexts.first??.contains(Messages.lookOnlyNote) == true)
        #expect(planner.results.dropLast(2) == ArraySlice(everyAction.map { _ in PlannerActionResult.denied(Messages.lookOnly) }))
        #expect(planner.results.suffix(2) == [.denied(Messages.lookOnly), .performed(.ok)])
        #expect(planner.confirmations == [.denied, .denied])
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(!rig.events.states.contains(.awaitingConfirmation))
        // Looking works: a screenshot, a sentence beside the run, the reply.
        #expect(rig.harness.capturer.captures == 1)
        #expect(rig.events.asides.map(\.text) == ["Un attimo."])
        #expect(rig.events.spoken.last == "È una pagina di ricette.")
        #expect(rig.events.failures.isEmpty)
        #expect(rig.harness.journal.records.last?.utterance == chat)
        #expect(rig.harness.journal.records.last?.route == Route.planner.name)
        // What was to be typed is not in the journal.
        #expect(rig.harness.journal.records.last?.actions.contains { $0.contains("ciao") } == false)
    }

    @Test("Typed or by push-to-talk: the same rule", arguments: [true, false])
    func otherWays(typed: Bool) async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig([chat], planner: planner)
        #expect(await rig.hearTurn(0))
        if typed { await rig.harness.run("sì") } else { await rig.harness.speak() }
        #expect(await rig.events.waitForTurns(2))
        #expect(planner.runs.map(\.goal) == [chat])
        #expect(planner.results == [.denied(Messages.lookOnly)])
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("A typed no: nothing is looked at")
    func typedNo() async throws {
        let planner = FakePlanner()
        let (rig, _) = try await rig([chat], planner: planner)
        #expect(await rig.hearTurn(0))
        await rig.harness.run("no grazie")
        #expect(rig.events.spoken == [Messages.offerToLook, Messages.offerDeclined])
        #expect(planner.runs.isEmpty)
    }

    @Test("Once its time is over, or something else was asked, a yes from the room is nothing")
    func expired() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Ecco."))
        let (late, _) = try await rig([chat, "Sì."], planner: planner)
        #expect(await late.hearTurn(0))
        late.harness.advance(seconds: 61)
        #expect(await late.hearIgnored(1))
        #expect(planner.runs.isEmpty)

        let (other, _) = try await rig([chat, "Sì."], planner: planner)
        #expect(await other.hearTurn(0))
        await other.harness.run("scorri giù")
        #expect(await other.hearIgnored(1))
        #expect(planner.runs.isEmpty)
    }

    @Test("An excluded app in front: nothing is looked at, nothing is opened")
    func excludedApp() async throws {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: [])
        let planner = FakePlanner([.capture], outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig(["secondo me dovresti aprire Safari", "Sì."], planner: planner, reader: FakeReader(excluded))
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        #expect(rig.events.failures == [Messages.excludedApp])
        #expect(planner.runs.isEmpty)
        #expect(rig.harness.capturer.captures == 0)
        #expect(rig.harness.actor.performed.isEmpty)
    }
}

@Suite("What a look leaves behind")
struct LookMemoryTests {
    @Test("A question it ended with takes a yes, which only looks: it does nothing on the Mac. The rest is for the judge", arguments: [
        ("Sì.", true), ("Quello a destra.", false),
    ])
    func question(sentence: String, looks: Bool) async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .ask("Vuoi che prema Salva?"))
        let (rig, _) = try await rig([chat, "Sì.", sentence], planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        #expect(rig.events.spoken.last == "Vuoi che prema Salva?")
        #expect(!rig.session.openMicContext(now: rig.harness.clock.current).awaitingAnswer)
        #expect(!rig.session.continuesLastTurn(sentence, now: rig.harness.clock.current))
        #expect(await (looks ? rig.hearTurn(2) : rig.hearIgnored(2)))
        #expect(planner.runs.count == (looks ? 2 : 1))
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.confirmer.asked.isEmpty)
    }

    @Test("Cut short, «continua» looks again and still does nothing")
    func resumed() async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .stopped("Troppi passi."), ending: .idleTurns)
        let (rig, _) = try await rig([chat, "Sì."], planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        await rig.harness.run("continua")
        #expect(planner.runs.map(\.goal) == [chat, chat])
        #expect(planner.results == [.denied(Messages.lookOnly), .denied(Messages.lookOnly)])
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("Later notes say that it was no request")
    func note() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig([chat, "Sì."], planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        let note = try #require(rig.session.memoryContext(now: rig.harness.clock.current))
        #expect(note.components(separatedBy: TurnMemory.noRequestNote).count == 3)
    }

    @Test("A request said to OnlySky while it looks is not for the look, which could not do it: it is the next turn")
    func instruction() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .call { started.signal(); await go.wait() }, .instructions, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco.")
        )
        let request = "OnlySky, compila il modulo con i miei dati"
        let (rig, _) = try await rig([chat, "Sì.", request], planner: planner)
        #expect(await rig.hearTurn(0))
        rig.listener.hear(1)
        #expect(await eventually { started.isOpen })
        await rig.hear(2)
        #expect(await eventually { rig.events.queued == [request] })
        go.signal()
        #expect(await rig.events.waitForTurns(3))
        #expect(planner.runs.map(\.goal) == [chat, request])
        #expect(planner.instructionBatches == [[], []])
        #expect(planner.results == [.denied(Messages.lookOnly), .performed(.ok)])
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
    }
}

@Suite("A remark the judge could not judge")
struct UnjudgedRemarkTests {
    private static let remark = "Mi sa che la stampante non va."

    /// The first turn opens the conversation window, where the remark is `.likelyCommand`.
    private func hear(_ sentence: String, judged: Bool, planner: FakePlanner) async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let responder = FakeResponder([.text("Bene.")], [.needsMac])
        let (rig, judge) = try await rig(["OnlySky, come stai?", sentence], verdicts: [.unknown], judged: judged, planner: planner, responder: responder)
        #expect(await rig.hearTurn(0))
        return (rig, judge)
    }

    @Test("Unknown verdict or no judge: it is talk, which offers to look and never reaches the planner", arguments: [true, false])
    func remark(judged: Bool) async throws {
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto."))
        let (rig, judge) = try await hear(Self.remark, judged: judged, planner: planner)
        #expect(await rig.hearTurn(1))
        #expect(judge.calls.count == (judged ? 1 : 0))
        #expect(rig.events.spoken == ["Bene.", Messages.offerToLook])
        #expect(planner.runs.isEmpty)
        #expect(rig.harness.capturer.captures == 0)
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("What wants more than words runs as before", arguments: [true, false])
    func request(judged: Bool) async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Fatto."))
        let request = "compila il modulo con i miei dati"
        let (rig, _) = try await hear(request, judged: judged, planner: planner)
        #expect(await rig.hearTurn(1))
        #expect(planner.runs.map(\.goal) == [request])
    }

    @Test("With nobody talking to OnlySky, a remark nobody could judge stays unheard")
    func unsure() async throws {
        let planner = FakePlanner()
        let responder = FakeResponder([.text("Bene.")])
        let (rig, _) = try await rig(["Come stai?"], verdicts: [.unknown], planner: planner, responder: responder)
        #expect(await rig.hearIgnored(0))
        #expect(responder.calls.isEmpty)
    }
}

@Suite("Looking without asking")
struct LookWithoutAskingTests {
    private static let question = "e secondo te cosa c'è in questa pagina?"

    /// The first turn's reply opens the conversation window.
    private func inConversation(_ sentence: String, verdict: AddresseeVerdict = .conversation, planner: FakePlanner, limits: RunLimits = RunLimits()) async throws -> ListeningRig {
        let responder = FakeResponder([.text("Bene.")], [.needsMac])
        let (rig, _) = try await rig(["OnlySky, come stai?", sentence], verdicts: [verdict], planner: planner, responder: responder, limits: limits)
        #expect(await rig.hearTurn(0))
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
        return rig
    }

    @Test("In conversation, judged talk: it looks at once, in the same turn, and can do nothing else")
    func looks() async throws {
        let planner = FakePlanner(
            [.capture] + everyAction.map(FakePlanner.Step.perform) + [.confirm("Procedo?"), .confirmAt("Premo Salva?", CGPoint(x: 230, y: 215))],
            outcome: .done(summary: "È una pagina di ricette.")
        )
        let rig = try await inConversation(Self.question, planner: planner)
        #expect(await rig.hearTurn(1))
        #expect(rig.events.records.count == 2)
        #expect(!rig.events.spoken.contains(Messages.offerToLook))
        #expect(rig.events.spoken.last == "È una pagina di ricette.")
        #expect(planner.runs.map(\.goal) == [Self.question])
        #expect(planner.contexts.first??.contains(Messages.lookOnlyNote) == true)
        #expect(planner.results == everyAction.map { _ in PlannerActionResult.denied(Messages.lookOnly) })
        #expect(planner.confirmations == [.denied, .denied])
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(rig.harness.confirmer.asked.isEmpty)
        #expect(rig.harness.journal.records.last?.route == Route.planner.name)
        // The conversation goes on.
        #expect(rig.session.inConversation(now: rig.harness.clock.current))
        let note = try #require(rig.session.memoryContext(now: rig.harness.clock.current))
        #expect(note.contains(TurnMemory.noRequestNote))
    }

    @Test("With no verdict, or no conversation open, or people talking, it still asks")
    func stillAsks() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Ecco."))
        let unjudged = try await inConversation("Mi sa che la stampante non va.", verdict: .unknown, planner: planner)
        #expect(await unjudged.hearTurn(1))
        #expect(unjudged.events.spoken.last == Messages.offerToLook)

        let (cold, _) = try await rig([chat], planner: planner)
        #expect(await cold.hearTurn(0))
        #expect(cold.events.spoken == [Messages.offerToLook])

        let talking = try await inConversation(chat, planner: planner)
        talking.session.notePeopleTalking()
        #expect(await talking.hearTurn(1))
        #expect(talking.events.spoken.last == Messages.offerToLook)
        #expect(planner.runs.isEmpty)
    }

    @Test("An excluded app in front: nothing is looked at")
    func excludedApp() async throws {
        let planner = FakePlanner([.capture], outcome: .done(summary: "Ecco."))
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: [])
        let responder = FakeResponder([.text("Bene.")], [.needsMac])
        let (rig, _) = try await rig(["OnlySky, come stai?", Self.question], verdicts: [.conversation], planner: planner, responder: responder, reader: FakeReader(excluded))
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        #expect(rig.events.failures == [Messages.excludedApp])
        #expect(planner.runs.isEmpty && rig.harness.capturer.captures == 0)
    }

    @Test("What is said meanwhile is not for the look, but for the next turn")
    func instruction() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .call { started.signal(); await go.wait() }, .instructions, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco.")
        )
        let request = "OnlySky, compila il modulo con i miei dati"
        let responder = FakeResponder([.text("Bene.")], [.needsMac])
        let (rig, _) = try await rig(["OnlySky, come stai?", Self.question, request], verdicts: [.conversation], planner: planner, responder: responder)
        #expect(await rig.hearTurn(0))
        rig.listener.hear(1)
        #expect(await eventually { started.isOpen })
        await rig.hear(2)
        #expect(await eventually { rig.events.queued == [request] })
        go.signal()
        #expect(await rig.events.waitForTurns(3))
        #expect(planner.runs.map(\.goal) == [Self.question, request])
        #expect(planner.instructionBatches == [[], []])
        #expect(rig.harness.actor.performed == [PlannerSample.onSalva])
    }
}
