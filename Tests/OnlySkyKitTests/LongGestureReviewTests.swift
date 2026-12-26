// Long gestures at their edges, as the session does them.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func stroke(_ points: [(Int, Int)]) -> Action {
    .stroke(points: points.map { StrokePoint(x: $0.0, y: $0.1) }, holdMs: 0, smooth: false, modifiers: [])
}

@Suite("Found in review — the session")
struct ReviewKitTests {
    @Test("a file approved for one chat of a list must still find that chat when the button comes up")
    func chatRow() async {
        let row = element(0, "AXRow", "Marco", x: 380, y: 260, width: 200, height: 40)
        let place = DropSpot(appName: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", pid: 310, element: row, containerLabels: ["Chat"], windowTitle: "WhatsApp")
        let actor = WebSample.actor(live: [GestureSample.photo])
        actor.dropPlaces.withLock { $0 = [.otherApp(place)] }
        let finder = WebSample.snapshot(title: "Scaricati", bundleID: "com.apple.finder", app: "Finder")
        let harness = visionHarness(planner: FakePlanner([.perform(GestureSample.drag)]), reader: FakeReader(finder), actor: actor, profile: .relaxed, confirm: true)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == 1)
        #expect(actor.crossDrops.current.map(\.spot) == [place])
        #expect(actor.crossDrops.current.map(\.anywhereInWindow) == [false])
    }

    private static func chat() -> UISnapshot {
        let field = UIElement(id: 1, role: "AXTextArea", label: "Messaggio", value: "Ciao, come stai?", frame: CGRect(x: 300, y: 700, width: 400, height: 24),
                              enabled: true, focused: true, secure: false)
        return Sample.snapshot(app: "Signal", bundleID: "org.whispersystems.signal-desktop", title: "Nadia", elements: [field])
    }

    @Test("a send button nothing names, with a text written: a click asks, and so does a short stroke or drag inside it", arguments: [
        Action.clickPoint(x: 1_100, y: 710), stroke([(1_100, 710), (1_120, 724), (1_110, 712)]), stroke([(1_100, 710), (1_112, 710)]),
        .drag(fromX: 1_100, fromY: 710, toX: 1_112, toY: 710, modifiers: []),
    ])
    func unnamedSend(action: Action) async {
        let write = Action.type(element: nil, text: "Ciao, come stai?")
        let actor = WebSample.actor(live: [nil])
        let harness = visionHarness(planner: FakePlanner([.perform(write), .perform(action)]), reader: FakeReader(Self.chat()), actor: actor, profile: .relaxed)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == 1)
        #expect(actor.performed == [write])
    }

    @Test("while OnlySky's own field is open nothing is typed: it would land there")
    func ownField() async {
        let actor = FakeActor()
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), actor: actor, confirm: true, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(FakePlanner([.perform(.type(element: nil, text: "ciao"))]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { $0.ownMenuIsInUse = { true } }
        )
        await harness.run(Sample.modelUtterance)
        #expect(actor.performed.isEmpty)
    }

    @Test("an app that was refused was not opened that day")
    func refusedApp() {
        let directory = ReasonedJournalTests.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let day = DateInterval(start: Date(timeIntervalSince1970: 864_000), duration: 86_400)
        let record = TurnRecord(
            startedAt: day.start.addingTimeInterval(3_600), utterance: "riassumi la pagina", route: "planner",
            actions: [ActionParser.render(.open(app: "Safari")), ActionParser.render(.open(app: "1Password"))], outcomes: ["ok", "denied: app esclusa"]
        )
        ReasonedJSONLJournal(directory: directory).append(record, details: JournalDetails())
        #expect(EarlierRequests.load(directory: directory, day).map(\.apps) == [["Safari"]])
    }

    @Test("what was done ahead is not done again", arguments: [
        ["OnlySky, apri una nuova scheda e vai", "OnlySky, apri una nuova scheda e vai su", "OnlySky, apri una nuova scheda e vai su YouTube."],
        ["OnlySky, apri una nuova scheda e cerca", "OnlySky, apri una nuova scheda e cerca voli", "OnlySky, apri una nuova scheda e cerca voli per Roma."],
        ["OnlySky, apri una nuova scheda e cerca su", "OnlySky, apri una nuova scheda e cerca su Google", "OnlySky, apri una nuova scheda e cerca su Google voli per Roma."],
        ["OnlySky, scorri giù e", "OnlySky, scorri giù e poi", "OnlySky, scorri giù e poi ancora."],
        ["OnlySky, scorri giù un", "OnlySky, scorri giù un po'", "OnlySky, scorri giù un po'."],
    ])
    func ahead(said: [String]) async throws {
        let actor = FakeActor()
        let front = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox")
        let rig = try await ListeningRig.make(
            [said[2]], mode: .act, reader: FakeReader(front), actor: actor,
            escalation: testEscalation(FakePlanner([], outcome: .done(summary: "Ecco.")), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        #expect(await rig.sayPartial(said[0], segment: 1))
        #expect(await rig.sayPartial(said[1], segment: 1))
        #expect(await rig.hearTurn(0))
        let (tabs, scrolls) = (actor.performed.filter { $0 == .key(KeyChord(modifiers: [.cmd], key: "t")) }.count, actor.performed.count { if case .scroll = $0 { true } else { false } })
        #expect(tabs <= 1 && scrolls <= 1, "\(actor.performed), \(rig.events.records.map(\.route))")
    }

    @Test("three strokes of a drawing ask nothing, whatever its window is called", arguments: ["Schema della rete", "Shared whiteboard", "Bozza"])
    func drawing(title: String) async {
        let lines = [stroke([(400, 250), (420, 260), (450, 280)]), stroke([(300, 250), (320, 260), (350, 280)]), stroke([(300, 150), (320, 160), (350, 180)])]
        let actor = WebSample.actor(live: [nil])
        actor.dropPlaces.withLock { $0 = [.inFront] }
        let table = Sample.snapshot(app: "Freeform", bundleID: "com.apple.freeform", title: title, elements: [element(3, "AXGroup", "", x: 0, y: 0, width: 520, height: 320)])
        let harness = visionHarness(planner: FakePlanner(lines.map { .perform($0) }), reader: FakeReader(table), actor: actor, profile: .relaxed, confirm: true)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.map(\.reason) == [])
        #expect(actor.performed == lines)
    }

    @Test("a slider dragged in System Settings, Sound, asks nothing, as the click on it")
    func slider() async {
        let volume = UIElement(id: 1, role: "AXSlider", label: "Volume di uscita", value: "50", frame: CGRect(x: 380, y: 240, width: 200, height: 60), enabled: true, focused: false, secure: false)
        let table = Sample.snapshot(app: "Impostazioni di Sistema", bundleID: "com.apple.systempreferences", title: "Suono", elements: [volume])
        for action in [Action.clickPoint(x: 450, y: 280), GestureSample.drag] {
            let actor = WebSample.actor(live: [volume])
            actor.dropPlaces.withLock { $0 = [.inFront] }
            let harness = visionHarness(planner: FakePlanner([.perform(action)]), reader: FakeReader(table), actor: actor, profile: .relaxed)
            await harness.run(Sample.modelUtterance)
            #expect(harness.confirmer.asked.isEmpty, "\(action)")
        }
    }
}
