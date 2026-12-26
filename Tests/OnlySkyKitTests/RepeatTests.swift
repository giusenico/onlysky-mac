// «Ancora», «altre due volte» after a step that needed no model: the same step at once, for a short while, and only for whoever is talking to
// OnlySky.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let scroll = Action.scroll(.down, amount: 3)

@Suite("The last step once more, by voice or typed")
struct RepeatTests {
    private func rig(_ texts: [String], verdicts: [AddresseeVerdict] = [.notForAssistant]) async throws -> (rig: ListeningRig, judge: FakeJudge, planner: FakePlanner) {
        let judge = FakeJudge(verdicts), planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let rig = try await ListeningRig.make(
            texts, judge: judge, mode: .act, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), responder: FakeResponder([.text("Bene.")])
        )
        return (rig, judge, planner)
    }

    @Test("Said right after it: no judge, no model, again and again")
    func said() async throws {
        let (rig, judge, planner) = try await rig(["Scorri giù.", "Ancora.", "Altre due volte.", "Again."])
        for index in 0..<4 { #expect(await rig.hearTurn(index)) }
        // One, one more, two more, and those two again.
        #expect(rig.harness.actor.performed == Array(repeating: scroll, count: 6))
        #expect(judge.calls.isEmpty && planner.runs.isEmpty && rig.events.failures.isEmpty)
        #expect(rig.events.heard == ["Scorri giù.", "Ancora.", "Altre due volte.", "Again."])
    }

    @Test("Not after twenty seconds, nor while people talk to each other")
    func later() async throws {
        let (rig, _, _) = try await rig(["Scorri giù.", "Ancora.", "Scorri giù.", "Mi ha detto Marco che domani arriva il pacco.", "Ancora."])
        #expect(await rig.hearTurn(0))
        rig.harness.advance(seconds: 21)
        #expect(await rig.hearIgnored(1))
        #expect(await rig.hearTurn(2))
        #expect(await rig.hearIgnored(3))
        #expect(await rig.hearIgnored(4))
        #expect(rig.harness.actor.performed == [scroll, scroll])
    }

    @Test("Typed too; what came in between is what it would be about")
    func typed() async throws {
        let (rig, _, planner) = try await rig([])
        await rig.session.handle(utterance: "scorri giù")
        await rig.session.handle(utterance: "di più")
        #expect(rig.harness.actor.performed == [scroll, scroll] && planner.runs.isEmpty)
        await rig.session.handle(utterance: "come stai?")
        await rig.session.handle(utterance: "ancora")
        #expect(rig.harness.actor.performed == [scroll, scroll])
    }

    @Test("Never what may cost something", arguments: ["apri Safari", "premi invio", "chiudi la finestra", "incolla", "nuova scheda"])
    func harmful(_ first: String) async throws {
        let (rig, _, _) = try await rig(["Ancora."])
        await rig.session.handle(utterance: first)
        let done = rig.harness.actor.performed
        await rig.hear(0)
        #expect(await eventually { rig.session.state == .idle })
        #expect(rig.harness.actor.performed == done)
    }

    @Test("Not after a step that failed or was stopped")
    func failed() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make(["Scorri giù.", "Ancora."], judge: judge, mode: .act, actor: FakeActor { _, _ in .failed("no") })
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearIgnored(1))
        #expect(rig.harness.actor.performed == [scroll])
    }

    /// In front: first where the step was done, then the page of a shop with the cursor in one of its fields.
    private func moving(_ texts: [String] = []) async throws -> (rig: ListeningRig, front: Locked<UISnapshot>) {
        let front = Locked(Sample.snapshot(app: "TextEdit", bundleID: "com.apple.TextEdit"))
        let rig = try await ListeningRig.make(texts, judge: FakeJudge([.notForAssistant]), mode: .act, reader: FakeReader { _ in front.current }, spokenReplies: false)
        return (rig, front)
    }

    @Test("Not in another app: it is said that there is nothing to repeat here", arguments: [("cancella l'ultima parola", "ancora"), ("scorri giù", "di più"), ("annulla", "altre due volte"), ("premi freccia giù", "again")])
    func anotherApp(_ first: String, _ again: String) async throws {
        for typed in [true, false] {
            let (rig, front) = try await moving([again])
            await rig.session.handle(utterance: first)
            let done = rig.harness.actor.performed
            #expect(!done.isEmpty)
            front.withLock { $0 = Sample.snapshot(app: "Safari", bundleID: "com.apple.Safari") }
            if typed { await rig.session.handle(utterance: again) } else { #expect(await rig.hearTurn(0)) }
            #expect(rig.harness.actor.performed == done)
            // The events come by their own way: maybe after the turn has ended.
            #expect(await eventually { rig.events.spoken == ["Qui non c'è niente da ripetere."] })
            #expect(rig.events.failures.isEmpty)
        }
    }

    @Test("The sound and the brightness are the Mac's: again wherever one is, an app that is off limits included", arguments: ["alza il volume", "prossima canzone"])
    func theMacs(_ first: String) async throws {
        for bundleID in ["com.apple.Safari", "com.1password.1password"] {
            let (rig, front) = try await moving()
            await rig.session.handle(utterance: first)
            front.withLock { $0 = Sample.snapshot(app: "Altra", bundleID: bundleID) }
            await rig.session.handle(utterance: "ancora")
            let done = rig.harness.actor.performed
            #expect(done.count == 2 && done.first == done.last)
        }
    }

    @Test("The brightness too")
    func brightness() async throws {
        let (rig, front) = try await moving()
        await rig.session.handle(utterance: "aumenta la luminosità")
        let done = rig.harness.actor.performed
        front.withLock { $0 = Sample.snapshot(app: "Safari", bundleID: "com.apple.Safari") }
        await rig.session.handle(utterance: "ancora")
        #expect(!done.isEmpty && rig.harness.actor.performed == done + done)
    }
}
