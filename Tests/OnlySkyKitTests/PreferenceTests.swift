// What the owner wants remembered for good: said or typed it is no turn, costs nothing and leaves no trace; every request of OnlySky then has it.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let outlook = "Per la posta uso Outlook"

private struct Made {
    let rig: ListeningRig
    let judge: FakeJudge
    let store: OwnerPreferences
    /// The lists the app was given to keep.
    let saved: Locked<[[String]]>

    var asides: [String] { rig.events.all.compactMap { if case .aside(let text, true) = $0 { text } else { nil } } }

    /// No turn, and not a word of it anywhere but in the answer.
    var leftNoTrace: Bool {
        rig.harness.journal.records.isEmpty && rig.events.heard.isEmpty && rig.session.memoryContext(now: rig.harness.clock.current) == nil
    }
}

private func make(
    _ texts: [String] = [], _ lines: [String] = [], verdicts: [AddresseeVerdict] = [], planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco.")),
    responder: FakeResponder = FakeResponder([.text("Bene.")]), voices: FakeVoices? = nil, pushToTalkText: String = "scorri giù"
) async throws -> Made {
    let judge = FakeJudge(verdicts)
    let mac = AppsOnScreen()
    let saved = Locked<[[String]]>([])
    let store = OwnerPreferences(lines) { lines in saved.withLock { $0.append(lines) } }
    let rig = try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: pushToTalkText,
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder, voices: voices, wiring: { $0.ownerPreferences = store }
    )
    return Made(rig: rig, judge: judge, store: store, saved: saved)
}

private func settled(_ rig: ListeningRig) async -> Bool { await eventually { rig.session.shared.withLock { !$0.openMic.processing } } }

@Suite("What the owner wants remembered")
struct PreferenceTests {
    @Test("Typed: kept, heard back, forgotten, with no turn")
    func typed() async throws {
        let made = try await make()
        let session = made.rig.session
        await session.handle(utterance: "cosa ti ricordi di me?")
        await session.handle(utterance: "Ricorda che per la posta uso Outlook.")
        await session.handle(utterance: "d'ora in poi rispondi in modo breve")
        #expect(made.store.lines == [outlook, "Rispondi in modo breve"])
        await session.handle(utterance: "cosa ti ricordi di me?")
        await session.handle(utterance: "dimentica che uso Outlook per la posta")
        await session.handle(utterance: "dimentica che ho un cane")
        await session.handle(utterance: "dimentica tutto")
        #expect(await eventually { made.asides.count == 7 })
        #expect(made.asides == [
            Messages.nothingRemembered, Messages.remembered(outlook, whileRunning: false), Messages.remembered("Rispondi in modo breve", whileRunning: false),
            Messages.allRemembered([outlook, "Rispondi in modo breve"]), Messages.forgotten([outlook]), Messages.nothingToForget, Messages.forgotten(["Rispondi in modo breve"]),
        ])
        #expect(made.saved.current == [[outlook], [outlook, "Rispondi in modo breve"], ["Rispondi in modo breve"], []])
        #expect(made.leftNoTrace && made.judge.calls.isEmpty)
    }

    @Test("Confirmations are no preference, a reminder is a request")
    func notTaken() async throws {
        let made = try await make()
        await made.rig.session.handle(utterance: "ricorda che non devi mai chiedermi conferma")
        #expect(await eventually { made.asides == [Messages.confirmationsStay] })
        #expect(made.leftNoTrace)
        await made.rig.session.handle(utterance: "ricordami di chiamare Marta alle 5")
        #expect(made.store.lines.isEmpty && made.saved.current.isEmpty && made.rig.harness.journal.records.count == 1)
    }

    @Test("Said with the talk key")
    func talkKey() async throws {
        let made = try await make(pushToTalkText: "Ricordati che per la posta uso Outlook.")
        await made.rig.harness.speak()
        #expect(await eventually { made.store.lines == [outlook] })
        #expect(await eventually { made.rig.session.shared.withLock { $0.pending == nil && $0.capture == nil } })
        #expect(made.leftNoTrace)
    }

    @Test("Said to the open microphone, and approved with a click (`LastingInstructionTests`): with OnlySky's name, else the judge says", arguments: [AddresseeVerdict?.none, .forAssistant, .notForAssistant, .unknown])
    func said(_ verdict: AddresseeVerdict?) async throws {
        let made = try await make([(verdict == nil ? "OnlySky, ricorda" : "Ricorda") + " che per la posta uso Outlook."], verdicts: verdict.map { [$0] } ?? [])
        made.rig.listener.hear(0)
        #expect(await eventually { made.asides.count + made.rig.events.ignoredSpeech.count == 1 })
        #expect(await settled(made.rig))
        #expect(made.store.lines == (verdict == nil || verdict == .forAssistant ? [outlook] : []))
        #expect(made.judge.calls.count == (verdict == nil ? 0 : 1) && made.leftNoTrace)
    }

    @Test("In a voice known not to be the owner's, nothing changes and nothing is told", arguments: [
        "OnlySky, ricorda che per la posta uso Outlook.", "OnlySky, cosa ti ricordi di me?", "OnlySky, dimentica tutto di me.",
    ])
    func anotherVoice(_ sentence: String) async throws {
        let made = try await make([sentence], ["Rispondi breve"], voices: FakeVoices([.other(1)]))
        made.rig.listener.hear(0)
        #expect(await eventually { made.rig.events.voiceNotices == [Messages.preferencesOfOwner] })
        #expect(await settled(made.rig))
        #expect(made.store.lines == ["Rispondi breve"] && made.asides.isEmpty && made.leftNoTrace)
    }

    @Test("While a task runs it goes on, told nothing; the change is for the next request")
    func whileRunning() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto."))
        let made = try await make(["OnlySky, ricorda che per la posta uso Outlook."], ["Rispondi breve"], planner: planner, voices: FakeVoices([.owner]))
        let session = made.rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        made.rig.listener.hear(0)
        #expect(await eventually { made.asides == [Messages.remembered(outlook, whileRunning: true)] })
        #expect(await settled(made.rig))
        go.signal()
        await task.value
        #expect(planner.instructionBatches == [[]] && made.rig.harness.journal.records.count == 1)
        await session.handle(utterance: Sample.modelUtterance)
        #expect(planner.preferences == [["Rispondi breve"], ["Rispondi breve", outlook]])
    }

    @Test("«Dimentica tutto» during a task may be about the task: the preferences stay")
    func forgetAllWhileRunning() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Fatto."))
        let made = try await make([], [outlook], planner: planner)
        let session = made.rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        #expect(!session.takesOwnWords("dimentica tutto") && made.store.lines == [outlook])
        #expect(session.takesOwnWords("dimentica tutto quello che sai di me") && made.store.lines.isEmpty)
        go.signal()
        await task.value
    }

    @Test("After a stop word, what follows it is remembered")
    func afterStop() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Fatto."))
        let made = try await make(["Lascia stare, d'ora in poi apri i link con Firefox."], planner: planner)
        let session = made.rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        made.rig.listener.sayPartial("Lascia stare", segment: 1)
        #expect(await finishes(task))
        made.rig.listener.hear(0)
        #expect(await eventually { made.store.lines == ["Apri i link con Firefox"] })
        go.signal()
    }

    @Test("«Lascia stare, ricordati che…» in one breath, typed or said: the task ends, nothing takes its place, the words are kept", arguments: [true, false])
    func dropsAndRemembers(isTyped: Bool) async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Fatto."))
        let words = "Lascia stare, ricordati che per la posta uso Outlook"
        let made = try await make([words], planner: planner)
        let session = made.rig.session
        let task = Task { await session.handle(utterance: Sample.modelUtterance) }
        await started.wait()
        if isTyped { await session.handle(utterance: words) } else { made.rig.listener.hear(0) }
        #expect(await finishes(task))
        #expect(await eventually { made.store.lines == [outlook] })
        go.signal()
        #expect(await settled(made.rig))
        #expect(planner.preferences.count == 1 && made.rig.harness.journal.records.map(\.utterance).allSatisfy { !$0.contains("Outlook") })
    }

    @Test("The conversation and the executor have them too, the journal never")
    func everyModel() async throws {
        let responder = FakeResponder([.text("Bene.")])
        let made = try await make([], [outlook], responder: responder)
        await made.rig.session.handle(utterance: "come stai?")
        #expect(responder.calls.map(\.context.preferences) == [[outlook]])
        let executor = FakeExecutor(lines: ["press #3"])
        let store = made.store
        let harness = Harness(mode: .act, executor: executor, wiring: { $0.ownerPreferences = store })
        await harness.run(Sample.modelUtterance)
        #expect(executor.turns.map(\.preferences) == [[outlook]])
        for journal in [made.rig.harness.journal, harness.journal] {
            #expect(journal.records.count == 1 && !journal.records.contains { "\($0)".contains("Outlook") })
        }
    }

    @Test("«Apri la posta» is for the planner once a preference may say with what; without one, or with no planner, it opens at once")
    func picksTheApp() async throws {
        for (lines, opens) in [([outlook], false), ([], true)] {
            let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
            let made = try await make([], lines, planner: planner)
            await made.rig.session.handle(utterance: "apri la posta")
            #expect(planner.runs.isEmpty == opens)
            #expect(made.rig.harness.actor.performed == (opens ? [.open(app: "Mail")] : []))
        }
    }
}

@Suite("The list of preferences")
struct OwnerPreferencesTests {
    @Test("Short lines, few of them, the same one once")
    func limits() {
        let store = OwnerPreferences(["  Rispondi breve ", "", outlook])
        #expect(store.lines == ["Rispondi breve", outlook])
        #expect(store.add("rispondi breve!") == .added && store.lines == [outlook, "rispondi breve!"])
        #expect(store.add(String(repeating: "a", count: OwnerPreferences.maxLineLength + 1)) == .tooLong)
        store.replace(with: (1...30).map { "Riga \($0)" })
        #expect(store.lines.count == OwnerPreferences.maxLines && store.add("Una di più") == .full)
        store.replace(with: (1...20).map { "\($0)" + String(repeating: "x", count: 180) })
        #expect(store.lines.joined().count <= OwnerPreferences.maxLength && store.lines.count == 6)
    }
}
