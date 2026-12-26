// Once listening, OnlySky has seen the screen before anybody speaks, and the planner is asked while a likely order is still
// being judged. What is seen stays in memory; what the planner answers counts only once the sentence is a turn.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private let likely = "cerca voli per Roma"
private let certain = "OnlySky, cerca un regalo su Amazon."

/// The app in front, and what may forbid looking at it. Time stands still but when the test moves it.
private struct Desk {
    let front: Locked<UISnapshot>
    let secure = Locked(false)
    let isOn = Locked(true)
    let isLocked = Locked(false)
    let window = Locked(CGRect(x: 0, y: 0, width: 520, height: 320))
    let time = QuietTime()
    let hints = ScreenHints()

    init(_ table: UISnapshot = PlannerSample.snapshot()) { front = Locked(table) }

    func pass(ms: Int) { time.pass(ms: ms) }

    /// macOS says so.
    func comesInFront(_ table: UISnapshot) {
        front.withLock { $0 = table }
        hints.send()
    }

    func set(_ switched: Locked<Bool>, _ isOn: Bool) {
        switched.withLock { $0 = isOn }
        hints.send()
    }
}

private struct FrontOf: FrontWindowLocating {
    let front: Locked<UISnapshot>
    let window: Locked<CGRect>
    func frontWindow() async -> FrontWindow? {
        FrontWindow(bundleID: front.current.bundleID, appName: front.current.appName, frame: window.current)
    }
}

private func rig(
    _ texts: [String] = [], desk: Desk, watches: Bool = true, planner: (any VisionPlanning)? = FakePlanner([], outcome: .done(summary: "Ecco.")),
    judge: (any AddresseeJudging)? = nil, capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame), actor: FakeActor = FakeActor(),
    costMeter: CostMeter = CostMeter(), observations: Bool = true, voices: (any SpeakerIdentifying)? = nil, capUSD: Double? = nil,
    openApps: [OpenApp]? = nil, responder: (any ConversationResponding)? = nil, switchOn: Bool = true, executor: FakeExecutor? = nil,
    preferences: OwnerPreferences? = nil, tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
) async throws -> ListeningRig {
    let ledger = MonthlyLedger(
        directory: FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString)"),
        now: { Date(timeIntervalSince1970: 1_000_000) }, calendar: Calendar(identifier: .gregorian)
    )
    return try await ListeningRig.make(
        texts, judge: judge, mode: .act, reader: FakeReader { _ in desk.front.current }, executor: executor, actor: actor,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), costMeter: costMeter,
        clock: desk.time.clock, monthlyLedger: capUSD == nil ? nil : ledger, monthlyCapUSD: capUSD, switchOn: switchOn, spokenReplies: false,
        capturer: capturer, responder: responder, secureInput: SecureInputProbe { desk.secure.current }, plannerObservations: observations,
        frontWindow: FrontOf(front: desk.front, window: desk.window), voices: voices, openApps: openApps, watchesScreen: watches, screenIsOn: { desk.isOn.current },
        screenIsLocked: { desk.isLocked.current },
        wiring: {
            $0.screenMayHaveChanged = { desk.hints.stream() }
            if let preferences { $0.ownerPreferences = preferences }
        },
        tuning: { timing in
            timing.rest = desk.time.rest
            tuning?(&timing)
        }
    )
}

private func seen(_ rig: ListeningRig) -> ScreenLook? { rig.session.shared.withLock { $0.openMic.watch }?.seen?.look }

/// Long enough for whatever would look again, or ask, to have done it.
private func still() async { try? await Task.sleep(for: .milliseconds(60)) }

@Suite("The screen seen before anybody speaks")
struct ScreenWatchTests {
    @Test("Listening on: the screen is there, table and picture, with nobody speaking and nothing asked")
    func ready() async throws {
        let (desk, planner) = (Desk(), FakePlanner([], outcome: .done(summary: "Ecco.")))
        let rig = try await rig(desk: desk, planner: planner)
        #expect(await eventually { seen(rig) != nil })
        #expect(seen(rig)?.table == desk.front.current && seen(rig)?.frame?.jpeg == PlannerSample.frame.jpeg)
        await still()
        #expect(rig.harness.reader.calls == 1 && rig.harness.capturer.captures == 1)
        #expect(planner.runs.isEmpty && rig.events.records.isEmpty && rig.harness.journal.details.isEmpty)
    }

    @Test("Not listening, or not wanted: nothing is looked at", arguments: [true, false])
    func off(watches: Bool) async throws {
        let rig = try await rig(desk: Desk(), watches: watches, switchOn: !watches)
        await still()
        #expect(rig.harness.reader.calls == 0 && rig.harness.capturer.captures == 0)
    }

    @Test("Listening off: what was seen is gone and it looks no more")
    func ends() async throws {
        let desk = Desk()
        let rig = try await rig(desk: desk)
        #expect(await eventually { seen(rig) != nil })
        let watch = try #require(rig.session.shared.withLock { $0.openMic.watch })
        try await rig.session.setContinuousListening(false)
        #expect(watch.seen == nil && rig.session.shared.withLock { $0.openMic.watch } == nil)
        let reads = rig.harness.reader.calls
        desk.pass(ms: 60_000)
        await still()
        #expect(rig.harness.reader.calls == reads)
    }

    @Test("It looks again when another app comes in front, when somebody starts speaking and while they speak")
    func again() async throws {
        let desk = Desk()
        let rig = try await rig(desk: desk)
        #expect(await eventually { rig.harness.capturer.captures == 1 })
        desk.comesInFront(PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox"))
        #expect(await eventually { seen(rig)?.table.appName == "Firefox" && rig.harness.capturer.captures == 2 })
        #expect(await rig.sayPartial("ieri sono", segment: 1))
        #expect(await eventually { rig.harness.capturer.captures == 3 })
        await still()
        #expect(rig.harness.capturer.captures == 3)
        desk.pass(ms: 700)
        #expect(await eventually { rig.harness.capturer.captures == 4 })
    }

    @Test("Never a password field, an excluded app, OnlySky, the lock screen or a display that is off: not even read, and forgotten",
          arguments: ["secure", "excluded", "own", "lock screen", "locked", "off"])
    func never(what: String) async throws {
        let desk = Desk()
        let rig = try await rig(desk: desk)
        #expect(await eventually { seen(rig) != nil })
        let reads = rig.harness.reader.calls
        switch what {
        case "secure":
            // The click in the field, or the Tab.
            desk.secure.withLock { $0 = true }
            rig.harness.input.send(.userActivity)
        case "excluded": desk.comesInFront(PlannerSample.snapshot(app: "Password", bundleID: "com.apple.Passwords"))
        case "own": desk.comesInFront(PlannerSample.snapshot(app: "OnlySky", bundleID: CaptureGuard.ownBundleID))
        case "lock screen": desk.comesInFront(PlannerSample.snapshot(app: "loginwindow", bundleID: "com.apple.loginwindow"))
        case "locked": desk.set(desk.isLocked, true)
        default: desk.set(desk.isOn, false)
        }
        #expect(await eventually { seen(rig) == nil })
        desk.pass(ms: 60_000)
        await still()
        #expect(rig.harness.reader.calls == reads && rig.harness.capturer.captures == 1)
    }

    @Test("While a turn runs it does not look: the turn does")
    func whileRunning() async throws {
        let (entered, release) = (Latch(), Latch())
        let desk = Desk()
        let planner = FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Ecco."))
        let rig = try await rig([certain], desk: desk, planner: planner)
        #expect(await eventually { seen(rig) != nil })
        rig.listener.hear(0)
        await entered.wait()
        #expect(await eventually { seen(rig) == nil })
        let captures = rig.harness.capturer.captures
        desk.pass(ms: 10_000)
        await still()
        #expect(rig.harness.capturer.captures == captures)
        release.signal()
        #expect(await rig.events.waitForTurns(1))
        #expect(await eventually {
            desk.pass(ms: 250)
            return seen(rig) != nil
        })
    }

    @Test("What the owner opens in the same app is seen at once: it checks while their hands are at work, and sleeps again after")
    func hands() async throws {
        let desk = Desk()
        let rig = try await rig(desk: desk)
        #expect(await eventually { rig.harness.capturer.captures == 1 && desk.time.sleepers == 1 })
        desk.pass(ms: 1_000)
        rig.harness.input.send(.userActivity)
        #expect(await eventually { rig.session.shared.withLock { $0.alerts.lastInput } != nil })
        desk.window.withLock { $0 = $0.offsetBy(dx: 40, dy: 0) }
        #expect(await eventually {
            desk.pass(ms: 250)
            return rig.harness.capturer.captures == 2
        })
        #expect(await desk.time.pass(minutes: 0.1))
        let before = desk.time.wakeUps
        #expect(await desk.time.pass(minutes: 1))
        #expect(desk.time.wakeUps - before <= 8)
    }

    @Test("An order starts on what was already seen: no table read and no capture for it")
    func used() async throws {
        let (desk, planner) = (Desk(), FakePlanner([], outcome: .done(summary: "Ecco.")))
        let rig = try await rig([certain], desk: desk, planner: planner)
        #expect(await eventually { seen(rig) != nil })
        #expect(await rig.hearTurn(0))
        let screen = try #require(planner.observations.first ?? nil)
        #expect(screen.screenText == ObservationText.render(desk.front.current) && screen.frame.jpeg == PlannerSample.frame.jpeg)
        // The second look is the one after the turn.
        #expect(rig.harness.capturer.captures <= 2 && rig.harness.reader.calls <= 2)
    }

    @Test("Too old, or another app in front by now: the turn looks for itself", arguments: [true, false])
    func stale(old: Bool) async throws {
        let (desk, planner) = (Desk(), FakePlanner([], outcome: .done(summary: "Ecco.")))
        // One look, then none until the order.
        let rig = try await rig([certain], desk: desk, planner: planner) { $0.rest = { _ in await Latch().wait() } }
        #expect(await eventually { seen(rig) != nil })
        if old { desk.pass(ms: 1_600) } else { desk.front.withLock { $0 = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox") } }
        #expect(await rig.session.readyLook() == nil)
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.capturer.captures == 2)
        #expect((planner.observations.first ?? nil)?.screenText == ObservationText.render(desk.front.current))
    }

    @Test("Slower and slower while nothing changes, at once for another app or a new sentence")
    func pace() {
        let timing = SessionTiming()
        let window = FrontWindow(bundleID: "a", appName: "A", frame: CGRect(x: 0, y: 0, width: 500, height: 300))
        let moved = FrontWindow(bundleID: "a", appName: "A", frame: CGRect(x: 9, y: 0, width: 500, height: 300))
        let other = FrontWindow(bundleID: "b", appName: "B", frame: window.frame)
        var (pace, now) = (ScreenPace(), Date(timeIntervalSince1970: 0))
        func due(_ front: FrontWindow, _ segment: Int?, after ms: Int) -> Bool {
            pace.msLeft(front: front, segment: segment, now: now.addingTimeInterval(Double(ms) / 1_000), timing: timing) == 0
        }
        #expect(due(window, nil, after: 0))
        pace.looked(at: now, front: window, segment: nil, changed: true, timing: timing)
        for wait in [2_000, 4_000, 8_000, 8_000] {
            #expect(!due(window, nil, after: wait - 1) && due(window, nil, after: wait))
            now = now.addingTimeInterval(Double(wait) / 1_000)
            pace.looked(at: now, front: window, segment: nil, changed: false, timing: timing)
        }
        #expect(due(other, nil, after: 0) && due(window, 1, after: 0))
        // With nobody there it waits longer still; the first sign of somebody, and it is late.
        #expect(pace.msLeft(front: window, segment: nil, now: now, isAlone: true, timing: timing) > 8_000)
        #expect(!due(moved, nil, after: 699) && due(moved, nil, after: 700))
        pace.looked(at: now, front: window, segment: 1, changed: true, timing: timing)
        #expect(!due(window, 1, after: 699) && due(window, 1, after: 700) && due(window, 2, after: 0) && !due(window, nil, after: 1_999))
    }

    @Test("The live composition watches the screen; building it looks at nothing")
    func live() {
        var dependencies = Harness().session.deps
        #expect(!dependencies.watchesScreen)
        LiveComposition.applySystemLookups(to: &dependencies)
        #expect(dependencies.watchesScreen && dependencies.screenIsOn != nil && dependencies.frontWindow != nil)
        #expect(dependencies.microphoneMayBeBack != nil && dependencies.screenMayHaveChanged != nil && dependencies.lidIsClosed != nil)
    }
}

@Suite("The planner asked before the turn")
struct AskedAheadTests {
    private static let click = PlannerSSE.calls([PlannerSSE.click("c1", x: 230, y: 215)])

    private func planner(_ http: ScriptedHTTP, _ meter: CostMeter = CostMeter()) -> ComputerUsePlanner { scriptedPlanner(http, meter: meter) }

    @Test("A likely order: the request leaves with the judge's, nothing happens before the verdict, and the turn takes its answer")
    func likelyOrder() async throws {
        let (held, http, actor) = (Latch(), ScriptedHTTP([Self.click, PlannerSSE.done("Ecco.")]), FakeActor())
        let judge = HeldJudge(.forAssistant, until: held)
        let desk = Desk()
        let apps = [OpenApp(name: "Note", bundleID: "com.apple.Notes"), OpenApp(name: "Password", bundleID: "com.apple.Passwords")]
        let rig = try await rig([likely], desk: desk, planner: planner(http), judge: judge, actor: actor, openApps: apps)
        #expect(await rig.sayPartial(likely, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 && judge.asked.current == 1 })
        await still()
        #expect(actor.performed.isEmpty && rig.events.records.isEmpty && rig.events.spoken.isEmpty)
        #expect(!http.sentBodies[0].contains("Password"))
        desk.pass(ms: 900)
        held.signal()
        #expect(await rig.hearTurn(0))
        // The second is the one after the click.
        #expect(http.sent.count == 2 && actor.performed == [.clickPoint(x: 230, y: 215)])
        #expect(rig.events.spoken.last == "Ecco.")
        #expect((rig.harness.journal.details.last??.askedAheadMs ?? 0) >= 900)
    }

    @Test("A certain order is asked at its first silence too, with no judge")
    func certainOrder() async throws {
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")])
        let rig = try await rig([certain], desk: Desk(), planner: planner(http))
        #expect(await rig.sayPartial(certain, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        #expect(rig.events.records.isEmpty)
        #expect(await rig.hearTurn(0))
        #expect(http.sent.count == 1 && rig.events.spoken.last == "Ecco.")
    }

    /// The last turn, in the session's memory.
    private func remember(_ rig: ListeningRig, ending: TurnEnding = .done, byLimit: Bool = false, reply: String? = nil) {
        rig.session.rememberTurn(TurnNote(
            utterance: "fai uno schema", route: "planner", actions: [], ending: ending, stoppedByLimit: byLimit, endedAt: rig.harness.clock.current,
            reply: reply, closing: reply.flatMap(ReplyClosing.init(of:))
        ))
    }

    @Test("The answer to what the last task asked, and «continua» after a limit: asked at the first silence, one word or more", arguments: [
        ("reply", "Sì."), ("reply", "Sì, fallo"), ("reply", "quello di ieri"), ("reply", "Elimina"), ("question", "Amazon"), ("limit", "Continua"),
    ])
    func answers(to what: String, said: String) async throws {
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")])
        let rig = try await rig([said], desk: Desk(), planner: planner(http), judge: FakeJudge([.notForAssistant]))
        switch what {
        case "reply": remember(rig, reply: "Ho fatto lo schema. Vuoi che aggiunga un titolo?")
        case "question": remember(rig, ending: .asked("Dove vuoi cercare?"))
        default:
            remember(rig, ending: .stopped("Limite"), byLimit: true)
            let soon = rig.harness.clock.current.addingTimeInterval(30)
            rig.session.shared.withLock { $0.conversationUntil = soon }
        }
        #expect(await rig.sayPartial(said, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        #expect(rig.events.records.isEmpty)
        #expect(await rig.hearTurn(0))
        #expect(http.sent.count == 1 && rig.events.spoken.last == "Ecco.")
        #expect(rig.harness.journal.details.last??.askedAheadMs != nil)
    }

    @Test("Nothing is asked ahead of a «sì» to nothing, to an old question or while people talk", arguments: ["nothing", "old", "people"])
    func noAnswer(what: String) async throws {
        let (http, desk) = (ScriptedHTTP([PlannerSSE.done("Ecco.")]), Desk())
        let rig = try await rig(desk: desk, planner: planner(http), judge: FakeJudge([.notForAssistant]))
        if what != "nothing" { remember(rig, reply: "Ho fatto lo schema. Vuoi che aggiunga un titolo?") }
        if what == "old" { desk.pass(ms: 61_000) }
        if what == "people" { rig.session.notePeopleTalking() }
        #expect(await rig.sayPartial("Sì.", segment: 1, covers: true))
        await still()
        #expect(http.sent.isEmpty)
    }

    @Test("«Aprilo» after a task is for the planner too, which alone knows what that task did: asked at the first silence")
    func leansOnEarlier() async throws {
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")])
        let rig = try await rig(["OnlySky, aprilo"], desk: Desk(Self.manyButtons), planner: planner(http))
        remember(rig, reply: "Ho trovato il file.")
        #expect(await rig.sayPartial("OnlySky, aprilo", segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        #expect(await rig.hearTurn(0))
        #expect(http.sent.count == 1 && rig.events.spoken.last == "Ecco.")
    }

    /// Enough controls for a sentence outside the grammar to go to the executor.
    private static let manyButtons = PlannerSample.snapshot(elements: (1...40).map {
        element($0, "AXButton", "Voce \($0)", x: 100, y: Double(20 * $0), width: 80, height: 15)
    })

    // MARK: - The executor

    /// What the executor does with `manyButtons`: outside the grammar, no label.
    private static let forExecutor = "premi la terza voce dall'alto"

    @Test("An order for the executor: its request leaves with the judge's, nothing is done before the verdict, and the turn takes its lines")
    func executorAhead() async throws {
        let (held, actor, desk) = (Latch(), FakeActor(), Desk(Self.manyButtons))
        let executor = FakeExecutor(lines: ["click #3", "done"])
        let judge = HeldJudge(.forAssistant, until: held)
        let rig = try await rig([Self.forExecutor], desk: desk, judge: judge, actor: actor, executor: executor)
        #expect(await rig.sayPartial(Self.forExecutor, segment: 1, covers: true))
        #expect(await eventually { executor.calls == 1 && judge.asked.current == 1 })
        await still()
        #expect(actor.performed.isEmpty && rig.events.records.isEmpty)
        desk.pass(ms: 600)
        held.signal()
        #expect(await rig.hearTurn(0))
        #expect(executor.calls == 1 && actor.performed == [.clickElement(3)])
        #expect((rig.harness.journal.details.last??.askedAheadMs ?? 0) >= 600)
    }

    @Test("The owner's preferences go with what is asked ahead, once; changed meanwhile, it is asked again with the new ones", arguments: [false, true])
    func aheadWithPreferences(changes: Bool) async throws {
        let store = OwnerPreferences(["Rispondi in modo breve"])
        for (said, table) in [(Self.forExecutor, Self.manyButtons), (likely, PlannerSample.snapshot())] {
            let (held, http) = (Latch(), ScriptedHTTP([PlannerSSE.done("Ecco."), PlannerSSE.done("Ecco.")]))
            let executor = FakeExecutor(lines: ["click #3", "done"])
            let judge = HeldJudge(.forAssistant, until: held)
            let rig = try await rig([said], desk: Desk(table), planner: planner(http), judge: judge, executor: executor, preferences: store)
            func asked() -> Int { said == likely ? http.sent.count : executor.calls }
            #expect(await rig.sayPartial(said, segment: 1, covers: true))
            #expect(await eventually { asked() == 1 && judge.asked.current == 1 })
            if changes { _ = store.add("Usa Outlook per la posta \(said.count)") }
            held.signal()
            #expect(await rig.hearTurn(0))
            #expect(asked() == (changes ? 2 : 1), "\(said)")
            if said == likely { #expect(http.sentBodies.last?.contains(store.lines.last ?? "") == true) }
        }
    }

    @Test("…not used when the screen, or the sentence, is another one by then; dropped when it was not for OnlySky", arguments: ["screen", "words", "no"])
    func executorAheadDropped(what: String) async throws {
        let (held, actor, desk) = (Latch(), FakeActor(), Desk(Self.manyButtons))
        let executor = FakeExecutor(lines: ["click #3", "done"])
        let said = what == "words" ? Self.forExecutor + " a destra" : Self.forExecutor
        let judge = HeldJudge(what == "no" ? .notForAssistant : .forAssistant, until: held)
        let rig = try await rig([said], desk: desk, judge: judge, actor: actor, executor: executor)
        #expect(await rig.sayPartial(Self.forExecutor, segment: 1, covers: true))
        #expect(await eventually { executor.calls == 1 })
        // Longer than an asked screen is kept: the turn reads again.
        if what == "screen" { desk.pass(ms: 4_100) }
        held.signal()
        if what == "no" { #expect(await rig.hearIgnored(0)) } else { #expect(await rig.hearTurn(0)) }
        #expect(executor.calls == (what == "no" ? 1 : 2) && actor.performed.count == (what == "no" ? 0 : 1))
        // The whole sentence was asked about beside the judge.
        #expect(rig.harness.journal.details.allSatisfy { ($0?.askedAheadMs != nil) == (what == "words") })
    }

    @Test("Never the executor ahead for an unsure sentence, with people talking or at the month's cap", arguments: ["people", "cap", "unsure"])
    func executorNever(what: String) async throws {
        let executor = FakeExecutor(lines: ["done"])
        let desk = Desk(Self.manyButtons)
        let rig = try await rig(desk: desk, judge: HeldJudge(.notForAssistant, until: Latch()), capUSD: what == "cap" ? 0 : nil, executor: executor)
        let now = desk.time.clock.current
        if what == "people" { rig.session.shared.withLock { $0.openMic.peopleTalkingAt = now } }
        #expect(await rig.sayPartial(what == "unsure" ? "quella voce lì in alto mi piace poco" : Self.forExecutor, segment: 1, covers: true))
        await still()
        #expect(executor.calls == 0)
    }

    @Test("Without partials it is asked beside the judge")
    func besideTheJudge() async throws {
        let (held, http) = (Latch(), ScriptedHTTP([PlannerSSE.done("Ecco.")]))
        let judge = HeldJudge(.forAssistant, until: held)
        let rig = try await rig([likely], desk: Desk(), planner: planner(http), judge: judge)
        rig.listener.hear(0)
        #expect(await eventually { http.sent.count == 1 })
        #expect(rig.events.records.isEmpty)
        held.signal()
        #expect(await rig.events.waitForTurns(1))
        #expect(http.sent.count == 1 && rig.events.spoken.last == "Ecco.")
    }

    @Test("Not for OnlySky, or only talk: the answer is dropped, never shown, done or journaled", arguments: [AddresseeVerdict.notForAssistant, .conversation])
    func dropped(verdict: AddresseeVerdict) async throws {
        let (http, actor) = (ScriptedHTTP([Self.click, PlannerSSE.done("Segreto.")]), FakeActor())
        // By its own words «cerca anche…» is an order, whatever the judge calls it: only talk is this.
        let said = verdict == .conversation ? "secondo te questa pagina è chiara" : likely
        let rig = try await rig(
            [said], desk: Desk(), planner: planner(http), judge: FakeJudge([verdict]), actor: actor, responder: FakeResponder([.text("Bene.")])
        )
        #expect(await rig.sayPartial(said, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        if verdict == .conversation { #expect(await rig.hearTurn(0)) } else { #expect(await rig.hearIgnored(0)) }
        await still()
        #expect(http.sent.count == 1 && actor.performed.isEmpty && !rig.events.spoken.contains("Segreto."))
        #expect(rig.harness.journal.details.allSatisfy { $0?.askedAheadMs == nil })
    }

    @Test("The sentence goes on: the turn asks about the whole of it")
    func goesOn() async throws {
        let whole = "cerca voli per Roma domani mattina"
        let http = ScriptedHTTP([PlannerSSE.done("Prima."), PlannerSSE.done("Tutta.")])
        let rig = try await rig([whole], desk: Desk(), planner: planner(http), judge: FakeJudge([.forAssistant]))
        #expect(await rig.sayPartial(likely, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        #expect(await rig.sayPartial("cerca voli per Roma domani", segment: 1))
        #expect(await rig.hearTurn(0))
        #expect(rig.events.spoken.last == "Tutta." && http.sentBodies.last?.contains(whole) == true)
        #expect(!rig.events.spoken.contains("Prima."))
    }

    @Test("Never asked ahead: unsure, people talking, only the owner, a password field, an excluded app, observations off, the month's cap",
          arguments: ["unsure", "people", "owner", "secure", "excluded", "off", "cap"])
    func never(what: String) async throws {
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")])
        let desk = Desk(what == "excluded" ? PlannerSample.snapshot(app: "Password", bundleID: "com.apple.Passwords") : PlannerSample.snapshot())
        let judge = HeldJudge(.notForAssistant, until: Latch())
        let rig = try await rig(
            desk: desk, planner: planner(http), judge: judge, observations: what != "off", voices: what == "owner" ? FakeVoices([.owner]) : nil,
            capUSD: what == "cap" ? 0 : nil
        )
        let now = desk.time.clock.current
        if what == "owner" { #expect(rig.session.setOnlyOwner(true)) }
        if what == "secure" { desk.secure.withLock { $0 = true } }
        if what == "people" { rig.session.shared.withLock { $0.openMic.peopleTalkingAt = now } }
        #expect(await rig.sayPartial(what == "unsure" ? "quel volo per Roma costa troppo secondo me" : likely, segment: 1, covers: true))
        await still()
        #expect(http.sent.isEmpty)
    }

    @Test("At most twice in a sentence, and so many a minute", arguments: [true, false])
    func bounded(bySentence: Bool) async throws {
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")])
        let rig = try await rig(desk: Desk(), planner: planner(http), judge: FakeJudge([.forAssistant])) { $0.aheadRequestsPerMinute = 3 }
        for (index, text) in [likely, "cerca voli per Milano", "cerca voli per Torino", "cerca voli per Parigi"].enumerated() {
            #expect(await rig.sayPartial(text, segment: bySentence ? 1 : index, covers: true))
            #expect(await eventually { http.sent.count == min(index + 1, bySentence ? 2 : 3) })
        }
        await still()
        #expect(http.sent.count == (bySentence ? 2 : 3))
    }

    @Test("The app opened while the sentence was being said is told in the request, as the turn tells it")
    func afterHeadStart() async throws {
        let order = "OnlySky, apri Firefox e cerca un volo per Lisbona."
        let desk = Desk()
        let actor = FakeActor { action, _ in
            if case .open = action { desk.front.withLock { $0 = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox") } }
            return .ok
        }
        let http = ScriptedHTTP([PlannerSSE.done("Ecco.")])
        let rig = try await rig([order], desk: desk, planner: planner(http), actor: actor)
        #expect(await rig.sayPartial("OnlySky, apri Firefox e", segment: 1))
        #expect(await rig.sayPartial("OnlySky, apri Firefox e cerca", segment: 1))
        #expect(await rig.sayPartial(order, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        #expect(await rig.hearTurn(0))
        #expect(http.sent.count == 1 && rig.events.spoken.last == "Ecco." && actor.performed == [.open(app: "Firefox")])
    }

    @Test("Another app in front when the turn starts, or a password field: the answer is not used", arguments: [true, false])
    func noLongerThere(otherApp: Bool) async throws {
        let (held, http, actor) = (Latch(), ScriptedHTTP([Self.click, PlannerSSE.done("Guardo di nuovo.")]), FakeActor())
        let desk = Desk()
        let rig = try await rig([likely], desk: desk, planner: planner(http), judge: HeldJudge(.forAssistant, until: held), actor: actor)
        #expect(await rig.sayPartial(likely, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        if otherApp { desk.front.withLock { $0 = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox") } } else { desk.secure.withLock { $0 = true } }
        held.signal()
        #expect(await rig.hearTurn(0))
        #expect(actor.performed.isEmpty && http.sent.count == (otherApp ? 2 : 1))
    }

    @Test("Its answer is waited for longer than a look alone: used after 3 s, not after 4.1", arguments: [3_000, 4_100])
    func age(ms: Int) async throws {
        let (held, http) = (Latch(), ScriptedHTTP([PlannerSSE.done("Ecco."), PlannerSSE.done("Di nuovo.")]))
        let desk = Desk()
        let rig = try await rig([likely], desk: desk, planner: planner(http), judge: HeldJudge(.forAssistant, until: held))
        #expect(await rig.sayPartial(likely, segment: 1, covers: true))
        #expect(await eventually { http.sent.count == 1 })
        desk.pass(ms: ms)
        held.signal()
        #expect(await rig.hearTurn(0))
        #expect(rig.events.spoken.last == (ms < 4_000 ? "Ecco." : "Di nuovo.") && http.sent.count == (ms < 4_000 ? 1 : 2))
    }

    @Test("What an unused request cost is on the month's bill")
    func cost() async throws {
        let (meter, http) = (CostMeter(), ScriptedHTTP([PlannerSSE.done("Ecco.")]))
        let held = Latch()
        let rig = try await rig(
            [likely], desk: Desk(), planner: planner(http, meter), judge: HeldJudge(.notForAssistant, until: held), costMeter: meter, capUSD: 100
        )
        #expect(await rig.sayPartial(likely, segment: 1, covers: true))
        // Answered, and nobody has read it yet.
        #expect(await eventually { meter.totalUSD > 0 })
        held.signal()
        #expect(await rig.hearIgnored(0))
        #expect(abs((rig.session.monthlySpend?.spentUSD ?? 0) - meter.totalUSD) < 1e-9)
    }
}

/// A judge that waits for the test.
private final class HeldJudge: AddresseeJudging, @unchecked Sendable {
    let asked = Locked(0)
    private let verdict: AddresseeVerdict
    private let hold: Latch

    init(_ verdict: AddresseeVerdict, until hold: Latch) {
        self.verdict = verdict
        self.hold = hold
    }

    func judge(transcript: String, recentTurns: String?) async -> AddresseeJudgement {
        asked.withLock { $0 += 1 }
        await hold.wait()
        return AddresseeJudgement(verdict: verdict, usage: nil)
    }

    func judge(transcript: String, recentTurns: String?, peopleTalking: Bool) async -> AddresseeJudgement {
        await judge(transcript: transcript, recentTurns: recentTurns)
    }
}
