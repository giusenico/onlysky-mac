// The gestures that last and the drags that end in another app, Kit side: what the gate is shown, what is asked and what is not, what the
// platform must still find, and how they are told.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let finder = WebSample.snapshot(title: "Scaricati", bundleID: "com.apple.finder", app: "Finder")
private let placeholder = element(0, "AXButton", "Segnaposto", x: 430, y: 270, width: 60, height: 20)
private let pages = DropSpot(appName: "Pages", bundleID: "com.apple.iWork.Pages", pid: 300, element: placeholder, containerLabels: ["Relazione"], windowTitle: "Relazione")
private let chrome = page("Nuovo post")
private let trash = DropSpot(
    appName: "Dock", bundleID: "com.apple.dock", pid: 301, element: element(0, "AXDockItem", "Cestino", x: 430, y: 270, width: 60, height: 20))

private func page(_ title: String, element: UIElement? = nil) -> DropSpot {
    DropSpot(appName: "Google Chrome", bundleID: "com.google.Chrome", pid: 302, element: element, containerLabels: [title], windowTitle: title)
}

private func stroke(_ points: [(Int, Int)], holdMs: Int = 0, modifiers: Set<Modifier> = []) -> Action {
    .stroke(points: points.map { StrokePoint(x: $0.0, y: $0.1) }, holdMs: holdMs, smooth: false, modifiers: modifiers)
}

private let line = stroke([(400, 250), (420, 260), (450, 280)])
private let press = stroke([(400, 250)], holdMs: 800)
private let arrow = Action.holdKey(KeyChord(modifiers: [.shift], key: "right"), ms: 800)

private func rig(
    _ steps: [FakePlanner.Step], live: [UIElement?] = [GestureSample.photo], places: [DropPlace] = [.inFront], profile: SafetyProfile = .relaxed,
    confirm: Bool = false, snapshot: UISnapshot = finder
) -> (harness: Harness, actor: FakeActor) {
    let actor = WebSample.actor(live: live)
    actor.dropPlaces.withLock { $0 = places }
    let harness = visionHarness(planner: FakePlanner(steps), reader: FakeReader(snapshot), actor: actor, profile: profile, confirm: confirm)
    return (harness, actor)
}

private extension Harness {
    func turn() async { await run(Sample.modelUtterance) }
    var firstConfirmation: JournalConfirmation? { journal.details.first??.confirmations.first ?? nil }
}

// MARK: - Another app

@Suite("Drags between two apps")
struct CrossAppDragTurnTests {
    @Test("A file dropped in a document of this Mac: nobody asked; the platform must still find that place there", arguments: [GestureSample.drag, line])
    func localApp(action: Action) async {
        let (harness, actor) = rig([.perform(action)], places: [.otherApp(pages)])
        await harness.turn()
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed == [action])
        #expect(actor.crossDrops.current.map(\.spot) == [pages])
        #expect(actor.crossDrops.current.map(\.anywhereInWindow) == [false])
        #expect(actor.pointExpectations.current == [GestureSample.photo])
        #expect(actor.dropPlaceCalls.current == [GestureSample.drop])
        #expect(actor.liveCalls.current == [GestureSample.start])
    }

    @Test("Nothing identifiable there (a drawing, an empty folder): it goes all the same")
    func unidentified() async {
        let empty = DropSpot(appName: "Pages", bundleID: "com.apple.iWork.Pages", pid: 300, element: nil, windowTitle: "Relazione")
        let (harness, actor) = rig([.perform(GestureSample.drag)], places: [.otherApp(empty)])
        await harness.turn()
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.crossDrops.current.map(\.spot) == [empty])
    }

    @Test("A page of the browser: asked as a file handed over, with the app's name and the file's; not approved, nothing moves")
    func browser() async throws {
        let (harness, actor) = rig([.perform(GestureSample.drag)], places: [.otherApp(chrome)])
        await harness.turn()
        let asked = try #require(harness.confirmer.asked.first)
        #expect(asked.targetLabel == "foto.jpg")
        #expect(asked.reason == Messages.dropUpload(on: "Google Chrome"))
        #expect(harness.firstConfirmation?.code == "drop_upload")
        #expect(actor.performed.isEmpty)
    }

    @Test("Approved: read again, then dropped wherever the page shows its place, in that window")
    func browserApproved() async {
        let (harness, actor) = rig([.perform(GestureSample.drag)], places: [.otherApp(chrome)], confirm: true)
        await harness.turn()
        #expect(harness.confirmer.asked.count == 1)
        #expect(actor.dropPlaceCalls.current == [GestureSample.drop, GestureSample.drop])
        #expect(actor.crossDrops.current.map(\.spot) == [chrome])
        #expect(actor.crossDrops.current.map(\.anywhereInWindow) == [true])
    }

    @Test("Approved, and then another page, another app or nothing of it there: refused before anything moves", arguments: [
        .otherApp(page("Altra pagina")), .otherApp(pages), .inFront, .refused,
        .otherApp(page("Nuovo post", element: element(0, "AXButton", "Pubblica", x: 430, y: 270, width: 60, height: 20))),
    ] as [DropPlace])
    func changedAfterApproval(now: DropPlace) async {
        let (harness, actor) = rig([.perform(GestureSample.drag)], places: [.otherApp(chrome), now], confirm: true)
        await harness.turn()
        #expect(actor.performed.isEmpty)
        #expect(harness.firstConfirmation?.result == .changedAfterApproval)
    }

    @Test("The Trash of the Dock asks, as in a window")
    func dockTrash() async {
        let (harness, actor) = rig([.perform(GestureSample.drag)], places: [.otherApp(trash)])
        await harness.turn()
        #expect(harness.firstConfirmation?.code == "drop_on_trash")
        #expect(actor.performed.isEmpty)
    }

    @Test("An excluded app, the lock screen, OnlySky's own window: said and refused, with no panel", arguments: [GestureSample.drag, line])
    func refused(action: Action) async {
        let (harness, actor) = rig([.perform(action)], places: [.refused], confirm: true)
        await harness.turn()
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.dropRefused])
    }

    @Test("Where an unknown point always asks, the app it ends in counts too")
    func unknownPointInATerminal() async {
        let terminal = DropSpot(appName: "Terminale Pro", bundleID: "com.example.ops", pid: 303, element: nil, windowTitle: "server")
        let (harness, actor) = rig([.perform(GestureSample.drag)], places: [.otherApp(terminal)])
        await harness.turn()
        #expect(harness.confirmer.asked.count == 1)
        #expect(actor.performed.isEmpty)
    }

    @Test("What was done is remembered with the app it ended in")
    func remembered() {
        #expect(ActionSummary.entry(for: GestureSample.drag, target: GestureSample.photo, dropTarget: placeholder, dropApp: "Pages")?.line
            == "trascinato «foto.jpg» su «Segnaposto» in Pages")
        #expect(ActionSummary.entry(for: GestureSample.drag, target: GestureSample.photo, dropApp: "Pages")?.line == "trascinato «foto.jpg» in Pages")
        #expect(ActionSummary.entry(for: GestureSample.drag, target: nil, dropApp: "Pages")?.line == "trascinamento in Pages")
    }
}

@Suite("Drags between two apps — the planner asked first")
struct CrossAppApprovalTests {
    private static let summary = "Sto per trascinare foto.jpg nella pagina di Google Chrome: lascerà il Mac."

    @Test("One panel is enough, and it names the app where the drop would land", arguments: [
        chrome, page("Nuovo post", element: element(0, "AXGroup", "Trascina qui le foto", x: 380, y: 240, width: 200, height: 100)),
    ])
    func once(place: DropSpot) async throws {
        let (harness, actor) = rig(
            [.confirmAt(Self.summary, GestureSample.drop), .perform(GestureSample.drag)], places: [.otherApp(place)], confirm: true)
        await harness.turn()
        #expect(harness.confirmer.asked.count == 1)
        let asked = try #require(harness.confirmer.asked.first)
        #expect(asked.appName == "Google Chrome")
        #expect(asked.gateReason == Messages.dropUpload(on: Messages.dropName(element: place.element, app: "Google Chrome")))
        // The yes covers it: the panel does not say that it will be asked again.
        #expect(asked.sentRead == .whole && asked.sentText == nil)
        #expect(actor.performed == [GestureSample.drag])
        #expect(actor.crossDrops.current.map(\.anywhereInWindow) == [true])
    }

    @Test("Another item, another place or another page than those approved: asked again", arguments: [
        ("Sto per trascinare un file nella pagina di Google Chrome.", GestureSample.drop, chrome),
        (summary, CGPoint(x: 450, y: 400), chrome),
        (summary, GestureSample.drop, page("Altra pagina")),
    ])
    func notCovered(summary: String, point: CGPoint, then: DropSpot) async {
        let (harness, _) = rig(
            [.confirmAt(summary, point), .perform(GestureSample.drag)], places: [.otherApp(chrome), .otherApp(then)], confirm: true)
        await harness.turn()
        #expect(harness.confirmer.asked.count == 2)
    }

    @Test("It covers the drop, not the Trash nor what else the gate asks about")
    func onlyTheDrop() async {
        let (harness, actor) = rig(
            [.confirmAt("Sto per trascinare foto.jpg su Pages.", GestureSample.drop), .perform(GestureSample.drag)],
            places: [.otherApp(pages), .otherApp(trash)], confirm: true)
        await harness.turn()
        #expect(harness.confirmer.asked.count == 2)
        #expect(actor.performed == [GestureSample.drag])
    }
}

// MARK: - Strokes, press and hold

@Suite("Strokes and press and hold")
struct StrokeTurnTests {
    @Test("Several strokes on a drawing, where nothing is identifiable: nobody asked, one after the other without waiting for the screen")
    func drawing() async {
        let strokes = [line, stroke([(300, 300), (310, 310)]), stroke([(320, 300), (330, 310), (320, 300)])]
        let (harness, actor) = rig([.batch(strokes)], live: [])
        await harness.turn()
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed == strokes)
        #expect(actor.dropExpectations.current == [nil, nil, nil])
        #expect(SettlePace(after: line, next: .action(strokes[1])) == .none)
        #expect(SettlePace(after: line, next: .action(press)) == .whole)
        #expect(SettlePace(after: line, next: .nothing) == .whole)
    }

    @Test("Strict asks, for neither end is known")
    func strict() async {
        let (harness, actor) = rig([.perform(line)], live: [], profile: .strict)
        await harness.turn()
        #expect(harness.firstConfirmation?.code == "drag_unidentified_end")
        #expect(actor.performed.isEmpty)
    }

    @Test("Both ends in the app in front are what the gate judges and the platform must find again")
    func bothEnds() async {
        let (harness, actor) = rig([.perform(line)], live: [GestureSample.photo, GestureSample.trash])
        await harness.turn()
        #expect(harness.firstConfirmation?.code == "drop_on_trash")
        let going = rig([.perform(line)], live: [GestureSample.photo, GestureSample.folder])
        await going.harness.turn()
        #expect(going.actor.pointExpectations.current == [GestureSample.photo])
        #expect(going.actor.dropExpectations.current == [GestureSample.folder])
        #expect(actor.performed.isEmpty)
    }

    @Test("Press and hold is a click that lasts: it goes on what a click would go on, asks where one asks, expects what was judged")
    func pressAndHold() async {
        let going = rig([.perform(press)], live: [WebSample.search])
        await going.harness.turn()
        #expect(going.harness.confirmer.asked.isEmpty)
        #expect(going.actor.performed == [press])
        #expect(going.actor.pointExpectations.current == [WebSample.search])
        #expect(going.actor.dropPlaceCalls.current.isEmpty)

        let asking = rig([.perform(press)], live: [WebSample.buy])
        await asking.harness.turn()
        #expect(asking.harness.confirmer.asked.first?.targetLabel == "Acquista ora")
        #expect(asking.actor.performed.isEmpty)

        let click = Action.pointerClick(x: 400, y: 250, button: .left, count: 1, modifiers: [])
        var codes: [String?] = []
        for action in [press, click] {
            let unknown = rig([.perform(action)], live: [], profile: .strict)
            await unknown.harness.turn()
            #expect(unknown.actor.performed.isEmpty)
            codes.append(unknown.harness.firstConfirmation?.code)
        }
        #expect(codes[0] != nil && codes[0] == codes[1])
    }

    @Test("After a screenshot only the app must be the same, as for a click")
    func sameScreen() {
        #expect(!TurnRun.dependsOnFocus(line))
        #expect(TurnRun.isPointAction(line) && TurnRun.isPointAction(press))
        #expect(TurnRun.dependsOnFocus(arrow))
    }
}

// MARK: - Held key

@Suite("Held key")
struct HeldKeyTurnTests {
    @Test("An arrow goes, judged on what has the focus")
    func arrowGoes() async {
        let (harness, actor) = rig([.perform(arrow)])
        await harness.turn()
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed == [arrow])
        let focused = element(1, "AXTextField", "Nome", x: 0, y: 0, width: 10, height: 10, focused: true)
        #expect(TargetResolver.resolve(arrow, in: WebSample.snapshot(elements: [focused]), modelSnapshot: nil) == .target(focused))
    }

    @Test("Return, delete, quit: refused with a word on why, nobody asked", arguments: [
        KeyChord(modifiers: [], key: "return"), KeyChord(modifiers: [], key: "delete"), KeyChord(modifiers: [.cmd], key: "q"),
    ])
    func refused(chord: KeyChord) async {
        let (harness, actor) = rig([.perform(.holdKey(chord, ms: 800))], confirm: true)
        await harness.turn()
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed.isEmpty)
        #expect(harness.events.denials.count == 1)
    }

    @Test("Both act on the app in front: nothing goes while it is excluded, unreadable or takes a password")
    func actsOnTheAppInFront() {
        #expect(TurnRun.needsFrontmostApp(arrow) && TurnRun.touchesFrontmostApp(arrow))
        #expect(TurnRun.needsFrontmostApp(line) && TurnRun.touchesFrontmostApp(line))
    }

    @Test("A letter held in a text is typed text for the next Return")
    func typedRun() async {
        let scorer = FakeScorer(risk: 0)
        let steps: [Action] = [.type(element: nil, text: "ci"), .holdKey(KeyChord(modifiers: [], key: "a"), ms: 200), .type(element: nil, text: "o")]
        let planner = testEscalation(FakePlanner([.batch(steps)]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), scorer: scorer, escalation: planner, capturer: FakeCapturer(frame: PlannerSample.frame))
        await harness.turn()
        #expect(harness.actor.performed == steps)
        #expect(scorer.received.last?.context?.typedRun == "cia")
        #expect(TurnRun.addsToTypedRun(steps[1]) && !TurnRun.addsToTypedRun(arrow))
    }
}

// MARK: - Texts

@Suite("Long gestures — texts for people")
struct LongGestureWordsTests {
    @Test("In plain words, with no coordinate")
    func words() {
        #expect(ActionWords.describe(line, target: nil) == "traccio un tratto")
        #expect(ActionWords.describe(stroke([(1, 2), (30, 40)], modifiers: [.shift]), target: "«Tela»") == "traccio un tratto tenendo premuto ⇧")
        #expect(ActionWords.describe(press, target: "«Foto»") == "pressione prolungata su «Foto»")
        #expect(ActionWords.describe(arrow, target: nil) == "tengo premuto ⇧→")
        #expect(ActionWords.describe(.scroll(.up, amount: 3, modifiers: [.cmd]), target: nil) == "scorro su di 3 tenendo premuto ⌘")
        #expect(SessionEventText.line(for: .performed(line, .ok), mode: .act) == "fatto: traccio un tratto")
    }

    @Test("In the note for the next turn: a held letter is not shown")
    func memory() {
        #expect(ActionSummary.entry(for: line, target: nil)?.line == "tracciato un tratto")
        #expect(ActionSummary.entry(for: press, target: WebSample.search)?.line == "pressione prolungata su «Cerca»")
        #expect(ActionSummary.entry(for: arrow, target: nil)?.line == "tenuto premuto ⇧→")
        #expect(ActionSummary.entry(for: .holdKey(KeyChord(modifiers: [], key: "k"), ms: 500), target: nil)?.line == "tenuto premuto un tasto")
        #expect(ActionSummary.entry(for: .scroll(.up, amount: 3, modifiers: [.cmd]), target: nil)?.line == "scorso su tenendo premuto ⌘")
    }

    @Test("Where it would land: the thing and its app, or the app alone")
    func dropName() {
        #expect(Messages.dropName(element: placeholder, app: "Pages") == "«Segnaposto» in Pages")
        #expect(Messages.dropName(element: nil, app: "Pages") == "Pages")
        #expect(Messages.dropName(element: placeholder, app: nil) == "«Segnaposto»")
        #expect(Messages.dropName(element: nil, app: nil) == nil)
    }
}
