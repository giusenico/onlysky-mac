// Between the table an action was chosen or approved on and the action, a list may change: the same button of another row is then in the same
// place (`ListRows`). What acts by `#N` follows its row or is stale; what acts at a point is stale; the gate judges what is pressed.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// The row an element of `mails(rows)` is in.
private func row(_ element: UIElement?, _ rows: [String]) -> String? { element.map { rows[($0.id - 1) / 4] } }

/// The rows whose buttons were pressed, by the table each press was given.
private func pressed(_ actor: FakeActor) -> [String] {
    zip(actor.performed, actor.snapshots).compactMap { action, table in
        guard let id = TargetResolver.elementID(of: action), let element = table?.element(id) else { return nil }
        return table?.elements.first { $0.role == "AXStaticText" && $0.frame.minY == element.frame.minY }?.label
    }
}

@Suite("The same control: the row decides, not the place")
struct SameRowTests {
    typealias Change = ListRowsTests.Change

    /// A name that is the only one like it in both tables is taken for the same, as before.
    static let changes = ListRowsTests.changes.filter { $0.before.count > 1 || $0.after.count > 1 }

    @Test("`#N` on a newer table: its own row wherever it is now, or stale", arguments: changes, Around.allCases)
    func resolve(_ change: Change, _ around: Around) {
        let id = change.row * 4 + 3
        func table(_ rows: [String], fields: Bool) -> UISnapshot {
            mailTable(around.elements + mails(rows).map { fields && $0.label == "Archivia" ? element($0.id, "AXTextField", "Rispondi", x: 400, y: $0.frame.minY, width: 24, height: 24) : $0 })
        }
        for action in [Action.press(id), .clickElement(id), .press(id + 1), .type(element: id, text: "ciao")] {
            var fields = false
            if case .type = action { fields = true }
            let (model, fresh) = (table(change.before, fields: fields), table(change.after, fields: fields))
            switch TargetResolver.resolve(action, in: fresh, modelSnapshot: model) {
            case .target(let found):
                #expect(row(found, change.after) == change.before[change.row] && found?.label == TargetResolver.elementID(of: action).flatMap(model.element)?.label)
            case .stale: #expect(around != .nothing || !change.isFound)
            case .missing: Issue.record("missing")
            }
        }
    }

    @Test("After the owner's click on the panel: the row that was approved, or none", arguments: changes, Around.allCases)
    func revalidate(_ change: Change, _ around: Around) {
        let id = change.row * 4 + 4
        let (shown, fresh) = (mailTable(around.elements + mails(change.before)), mailTable(around.elements + mails(change.after)))
        let found = TargetResolver.revalidate(.press(id), approved: shown.element(id), approvedIn: shown, in: fresh)
        if let found { #expect(row(found, change.after) == change.before[change.row]) } else { #expect(around != .nothing || !change.isFound) }
    }

    @Test("Typing into the field with the focus: the one of another row, in the same place, is not it")
    func focused() {
        func table(_ rows: [String], focus: Int) -> UISnapshot {
            mailTable(mails(rows).map { $0.label == "Archivia" ? element($0.id, "AXTextField", "Rispondi", x: 400, y: $0.frame.minY, width: 24, height: 24, focused: $0.id == focus) : $0 })
        }
        let judged = table(["Marta", "Luca"], focus: 3)
        for action in [Action.type(element: nil, text: "ciao"), .key(KeyChord(modifiers: [], key: "return"))] {
            #expect(TargetResolver.revalidate(action, approved: judged.element(3), approvedIn: judged, in: table(["Banca", "Marta", "Luca"], focus: 3)) == nil)
            #expect(TargetResolver.revalidate(action, approved: judged.element(3), approvedIn: judged, in: table(["Marta", "Luca", "Anna"], focus: 3)) != nil)
        }
    }

    @Test("Two buttons of one reply: the first takes its row away, and the second still presses the row the model meant")
    func oneReply() async {
        let reader = FakeReader(sequence: [mailTable(mails(["Marta", "Luca", "Anna"])), mailTable(mails(["Luca", "Anna"]))])
        let harness = Harness(mode: .act, reader: reader, executor: FakeExecutor([[.text("press #3"), .text("press #7")], [.text("done")]]))
        await harness.run(Sample.modelUtterance)
        #expect(pressed(harness.actor) == ["Marta", "Luca"])
    }

    @Test("Found in a new place: the panel shows it there, the gate judges it there, and it is what is pressed")
    func judgedWhereItIs() async throws {
        let actor = FakeActor()
        let reader = FakeReader { _ in mailTable(mails(actor.performed.isEmpty ? Self.three : ["Banca"] + Self.three, delete: "Elimina account")) }
        let executor = FakeExecutor([[.text("scroll down 1"), .text("press #4")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, actor: actor, executor: executor, confirm: true, gate: SafetyGate(policy: SafetyPolicy(profile: .strict)))
        await harness.run(Sample.modelUtterance)
        let asked = try #require(harness.confirmer.asked.first)
        #expect(asked.targetFrame?.minY == 40 && asked.action == .press(8))
        #expect(pressed(actor) == ["Marta"])
    }

    private static let three = ["Marta", "Luca", "Anna"]

    @Test("A mail comes in behind the panel: the approved row is pressed where it is, or nothing is", arguments: [["Banca"] + three, ["Marta#2"] + three, ["Banca", "Luca", "Anna"]])
    func behindThePanel(_ after: [String]) async {
        let isAsked = Locked(false)
        let reader = FakeReader { _ in mailTable(mails(isAsked.current ? after : Self.three, delete: "Elimina account")) }
        let harness = Harness(mode: .act, reader: reader, executor: FakeExecutor(lines: ["press #4"]), confirm: true, gate: SafetyGate(policy: SafetyPolicy(profile: .strict)), holdConfirmation: true)
        async let run: Void = harness.run(Sample.modelUtterance)
        await harness.confirmer.entered.wait()
        isAsked.withLock { $0 = true }
        harness.confirmer.release?.signal()
        await run
        #expect(harness.confirmer.asked.map(\.action) == [.press(4)])
        if after == ["Banca"] + Self.three {
            #expect(harness.actor.performed == [.press(8)] && pressed(harness.actor) == ["Marta"])
        } else {
            #expect(harness.actor.performed.isEmpty && harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
        }
    }

    @Test("«clicca Elimina» on the only mail, and another comes in on top before the click: not the one in its place")
    func instantRoute() async {
        let executor = FakeExecutor(lines: [])
        let harness = Harness(mode: .act, reader: FakeReader(sequence: [mailTable(mails(["Marta"])), mailTable(mails(["Banca", "Marta"]))]), executor: executor, confirm: true)
        await harness.run("clicca Elimina")
        #expect(executor.calls == 0 && pressed(harness.actor) == ["Marta"])
    }

    // MARK: - At a point

    private static let point = CGPoint(x: 440, y: 12), click = Action.clickPoint(x: 440, y: 12)

    /// The planner, on a list that becomes `after` once `changes` is called.
    private func planner(_ steps: (@escaping @Sendable () async -> Void) -> [FakePlanner.Step], _ after: [String], live: [UIElement?] = [], delete: String = "Elimina account") -> (Harness, FakeActor) {
        let isAfter = Locked(false)
        let reader = FakeReader { _ in mailTable(mails(isAfter.current ? after : ["Marta", "Luca"], delete: delete)) }
        let actor = WebSample.actor(live: live)
        let steps = steps { isAfter.withLock { $0 = true } }
        return (visionHarness(planner: FakePlanner(steps), reader: reader, actor: actor, confirm: true), actor)
    }

    @Test("A click at a point, and a mail comes in behind the panel: another row's button is there, and nothing is clicked", arguments: [["Marta", "Luca", "Anna"], ["Banca", "Marta", "Luca"], ["Marta#2", "Marta", "Luca"]])
    func approvedPoint(_ after: [String]) async {
        let actor = WebSample.actor(live: [])
        let table = mailTable(mails(["Marta", "Luca"], delete: "Elimina account")), fresh = mailTable(mails(after, delete: "Elimina account"))
        let asked = Locked(false)
        let harness = visionHarness(planner: FakePlanner([.perform(Self.click)]), reader: FakeReader { _ in asked.current ? fresh : table }, actor: actor, confirm: true, hold: true)
        async let run: Void = harness.run(Sample.modelUtterance)
        await harness.confirmer.entered.wait()
        asked.withLock { $0 = true }
        harness.confirmer.release?.signal()
        await run
        #expect(actor.performed == (after[0] == "Marta" ? [Self.click] : []))
    }

    @Test("What the owner approved on the planner's panel does not cover the button of another row in its place")
    func plannerApproval() async {
        for (after, asks) in [(["Marta", "Luca", "Anna"], 1), (["Banca", "Marta", "Luca"], 2)] {
            let (harness, _) = planner({ [.confirmAt("Elimino la mail di Marta", Self.point), .call($0), .perform(Self.click)] }, after)
            await harness.run(Sample.modelUtterance)
            #expect(harness.confirmer.asked.count == asks)
        }
    }

    @Test("The planner clicks where it saw a row's button: another row's is there now, and it looks again", arguments: [["Marta", "Luca", "Anna"], ["Banca", "Marta", "Luca"]])
    func afterScreenshot(_ after: [String]) async {
        let (harness, actor) = planner({ [.capture, .call($0), .perform(Self.click)] }, after, delete: "Sposta")
        await harness.run(Sample.modelUtterance)
        #expect(actor.performed == (after[0] == "Marta" ? [Self.click] : []))
        #expect(harness.events.skips.contains(Messages.screenChangedSinceScreenshot) == (after[0] != "Marta"))
    }

    @Test("An icon the table does not know, in a row that is another's now: not what was approved")
    func liveIcon() async {
        let icon = element(0, "AXButton", "", x: 480, y: 0, width: 24, height: 24), click = Action.clickPoint(x: 490, y: 12)
        for (after, clicks) in [(["Marta", "Luca", "Anna"], [click]), (["Banca", "Marta", "Luca"], [])] {
            let asked = Locked(false)
            let reader = FakeReader { _ in mailTable(mails(asked.current ? after : ["Marta", "Luca"])) }
            let actor = WebSample.actor(live: [icon])
            let harness = visionHarness(planner: FakePlanner([.perform(click)]), reader: reader, actor: actor, confirm: true, hold: true)
            async let run: Void = harness.run(Sample.modelUtterance)
            await harness.confirmer.entered.wait()
            asked.withLock { $0 = true }
            harness.confirmer.release?.signal()
            await run
            #expect(actor.performed == clicks)
        }
    }

    @Test("A slow decider, and a mail comes in meanwhile: `#N` is of the table that was judged, and a button the table leaves out is looked at again")
    func slowDecider() async {
        // A word that the decider is asked about in the default profile.
        func table(_ rows: [String], isWhole: Bool) -> UISnapshot {
            mailTable(mails(rows, delete: "Ripristina").filter { isWhole || $0.label != "Ripristina" || $0.frame.minY > 0 })
        }
        let unlisted = element(0, "AXButton", "Ripristina", x: 428, y: 0, width: 24, height: 24)
        func run(_ after: [String], _ planner: FakePlanner?) async -> FakeActor {
            let clock = Locked(Date(timeIntervalSince1970: 1_000_000)), scorer = PointApprovalTests.SlowScorer(clock: clock), actor = WebSample.actor(live: [unlisted])
            let harness = Harness(
                mode: .act, reader: FakeReader { _ in table(scorer.calls == 0 ? Self.three : after, isWhole: planner == nil) }, actor: actor,
                executor: FakeExecutor(lines: [planner == nil ? "press #4" : "escalate"]), gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed), scorer: scorer),
                escalation: planner.map { testEscalation($0, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())) }, clock: clock,
                capturer: FakeCapturer(frame: PlannerSample.frame)
            )
            await harness.run(Sample.modelUtterance)
            #expect(scorer.calls == 1)
            return actor
        }
        let numbered = await run(["Banca"] + Self.three, nil)
        #expect(pressed(numbered) == ["Marta"] && numbered.snapshots == [table(Self.three, isWhole: true)])
        for (after, clicks) in [(Self.three, 1), (["Banca"] + Self.three, 0)] {
            #expect(await run(after, FakePlanner([.perform(.clickPoint(x: 440, y: 12))])).performed.count == clicks)
        }
    }

    // MARK: - The only button of its name

    /// A panel: what it is about is written above its buttons.
    static func panel(_ texts: [String], ok: String = "Ammetti", among others: Int = 0) -> UISnapshot {
        let texts = texts.enumerated().map { index, text in
            // In the middle of the panel, as macOS has them.
            element(index + 1, "AXStaticText", text, x: 200 - Double(text.count * 4), y: Double(100 + index * 26), width: Double(text.count * 8), height: 20)
        }
        let below = Double(110 + texts.count * 26)
        return mailTable(texts + [element(11, "AXButton", ok, x: 110, y: below, width: 80, height: 24), element(12, "AXButton", "Rifiuta", x: 210, y: below, width: 80, height: 24)]
            + (0..<others).map { element(20 + $0, "AXButton", "Voce \($0)", x: 600, y: Double($0 * 30), width: 80, height: 24) })
    }

    @Test("What is written above it says that it is about something else now: not pressed, not what was approved, and the numbers are drawn again", arguments: [
        (["Marta vuole entrare"], ["Sconosciuto vuole entrare"]), (["Invito di Anna"], ["Invito di Marco"]), (["Eliminare «Tesi»?"], ["Eliminare «Foto»?"]),
        (["Eliminare «Tesi»?", "Non si può annullare."], ["Eliminare «Foto»?", "Non si può annullare."]), (["Eliminare «Tesi»?"], ["Svuotare il cestino?"]),
        (["Eliminare 3 elementi?"], ["Eliminare 300 elementi?"]), (["Totale 100 €"], ["Totale 900 €"]), (["Volo per Roma, 9:40"], ["Volo per Roma, 11:15"]),
    ])
    func aboutAnother(_ before: [String], _ after: [String]) throws {
        for beside in ["", "Decidi tu"] { try aboutAnother(before, after, beside: beside) }
    }

    private func aboutAnother(_ before: [String], _ after: [String], beside: String) throws {
        func table(_ texts: [String]) -> UISnapshot {
            mailTable(Self.panel(texts).elements + (beside.isEmpty ? [] : [element(13, "AXStaticText", beside, x: 300, y: Double(110 + texts.count * 26), width: 90, height: 20)]))
        }
        let (drawn, fresh) = (table(before), table(after)), items = NumberedControls.choose(from: drawn), item = try #require(items.first)
        #expect(NumberedControls.find(item, drawnFrom: drawn, in: fresh) == nil)
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh))
        #expect(TargetResolver.resolve(.press(11), in: fresh, modelSnapshot: drawn) == .stale(11))
        #expect(TargetResolver.revalidate(.press(11), approved: drawn.element(11), approvedIn: drawn, in: fresh) == nil)
        #expect(!TargetResolver.samePointTarget(approved: drawn.element(11), current: fresh.element(11), of: drawn, in: fresh))
        // One the table leaves out.
        func without(_ table: UISnapshot) -> UISnapshot { mailTable(table.elements.filter { $0.id != 11 }) }
        #expect(!TargetResolver.samePointTarget(approved: drawn.element(11), current: fresh.element(11), of: without(drawn), in: without(fresh)))
    }

    @Test("A line that changes by itself above it is nothing: pressed", arguments: [
        ("Non salvato", "Salvato"), ("Salvataggio in corso…", "Bozza salvata"), ("Salvato alle 10:31", "Salvato alle 10:32"), ("Salvato 1 min fa", "Salvato 2 min fa"), ("3 elementi", "4 elementi"),
        ("Carrello (3)", "Carrello (4)"), ("Caricamento 34 %", "Caricamento 80 %"), ("Notte fonda", "Il mare d'inverno"), ("Connesso", "Connesso a Casa"), ("Diapositiva 3 di 10", "Diapositiva 4 di 10"),
    ])
    func statusLine(_ before: String, _ after: String) throws {
        let (drawn, fresh) = (Self.panel([before], ok: "Avanti"), Self.panel([after], ok: "Avanti")), items = NumberedControls.choose(from: drawn), item = try #require(items.first)
        #expect(NumberedControls.find(item, drawnFrom: drawn, in: fresh)?.id == 11)
        #expect(!NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh))
        #expect(TargetResolver.resolve(.press(11), in: fresh, modelSnapshot: drawn) == .target(fresh.element(11)))
        #expect(TargetResolver.samePointTarget(approved: drawn.element(11), current: fresh.element(11), of: drawn, in: fresh))
    }

    @Test("A list above the only button of its name moves: the button is about none of its rows", arguments: [
        ["Ordine di Anna", "Ordine di Marta", "Ordine di Luca"], ["Ordine di Marta", "Ordine di Luca", "Ordine di Anna"], ["Ordine di Marta", "Ordine di Anna"], ["Ordine di Luca", "Ordine di Marta"],
    ])
    func underAList(_ after: [String]) {
        func table(_ rows: [String]) -> UISnapshot {
            mailTable(rows.enumerated().map { element($0 + 1, "AXStaticText", $1, x: 0, y: Double($0 * 26), width: 150, height: 20) } + [element(11, "AXButton", "Nuovo", x: 0, y: 90, width: 80, height: 24)])
        }
        let (before, now) = (table(["Ordine di Marta", "Ordine di Luca", "Ordine di Zeno"]), table(after))
        #expect(TargetResolver.resolve(.press(11), in: now, modelSnapshot: before) == .target(now.element(11)))
    }

    @Test("«Avanti» twice in one reply: that the picture is another now is its own doing")
    func onAndOn() async {
        let actor = FakeActor()
        let reader = FakeReader { _ in Self.panel(["Foto di \(["Marta", "Luca", "Anna"][min(actor.performed.count, 2)])"], ok: "Avanti", among: 6) }
        let harness = Harness(mode: .act, reader: reader, actor: actor, executor: FakeExecutor([[.text("press #11"), .text("press #11")], [.text("done")]]))
        await harness.run(Sample.modelUtterance)
        #expect(actor.performed == [.press(11), .press(11)])
    }

    @Test("The picture is another after «Avanti»: «Elimina» of the same reply was for the one before")
    func onThenDelete() async {
        let actor = FakeActor()
        let reader = FakeReader { _ in Self.panel(["Foto di \(actor.performed.isEmpty ? "Marta" : "Luca")"], ok: "Avanti", among: 6) }
        let harness = Harness(mode: .act, reader: reader, actor: actor, executor: FakeExecutor([[.text("press #11"), .text("press #12")], [.text("done")]]))
        await harness.run(Sample.modelUtterance)
        #expect(actor.performed == [.press(11)] && harness.events.skips.contains(Messages.changedElement(12)))
    }

    @Test("Approved for one, and the panel asks about another now: nothing is pressed")
    func approvedForAnother() async {
        let isAsked = Locked(false)
        let reader = FakeReader { _ in Self.panel([isAsked.current ? "Eliminare «Foto»?" : "Eliminare «Tesi»?"], ok: "Elimina", among: 6) }
        let harness = Harness(mode: .act, reader: reader, executor: FakeExecutor(lines: ["press #11"]), confirm: true, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)), holdConfirmation: true)
        async let run: Void = harness.run(Sample.modelUtterance)
        await harness.confirmer.entered.wait()
        isAsked.withLock { $0 = true }
        harness.confirmer.release?.signal()
        await run
        #expect(harness.confirmer.asked.count == 1 && harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
    }

    @Test("«Uno» was for somebody else than who asks to come in now")
    func letIn() async throws {
        let rig = try NumbersRig(NumbersScreen(Self.panel(["Marta vuole entrare"]).elements))
        await rig.show("mostra i numeri", 2)
        rig.screen.show(Self.panel(["Sconosciuto vuole entrare"]).elements)
        await rig.harness.session.handle(utterance: "uno")
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(await eventually { rig.events.numbersUp == [2, 0, 2] })
    }

    // MARK: - No more timid than before

    private func found(_ index: Int, _ before: [String], _ after: [String]) -> String? {
        guard case .target(let element) = TargetResolver.resolve(.press(index * 4 + 4), in: mailTable(mails(after)), modelSnapshot: mailTable(mails(before))) else { return nil }
        return row(element, after)
    }

    @Test("More of the list is loaded, or a row far from it goes: what is still in its place is pressed there")
    func atTheEnd() {
        #expect(found(0, ["Marta/Oggi", "Luca/Oggi"], ["Marta/Oggi", "Luca/Oggi", "Anna/Oggi"]) == "Marta/Oggi")
        #expect(found(1, ["Marta/Cena", "Luca/Cena", "Marta/Fattura"], ["Marta/Cena", "Luca/Cena", "Marta/Fattura", "Luca/Fattura"]) == "Luca/Cena")
        #expect(found(0, ["Lezione 1", "Lezione 2", "Lezione 3"], ["Lezione 1", "Lezione 3"]) == "Lezione 1")
        #expect(found(2, ["Lezione 1", "Lezione 2", "Lezione 3"], ["Lezione 1", "Lezione 3"]) == "Lezione 3")
    }

    @Test("«Segui» on one becomes «Segui già»: the others, that all say the same beside it, are still where they were")
    func anotherButton() {
        let people = ["Marta/Per te", "Luca/Per te", "Marta/Per te"], before = mailTable(mails(people, delete: "Segui"))
        let after = mailTable(before.elements.map { $0.id == 4 ? element(4, "AXButton", "Segui già", x: 428, y: 0, width: 24, height: 24) : $0 })
        for id in [8, 12] { #expect(TargetResolver.resolve(.press(id), in: after, modelSnapshot: before) == .target(after.element(id))) }
    }

    @Test("What only counts or ticks is the same row; with nothing written in the row the place is enough, and a layout that settles is nothing")
    func same() {
        for (before, after) in [(["a.zip/34 %", "b.zip/80 %"], ["a.zip/35 %", "b.zip/81 %"]), (["Marta/1 min fa", "Marta/7 min fa"], ["Marta/3 min fa", "Marta/9 min fa"])] {
            #expect(TargetResolver.resolve(.press(7), in: mailTable(mails(after)), modelSnapshot: mailTable(mails(before))) == .target(mailTable(mails(after)).element(7)))
        }
        // Each reads now as the next did: a minute has gone by, or the first row has.
        #expect(TargetResolver.resolve(.press(7), in: mailTable(mails(["Marta/2 min fa", "Marta/3 min fa"])), modelSnapshot: mailTable(mails(["Marta/1 min fa", "Marta/2 min fa"]))) == .stale(7))
        func icons(_ xs: [Double], _ title: String) -> UISnapshot {
            mailTable(xs.enumerated().map { element($0 + 1, "AXButton", "", x: $1, y: 0, width: 24, height: 24) } + [element(9, "AXStaticText", title, x: 0, y: 300, width: 100, height: 20)])
        }
        let toolbar = icons([0, 40, 80], "Uno")
        #expect(TargetResolver.resolve(.press(2), in: icons([0, 44, 80], "Due"), modelSnapshot: toolbar) == .target(icons([0, 44, 80], "Due").element(2)))
        #expect(TargetResolver.resolve(.press(2), in: icons([0, 40, 80, 120], "Uno"), modelSnapshot: toolbar) == .target(toolbar.element(2)))
        #expect(TargetResolver.resolve(.press(2), in: icons([0, 60, 80], "Uno"), modelSnapshot: toolbar) == .stale(2))
    }
}
