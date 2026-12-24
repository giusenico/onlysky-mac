// It always answers. Thinking aloud is not a conversation between people; a «no» of the judge does not keep that going by itself;
// it looks instead of asking whether to look; a plan cut short does not end the turn.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let aloud = "Vediamo un po' se funziona"
private let toAFriend = "E l'hai montato tu?"
private let chat = "Mi ha detto Marco che domani arriva il pacco."
private let nextOrder = "Benissimo. Lanciami subito Apple Music."

@Suite("People talking, or the owner alone")
struct OwnerAloneTests {
    private func rig(
        _ texts: [String], verdicts: [AddresseeVerdict], voices: FakeVoices? = FakeVoices([.owner]), planner: FakePlanner = FakePlanner([], outcome: .done(summary: "Ecco.")),
        responder: FakeResponder = FakeResponder([.text("Bene.")])
    ) async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let judge = FakeJudge(verdicts)
        let mac = AppsOnScreen()
        let rig = try await ListeningRig.make(
            texts, judge: judge, mode: .act, reader: mac.reader, actor: mac.actor,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder, voices: voices
        )
        return (rig, judge)
    }

    private func talking(_ rig: ListeningRig) -> Bool { rig.session.peopleTalking(now: rig.harness.clock.current) }

    @Test("A thought said aloud, then the next order runs at once, with no judge")
    func fromThoughtToOrder() async throws {
        let (rig, judge) = try await rig([aloud, nextOrder], verdicts: [.notForAssistant])
        rig.session.openConversationWindow()
        #expect(await rig.hearIgnored(0))
        #expect(!talking(rig))
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.actor.performed == [.open(app: "Music")] && judge.calls.count == 1)
    }

    @Test("Two in a row do say it, whoever speaks; a request for OnlySky between them starts again", arguments: [true, false])
    func twoInARow(withRequest: Bool) async throws {
        let (rig, _) = try await rig([chat, "Scorri giù.", chat], verdicts: [.unknown])
        #expect(await rig.hearIgnored(0))
        if withRequest { #expect(await rig.hearTurn(1)) }
        #expect(await rig.hearIgnored(2))
        #expect(talking(rig) == !withRequest)
    }

    @Test("Somebody else's voice says it with one; two over 45 s apart do not")
    func otherVoiceAndAge() async throws {
        let (rig, _) = try await rig([chat], verdicts: [.unknown], voices: FakeVoices([.other(1)]))
        // Known before its text is judged: the voice is waited for by the judge only.
        #expect(await rig.hearIgnored(0))
        let (alone, _) = try await self.rig([chat, chat], verdicts: [.unknown])
        #expect(await alone.hearIgnored(0))
        alone.harness.advance(seconds: 46)
        #expect(await alone.hearIgnored(1))
        #expect(!talking(alone))
    }

    @Test("A judge told that people are talking does not keep it going by its own no")
    func noLoop() async throws {
        let (rig, judge) = try await rig([chat, toAFriend, toAFriend], verdicts: [.notForAssistant], voices: nil)
        #expect(await rig.hearIgnored(0))
        rig.harness.advance(seconds: 40)
        #expect(await rig.hearIgnored(1))
        #expect(judge.calls.map(\.peopleTalking) == [true])
        rig.harness.advance(seconds: 6)
        #expect(!talking(rig))
    }

    @Test("With people talking, an order only a Mac can carry out runs right after OnlySky answered; the rest is judged")
    func clearOrder() async throws {
        let (rig, judge) = try await rig([nextOrder, "chiudi la finestra", nextOrder], verdicts: [.notForAssistant], voices: nil)
        rig.session.openConversationWindow()
        rig.session.notePeopleTalking()
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.isEmpty)
        rig.session.notePeopleTalking()
        #expect(await rig.hearIgnored(1))
        // Long after its last answer it is judged as well.
        rig.harness.advance(seconds: 100)
        rig.session.notePeopleTalking()
        #expect(await rig.hearIgnored(2))
        #expect(judge.calls.count == 2)
    }

    @Test("«Come ti sembra questa pagina?»: it looks, also with no conversation open; with people talking it asks first", arguments: [true, false])
    func looksAtOnce(people: Bool) async throws {
        let planner = FakePlanner([], outcome: .done(summary: "È chiaro e ordinato."))
        let (rig, _) = try await rig(
            ["Allora, come ti sembra questa pagina?"], verdicts: [.conversation], planner: planner, responder: FakeResponder([.needsMac])
        )
        if people { rig.session.notePeopleTalking() }
        #expect(await rig.hearTurn(0))
        #expect(rig.events.spoken.last == (people ? Messages.offerToLook : "È chiaro e ordinato.") && planner.runs.count == (people ? 0 : 1))
    }
}

@Suite("A plan that does not answer")
struct PlanGoesOnTests {
    private func run(_ executor: FakeExecutor, _ utterance: String, planner: FakePlanner, mode: ExecutionMode = .act) async -> Harness {
        let harness = Harness(
            mode: mode, executor: executor, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(utterance)
        return harness
    }

    @Test("Cut short, unreadable or empty: the planner goes on in the same turn, told what was done", arguments: ["cut", "cut after a step", "line", "prose", "nothing"])
    func goesOn(how: String) async throws {
        let script: [Chunk] = switch how {
        case "cut": [.text("Ecco le tue ultime mail"), .fail(ClaudeError.malformedStream)]
        case "cut after a step": [.text("press #3"), .fail(ClaudeError.malformedStream)]
        case "line": [.text("press #3\npress #4")]
        case "prose": [.text("Non posso leggere le mail da qui.")]
        default: [.text("done")]
        }
        let planner = FakePlanner([], outcome: .done(summary: "Sono tre."))
        let harness = await run(FakeExecutor([script]), Sample.modelUtterance, planner: planner)
        #expect(planner.runs.count == 1 && harness.events.spoken.last == "Sono tre." && harness.events.failures.isEmpty)
        #expect(harness.actor.performed == (how == "cut after a step" ? [.press(3)] : []))
        #expect(harness.journal.records.first?.error == nil)
        #expect(harness.journal.details.last??.handOver == (["cut", "cut after a step", "line"].contains(how) ? "cut-short" : "nothing-done"))
    }

    @Test("Any other failure of the model still ends the turn; so does a cut plan with no planner to go on")
    func stillEnds() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Sono tre."))
        let rejected = await run(FakeExecutor([[.fail(ClaudeError.unauthorized)]]), Sample.modelUtterance, planner: planner)
        #expect(planner.runs.isEmpty && rejected.events.failures == [Messages.keyRejected])
        let alone = Harness(mode: .act, executor: FakeExecutor([[.fail(ClaudeError.malformedStream)]]))
        await alone.run(Sample.modelUtterance)
        #expect(alone.events.failures.count == 1)
    }

    @Test("What asks to be told something, in any app, is never the executor's", arguments: [
        "Apri Mail, guarda gli ultimi tre messaggi, e se riesci dimmi chi li ha scritti.", "analizza le mail a cui devo rispondere",
        "controlla il calendario di domani", "apri il calendario e guarda se ho un buco giovedì", "leggi l'ultimo messaggio di Teams",
        "apri WhatsApp, vedi se mi ha risposto qualcuno", "puoi controllare le notifiche", "analizza questo documento", "confronta queste due tabelle",
        "guarda i prezzi su questa pagina", "vedi un attimo se il download è finito", "vai su GitHub e fammi un riassunto delle issue",
        "apri Note e fammi sapere cosa c'è da fare", "check my calendar", "Benissimo, verifica i voli di ritorno",
        "Comincia a leggere il contratto cosa prevede", "Riesci a spiegare il senso di queste curve", "prova a leggere il documento",
    ])
    func answers(sentence: String) {
        #expect(Conversation.asksForAnswer(sentence))
    }

    @Test("«Aprilo» right after a turn is about what that turn did: the planner, which has the note on it; with nothing before, the table is enough")
    func leaning() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Aperto."))
        let harness = await run(FakeExecutor([[.text("press #3")], [.text("done")]]), Sample.modelUtterance, planner: planner)
        #expect(planner.runs.isEmpty)
        await harness.run("Benissimo, aprilo")
        #expect(planner.runs.map(\.goal) == ["Benissimo, aprilo"])
        #expect(try #require(planner.contexts.last ?? nil).contains(Sample.modelUtterance))

        let alone = FakePlanner([], outcome: .done(summary: "Aperto."))
        _ = await run(FakeExecutor([[.text("press #3")]]), "Benissimo, aprilo", planner: alone)
        #expect(alone.runs.isEmpty)
    }

    @Test("What stands for something said before", arguments: [
        ("aprilo", true), ("Benissimo, aprilo", true), ("aprilo con Safari, su", true), ("ok mandamelo su Telegram", true), ("puoi chiuderla", true),
        ("adesso spostali in Documenti", true), ("apri quello", true), ("Rinominalo in Contratto", true),
        ("apri Safari", false), ("clicca Salva", false), ("scrivi aprilo nel campo Nome", false), ("apri il file quello blu", false), ("salva il documento", false),
        ("", false),
    ])
    func leans(sentence: String, expected: Bool) { #expect(Conversation.leansOnEarlier(sentence) == expected) }

    @Test("Orders stay orders", arguments: [
        "apri Safari", "chiudi la finestra", "guarda, apri Safari", "apri Outlook e scrivi una mail", "clicca su Invia", "fammi vedere il desktop",
        "scrivi a Marco per dire che arrivo", "scrivi leggi qui nel campo Nome", "metti la canzone dopo", "fai doppio clic sulla cartella",
    ])
    func orders(sentence: String) {
        #expect(!Conversation.asksForAnswer(sentence))
    }

    @Test("Whatever the app, the planner reads it and the fast executor is not asked", arguments: [
        "controlla il calendario di domani", "leggi l'ultimo messaggio di Teams", "analizza questo documento",
    ])
    func plannerReads(sentence: String) async {
        let planner = FakePlanner([], outcome: .done(summary: "Hai due riunioni."))
        let executor = FakeExecutor([[.text("press #3")]])
        let harness = await run(executor, sentence, planner: planner)
        #expect(executor.calls == 0 && planner.runs.map(\.goal) == [sentence] && harness.events.spoken.last == "Hai due riunioni.")
    }
}

@Suite("How many sentences were let go, in the journal")
struct DroppedCountTests {
    @Test("Counts by reason since the last turn, never a word of them; then from zero")
    func counted() async throws {
        let rig = try await ListeningRig.make([chat, "Grazie a tutti", toAFriend, "Scorri giù.", "Scorri giù."], judge: FakeJudge([.notForAssistant]), mode: .act)
        #expect(await rig.hearIgnored(0))
        #expect(await rig.hearIgnored(1))
        #expect(await rig.hearIgnored(2))
        #expect(await rig.hearTurn(3))
        #expect(rig.harness.journal.details.last??.letGo == ["notARequest": 1, "filler": 1, "judgedNo": 1])
        #expect(rig.harness.journal.details.last??.peopleTalking == true)
        #expect(await rig.hearTurn(4))
        #expect(rig.harness.journal.details.last??.letGo.isEmpty == true)
        #expect(!rig.harness.journal.records.contains { "\($0)".contains("Marco") || "\($0)".contains("montato") })
    }
}
