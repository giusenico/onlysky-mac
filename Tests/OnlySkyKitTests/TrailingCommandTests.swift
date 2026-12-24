// A command at the end of a longer sentence runs at once, once the sentence is known to be for OnlySky.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

let trailingFirefox = "Devo consegnarlo, però aprimi una nuova finestra su Firefox."
let trailingWeather = "Ok, perché devo consegnarlo? Mi apri l'app meteo?"
private let newWindow: [Action] = [.open(app: "Firefox"), .key(KeyChord(modifiers: [.cmd], key: "n"))]

/// A Mac where the app that was opened last is in front.
struct AppsOnScreen {
    let front = Locked("Mail")
    /// The app whose new tab has its cursor in the address field, after ⌘T.
    let newTab = Locked<String?>(nil)
    var actor: FakeActor {
        let (front, newTab) = (self.front, self.newTab)
        return FakeActor(resolving: { action, _ in
            if case .open(let app) = action { front.withLock { $0 = app } }
            if action == .key(KeyChord(modifiers: [.cmd], key: "t")) { newTab.withLock { $0 = front.current } }
            return .ok
        })
    }
    var reader: FakeReader {
        let (front, newTab) = (self.front, self.newTab)
        return FakeReader { _ in
            let app = front.current
            return PlannerSample.snapshot(
                app: app, bundleID: "test.\(app.lowercased())", elements: newTab.current == app ? Self.inAddressField : PlannerSample.elements
            )
        }
    }

    /// `PlannerSample.elements` with the focus in a browser's address field.
    static let inAddressField = PlannerSample.elements.filter { !$0.focused } + [
        element(2, "AXTextField", "Cerca", x: 300, y: 100, width: 200, height: 24),
        element(5, "AXComboBox", "Cerca con Google o inserisci un indirizzo", x: 200, y: 40, width: 600, height: 28, focused: true),
    ]
}

@Suite("A command at the end of a longer sentence")
struct TrailingCommandTests {
    private func rig(
        _ texts: [String], verdicts: [AddresseeVerdict] = [.forAssistant], judged: Bool = true, planner: FakePlanner, responder: FakeResponder? = nil,
        pushToTalkText: String = trailingFirefox
    ) async throws -> (rig: ListeningRig, judge: FakeJudge) {
        let judge = FakeJudge(verdicts)
        let mac = AppsOnScreen()
        let rig = try await ListeningRig.make(
            texts, judge: judged ? judge : nil, mode: .act, reader: mac.reader, actor: mac.actor, confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: pushToTalkText,
            spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder
        )
        return (rig, judge)
    }

    @Test("Judged for OnlySky: only the command runs, no planner; the journal keeps the whole sentence", arguments: [
        (trailingFirefox, newWindow), (trailingWeather, [Action.open(app: "Weather")]),
    ])
    func runs(sentence: String, actions: [Action]) async throws {
        let planner = FakePlanner()
        let (rig, judge) = try await rig([sentence], planner: planner)
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.map(\.transcript) == [sentence])
        #expect(rig.harness.actor.performed == actions)
        #expect(planner.runs.isEmpty)
        #expect(rig.events.routes == [.instant(actions)])
        #expect(rig.harness.journal.records.map(\.utterance) == [sentence])
        #expect(rig.harness.journal.records.first?.route == Route.instant(actions).name)
        #expect(rig.events.failures.isEmpty)
    }

    @Test("Not before the verdict, nor without a clear yes", arguments: [AddresseeVerdict.notForAssistant, .unknown, .conversation])
    func needsAYes(verdict: AddresseeVerdict) async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig([trailingFirefox], verdicts: [verdict], planner: planner, responder: FakeResponder([.text("Capisco.")]))
        await rig.hear(0)
        #expect(await eventually { rig.session.state == .idle && (!rig.events.records.isEmpty || !rig.events.ignoredSpeech.isEmpty) })
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(planner.runs.isEmpty)
    }

    @Test("A likely sentence that nobody judged goes whole to the planner, as before", arguments: [true, false])
    func unjudged(judged: Bool) async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let (rig, _) = try await rig(["OnlySky, come stai?", trailingFirefox], verdicts: [.unknown], judged: judged, planner: planner, responder: FakeResponder([.text("Bene.")]))
        // Its reply opens the conversation window: the next sentence is a likely one.
        #expect(await rig.hearTurn(0))
        #expect(await rig.hearTurn(1))
        #expect(planner.runs.last?.goal == trailingFirefox)
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("Typed or by push-to-talk: certainly a request, so the same", arguments: [true, false])
    func otherWays(typed: Bool) async throws {
        let planner = FakePlanner()
        let (rig, judge) = try await rig([], planner: planner)
        if typed { await rig.harness.run(trailingFirefox) } else { await rig.harness.speak() }
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.harness.actor.performed == newWindow)
        #expect(planner.runs.isEmpty && judge.calls.isEmpty)
        // Nobody else was heard.
        #expect(!rig.session.peopleTalking(now: rig.harness.clock.current))
    }

    @Test("The answer to OnlySky's question is for the planner")
    func answer() async throws {
        let planner = FakePlanner([], outcome: .ask("Quale finestra?"))
        let (rig, _) = try await rig([trailingFirefox], planner: planner)
        await rig.harness.run("sistema le finestre di lavoro")
        #expect(await rig.hearTurn(0))
        #expect(planner.runs.map(\.goal) == ["sistema le finestre di lavoro", trailingFirefox])
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("In an excluded app only an `open` runs, as for a plain command", arguments: [(trailingWeather, true), (trailingFirefox, false)])
    func excludedApp(sentence: String, runs: Bool) async throws {
        let excluded = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password", elements: [])
        let harness = Harness(mode: .act, reader: FakeReader(excluded))
        await harness.run(sentence)
        #expect(harness.actor.performed == (runs ? [.open(app: "Weather")] : []))
        #expect(harness.events.failures == (runs ? [] : [Messages.excludedApp]))
    }
}
