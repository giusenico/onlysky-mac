// The live board: what is said while it draws becomes a diagram, sentence being spoken included; what stays an order; what stops it;
// and that nothing heard for it is kept.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// A scripted pen: request k plays script k (past the last one: nothing to draw).
private final class FakeDrafter: BoardDrafting, @unchecked Sendable {
    enum Step: Sendable {
        case line(String)
        case hold(Latch)
        case fail(any Error & Sendable)
        case spend(CostMeter, usd: Double)
    }

    private let scripts: [[Step]]
    private let received = Locked<[BoardDraft]>([])
    private let cancelledCount = Locked(0)

    init(_ scripts: [Step]...) { self.scripts = scripts }

    var drafts: [BoardDraft] { received.current }
    var words: [String] { drafts.map(\.words) }
    var cancelled: Int { cancelledCount.current }

    func lines(for draft: BoardDraft) -> AsyncThrowingStream<String, Error> {
        let index = received.withLock { list -> Int in
            list.append(draft)
            return list.count - 1
        }
        let steps = index < scripts.count ? scripts[index] : []
        let cancelledCount = self.cancelledCount
        return AsyncThrowingStream { continuation in
            let task = Task {
                for step in steps {
                    switch step {
                    case .line(let line): continuation.yield(line)
                    case .hold(let latch): await latch.wait()
                    case .fail(let error): return continuation.finish(throwing: error)
                    case .spend(let meter, let usd): meter.record(sonnetSpend(usd: usd))
                    }
                    if Task.isCancelled { return }
                }
                continuation.finish()
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason {
                    cancelledCount.withLock { $0 += 1 }
                    task.cancel()
                }
            }
        }
    }
}

private let opening = "OnlySky, fammi uno schema mentre parlo."
private let order = "Il cliente ordina e il magazzino spedisce."

private extension EventLog {
    var boards: [BoardStatus?] {
        all.compactMap { if case .board(let status) = $0 { .some(status) } else { nil } }
    }
    var hearings: [String] {
        all.compactMap { if case .boardHearing(let text) = $0 { text } else { nil } }
    }
    var copies: Int { all.count { $0 == .boardCopyAsked } }
}

private extension ListeningRig {
    var board: BoardStatus? { session.shared.withLock { $0.board?.status } }
    var labels: [String] { board?.diagram.nodes.map(\.label) ?? [] }

    /// The board is open and drawing, and the turn that opened it is over.
    func openBoard(_ index: Int = 0) async {
        #expect(await hearTurn(index))
        #expect(await eventually { board?.phase == .drawing })
    }

    /// No request is on its way.
    func settled() async -> Bool {
        await eventually { session.shared.withLock { $0.board?.request == nil } }
    }
}

private func rig(
    _ texts: [String], _ drafter: FakeDrafter?, judge: FakeJudge? = nil, responder: FakeResponder? = nil, escalation: (any SessionEscalationHandling)? = nil,
    mode: ExecutionMode = .act, meter: CostMeter = CostMeter(), ledger: MonthlyLedger? = nil, cap: Double? = nil, listener: FakeListener = FakeListener(),
    switchOn: Bool = true, tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) async throws -> ListeningRig {
    let mac = AppsOnScreen()
    return try await ListeningRig.make(
        texts, judge: judge, mode: mode, reader: mac.reader, actor: mac.actor, escalation: escalation, costMeter: meter, monthlyLedger: ledger, monthlyCapUSD: cap,
        listener: listener, switchOn: switchOn, spokenReplies: false, responder: responder, drafter: drafter, tuning: tuning
    )
}

@Suite("The board opens")
struct BoardOpeningTests {
    @Test("«Fammi uno schema mentre parlo»: a turn that says so; the next sentence is drawn, not run")
    func opens() async throws {
        let drafter = FakeDrafter([.line("title Ordini"), .line("node a start Cliente ordina"), .line("node b step Spedizione"), .line("link a b"), .line("open Safari")])
        let judge = FakeJudge([.forAssistant])
        let rig = try await rig([opening, order], drafter, judge: judge)
        await rig.openBoard()
        #expect(rig.events.records.map(\.route) == ["board"])
        #expect(rig.events.all.contains(.spoke("Ti ascolto: disegno mentre parli.")))
        #expect(drafter.drafts.isEmpty)
        await rig.hear(1)
        #expect(await eventually { rig.board?.diagram.links.count == 1 })
        #expect(rig.board?.diagram.title == "Ordini" && rig.labels == ["Cliente ordina", "Spedizione"])
        #expect(rig.board?.latest == "b")
        #expect(drafter.drafts == [BoardDraft(diagram: "", heard: "", words: order)])
        // One event for each change, and none of it touches the Mac or another model.
        #expect(await eventually { rig.events.boards.count == 5 })
        #expect(judge.calls.isEmpty && rig.harness.actor.performed.isEmpty && rig.events.records.count == 1)
    }

    @Test("«Fammi uno schema del ciclo dell'acqua»: the sentence is drawn at once, and the board goes on listening")
    func subject() async throws {
        let drafter = FakeDrafter([.line("node a start Evaporazione")])
        let rig = try await rig(["OnlySky, fammi uno schema del ciclo dell'acqua."], drafter)
        await rig.openBoard()
        #expect(await eventually { rig.labels == ["Evaporazione"] })
        #expect(drafter.words == ["OnlySky, fammi uno schema del ciclo dell'acqua."])
        #expect(rig.board?.phase == .drawing)
    }

    @Test("Without the name: certain words open it at once, the others on the judge's word, for a request or for words", arguments: [
        ("Fammi uno schema mentre parlo.", [AddresseeVerdict.notForAssistant], 0, true), ("Fammi uno schema delle spese.", [.forAssistant], 1, true),
        ("Fammi uno schema delle spese.", [.conversation], 1, true), ("Fammi uno schema delle spese.", [.notForAssistant], 1, false),
    ])
    func withoutName(sentence: String, verdicts: [AddresseeVerdict], asked: Int, opens: Bool) async throws {
        let judge = FakeJudge(verdicts)
        let responder = FakeResponder([.text("Bene.")])
        let rig = try await rig([sentence], FakeDrafter(), judge: judge, responder: responder)
        await rig.hear(0)
        #expect(await eventually { (rig.board?.phase == .drawing) == opens && rig.session.state == .idle })
        #expect(judge.calls.count == asked && responder.calls.isEmpty)
    }

    @Test("Without a key the sentence goes the usual way, and the button says what is missing")
    func noDrafter() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let rig = try await rig([opening], nil, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())))
        #expect(await rig.hearTurn(0))
        #expect(rig.events.records.first?.route != "board" && rig.board == nil)
        rig.session.drawOnBoard()
        #expect(await rig.events.waitUntil { events in events.contains { if case .failed = $0 { true } else { false } } })
        #expect(rig.board == nil)
    }

    @Test("Typed with the microphone off: it is switched on for the drawing, and off with it")
    func microphone() async throws {
        let rig = try await rig([], FakeDrafter(), switchOn: false)
        await rig.session.handle(utterance: "fammi uno schema mentre parlo")
        #expect(rig.session.isContinuousListening && rig.board?.phase == .drawing)
        rig.session.stopDrawing()
        #expect(await eventually { !rig.session.isContinuousListening && !rig.listener.isStarted })
        #expect(rig.board?.phase == .stopped(why: nil))
        // The owner's own switch stays on.
        await rig.session.handle(utterance: "fammi uno schema mentre parlo")
        try await rig.session.setContinuousListening(true)
        rig.session.closeBoard()
        #expect(rig.session.isContinuousListening && rig.board == nil)
    }

    @Test("The microphone cannot be opened: no board to listen with; a subject is drawn all the same")
    func noMicrophone() async throws {
        let drafter = FakeDrafter([.line("node a start Evaporazione")])
        let rig = try await rig([], drafter, listener: FakeListener(startError: ContinuousListeningError.modelNotDownloaded), switchOn: false)
        await rig.session.handle(utterance: "fammi uno schema mentre parlo")
        #expect(rig.board == nil)
        #expect(await eventually { rig.events.records.last?.error != nil })
        await rig.session.handle(utterance: "fammi uno schema del ciclo dell'acqua")
        #expect(await eventually { rig.labels == ["Evaporazione"] })
        guard case .stopped(let why)? = rig.board?.phase else {
            Issue.record("still drawing")
            return
        }
        #expect(why != nil)
    }

    @Test("Asked for while a task runs: it opens beside it, and the task goes on")
    func besideTask() async throws {
        let (started, hold) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await hold.wait() }], outcome: .done(summary: "Ecco."))
        let rig = try await rig(
            ["OnlySky, organizza i file sulla scrivania per tipo.", opening], FakeDrafter(), judge: FakeJudge([.forAssistant]),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        )
        await rig.hear(0)
        #expect(await eventually { started.isOpen })
        await rig.hear(1)
        #expect(await eventually { rig.board?.phase == .drawing })
        #expect(rig.events.records.isEmpty)
        hold.signal()
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.events.records.first?.error == nil && rig.board?.phase == .drawing)
    }
}

@Suite("Words become boxes while they are said")
struct BoardListeningTests {
    @Test("A sentence still being spoken is sent once enough of it is settled; the end of it sends only the rest")
    func whileSpeaking() async throws {
        let drafter = FakeDrafter([.line("node a start Cliente")], [.line("node b step Pagamento"), .line("link a b")])
        let rig = try await rig([opening, "allora il cliente entra nel sito, sceglie un prodotto e poi paga con la carta"], drafter)
        await rig.openBoard()
        rig.listener.sayPartial("allora il cliente entra", segment: 5)
        rig.listener.sayPartial("allora il cliente entra nel sito sceglie un", segment: 5)
        #expect(await eventually { rig.labels == ["Cliente"] })
        // The last two words may still change.
        #expect(drafter.words == ["allora il cliente entra nel sito"])
        #expect(await rig.settled())
        await rig.hear(1)
        #expect(await eventually { rig.labels == ["Cliente", "Pagamento"] })
        #expect(drafter.words.last == "sceglie un prodotto e poi paga con la carta")
        #expect(drafter.drafts.last?.heard == "allora il cliente entra nel sito")
        #expect(drafter.drafts.last?.diagram == "layout down\nnode a start Cliente")
        // On the board's foot, never on the bar.
        #expect(await eventually { rig.events.hearings.contains("allora il cliente entra") })
        #expect(!rig.events.all.contains { if case .partial(let text) = $0 { text.contains("cliente") } else { false } })
    }

    @Test("At a pause fewer words are enough, and the final adds nothing")
    func pause() async throws {
        let drafter = FakeDrafter()
        let rig = try await rig([opening, "poi paga"], drafter)
        await rig.openBoard()
        rig.listener.sayPartial("poi il cliente paga", segment: 5, covers: true)
        #expect(await eventually { drafter.words == ["poi il cliente paga"] })
        #expect(await rig.settled())
        rig.listener.hear(1, transcript: "Poi il cliente paga.")
        #expect(await eventually { rig.events.hearings.last == "" })
        #expect(drafter.drafts.count == 1)
    }

    @Test("One request at a time: what is said meanwhile goes with the next, all together")
    func oneAtATime() async throws {
        let hold = Latch()
        let drafter = FakeDrafter([.line("node a start Uno"), .hold(hold)])
        let rig = try await rig([opening, "Primo passo.", "Secondo passo.", "Terzo passo."], drafter)
        await rig.openBoard()
        for index in 1...3 { await rig.hear(index) }
        #expect(await eventually { rig.labels == ["Uno"] })
        #expect(drafter.words == ["Primo passo."])
        hold.signal()
        #expect(await eventually { drafter.words == ["Primo passo.", "Secondo passo. Terzo passo."] })
        #expect(drafter.drafts.last?.heard == "Primo passo.")
    }

    @Test("Said to OnlySky by name, it is a command as always, and the board goes on")
    func byName() async throws {
        let drafter = FakeDrafter()
        let rig = try await rig([opening, "OnlySky, apri il meteo.", "OnlySky, aggiungi un riquadro Marketing."], drafter)
        await rig.openBoard()
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.actor.performed == [.open(app: "Weather")])
        #expect(drafter.drafts.isEmpty && rig.board?.phase == .drawing)
        // About the diagram: for the board, not for the planner.
        await rig.hear(2)
        #expect(await eventually { drafter.words == ["OnlySky, aggiungi un riquadro Marketing."] })
        #expect(rig.events.records.count == 2)
    }

    @Test("With «solo io» nothing is read before the sentence is over")
    func onlyOwner() async throws {
        let drafter = FakeDrafter()
        let rig = try await rig([opening, order], drafter)
        await rig.openBoard()
        rig.session.shared.withLock { $0.onlyOwner = true }
        rig.listener.sayPartial("il cliente ordina e poi il magazzino spedisce tutto", segment: 5, covers: true)
        try await Task.sleep(for: .milliseconds(50))
        #expect(drafter.drafts.isEmpty && rig.events.hearings.allSatisfy(\.isEmpty))
    }

    @Test("Nothing heard for the board is journaled, remembered or said on the bar")
    func privacy() async throws {
        let drafter = FakeDrafter([.line("node a start Cliente")])
        let rig = try await rig([opening, order, "Marco compie gli anni domani."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        await rig.hear(2)
        #expect(await eventually { drafter.drafts.count == 2 })
        #expect(rig.harness.journal.records.map(\.utterance) == [opening])
        #expect(rig.events.ignoredSpeech.isEmpty)
        #expect(!(rig.session.memoryContext(now: rig.harness.clock.current) ?? "").contains("Marco"))
        #expect(!rig.events.all.map { SessionEventText.line(for: $0, mode: .act) }.contains { $0.contains("Marco") || $0.contains("magazzino") })
    }
}

@Suite("The board's orders, and what stops it")
struct BoardOrdersTests {
    @Test("Undo, clear, copy, close, said while it draws")
    func orders() async throws {
        let drafter = FakeDrafter([.line("node a start Uno")], [.line("node b step Due"), .line("node c step Tre")])
        let rig = try await rig([opening, "Primo passo.", "Secondo passo.", "Annulla.", "Cancella tutto.", "Annulla.", "Copia lo schema.", "Chiudi la lavagna."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { rig.labels == ["Uno"] })
        #expect(await rig.settled())
        await rig.hear(2)
        #expect(await eventually { rig.labels == ["Uno", "Due", "Tre"] })
        #expect(await rig.settled())
        // A whole answer is one change.
        await rig.hear(3)
        #expect(rig.labels == ["Uno"] && rig.board?.canUndo == true)
        await rig.hear(4)
        #expect(rig.labels.isEmpty)
        await rig.hear(5)
        #expect(rig.labels == ["Uno"])
        await rig.hear(6)
        #expect(await rig.events.waitUntil { $0.contains(.boardCopyAsked) } && rig.events.copies == 1)
        await rig.hear(7)
        #expect(rig.board == nil)
        #expect(await eventually { rig.events.boards.last == .some(nil) })
        #expect(rig.events.records.count == 1 && drafter.drafts.count == 2)
    }

    @Test("Undone while the model is still writing: the rest of its lines is nobody's")
    func undoneMeanwhile() async throws {
        let hold = Latch()
        let drafter = FakeDrafter([.line("node a start Uno"), .hold(hold), .line("node b step Due")])
        let rig = try await rig([opening, "Primo passo."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { rig.labels == ["Uno"] })
        rig.session.undoOnBoard()
        #expect(rig.labels.isEmpty && rig.board?.canUndo == false)
        #expect(await eventually { drafter.cancelled == 1 })
        hold.signal()
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.labels.isEmpty)
    }

    @Test("«Ho finito», «ferma»: the board stays, what was said before is still drawn, what follows is not", arguments: ["Ho finito.", "Ferma.", "OnlySky, fermati."])
    func stops(stop: String) async throws {
        let hold = Latch()
        let drafter = FakeDrafter([.hold(hold), .line("node a start Uno")], [.line("node b step Due")])
        let rig = try await rig([opening, "Primo passo.", "Secondo passo.", stop, "Mi ha detto Marco che domani arriva il pacco."], drafter)
        await rig.openBoard()
        for index in 1...3 { await rig.hear(index) }
        #expect(rig.board?.phase == .stopped(why: nil))
        #expect(await rig.hearIgnored(4))
        hold.signal()
        #expect(await eventually { rig.labels == ["Uno", "Due"] })
        #expect(await rig.settled())
        #expect(drafter.words == ["Primo passo.", "Secondo passo."])
        #expect(rig.session.isContinuousListening && rig.events.records.count == 1)
    }

    @Test("A stop word stops the running task first, and the board goes on")
    func stopsTheTaskFirst() async throws {
        let (started, hold) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await hold.wait() }], outcome: .done(summary: "Ecco."))
        let rig = try await rig(
            [opening, "OnlySky, organizza i file sulla scrivania per tipo.", "Ferma."], FakeDrafter(), judge: FakeJudge([.forAssistant]),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        )
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { started.isOpen })
        await rig.hear(2)
        #expect(await eventually { rig.session.state == .idle })
        #expect(rig.board?.phase == .drawing)
        hold.signal()
    }

    @Test("Stopped, it draws again on request; a change asked by name is drawn without listening")
    func resumes() async throws {
        let drafter = FakeDrafter([.line("node a start Uno")])
        let rig = try await rig([opening, "Ho finito.", "Aggiungi un riquadro Uno.", "Riprendi a disegnare."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        await rig.hear(2)
        #expect(await eventually { rig.labels == ["Uno"] })
        #expect(rig.board?.phase == .stopped(why: nil))
        await rig.hear(3)
        #expect(await eventually { rig.board?.phase == .drawing })
        #expect(rig.labels == ["Uno"])
    }

    @Test("Double Escape: nothing more is sent, not even what was waiting")
    func killSwitch() async throws {
        let drafter = FakeDrafter([.hold(Latch())])
        let rig = try await rig([opening, "Primo passo.", "Secondo passo."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        await rig.hear(2)
        #expect(await eventually { drafter.drafts.count == 1 })
        rig.harness.input.send(.doubleEscape)
        #expect(await eventually { rig.board?.phase == .stopped(why: nil) && !rig.session.isContinuousListening })
        #expect(await eventually { drafter.cancelled == 1 })
        try await Task.sleep(for: .milliseconds(30))
        #expect(drafter.drafts.count == 1)
    }

    @Test("Listening switched off, by the menu or by voice: the drawing stops with it")
    func listeningOff() async throws {
        let rig = try await rig([opening, "Smetti di ascoltare."], FakeDrafter())
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { rig.board?.phase == .stopped(why: nil) && !rig.session.isContinuousListening })
    }

    @Test("Ten minutes without a change: it stops by itself, and says why")
    func idle() async throws {
        let rig = try await rig([opening], FakeDrafter(), tuning: { $0.boardPollMs = 5 })
        await rig.openBoard()
        rig.harness.clock.withLock { $0 += 599 }
        try await Task.sleep(for: .milliseconds(40))
        #expect(rig.board?.phase == .drawing)
        rig.harness.clock.withLock { $0 += 2 }
        #expect(await eventually { rig.board?.phase == .stopped(why: Messages.boardIdle) })
    }

    @Test("A failed request is asked again with its words; the third in a row stops it, with a readable line")
    func failures() async throws {
        let drafter = FakeDrafter([.fail(ClaudeError.overloaded)], [.line("node a start Uno")], [.fail(ClaudeError.overloaded)], [.fail(ClaudeError.overloaded)], [.fail(ClaudeError.overloaded)])
        let rig = try await rig([opening, "Primo passo.", "Secondo passo."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { rig.labels == ["Uno"] })
        #expect(await rig.settled())
        await rig.hear(2)
        #expect(await eventually { if case .stopped(let why?) = rig.board?.phase { !why.isEmpty } else { false } })
        #expect(drafter.words == ["Primo passo.", "Primo passo.", "Secondo passo.", "Secondo passo.", "Secondo passo."])
        #expect(rig.labels == ["Uno"])
    }

    @Test("Every request's spend reaches the month; at the cap no other is sent")
    func spend() async throws {
        let meter = CostMeter()
        let ledger = MonthlyLedger(directory: makeTasksRoot(), now: { Date(timeIntervalSince1970: 1_000_000) }, calendar: Calendar(identifier: .gregorian))
        let drafter = FakeDrafter([.line("node a start Uno"), .spend(meter, usd: 2)], [.line("node b step Due")])
        let rig = try await rig([opening, "Primo passo.", "Secondo passo."], drafter, meter: meter, ledger: ledger, cap: 1)
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { rig.session.monthlyRefusal() != nil })
        #expect(await rig.settled())
        await rig.hear(2)
        #expect(await eventually { if case .stopped(.some) = rig.board?.phase { true } else { false } })
        #expect(drafter.drafts.count == 1)
    }

    @Test("A settings change replaces the session: the diagram stays, and listens again only when asked")
    func kept() async throws {
        let drafter = FakeDrafter([.line("node a start Uno")])
        let rig = try await rig([opening, "Primo passo."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { rig.labels == ["Uno"] })
        let next = try await OnlySkyKitTests.rig(["Riprendi a disegnare."], FakeDrafter())
        next.session.keepBoard(try #require(rig.session.openBoard))
        #expect(next.labels == ["Uno"] && next.board?.phase == .stopped(why: Messages.boardSettingsChanged) && next.board?.canUndo == false)
        await next.hear(0)
        #expect(await eventually { next.board?.phase == .drawing })
        #expect(next.labels == ["Uno"])
    }

    @Test("Too many sentences at once: the one that is dropped does not keep the next ones waiting")
    func droppedSentence() async throws {
        let hold = Latch()
        let drafter = FakeDrafter()
        let rig = try await ListeningRig.make([opening, "uno", "due", "tre"], holds: [1: hold], spokenReplies: false, drafter: drafter, tuning: { $0.openMicBacklog = 1 })
        await rig.openBoard()
        rig.listener.hear(1)
        rig.listener.sayPartial("questa frase si perde perché sono troppe", segment: 6)
        #expect(await eventually { rig.session.shared.withLock { $0.board?.open?.segment == 6 } })
        rig.listener.hear(2)
        rig.listener.hear(3)
        #expect(await eventually { rig.session.shared.withLock { $0.board?.open == nil } })
        hold.signal()
    }

    @Test("The session ends: the request is cut, and nothing follows")
    func sessionStops() async throws {
        let drafter = FakeDrafter([.hold(Latch())])
        let rig = try await rig([opening, "Primo passo."], drafter)
        await rig.openBoard()
        await rig.hear(1)
        #expect(await eventually { drafter.drafts.count == 1 })
        rig.session.stop()
        #expect(await eventually { drafter.cancelled == 1 })
        #expect(rig.board?.phase == .stopped(why: nil))
    }
}

@Suite("The board's words")
struct BoardStateTests {
    @Test("What a newer reading adds to what was sent, also when words were split or joined", arguments: [
        ("a b c d e", "a b c", "d e"),
        ("Se c'è il prodotto, lo spedisce subito", "se ce il prodotto", "lo spedisce subito"),
        ("se c è il prodotto lo spedisce", "se ce il prodotto", "lo spedisce"),
        ("poi poi poi paga", "poi poi", "poi paga"),
        ("tutt'altra frase con altre parole", "il cliente paga", "altre parole"),
        ("corto", "molto più lungo di così", ""),
        ("a b", "", "a b"),
    ])
    func rest(words: String, sent: String, expected: String) {
        #expect(BoardState.rest(of: BoardState.words(words), after: BoardState.words(sent)).joined(separator: " ") == expected)
    }

    @Test("A link written before its boxes waits for them")
    func earlyLink() {
        var board = BoardState(now: Date())
        board.request = BoardRequest(id: 1, words: "")
        for line in ["link a b poi", "node a start Uno", "node b step Due"] { _ = board.apply(BoardEdit(line: line)!, now: Date()) }
        #expect(board.status.diagram.links.map(\.id) == ["a>b"])
        #expect(board.history.count == 1)
    }
}
