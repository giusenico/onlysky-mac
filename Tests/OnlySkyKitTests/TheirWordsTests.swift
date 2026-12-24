// A dictated reply is written in the words it was dictated in, by the model that sees the chat, and what the owner says to correct it
// while the confirmation is up is not lost. The names and the messages are invented.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let dictated = "Rispondi a Luca dicendo ci vediamo lì"
private let reworded = "Ciao Luca, a dopo allora!"
private let sendKey = KeyChord(modifiers: [], key: "return")

private func escalation(_ planner: FakePlanner) -> PlannerEscalation {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

@Suite("The owner's own words")
struct TheirWordsTests {
    private func harness(_ executor: FakeExecutor? = nil, planner: FakePlanner, workArea: (@Sendable (WorkArea) -> Void)? = nil) -> Harness {
        Harness(mode: .act, executor: executor, escalation: escalation(planner), capturer: FakeCapturer(frame: PlannerSample.frame), workArea: workArea)
    }

    @Test("A message for a person is the planner's, which sees the chat; the fast executor is not asked", arguments: [
        dictated, "Scrivi a Marta che faccio tardi", "Digli che va bene", "Manda una mail al commercialista",
    ])
    func plannerWrites(sentence: String) async {
        let executor = FakeExecutor([[.text("done")]])
        let planner = FakePlanner([], outcome: .done(summary: "Fatto."))
        let harness = harness(executor, planner: planner)
        await harness.run(sentence)
        #expect(planner.runs.count == 1 && executor.turns.isEmpty)
    }

    @Test("Another text than the dictated one is not typed: the model is given the words; then they are")
    func notReworded() async {
        let planner = FakePlanner([.batch([.type(element: 6, text: reworded), .key(sendKey)]), .perform(.type(element: 6, text: "Ci vediamo lì"))], outcome: .done(summary: "Scritto."))
        let harness = harness(planner: planner)
        await harness.run(dictated)
        #expect(harness.actor.performed == [.type(element: 6, text: "Ci vediamo lì")])
        #expect(harness.events.spoken.last == "Scritto." && harness.events.failures.isEmpty)
        #expect(harness.journal.details.last??.outcomeReasons.first?.hasPrefix("not-their-words") == true)
    }

    @Test("It is said once: the same text again may be something else, and is typed")
    func onlyOnce() async {
        let planner = FakePlanner([.perform(.type(element: 6, text: reworded)), .perform(.type(element: 6, text: reworded))], outcome: .done(summary: "Scritto."))
        let harness = harness(planner: planner)
        await harness.run(dictated)
        #expect(harness.actor.performed == [.type(element: 6, text: reworded)])
    }

    @Test("What is typed on the way, and a text OnlySky was asked to compose, are left alone")
    func otherTexts() async {
        let planner = FakePlanner([.perform(.type(element: 6, text: "Luca")), .perform(.type(element: 6, text: "Ci vediamo lì."))], outcome: .done(summary: "Scritto."))
        let harness = harness(planner: planner)
        await harness.run(dictated)
        #expect(harness.actor.performed.count == 2)
        let composing = FakePlanner([.perform(.type(element: 6, text: reworded))], outcome: .done(summary: "Scritto."))
        let other = self.harness(planner: composing)
        await other.run("Rispondi tu a Luca qualcosa di gentile")
        #expect(other.actor.performed == [.type(element: 6, text: reworded)])
    }

    @Test("The executor that changes dictated words types nothing: the planner goes on, told which they are")
    func executorHandsOver() async {
        let planner = FakePlanner([], outcome: .done(summary: "Scritto."))
        let harness = harness(FakeExecutor(lines: ["type #6 \"La spesa: latte e pane\"", "done"]), planner: planner)
        await harness.run("Metti qui un appunto con scritto comprare il latte")
        #expect(harness.actor.performed.isEmpty && planner.runs.count == 1)
        #expect(harness.journal.details.last??.handOver == "not-their-words")
        #expect(planner.alreadyDone.first??.contains("«comprare il latte»") == true)
    }

    @Test("Each table read tells the app where the work is: the focused field and the rest, never a word")
    func workArea() async throws {
        let areas = Locked<[WorkArea]>([])
        let harness = harness(planner: FakePlanner([], outcome: .done(summary: "Ecco.")), workArea: { area in areas.withLock { $0.append(area) } })
        await harness.run("Cosa c'è scritto qui?")
        let area = try #require(areas.current.last)
        #expect(area.focus == CGRect(x: 10, y: 100, width: 300, height: 24) && area.items.count == Sample.elements.count - 1)
    }
}

@Suite("A correction said while the confirmation is up")
struct CorrectionTests {
    /// The first sentence starts the task, the others are said while the panel is up; the panel is then answered.
    private func run(_ executor: FakeExecutor?, _ planner: FakePlanner, _ sentences: [String], confirm: Bool = false) async throws -> ListeningRig {
        let mac = FakeReader(Sample.snapshot(app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp"))
        let rig = try await ListeningRig.make(
            Array(sentences.dropFirst()), judge: FakeJudge([.forAssistant]), mode: .act, reader: mac, executor: executor, confirm: confirm,
            escalation: escalation(planner), holdConfirmation: true, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let harness = rig.harness
        let turn = Task { await harness.run(sentences[0]) }
        try #require(await eventually { harness.confirmer.asked.count == 1 })
        for index in sentences.indices.dropLast() { await rig.hear(index) }
        #expect(await eventually { rig.events.queued.count == sentences.count - 1 })
        rig.harness.confirmer.release?.signal()
        await turn.value
        return rig
    }

    @Test("Turned down with a correction waiting: the turn goes on with the planner, which gets the words; nothing was sent")
    func goesOn() async throws {
        let planner = FakePlanner([.instructions, .perform(.type(element: 6, text: "Va bene domani"))], outcome: .done(summary: "Corretto."))
        let rig = try await run(FakeExecutor(lines: ["key return", "done"]), planner, ["Compila il modulo con i miei dati", "No, scrivi va bene domani e basta."])
        #expect(planner.runs.count == 1 && planner.instructionBatches == [["No, scrivi va bene domani e basta."]])
        #expect(rig.harness.actor.performed == [.type(element: 6, text: "Va bene domani")])
        #expect(rig.harness.journal.details.last??.handOver == "corrected" && rig.events.failures.isEmpty)
    }

    @Test("Turned down with nothing said: the turn ends there, as before")
    func plainNo() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "No."))
        let rig = try await run(FakeExecutor(lines: ["key return", "done"]), planner, ["Compila il modulo con i miei dati"])
        #expect(planner.runs.isEmpty && rig.harness.actor.performed.isEmpty)
    }

    @Test("Words never answer the panel: it stays up, and approved it sends what it showed")
    func neverAnswers() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "No."))
        let rig = try await run(
            FakeExecutor(lines: ["key return", "done"]), planner, ["Compila il modulo con i miei dati", "Sì, invia pure al suo indirizzo."], confirm: true
        )
        #expect(rig.harness.confirmer.asked.count == 1 && rig.harness.actor.performed.first == .key(sendKey))
    }

    /// The panel stays up (nobody answers it): what is said has to close it.
    private func said(_ sentence: String, _ executor: FakeExecutor?, _ planner: FakePlanner, first: String = "Compila il modulo con i miei dati") async throws -> (ListeningRig, Task<Void, Never>) {
        let mac = FakeReader(executor == nil ? PlannerSample.snapshot() : Sample.snapshot(app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp"))
        let rig = try await ListeningRig.make(
            [sentence], judge: FakeJudge([.forAssistant]), mode: .act, reader: mac, executor: executor, confirm: true,
            escalation: escalation(planner), holdConfirmation: true, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let harness = rig.harness
        let turn = Task { await harness.run(first) }
        try #require(await eventually { harness.confirmer.asked.count == 1 })
        await rig.hear(0)
        #expect(await eventually { rig.events.queued.count == 1 })
        return (rig, turn)
    }

    @Test("A correction closes the panel by itself: nothing sent, the planner gets the words, the panel's yes comes too late")
    func withdraws() async throws {
        let planner = FakePlanner([.instructions, .perform(.type(element: 6, text: "Va bene domani"))], outcome: .done(summary: "Corretto."))
        let (rig, turn) = try await said("No, scrivi va bene domani e basta.", FakeExecutor(lines: ["key return", "done"]), planner)
        try #require(await eventually { planner.runs.count == 1 })
        await turn.value
        rig.harness.confirmer.release?.signal()
        #expect(planner.instructionBatches == [["No, scrivi va bene domani e basta."]])
        #expect(rig.harness.actor.performed == [.type(element: 6, text: "Va bene domani")])
        #expect(rig.harness.journal.details.last??.confirmations.compactMap { $0?.result } == [.corrected])
        #expect(!rig.session.isConfirmationPending && rig.events.failures.isEmpty)
    }

    @Test("The planner's own request too: it is told no, takes the words, and a new confirmation is asked for the corrected text")
    func withdrawsForPlanner() async throws {
        let planner = FakePlanner(
            [.capture, .confirm("Invio il messaggio"), .instructions, .confirm("Invio il messaggio corretto")], outcome: .done(summary: "Fatto.")
        )
        let (rig, turn) = try await said("Anzi metti lunedì", nil, planner, first: Sample.modelUtterance)
        try #require(await eventually { rig.harness.confirmer.asked.count == 2 })
        #expect(planner.confirmations == [.denied] && planner.instructionBatches == [["Anzi metti lunedì"]])
        // The second panel is the owner's to answer: the words already taken do not close it.
        try await Task.sleep(for: .milliseconds(150))
        #expect(rig.session.isConfirmationPending)
        rig.harness.confirmer.release?.signal()
        await turn.value
        #expect(planner.confirmations == [.denied, .approved])
    }

    @Test("A yes, a bare no, a question leave the panel up", arguments: ["Sì, invia pure al suo indirizzo.", "Metti la musica dopo."])
    func staysUp(_ sentence: String) async throws {
        let (rig, turn) = try await said(sentence, FakeExecutor(lines: ["key return", "done"]), FakePlanner([], outcome: .done(summary: "No.")))
        try await Task.sleep(for: .milliseconds(150))
        #expect(rig.session.isConfirmationPending && rig.harness.actor.performed.isEmpty)
        rig.harness.confirmer.release?.signal()
        await turn.value
        #expect(rig.harness.actor.performed.first == .key(sendKey))
    }
}
