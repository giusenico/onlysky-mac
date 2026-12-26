// The session's memory of its last turns, handed to the planner as `context:`,
// the answer to a question and «continua» after a limit going straight to the planner, and the limit
// messages saying how far the task got.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// A reader that shows the planner's sample table (few elements: the planner route) or, once `busy` is
/// set, the 20-element TextEdit table (the executor route), or an excluded app.
final class SwitchingScreen: @unchecked Sendable {
    enum Screen { case planner, busy, excluded }
    let screen = Locked(Screen.planner)
    let busyTable: UISnapshot

    init(busyTable: UISnapshot = Sample.snapshot()) {
        self.busyTable = busyTable
    }

    var reader: FakeReader {
        FakeReader { [self] _ in
            switch screen.current {
            case .planner: return PlannerSample.snapshot()
            case .busy: return busyTable
            case .excluded: return TwoApps.excluded()
            }
        }
    }

    func show(_ next: Screen) {
        screen.withLock { $0 = next }
    }
}

@Suite("Hands-free: memory across turns")
struct TurnMemoryTests {
    private static let start = Date(timeIntervalSince1970: 1_000_000)

    private static func note(
        _ utterance: String = "apri Safari", route: String = "planner", actions: [String] = [],
        ending: TurnEnding = .done, limit: Bool = false, at seconds: TimeInterval = 0
    ) -> TurnNote {
        TurnNote(utterance: utterance, route: route, actions: actions, ending: ending, stoppedByLimit: limit, endedAt: start.addingTimeInterval(seconds))
    }

    // MARK: - The note

    @Test("Texts are clipped to 200 characters on one line, the request kept whole for «continua»; the note lists route, actions and ending")
    func noteContentAndClipping() throws {
        let long = String(repeating: "a", count: 300)
        let note = Self.note(long + "\nb", ending: .asked(long))
        #expect(note.utterance == long + " b")
        #expect(Self.note(String(repeating: "a", count: 5_000)).utterance.count == TurnMemory.maxRequestLength)
        #expect(note.ending == .asked(String(repeating: "a", count: 199) + "…"))
        #expect(Self.note(ending: .stopped(long)).ending == .stopped(String(repeating: "a", count: 199) + "…"))
        #expect(Self.note(ending: .failed(long)).ending == .failed(String(repeating: "a", count: 199) + "…"))

        var memory = TurnMemory()
        memory.append(Self.note("cerca voli per Roma", actions: ["aperta app Safari", "premuto ⌘T"], ending: .asked("Per quale data?")))
        let context = try #require(memory.context(now: Self.start.addingTimeInterval(130)))
        #expect(context == """
        Turno 1 di 1 (2 min fa): «cerca voli per Roma» — percorso: planner
        azioni: aperta app Safari; premuto ⌘T
        esito: chiesto «Per quale data?»
        """)
    }

    @Test("At most 8 turns, only those ended in the last 10 minutes; endings in words")
    func windowAndCount() throws {
        var memory = TurnMemory()
        for index in 6...9 { memory.append(Self.note("prima \(index)", at: 0)) }
        for index in 1...5 { memory.append(Self.note("turno \(index)", at: Double(index))) }
        #expect(memory.notes.map(\.utterance) == ["prima 7", "prima 8", "prima 9", "turno 1", "turno 2", "turno 3", "turno 4", "turno 5"])
        // 601 s after the second turn ended: it is left out; the third ended exactly 600 s ago and stays.
        let context = try #require(memory.context(now: Self.start.addingTimeInterval(603)))
        #expect(!context.contains("«turno 2»"))
        #expect(context.contains("Turno 1 di 3 (10 min fa): «turno 3»"))
        #expect(context.contains("Turno 3 di 3 (9 min fa): «turno 5»"))
        #expect(memory.context(now: Self.start.addingTimeInterval(606)) == nil)

        memory.clear()
        memory.append(Self.note("a", ending: .stopped("fermato dall'utente")))
        memory.append(Self.note("b", ending: .failed("Azione non riuscita")))
        memory.append(Self.note("c", route: ""))
        let words = try #require(memory.context(now: Self.start))
        #expect(words.contains("esito: fermato: fermato dall'utente"))
        #expect(words.contains("esito: non riuscito: Azione non riuscita"))
        #expect(words.contains("«c» — percorso: nessuno\nazioni: nessuna\nesito: fatto"))
    }

    @Test("A long note drops its oldest turns first; long action lists keep their last 10")
    func noteBudget() throws {
        var memory = TurnMemory()
        let actions = (1...12).map { "clic su «Voce \($0) \(String(repeating: "x", count: 25))»" }
        for index in 1...4 { memory.append(Self.note(String(repeating: "\(index)", count: 200), actions: actions)) }
        let context = try #require(memory.context(now: Self.start))
        #expect(context.count <= TurnMemory.maxNoteLength)
        #expect(context.contains(String(repeating: "4", count: 200)))
        #expect(!context.contains(String(repeating: "1", count: 200)))
        #expect(context.contains("azioni: …(2 precedenti); clic su «Voce 3"))
    }

    @Test("What a long turn squeezes is what the older ones did, not what the owner said in them: where they work and what they turned down stay")
    func olderTurnsInBrief() throws {
        var memory = TurnMemory()
        let long = (1...12).map { "clic su «Voce \($0) \(String(repeating: "x", count: 25))»" }
        memory.append(Self.note("apri Firefox e fammi un documento nuovo su Lavagna", actions: ["aperta app Firefox"] + long))
        memory.append(Self.note("creane uno nuovo", ending: .asked("Lo creo in Note?")))
        memory.append(Self.note("no, sempre su Lavagna", ending: .asked("Che cosa ci scrivo?")))
        memory.append(Self.note("prendi un argomento e fanne uno schema", actions: long))
        let context = try #require(memory.context(now: Self.start))
        #expect(context.count <= TurnMemory.maxNoteLength)
        for said in ["fammi un documento nuovo su Lavagna", "Lo creo in Note?", "no, sempre su Lavagna", "fanne uno schema"] { #expect(context.contains(said)) }
        #expect(context.contains("azioni: aperta app Firefox; …(12 altre)"))
        // The last turn is whole.
        #expect(context.hasSuffix("clic su «Voce 12 \(String(repeating: "x", count: 25))»\nesito: fatto"))
    }

    @Test("Action summaries: from the action and the target's role and label; typing only as a count")
    func actionSummaries() {
        let field = element(1, "AXTextField", "Cerca", x: 0, y: 0, width: 100, height: 20, value: "testo già scritto", focused: true)
        let secure = element(2, "AXSecureTextField", "Password", x: 0, y: 30, width: 100, height: 20, value: "hunter2", secure: true)
        let unnamed = element(3, "AXButton", "", x: 0, y: 60, width: 20, height: 20)
        func line(_ action: Action, _ target: UIElement? = nil) -> String? { ActionSummary.entry(for: action, target: target)?.line }

        #expect(line(.open(app: "Safari")) == "aperta app Safari")
        #expect(line(.key(KeyChord(modifiers: [.cmd], key: "t"))) == "premuto ⌘T")
        #expect(line(.key(KeyChord(modifiers: [.cmd, .shift, .ctrl, .alt], key: "k"))) == "premuto ⌃⌥⇧⌘K")
        #expect(line(.key(KeyChord(modifiers: [], key: "return"))) == "premuto Invio")
        #expect(line(.key(KeyChord(modifiers: [.cmd], key: "return"))) == "premuto ⌘Invio")
        #expect(line(.key(KeyChord(modifiers: [], key: "a")), field) == "scritto 1 carattere in «Cerca»")
        #expect(line(.type(element: nil, text: "segreto-xyz"), field) == "scritto 11 caratteri in «Cerca»")
        #expect(line(.type(element: 2, text: "pw"), secure) == "scritto 2 caratteri in «Password»")
        #expect(line(.type(element: nil, text: "ciao")) == "scritto 4 caratteri")
        #expect(line(.press(1), field) == "clic su «Cerca»")
        #expect(line(.clickPoint(x: 5, y: 65), unnamed) == "clic su un elemento senza nome (pulsante)")
        #expect(line(.clickPoint(x: 900, y: 900)) == "clic in un punto dello schermo")
        #expect(line(.scroll(.down, amount: 3)) == "scorso giù")
        #expect(line(.wait(ms: 300)) == nil)
        #expect(line(.say("ciao")) == nil)

        var entries: [ActionSummary.Entry] = []
        for character in ["c", "i", "a", "o"] {
            ActionSummary.append(.typed(count: 1, into: "Cerca"), to: &entries)
            _ = character
        }
        ActionSummary.append(.other("premuto Invio"), to: &entries)
        ActionSummary.append(.typed(count: 2, into: nil), to: &entries)
        #expect(entries.map(\.line) == ["scritto 4 caratteri in «Cerca»", "premuto Invio", "scritto 2 caratteri"])
    }

    // MARK: - Through the session

    @Test("The planner's next run gets the note: what was asked, done (in order) and how it ended — no typed text")
    func noteReachesThePlanner() async throws {
        let apps = TwoApps()
        let planner = FakePlanner([
            .capture, .perform(.open(app: "Safari")), .capture,
            .perform(.key(KeyChord(modifiers: [.cmd], key: "t"))),
            .perform(.type(element: nil, text: "segreto-xyz")),
            .perform(TwoApps.onSidebar),
        ])
        let harness = plannerHarness(planner: planner, reader: apps.reader, actor: apps.actor())
        await harness.run(Sample.modelUtterance)
        apps.front.withLock { $0 = nil }
        await harness.run(Sample.modelUtterance)

        #expect(planner.contexts.count == 2)
        #expect(planner.contexts.first == .some(nil))
        let context = try #require(planner.contexts.last ?? nil)
        #expect(context == """
        Turno 1 di 1 (meno di un minuto fa): «\(Sample.modelUtterance)» — percorso: planner
        azioni: aperta app Safari; premuto ⌘T; scritto 11 caratteri in «Cerca o inserisci un sito web»; clic su «Mostra barra laterale»
        esito: fatto
        """)
        #expect(!context.contains("segreto"))
    }

    @Test("No field value and no secure text in the note: a secure field is named by its label only")
    func noSecureValues() async throws {
        let password = element(5, "AXSecureTextField", "Password", x: 300, y: 150, width: 200, height: 24, value: "hunter2", secure: true)
        let table = PlannerSample.snapshot(elements: PlannerSample.elements + [password])
        let planner = FakePlanner([.capture, .perform(.clickPoint(x: 310, y: 160)), .perform(.type(element: 5, text: "pw-123456"))])
        let harness = plannerHarness(planner: planner, reader: FakeReader(table), confirm: true)
        await harness.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)

        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("clic su «Password»"))
        // The gate denies typing into a password field: denied actions are not in the note.
        #expect(!context.contains("scritto"))
        #expect(!context.contains("hunter2"))
        #expect(!context.contains("pw-123456"))
    }

    @Test("After a question, the next utterance is its answer: straight to the planner with the question in the note")
    func answerGoesToThePlanner() async throws {
        let amazon = element(21, "AXLink", "Amazon", x: 400, y: 10, width: 80, height: 20)
        let busy = Sample.snapshot(elements: Sample.elements + [amazon])
        // Without the question the router would not pick the planner for «Amazon» on this screen.
        #expect(Router().route("Amazon", snapshot: busy) != .planner)
        let screen = SwitchingScreen(busyTable: busy)
        let planner = FakePlanner([.capture], outcome: .ask("Dove vuoi cercare?"))
        let harness = plannerHarness(planner: planner, reader: screen.reader)
        await harness.run(Sample.modelUtterance)
        screen.show(.busy)
        await harness.run("Amazon")

        #expect(harness.events.routes == [.planner, .planner])
        #expect(planner.runs.map(\.goal) == [Sample.modelUtterance, "Amazon"])
        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("«\(Sample.modelUtterance)»"))
        #expect(context.contains("esito: chiesto «Dove vuoi cercare?»"))
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.journal.records.last?.route == "planner")
    }

    @Test("The executor's `ask` counts too: the answer goes to the planner, with the question in the note")
    func executorQuestion() async throws {
        let planner = FakePlanner([.capture])
        let executor = FakeExecutor(lines: ["ask \"Quale documento?\""])
        let harness = Harness(
            mode: .act, executor: executor,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        await harness.run("quello di ieri")

        #expect(harness.events.routes == [.executor, .planner])
        #expect(executor.calls == 1)
        let context = try #require(planner.contexts.first ?? nil)
        #expect(context.contains("esito: chiesto «Quale documento?»"))
    }

    @Test("After a question, an explicit background request keeps its route")
    func backgroundRequestAfterQuestion() async {
        let planner = FakePlanner([.capture], outcome: .ask("Dove vuoi cercare?"))
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        await harness.run("in background riordina i download")

        #expect(harness.events.routes == [.planner, .background("riordina i download")])
        #expect(planner.runs.count == 1)
    }

    @Test("A turn replaced by a new command is remembered as stopped, with the reason")
    func replacedTurnIsStopped() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var memory = TurnMemory()
        memory.append(TurnNote(utterance: "a", route: "planner", actions: ["aperta app Safari"], ending: .stopped(Messages.replacedByCommand), stoppedByLimit: false, endedAt: now))
        #expect(memory.context(now: now)?.contains("esito: fermato: \(Messages.replacedByCommand)") == true)
        #expect(memory.pendingQuestion(now: now) == nil)
        #expect(!memory.lastStoppedByLimit(now: now))
    }

    @Test("A stop word after a question is still a stop, and clears the memory")
    func stopAfterQuestion() async {
        let planner = FakePlanner([.capture], outcome: .ask("Dove vuoi cercare?"))
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        await harness.run("stop")
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.planner, .stop, .planner])
        #expect(planner.contexts == [nil, nil])
    }

    @Test("Cleared by a stop word")
    func clearedByStopWord() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        await harness.run("ferma")
        await harness.run(Sample.modelUtterance)

        #expect(planner.contexts == [nil, nil])
    }

    @Test("Cleared by Session.stop()")
    func clearedByStop() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        #expect(harness.session.memoryContext(now: harness.clock.current) != nil)
        harness.session.stop()
        #expect(harness.session.memoryContext(now: harness.clock.current) == nil)
        harness.session.rememberTurn(TurnNote(utterance: "dopo", route: "planner", actions: [], ending: .done, stoppedByLimit: false, endedAt: harness.clock.current))
        #expect(harness.session.memoryContext(now: harness.clock.current) == nil)
    }

    @Test("A mode change starts with no memory: the mode is fixed per session, and a new session remembers nothing")
    func newSessionAfterModeChange() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        let rebuilt = Session(deps: harness.session.deps, mode: .dryRun, limits: RunLimits(), timing: harness.session.timing)
        #expect(harness.session.memoryContext(now: harness.clock.current) != nil)
        #expect(rebuilt.memoryContext(now: harness.clock.current) == nil)
    }

    @Test("Cleared when a turn starts with an excluded app in front; that turn is not remembered either")
    func clearedByExcludedApp() async {
        let screen = SwitchingScreen()
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner, reader: screen.reader)
        await harness.run(Sample.modelUtterance)
        screen.show(.excluded)
        await harness.run("scorri giù")
        #expect(harness.session.memoryContext(now: harness.clock.current) == nil)
        screen.show(.planner)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.failures == [Messages.excludedApp])
        #expect(planner.contexts == [nil, nil])
    }

    @Test("A turn that ended more than 10 minutes ago is not in the note; one 9 minutes ago is")
    func oldTurnsLeftOut() async {
        let planner = FakePlanner([.capture])
        let harness = plannerHarness(planner: planner)
        await harness.run(Sample.modelUtterance, advancingAfter: 9 * 60)
        await harness.run(Sample.modelUtterance, advancingAfter: 10 * 60 + 1)
        await harness.run(Sample.modelUtterance)

        #expect(planner.contexts.count == 3)
        #expect(planner.contexts[0] == nil)
        #expect(planner.contexts[1]?.contains("9 min fa") == true)
        #expect(planner.contexts[2] == nil)
    }

    @Test("Executor turn refused at the confirmation, then the executor escalates: the planner's note says «azione rifiutata», not the gate's reason")
    func refusalAndEscalation() async throws {
        let planner = FakePlanner([.capture])
        let executor = FakeExecutor([[.text("press #5")], [.text("escalate")]])
        let harness = Harness(
            mode: .act, executor: executor, confirm: false,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.routes == [.executor, .executor])
        let context = try #require(planner.contexts.first ?? nil)
        #expect(context.contains("percorso: executor\nazioni: nessuna\nesito: non riuscito: azione rifiutata"))
    }

    // MARK: - Limits (H3)

    @Test("«continua» after a limit: straight to the planner, whose note says how far the task got")
    func continueAfterLimit() async throws {
        #expect(Router().route("continua", snapshot: Sample.snapshot()) != .planner)
        let screen = SwitchingScreen()
        let meter = CostMeter()
        let click = FakePlanner.Step.perform(PlannerSample.onSalva)
        let planner = FakePlanner([.capture, click, click, .spend(sonnetSpend(usd: 0.6)), click], meter: meter)
        let harness = plannerHarness(planner: planner, reader: screen.reader, limits: halfDollar, costMeter: meter)
        await harness.run(Sample.modelUtterance)
        let limit = "Raggiunta la spesa massima per un compito ($0,50): mi fermo dopo 2 azioni eseguite. Di' «continua» per riprendere."
        #expect(harness.events.spoken.last == limit)
        #expect(harness.events.failures.isEmpty)
        screen.show(.busy)
        await harness.run("continua")

        #expect(harness.events.routes == [.planner, .planner])
        #expect(planner.runs.last?.goal == "continua")
        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("azioni: clic su «Salva»; clic su «Salva»"))
        #expect(context.contains("esito: fermato: \(limit)"))
    }

    @Test("«continua» only follows a limit; other words after a limit route as usual")
    func continuationOnlyAfterLimit() {
        let session = Harness().session
        let now = Date(timeIntervalSince1970: 1_000_000)
        session.rememberTurn(TurnNote(utterance: "a", route: "planner", actions: [], ending: .done, stoppedByLimit: false, endedAt: now))
        #expect(!session.continuesLastTurn("continua", now: now))
        session.rememberTurn(TurnNote(utterance: "b", route: "planner", actions: [], ending: .stopped("Limite"), stoppedByLimit: true, endedAt: now))
        #expect(session.continuesLastTurn("Continua!", now: now))
        #expect(session.continuesLastTurn("riprendi", now: now))
        #expect(!session.continuesLastTurn("vai avanti", now: now))
        #expect(!session.continuesLastTurn("apri Safari", now: now))
        #expect(!session.continuesLastTurn("continua", now: now.addingTimeInterval(601)))
    }

    @Test("Limit messages count the actions performed")
    func limitMessages() {
        let limits = halfDollar
        #expect(Messages.limit(.time, limits, performed: 0) == "Il tempo per un compito è finito (5 minuti): mi fermo, nessuna azione eseguita. Di' «continua» per riprendere.")
        #expect(Messages.limit(.time, limits, performed: 1) == "Il tempo per un compito è finito (5 minuti): mi fermo dopo 1 azione eseguita. Di' «continua» per riprendere.")
        #expect(Messages.limit(.spend, limits, performed: 7) == "Raggiunta la spesa massima per un compito ($0,50): mi fermo dopo 7 azioni eseguite. Di' «continua» per riprendere.")
    }

    @Test("The time limit's message counts the actions performed before the watchdog fired")
    func timeLimitCountsActions() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let hang = Latch()
        let planner = FakePlanner([
            .capture, .perform(PlannerSample.onSalva),
            .call {
                clock.withLock { $0 = $0.addingTimeInterval(310) }
                await hang.wait()
            },
        ], honoursStops: false)
        let harness = plannerHarness(planner: planner, clock: clock)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        let ended = await eventually(timeout: .seconds(3)) { planner.ended.isOpen }
        if !ended { hang.signal() }
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(harness.events.spoken.last == Messages.limit(.time, RunLimits(), performed: 1))
        #expect(harness.events.failures.isEmpty)
        #expect(harness.session.continuesLastTurn("continua", now: clock.current))
    }
}
