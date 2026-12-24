// What OnlySky draws over the apps (`Session+Drawings`): the planner's `draw_on_screen` in both modes, and when it goes. Marks belong to
// what they were put on; a card is something to keep in view.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let circle = ScreenDrawing.Mark(.circle(CGRect(x: 100, y: 100, width: 80, height: 30)), colour: .red)
private let shopping = ScreenDrawing.Card(title: "Spesa", rows: [.init("Pane", done: true), .init("Latte", done: false), .init("Uova")])
private let both = ScreenDrawing(marks: [circle], card: shopping)
private let onlyCard = ScreenDrawing(card: shopping)
private let nothing = ScreenDrawing()

private extension EventLog {
    var drawings: [ScreenDrawing] { all.compactMap { if case .drawings(let drawing) = $0 { drawing } else { nil } } }
}

private func window(_ app: String, x: Double = 0) -> FrontWindow {
    FrontWindow(bundleID: app, appName: app, frame: CGRect(x: x, y: 0, width: 800, height: 600))
}

/// The window in front, moved by the test.
private final class MovableFront: FrontWindowLocating, @unchecked Sendable {
    let front: Locked<FrontWindow?>
    init(_ front: FrontWindow?) { self.front = Locked(front) }
    func frontWindow() async -> FrontWindow? { front.current }
}

private func make(
    _ planner: FakePlanner, mode: ExecutionMode = .act, front: (any FrontWindowLocating)? = nil
) throws -> Harness {
    let harness = Harness(
        mode: mode, reader: FakeReader(PlannerSample.snapshot()), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: front, tuning: { $0.drawingsPollMs = 20 }
    )
    try harness.session.start(preparingVoice: false)
    return harness
}

/// A session with `drawing` up and its turn over.
private func drawn(_ drawing: ScreenDrawing, front: (any FrontWindowLocating)? = nil) async throws -> Harness {
    let harness = try make(FakePlanner([.capture, .draw(.add(drawing))], outcome: .done(summary: "Ecco.")), front: front)
    await harness.run("cerchia i due errori")
    #expect(await eventually { harness.events.drawings == [drawing] })
    return harness
}

@Suite("Drawing over the apps")
struct DrawingsTests {
    @Test("In both modes the whole scene goes to the app, the planner hears what is up, and nothing is asked or performed", arguments: [ExecutionMode.act, .dryRun])
    func draws(_ mode: ExecutionMode) async throws {
        let planner = FakePlanner([.capture, .draw(.add(ScreenDrawing(marks: [circle]))), .draw(.add(onlyCard)), .draw(.replace(onlyCard)), .draw(.clear)], outcome: .done(summary: "Ecco."))
        let harness = try make(planner, mode: mode)
        await harness.run("cerchia i due errori")
        #expect(harness.events.drawings == [ScreenDrawing(marks: [circle]), both, onlyCard, nothing])
        #expect(planner.drawn == [.shown(ScreenDrawing(marks: [circle])), .shown(both), .shown(onlyCard), .shown(nothing)])
        #expect(harness.actor.performed.isEmpty && harness.confirmer.asked.isEmpty)
    }

    @Test("Past the limit nothing changes, and the planner is told how many are up")
    func tooMany() async throws {
        let seven = ScreenDrawing(marks: Array(repeating: circle, count: 7))
        let planner = FakePlanner([.capture, .draw(.add(seven)), .draw(.add(seven))], outcome: .done(summary: "Ecco."))
        let harness = try make(planner)
        await harness.run("cerchia i due errori")
        #expect(planner.drawn == [.shown(seven), .tooMany(up: 7)] && harness.events.drawings == [seven])
    }

    @Test("The owner clicks, types or scrolls: the marks go, the card stays")
    func ownersInput() async throws {
        let harness = try await drawn(both)
        harness.input.send(.userActivity)
        #expect(await eventually { harness.events.drawings == [both, onlyCard] })
    }

    @Test("OnlySky acts: the marks go before the action; a wait takes nothing away")
    func ownAction() async throws {
        let planner = FakePlanner([.capture, .draw(.add(both)), .perform(.wait(ms: 10)), .capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco."))
        let harness = try make(planner)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.drawings == [both, onlyCard])
        let all = harness.events.all
        let gone = try #require(all.firstIndex(of: .drawings(onlyCard)))
        let waited = try #require(all.firstIndex { if case .performed(.wait, _) = $0 { true } else { false } })
        let clicked = try #require(all.firstIndex(of: .performed(PlannerSample.onSalva, .ok)))
        #expect(waited < gone && gone < clicked)
    }

    @Test("Esc takes everything away")
    func escape() async throws {
        let harness = try await drawn(both)
        harness.input.send(.escapePressed)
        #expect(await eventually { harness.events.drawings == [both, nothing] })
    }

    @Test("The window in front moves: the marks go, the card stays; another app comes in front with nothing running: the card goes too")
    func frontChanges() async throws {
        let front = MovableFront(window("a"))
        let harness = try await drawn(both, front: front)
        front.front.withLock { $0 = window("a", x: 40) }
        #expect(await eventually { harness.events.drawings == [both, onlyCard] })
        front.front.withLock { $0 = window("b") }
        #expect(await eventually { harness.events.drawings == [both, onlyCard, nothing] })
    }

    @Test("OnlySky's own window in front changes nothing; while a task runs the card follows it to the next app")
    func cardFollowsTask() async throws {
        let front = MovableFront(window("a"))
        let (up, go) = (Latch(), Latch())
        let planner = FakePlanner([.capture, .draw(.add(both)), .call { up.signal(); await go.wait() }], outcome: .done(summary: "Ecco."))
        let harness = try make(planner, front: front)
        let turn = beginTurn(harness)
        await up.wait()
        let seen = { harness.session.shared.withLock { $0.drawings.front?.bundleID } }
        front.front.withLock { $0 = window(CaptureGuard.ownBundleID) }
        front.front.withLock { $0 = window("b") }
        #expect(await eventually { seen() == "b" })
        go.signal()
        #expect(await turnFinished(turn, harness))
        #expect(harness.events.drawings == [both, onlyCard])
        front.front.withLock { $0 = window("c") }
        #expect(await eventually { harness.events.drawings == [both, onlyCard, nothing] })
    }

    @Test("After a generous time they go by themselves, the marks first")
    func time() async throws {
        let harness = try await drawn(both)
        harness.advance(seconds: 299)
        harness.advance(seconds: 2)
        #expect(await eventually { harness.events.drawings == [both, onlyCard] })
        harness.advance(seconds: 1_500)
        #expect(await eventually { harness.events.drawings == [both, onlyCard, nothing] })
    }

    @Test("«Togli i segni», typed: at once, no turn; with nothing up it is a request like any other")
    func clearTyped() async throws {
        let harness = try await drawn(both)
        await harness.session.handle(utterance: "togli i segni")
        #expect(await eventually { harness.events.drawings == [both, nothing] })
        #expect(harness.journal.records.count == 1)
        await harness.session.handle(utterance: "togli i segni")
        #expect(harness.journal.records.count == 2)
    }

    @Test("Said while a task runs: it goes on and is told nothing, nobody is asked; by push-to-talk no turn either")
    func clearSaid() async throws {
        let (up, go) = (Latch(), Latch())
        let planner = FakePlanner([.capture, .draw(.add(both)), .call { up.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Ecco."))
        let judge = FakeJudge([])
        let rig = try await ListeningRig.make(
            ["Togli i segni."], judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: "pulisci lo schermo",
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        let turn = beginTurn(rig.harness)
        await up.wait()
        rig.listener.hear(0)
        #expect(await eventually { rig.events.drawings == [both, nothing] })
        go.signal()
        #expect(await turnFinished(turn, rig.harness))
        #expect(planner.instructionBatches == [[]] && judge.calls.isEmpty && rig.harness.journal.records.count == 1)

        await rig.harness.run(Sample.modelUtterance)
        #expect(await eventually { rig.events.drawings.last == both })
        rig.harness.input.send(.talkDown)
        #expect(await eventually { rig.harness.session.state == .listening })
        rig.harness.audio.push([Float](repeating: 0.1, count: 8_000))
        rig.harness.input.send(.talkUp)
        #expect(await eventually { rig.events.drawings.last == nothing })
        #expect(await eventually { rig.harness.session.state == .idle })
        #expect(rig.harness.journal.records.count == 2)
    }

    @Test("The planner of the next turns knows what is up: the card's rows as they are, how many marks; nothing once they are gone")
    func nextTurnKnows() async throws {
        let planner = FakePlanner([.capture, .draw(.add(both))], outcome: .done(summary: "Ecco."))
        let harness = try make(planner)
        await harness.run("cerchia i due errori")
        await harness.run("spunta il latte")
        let note = try #require(planner.contexts.last ?? nil)
        #expect(note.contains("1 segno") && note.contains("scheda «Spesa»") && note.contains("[x] Pane; [ ] Latte; Uova"))
        harness.input.send(.escapePressed)
        #expect(await eventually { harness.events.drawings.last == nothing })
        await harness.run("cerchia i due errori")
        #expect(planner.contexts.last??.contains("Spesa") == false)
    }

    @Test("The executor knows nothing of the drawing: a sentence that would be its own goes to the planner while something is up, only then")
    func routeWhileUp() async throws {
        let planner = FakePlanner([.capture, .draw(.add(onlyCard))], outcome: .done(summary: "Ecco."))
        let executor = FakeExecutor(lines: ["press #5"])
        let harness = Harness(
            mode: .act, executor: executor, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run("spunta il latte")
        await harness.run("fammi una checklist per la spesa")
        await harness.run("spunta il latte")
        #expect(harness.events.routes == [.executor, .planner, .planner] && executor.calls == 1)
        // Orders that only an app can take stay as quick as ever.
        await harness.run("clicca il terzo risultato della lista")
        await harness.run("scorri fino alla fine e seleziona l'ultima riga")
        #expect(harness.events.routes.suffix(2) == [.executor, .executor] && executor.calls == 3)
        // The same verbs, about what is drawn.
        for said in ["torna alla checklist", "cerca di spostare la freccia più a destra", "copia la freccia anche a sinistra"] {
            await harness.run(said)
            #expect(harness.events.routes.last == .planner, "\(said)")
        }
    }

    @Test("The session ends: nothing stays on the screen")
    func stopped() async throws {
        let harness = try await drawn(both)
        harness.session.stop()
        #expect(await eventually { harness.events.drawings == [both, nothing] })
    }

    @Test("The fullest card still leaves the planner's note room for the recent turns")
    func noteFits() {
        let row = ScreenDrawing.Row(String(repeating: "a", count: ScreenDrawing.maxRowLength), done: false)
        let card = ScreenDrawing.Card(title: String(repeating: "b", count: ScreenDrawing.maxTitleLength), rows: Array(repeating: row, count: ScreenDrawing.maxRows))
        let full = ScreenDrawing(marks: Array(repeating: circle, count: ScreenDrawing.maxMarks), card: card)
        #expect(Messages.drawnNow(full).count + TurnMemory.maxNoteLength + 1 <= 2_600)
    }

    @Test("The log says how many, never the words")
    func logLine() {
        #expect(SessionEventText.line(for: .drawings(both), mode: .act) == "disegni: 1 segno e una scheda")
        #expect(SessionEventText.line(for: .drawings(nothing), mode: .act) == "disegni: tolti")
    }
}
