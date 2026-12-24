// An approved `click x y` on an identified row runs on the approved table; a key or text for the focused element allowed after a slow
// decider is judged again on a fresh read; the focused element's window is part of its identity; the window's texts nearest the
// action come first; only actionable containers, the 5 smallest.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Point approvals, slow verdicts, gate context")
struct PointApprovalTests {
    // MARK: -

    /// Few actionable elements (routes to the planner): look-alike «Elimina» buttons, one per draft (`value`
    /// stands for the Accessibility element behind the row), 30 pt apart, plus a search field.
    static func drafts(_ names: [String], takenAt: TimeInterval) -> UISnapshot {
        var elements = [element(1, "AXTextField", "Cerca", x: 300, y: 40, width: 200, height: 24, focused: true)]
        for (index, name) in names.enumerated() {
            elements.append(element(2 + index, "AXButton", "Elimina", x: 100, y: Double(100 + 30 * index), width: 80, height: 24, value: name))
        }
        return Sample.snapshot(elements: elements, takenAt: takenAt)
    }

    /// Platform's point click, emulated: the judged row is the smallest element at the point in the table
    /// it is given; that row's retained element must still be on the live screen (within 40 pt), and the
    /// element hit at the point on the live screen must be that row. Otherwise `.staleTarget`.
    static func pointPlatform(live: UISnapshot, clicked: Locked<[String?]>) -> FakeActor {
        FakeActor(resolving: { action, table in
            guard case .clickPoint(let x, let y) = action, let table,
                  let row = TargetResolver.hitTest(x: x, y: y, in: table) else { return .ok }
            guard let now = live.elements.first(where: { $0.value == row.value && $0.label == row.label }),
                  abs(now.frame.midY - row.frame.midY) <= 40,
                  TargetResolver.hitTest(x: x, y: y, in: live)?.value == row.value else { return .staleTarget }
            clicked.withLock { $0.append(row.value) }
            return .ok
        })
    }

    @Test("Approved click on a row's «Elimina»; a row inserted above during the panel → denied, never the neighbour")
    func pointApprovalRowInserted() async {
        let approved = Self.drafts(["bozza-1", "bozza-2", "bozza-3"], takenAt: 1_000)
        let fresh = Self.drafts(["bozza-0", "bozza-1", "bozza-2", "bozza-3"], takenAt: 2_000)
        let point = Action.clickPoint(x: 140, y: 142)              // inside bozza-2's button
        // The neighbour now sits at the point with the same role, label and frame.
        #expect(TargetResolver.hitTest(x: 140, y: 142, in: fresh)?.frame == TargetResolver.hitTest(x: 140, y: 142, in: approved)?.frame)
        let clicked = Locked<[String?]>([])
        let planner = FakePlanner([.capture, .perform(point)])
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [approved, approved, approved, fresh]),
            actor: Self.pointPlatform(live: fresh, clicked: clicked), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.first?.targetLabel == "Elimina")
        #expect(harness.actor.snapshots == [approved])
        #expect(!clicked.current.contains("bozza-1"))
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
    }

    @Test("Approved click on a row, nothing moved → clicked on the approved row; an unknown point runs on the fresh table")
    func pointApprovalUnchanged() async {
        let approved = Self.drafts(["bozza-1", "bozza-2", "bozza-3"], takenAt: 1_000)
        let same = Self.drafts(["bozza-1", "bozza-2", "bozza-3"], takenAt: 2_000)
        let clicked = Locked<[String?]>([])
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [approved, approved, approved, same]),
            actor: Self.pointPlatform(live: same, clicked: clicked), confirm: true,
            escalation: testEscalation(FakePlanner([.capture, .perform(.clickPoint(x: 140, y: 142))]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        #expect(clicked.current == ["bozza-2"])
        #expect(harness.actor.snapshots == [approved])

        #expect(TurnRun.runsOnApprovedTable(.clickPoint(x: 140, y: 142), target: approved.element(3)))
        #expect(!TurnRun.runsOnApprovedTable(.clickPoint(x: 900, y: 600), target: nil))
        #expect(TurnRun.runsOnApprovedTable(.press(3), target: approved.element(3)))
        #expect(!TurnRun.runsOnApprovedTable(.key(KeyChord(modifiers: [], key: "return")), target: approved.element(1)))
    }

    // MARK: -

    /// A decider that takes a second of session time, then answers `risk` (0: allow).
    final class SlowScorer: RiskScoring, @unchecked Sendable {
        let clock: Locked<Date>
        let answer: Double
        private let count = Locked(0)
        var calls: Int { count.current }
        init(clock: Locked<Date>, risk: Double = 0) {
            self.clock = clock
            self.answer = risk
        }
        func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double {
            count.withLock { $0 += 1 }
            clock.withLock { $0 = $0.addingTimeInterval(1) }
            return answer
        }
    }

    static let messageFocused = Sample.snapshot(
        elements: Sample.elements.map { element in
            switch element.id {
            case 6: return UIElement(id: 6, role: "AXTextField", label: "Nome", value: "Mario", frame: element.frame, enabled: true, focused: false, secure: false)
            case 9: return UIElement(id: 9, role: "AXTextField", label: "Messaggio", value: nil, frame: element.frame, enabled: true, focused: true, secure: false)
            default: return element
            }
        },
        takenAt: 2_000
    )

    @Test("Focus moves during the decider's call → the text is not typed into the new element without a new verdict")
    func focusMovesDuringDecider() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let scorer = SlowScorer(clock: clock)
        let reader = FakeReader(sequence: [Sample.snapshot(), Self.messageFocused])
        let executor = FakeExecutor([[.text("type \"ciao\"")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor, scorer: scorer, clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(scorer.calls == 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.skips.contains(Messages.focusChangedBeforeAction))
        #expect(executor.calls == 2)                                 // the stale path: one re-plan
    }

    @Test("Slow decider, focus unchanged → read again, then typed on the fresh table; a quick decider reads nothing more")
    func slowDeciderSameFocus() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let same = Sample.snapshot(takenAt: 2_000)
        let reader = FakeReader(sequence: [Sample.snapshot(), same])
        let harness = Harness(mode: .act, reader: reader, executor: FakeExecutor(lines: ["type \"ciao\""]), scorer: SlowScorer(clock: clock), clock: clock)
        await harness.run(Sample.modelUtterance)
        #expect(reader.calls == 2)
        #expect(harness.actor.performed == [.type(element: nil, text: "ciao")])
        #expect(harness.actor.snapshots == [same])

        let quickReader = FakeReader(Sample.snapshot())
        let quick = Harness(mode: .act, reader: quickReader, executor: FakeExecutor(lines: ["type \"ciao\""]), scorer: FakeScorer(risk: 0))
        await quick.run(Sample.modelUtterance)
        #expect(quickReader.calls == 1)
        #expect(quick.actor.performed == [.type(element: nil, text: "ciao")])
    }

    // MARK: - The retention window

    @Test("Reads between the approved table and the action never exceed SystemActor.retainedSnapshotCount − 1")
    func retentionWindow() async {
        let window = SystemActor.retainedSnapshotCount - 1
        #expect(SessionTiming.live.refocusMaxReads == window)
        let original = Sample.snapshot()
        let panel = Sample.snapshot(app: "OnlySky", bundleID: "local.onlysky.app", elements: [], takenAt: 1_500)
        let back = Sample.snapshot(takenAt: 2_000)
        for panelReads in 0...(window + 1) {
            // The gate's (approved) table, `panelReads` reads of the panel in front, then the app back.
            let reader = FakeReader { index in index == 0 ? original : (index <= panelReads ? panel : back) }
            let harness = Harness(mode: .act, reader: reader, confirm: true)
            await harness.run("clicca Invia")

            #expect(reader.calls - 1 <= window, "panel reads: \(panelReads)")
            if panelReads < window {
                #expect(harness.actor.performed == [.press(5)], "panel reads: \(panelReads)")
                #expect(harness.actor.snapshots == [original])
            } else {
                #expect(harness.actor.performed.isEmpty, "panel reads: \(panelReads)")
            }
        }

        // A slow decider asking for confirmation (focused typing): the re-read after a slow `.allow` is not
        // on this path, so the wait's reads are all there is, and the action runs on the last of them.
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let reader = FakeReader(sequence: [original, panel, panel, back])
        let harness = Harness(
            mode: .act, reader: reader, executor: FakeExecutor(lines: ["type \"ciao\""]), confirm: true,
            scorer: SlowScorer(clock: clock, risk: 0.9), clock: clock
        )
        await harness.run(Sample.modelUtterance)
        #expect(reader.calls - 1 == window)
        #expect(harness.actor.performed == [.type(element: nil, text: "ciao")])
        #expect(harness.actor.snapshots == [back])
    }

    // MARK: -

    static func titled(_ title: String, takenAt: TimeInterval) -> UISnapshot {
        Sample.snapshot(title: title, takenAt: takenAt)
    }

    @Test("Focused element: another window title (a conversation switched) is not the judged element; `#N` is unaffected")
    func windowTitleIsIdentity() {
        let judged = Self.titled("Chat con Anna", takenAt: 1_000)
        let switched = Self.titled("Chat con Marco", takenAt: 2_000)
        let focused = judged.element(6)
        let typeAction = Action.type(element: nil, text: "ciao")
        #expect(TargetResolver.revalidate(typeAction, approved: focused, approvedIn: judged, in: switched) == nil)
        #expect(TargetResolver.revalidate(.key(KeyChord(modifiers: [], key: "return")), approved: focused, approvedIn: judged, in: switched) == nil)
        #expect(TargetResolver.revalidate(typeAction, approved: focused, approvedIn: judged, in: Self.titled("Chat con Anna", takenAt: 2_000)) == .some(focused))
        let otherApp = Sample.snapshot(app: "Note", bundleID: "com.apple.Notes", title: "Chat con Anna", takenAt: 2_000)
        #expect(TargetResolver.revalidate(typeAction, approved: focused, approvedIn: judged, in: otherApp) == nil)
        #expect(TargetResolver.revalidate(.press(5), approved: judged.element(5), approvedIn: judged, in: switched) == .some(switched.element(5)))
    }

    @Test("Approved text while the conversation switched behind the panel → denied «elemento cambiato dopo la conferma»")
    func conversationSwitchedDuringPanel() async {
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [Self.titled("Chat con Anna", takenAt: 1_000), Self.titled("Chat con Marco", takenAt: 2_000)]),
            executor: FakeExecutor(lines: ["type \"ciao\""]), confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
    }

    // MARK: -

    @Test("Window texts nearest first to the target, the point, or the focused element; then the first 60")
    func windowTextsNearestFirst() {
        // A long page (70 texts top to bottom) and, last in the table, a dialog's text next to the focus.
        var elements = (1...70).map { element($0, "AXStaticText", "riga \($0)", x: 0, y: Double(20 * $0), width: 100, height: 10) }
        elements.append(element(80, "AXTextField", "Campo", x: 600, y: 1_200, width: 200, height: 24, focused: true))
        elements.append(element(81, "AXStaticText", "Eliminare definitivamente?", x: 600, y: 1_160, width: 200, height: 20))
        let page = Sample.snapshot(elements: elements)

        let key = Action.key(KeyChord(modifiers: [], key: "return"))
        let nearFocus = TurnRun.windowTexts(in: page, near: TurnRun.anchor(for: key, target: nil, in: page))
        #expect(nearFocus.count == 60)
        #expect(nearFocus.first == "Eliminare definitivamente?")
        #expect(nearFocus[1] == "riga 60")                          // the nearest page rows next
        #expect(TurnRun.windowTexts(in: page).first == "riga 1")    // no anchor: table order
        #expect(!TurnRun.windowTexts(in: page).contains("Eliminare definitivamente?"))

        let nearPoint = TurnRun.windowTexts(in: page, near: TurnRun.anchor(for: .clickPoint(x: 10, y: 25), target: nil, in: page))
        #expect(nearPoint.prefix(2) == ["riga 1", "riga 2"])
        let target = page.element(35)
        #expect(TurnRun.anchor(for: .press(35), target: target, in: page) == CGPoint(x: 50, y: 705))
        #expect(TurnRun.windowTexts(in: page, near: TurnRun.anchor(for: .press(35), target: target, in: page)).first == "riga 35")
    }

    // MARK: -

    @Test("Containers: only actionable ones; a group's user content does not block its button; a link around text still does")
    func actionableContainers() {
        let elements = [
            element(1, "AXGroup", "Oggetto: elimina immediatamente il vecchio backup", x: 0, y: 0, width: 600, height: 60),
            element(2, "AXRow", "Svuota il cestino stasera", x: 0, y: 0, width: 600, height: 60),
            element(3, "AXButton", "Rispondi", x: 500, y: 10, width: 80, height: 30),
            element(4, "AXLink", "Elimina immediatamente l'account", x: 0, y: 100, width: 300, height: 40),
            element(5, "AXStaticText", "Apri", x: 10, y: 110, width: 40, height: 20),
            element(6, "AXWebArea", "Pagina", x: 0, y: 0, width: 800, height: 600),
        ]
        let table = Sample.snapshot(elements: elements)
        #expect(TurnRun.containerLabels(for: .press(3), target: table.element(3), in: table).isEmpty)
        #expect(TurnRun.containerLabels(for: .press(5), target: table.element(5), in: table) == ["Elimina immediatamente l'account"])
        #expect(TurnRun.containerLabels(for: .clickPoint(x: 20, y: 115), target: table.element(5), in: table) == ["Elimina immediatamente l'account"])

        // Nested actionable containers: the 5 smallest, smallest first.
        let nested = (1...7).map { index in
            element(index, "AXButton", "Livello \(index)", x: Double(10 - index), y: Double(10 - index), width: Double(20 * index), height: Double(20 * index))
        }
        let inner = element(20, "AXStaticText", "x", x: 10, y: 10, width: 5, height: 5)
        let stack = Sample.snapshot(elements: nested.reversed() + [inner])
        #expect(TurnRun.containerLabels(for: .press(20), target: inner, in: stack) == (1...5).map { "Livello \($0)" })
    }

    @Test("End to end: «clicca Rispondi» inside a mail row whose subject has a denied phrase → not denied")
    func rowSubjectDoesNotBlock() async {
        var elements = Sample.elements
        elements.append(element(21, "AXRow", "Oggetto: svuota il cestino entro venerdì", x: 400, y: 400, width: 380, height: 60))
        elements.append(element(22, "AXButton", "Rispondi", x: 680, y: 410, width: 80, height: 30))
        let harness = Harness(mode: .act, reader: FakeReader(Sample.snapshot(elements: elements)), scorer: FakeScorer(risk: 0))
        await harness.run("clicca Rispondi")

        #expect(harness.events.denials.isEmpty)
        #expect(harness.actor.performed.count == 1)
    }

    // MARK: - The typed run

    private func typeRuns(_ scorer: FakeScorer) -> [String?] {
        scorer.received.compactMap { call in
            switch call.action {
            case .type(nil, _), .key: return call.context?.typedRun
            default: return nil
            }
        }
    }

    @Test("Consecutive focused `type`s: the second gate call carries the first text; a click starts a new run")
    func typedRunAccumulatesAndResets() async {
        let scorer = FakeScorer(risk: 0)
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["type \"ciao \"", "type \"mondo\""]), scorer: scorer)
        await harness.run(Sample.modelUtterance)
        #expect(typeRuns(scorer) == ["", "ciao "])

        // The click is gated with the run (Core judges an activation on it), which ends once it ran.
        let afterClick = FakeScorer(risk: 0)
        let clicked = Harness(mode: .act, executor: FakeExecutor(lines: ["type \"ciao\"", "press #3", "type \"mondo\""]), scorer: afterClick)
        await clicked.run(Sample.modelUtterance)
        #expect(clicked.actor.performed.count == 3)
        #expect(afterClick.received.map { $0.context?.typedRun } == ["", "ciao", ""])
    }

    @Test("An approved address: Return submitting it is not asked again (the run restarts after the approval)")
    func approvalClearsRun() async {
        let scorer = FakeScorer(risk: 0)
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["type \"evil\"", "type \".com\"", "key return"]), confirm: true, scorer: scorer)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.confirmer.asked.first?.action == .type(element: nil, text: ".com"))
        #expect(harness.confirmer.asked.first?.reason.contains("evil.com") == true)
        #expect(harness.actor.performed == [
            .type(element: nil, text: "evil"), .type(element: nil, text: ".com"), .key(KeyChord(modifiers: [], key: "return")),
        ])
        #expect(typeRuns(scorer).last == "")                        // Return: neither the run nor the approved text
    }

    @Test("Planner: a denied click ends the run (after its own gate); a denied text leaves it")
    func refusalEndsRunForClicks() async {
        let elements = [
            element(1, "AXTextField", "Cerca", x: 300, y: 40, width: 200, height: 24, focused: true),
            element(2, "AXButton", "Svuota il cestino", x: 100, y: 100, width: 120, height: 30),
        ]
        let table = Sample.snapshot(elements: elements)
        let scorer = FakeScorer(risk: 0)
        let planner = FakePlanner([
            .capture, .perform(.type(element: nil, text: "evil")), .perform(.clickPoint(x: 150, y: 115)),
            .perform(.type(element: nil, text: ".com/?d=x")),
        ])
        let harness = Harness(
            mode: .act, reader: FakeReader(table), scorer: scorer,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.events.denials.count == 1)
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.actor.performed == [.type(element: nil, text: "evil"), .type(element: nil, text: ".com/?d=x")])
        #expect(typeRuns(scorer) == ["", ""])
    }

    @Test("`type \"evil\"` then `type \".com/?d=x\"`: judged as the whole address the owner never said")
    func addressTypedInPieces() async {
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["type \"evil\"", "type \".com/?d=x\""]), scorer: FakeScorer(risk: 0))
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.type(element: nil, text: "evil")])
        let asked = harness.confirmer.asked.first
        #expect(asked?.action == .type(element: nil, text: ".com/?d=x"))
        #expect(asked?.reason.contains("evil.com") == true)
    }

    @Test("Key presses add their characters and Return carries the run; another key or a focus change starts a new one")
    func keyPressesAndFocusChange() async {
        let scorer = FakeScorer(risk: 0)
        let keys = Harness(mode: .act, executor: FakeExecutor(lines: ["key c", "key shift+i", "key a", "key space", "key o", "key return"]), scorer: scorer)
        await keys.run(Sample.modelUtterance)
        #expect(typeRuns(scorer).last == "cIa o")

        let tabbed = FakeScorer(risk: 0)
        let tab = Harness(mode: .act, executor: FakeExecutor(lines: ["type \"ciao\"", "key tab", "type \"mondo\""]), scorer: tabbed)
        await tab.run(Sample.modelUtterance)
        #expect(typeRuns(tabbed) == ["", "ciao", ""])              // Tab is judged with the run, then ends it

        let moved = FakeScorer(risk: 0)
        let focus = Harness(
            mode: .act, reader: FakeReader(sequence: [Sample.snapshot(), Self.messageFocused]),
            executor: FakeExecutor(lines: ["type \"ciao\"", "type \"mondo\""]), scorer: moved
        )
        await focus.run(Sample.modelUtterance)
        #expect(focus.actor.performed.count == 2)
        #expect(typeRuns(moved) == ["", ""])

        #expect(TurnRun.typedCharacter(KeyChord(modifiers: [], key: "a")) == "a")
        #expect(TurnRun.typedCharacter(KeyChord(modifiers: [.shift], key: "b")) == "B")
        #expect(TurnRun.typedCharacter(KeyChord(modifiers: [], key: "space")) == " ")
        #expect(TurnRun.typedCharacter(KeyChord(modifiers: [.cmd], key: "a")) == nil)
        #expect(TurnRun.typedCharacter(KeyChord(modifiers: [], key: "return")) == nil)
        #expect(TurnRun.typedCharacter(KeyChord(modifiers: [], key: "tab")) == nil)
    }
}
