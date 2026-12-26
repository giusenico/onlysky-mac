// What can start before the sentence is over. The app it needs is opened while the rest is still being said; at its first
// silence the screen is made ready and the addressee judge asked. The final transcript alone decides everything else.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private struct FrontOf: FrontWindowLocating {
    let front: Locked<UISnapshot>
    func frontWindow() async -> FrontWindow? {
        FrontWindow(bundleID: front.current.bundleID, appName: front.current.appName, frame: CGRect(x: 0, y: 0, width: 520, height: 320))
    }
}

/// The app being opened is not asked for before `opening`.
private struct SlowFront: FrontWindowLocating {
    let front: Locked<UISnapshot>
    let opening: Latch
    func frontWindow() async -> FrontWindow? {
        await opening.wait()
        return await FrontOf(front: front).frontWindow()
    }
}

/// A Mac where opening an app brings it to the front.
private struct Mac {
    let front: Locked<UISnapshot>
    let secure = Locked(false)
    let actor: FakeActor
    private static let bundles = ["Firefox": "org.mozilla.firefox", "Slack": "com.tinyspeck.slackmacgap", "Safari": "com.apple.Safari"]

    init(missing: Set<String> = []) {
        let front = Locked(PlannerSample.snapshot(app: "Note", bundleID: "com.apple.Notes"))
        self.front = front
        actor = FakeActor { action, _ in
            guard case .open(let app) = action else { return .ok }
            guard !missing.contains(app), let bundle = Self.bundles[app] else { return .failed("Nessuna app «\(app)»") }
            front.withLock { $0 = PlannerSample.snapshot(app: app, bundleID: bundle) }
            return .ok
        }
    }

    var opened: [String] {
        actor.performed.compactMap { if case .open(let app) = $0 { app } else { nil } }
    }
}

private func make(
    _ texts: [String], mac: Mac = Mac(), judge: (any AddresseeJudging)? = nil, mode: ExecutionMode = .act, planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco.")),
    clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)), voices: FakeVoices? = nil, observations: Bool = false,
    capturer: FakeCapturer = FakeCapturer(frame: PlannerSample.frame), ownMenu: Bool = false
) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: judge, mode: mode, reader: FakeReader { _ in mac.front.current }, actor: mac.actor,
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: clock, spokenReplies: false,
        capturer: capturer, responder: FakeResponder([.text("Bene.")]), secureInput: SecureInputProbe { mac.secure.current }, plannerObservations: observations,
        frontWindow: FrontOf(front: mac.front), voices: voices, wiring: { $0.ownMenuIsInUse = { ownMenu } }
    )
}

private func still() async { try? await Task.sleep(for: .milliseconds(40)) }

@Suite("The app is opened while the sentence is still being said")
struct HeadStartTests {
    private static let order = "Apri Firefox e cerca le notizie di oggi."

    @Test("Seen twice with more words after it: opened at once; the whole sentence then goes on from there")
    func opensWhileSpeaking() async throws {
        let (mac, clock) = (Mac(), Locked(Date(timeIntervalSince1970: 1_000_000)))
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco."))
        let rig = try await make([Self.order], mac: mac, planner: planner, clock: clock)
        #expect(await rig.sayPartial("Apri Fire", segment: 1))
        #expect(await rig.sayPartial("Apri Firefox", segment: 1))
        await still()
        #expect(mac.opened.isEmpty)
        #expect(await rig.sayPartial("Apri Firefox e cerca", segment: 1))
        #expect(await eventually { mac.opened == ["Firefox"] })
        #expect(await eventually { rig.events.asides.map(\.text) == [Messages.openedAhead("Firefox")] })
        #expect(rig.events.records.isEmpty && planner.runs.isEmpty)
        #expect(await rig.sayPartial("Apri Firefox e cerca le notizie", segment: 1))
        clock.withLock { $0 = $0.addingTimeInterval(1.2) }

        #expect(await rig.hearTurn(0))
        #expect(mac.opened == ["Firefox"])
        #expect(planner.runs.map(\.goal) == [Self.order])
        #expect(try #require(planner.alreadyDone.first ?? nil).contains("Firefox"))
        let record = try #require(rig.events.records.first)
        #expect(record.actions.first == ActionParser.render(.open(app: "Firefox")) && record.outcomes.first == "ok")
        #expect(rig.harness.journal.details.last??.headStartMs == 1_200)
        // The planner acted on Firefox, not on the app that was in front when the sentence began.
        #expect(mac.actor.performed == [.open(app: "Firefox"), PlannerSample.onSalva])
    }

    @Test("Only once in a sentence, and no more than that app", arguments: [["Apri Firefox e", "Apri Firefox e poi", "Apri Firefox e poi apri Slack e", "Apri Firefox e poi apri Slack e vai"]])
    func once(partials: [String]) async throws {
        let mac = Mac()
        let rig = try await make([], mac: mac)
        for text in partials { #expect(await rig.sayPartial(text, segment: 1)) }
        await still()
        #expect(mac.opened == ["Firefox"])
    }

    @Test("A web search opens the browser ahead")
    func webSearch() async throws {
        let mac = Mac()
        let rig = try await make([], mac: mac)
        #expect(await rig.sayPartial("OnlySky, cerca su Google voli", segment: 1))
        #expect(await rig.sayPartial("OnlySky, cerca su Google voli per Roma", segment: 1))
        #expect(await eventually { mac.opened == ["Firefox"] })
    }

    @Test("A site opens the browser ahead", arguments: [["OnlySky, apri YouTube e", "OnlySky, apri YouTube e cerca"], ["OnlySky, vai su YouTube e", "OnlySky, vai su YouTube e cerca"]])
    func website(partials: [String]) async throws {
        let mac = Mac()
        let rig = try await make([], mac: mac)
        for text in partials { #expect(await rig.sayPartial(text, segment: 1)) }
        #expect(await eventually { mac.opened == ["Firefox"] })
    }

    @Test("Named last, it is opened at the first silence, once the sentence needs more than opening it")
    func namedLast() async throws {
        let mac = Mac()
        let rig = try await make([], mac: mac)
        rig.session.openConversationWindow()
        #expect(await rig.sayPartial("vedi se ci sono messaggi", segment: 1))
        #expect(await rig.sayPartial("guarda cosa hanno scritto su Slack", segment: 2))
        await still()
        #expect(mac.opened.isEmpty)
        #expect(await rig.sayPartial("guarda cosa hanno scritto su Slack", segment: 2, covers: true))
        #expect(await eventually { mac.opened == ["Slack"] })
        // «Apri Firefox» alone is over at once: its own turn opens it.
        #expect(await rig.sayPartial("Apri Firefox", segment: 3, covers: true))
        await still()
        #expect(mac.opened == ["Slack"])
    }

    private static let newTab = Action.key(KeyChord(modifiers: [.cmd], key: "t"))

    @Test("A new tab in the browser in front opens while the sentence goes on, and is not opened twice")
    func newTab() async throws {
        let mac = Mac()
        mac.front.withLock { $0 = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox") }
        let order = "OnlySky, apri una nuova scheda e prenota un volo per Roma."
        let planner = FakePlanner([.capture, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Ecco."))
        let rig = try await make([order], mac: mac, planner: planner)
        #expect(await rig.sayPartial("OnlySky, apri una nuova scheda e", segment: 1))
        #expect(await rig.sayPartial("OnlySky, apri una nuova scheda e prenota", segment: 1))
        await still()
        #expect(mac.actor.performed.isEmpty)
        #expect(await rig.sayPartial("OnlySky, apri una nuova scheda e prenota un volo", segment: 1))
        #expect(await eventually { mac.actor.performed == [Self.newTab] })
        #expect(await rig.hearTurn(0))
        #expect(mac.actor.performed == [Self.newTab, PlannerSample.onSalva])
        #expect(try #require(planner.alreadyDone.first ?? nil).contains("⌘T"))
        #expect(rig.harness.journal.details.last??.headStartMs != nil)
    }

    @Test("The final asks for no more than what was done ahead: it is not done again")
    func instantRest() async throws {
        let mac = Mac()
        let rig = try await make(["OnlySky, scorri giù."], mac: mac)
        #expect(await rig.sayPartial("OnlySky, scorri giù e poi", segment: 1))
        #expect(await rig.sayPartial("OnlySky, scorri giù e poi apri", segment: 1))
        #expect(await eventually { mac.actor.performed.count == 1 })
        #expect(await rig.hearTurn(0))
        #expect(mac.actor.performed.count == 1)
        let record = try #require(rig.events.records.first)
        #expect(record.route == "instant" && record.outcomes == ["ok"] && record.error == nil)
    }

    @Test("A tab key goes to a browser only, and never into OnlySky's own menu", arguments: ["Note", "menu"])
    func notHere(what: String) async throws {
        let mac = Mac()
        if what == "menu" { mac.front.withLock { $0 = PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox") } }
        let rig = try await make([], mac: mac, ownMenu: what == "menu")
        #expect(await rig.sayPartial("OnlySky, apri una nuova scheda e prenota", segment: 1))
        #expect(await rig.sayPartial("OnlySky, apri una nuova scheda e prenota un volo", segment: 1))
        await still()
        #expect(mac.actor.performed.isEmpty)
    }

    @Test("Never for this", arguments: [
        ["ho aperto Firefox e", "ho aperto Firefox e cercavo"],
        ["Apri Firefox e"],
        ["Apri Firefox e", "Apri Slack e"],
        ["Apri 1Password e", "Apri 1Password e copia"],
        ["Marco, apri Firefox e", "Marco, apri Firefox e guarda"],
        ["scrivi: apri Firefox e", "scrivi: apri Firefox e cerca"],
        // Likely only, and nothing was going on with OnlySky.
        ["guarda subito su Slack se", "guarda subito su Slack se è arrivato"],
        ["Scorri giù e poi", "Scorri giù e poi guarda"],
    ])
    func never(partials: [String]) async throws {
        let mac = Mac()
        let rig = try await make([], mac: mac)
        for text in partials { #expect(await rig.sayPartial(text, segment: 1)) }
        await still()
        #expect(mac.actor.performed.isEmpty)
    }

    @Test("A likely order counts right after OnlySky did something, unless people are talking", arguments: [false, true])
    func afterActing(peopleTalking: Bool) async throws {
        let mac = Mac()
        let rig = try await make([], mac: mac)
        rig.session.noteActed()
        if peopleTalking { rig.session.shared.withLock { $0.openMic.peopleTalkingAt = rig.harness.clock.current } }
        #expect(await rig.sayPartial("guarda subito su Slack se", segment: 1))
        #expect(await rig.sayPartial("guarda subito su Slack se è arrivato", segment: 1))
        await still()
        #expect(mac.opened == (peopleTalking ? [] : ["Slack"]))
    }

    @Test("Not in dry run, with secure input on, while only the owner may command, or while a turn runs", arguments: ["dry", "secure", "owner", "running"])
    func notNow(what: String) async throws {
        let mac = Mac()
        let (entered, release) = (Latch(), Latch())
        let planner = FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Ok."))
        let rig = try await make([], mac: mac, mode: what == "dry" ? .dryRun : .act, planner: planner, voices: what == "owner" ? FakeVoices([.owner]) : nil)
        if what == "secure" { mac.secure.withLock { $0 = true } }
        if what == "owner" { #expect(rig.session.setOnlyOwner(true)) }
        let session = rig.session
        let running = what != "running" ? nil : Task { await session.handle(utterance: Sample.modelUtterance) }
        if running != nil { await entered.wait() }
        #expect(await rig.sayPartial("Apri Firefox e cerca", segment: 1))
        #expect(await rig.sayPartial("Apri Firefox e cerca le notizie", segment: 1))
        await still()
        #expect(mac.opened.isEmpty)
        release.signal()
        await running?.value
    }

    @Test("The app takes its time: the screen made ready before it came to the front is not used, and it is waited for")
    func slowApp() async throws {
        let order = "OnlySky, apri Firefox e cerca le notizie di oggi."
        let mac = Mac()
        let (note, firefox) = (mac.front.current, PlannerSample.snapshot(app: "Firefox", bundleID: "org.mozilla.firefox"))
        let reads = Locked(0)
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let front = Locked(note)
        let rig = try await ListeningRig.make(
            [order], mode: .act,
            reader: FakeReader { _ in
                let count = reads.withLock { $0 += 1; return $0 }
                if count == 4 { front.withLock { $0 = firefox } }
                return front.current
            },
            actor: mac.actor, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), plannerObservations: true, frontWindow: FrontOf(front: front)
        )
        #expect(await rig.sayPartial("OnlySky, apri Firefox e cerca", segment: 1))
        #expect(await rig.sayPartial(order, segment: 1, covers: true))
        #expect(await eventually { mac.opened == ["Firefox"] && reads.current == 1 })
        #expect(await rig.hearTurn(0))
        #expect(mac.opened == ["Firefox"])
        let screen = try #require(planner.observations.first ?? nil)
        #expect(screen.screenText == ObservationText.render(firefox))
    }

    @Test("The judge does not wait for the app that is being opened")
    func judgeBesideTheOpening() async throws {
        let mac = Mac()
        let opening = Latch()
        let judge = FakeJudge([.forAssistant])
        let sentence = "guarda subito su Slack se è arrivato Marco"
        let rig = try await ListeningRig.make(
            [sentence], judge: judge, mode: .act, reader: FakeReader { _ in mac.front.current }, actor: mac.actor,
            escalation: testEscalation(FakePlanner([], outcome: .done(summary: "Ecco.")), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            spokenReplies: false, frontWindow: SlowFront(front: mac.front, opening: opening)
        )
        rig.session.noteActed()
        #expect(await rig.sayPartial("guarda subito su Slack se", segment: 1))
        #expect(await rig.sayPartial("guarda subito su Slack se è arrivato", segment: 1))
        #expect(await rig.sayPartial(sentence, segment: 1, covers: true))
        #expect(await eventually { judge.calls.map(\.transcript) == [sentence] })
        #expect(mac.opened.isEmpty)
        opening.signal()
        #expect(await rig.hearTurn(0))
        #expect(mac.opened == ["Slack"] && judge.calls.count == 1)
    }

    @Test("The app is not there: nothing is shown, and the turn goes on as if nothing had been tried")
    func missing() async throws {
        let mac = Mac(missing: ["Firefox"])
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let rig = try await make([Self.order], mac: mac, planner: planner)
        #expect(await rig.sayPartial("Apri Firefox e", segment: 1))
        #expect(await rig.sayPartial("Apri Firefox e cerca", segment: 1))
        #expect(await eventually { mac.opened == ["Firefox"] })
        #expect(await rig.hearTurn(0))
        #expect(rig.events.asides.isEmpty && rig.events.failures.isEmpty)
        #expect(planner.runs.count == 1 && (planner.alreadyDone.first ?? nil) == nil)
    }
}

@Suite("Asked and made ready at the first silence")
struct EarlyReadingTests {
    private static let likely = "cerca voli per Roma"

    @Test("The judge is asked at the first silence; the final with the same words does not ask again")
    func early() async throws {
        let judge = FakeJudge([.forAssistant])
        let capturer = FakeCapturer(frame: PlannerSample.frame)
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let rig = try await make([Self.likely], judge: judge, planner: planner, observations: true, capturer: capturer)
        #expect(await rig.sayPartial(Self.likely, segment: 1, covers: true))
        #expect(await eventually { judge.calls.map(\.transcript) == [Self.likely] && capturer.captures == 1 })
        #expect(planner.runs.isEmpty && rig.events.records.isEmpty)
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.count == 1 && capturer.captures == 1 && planner.runs.count == 1)
        #expect((planner.observations.first ?? nil) != nil)
        #expect(rig.harness.journal.details.last??.judgedEarly == true)
    }

    @Test("With no mark at its end too, as the speech model often writes it; the final may have one", arguments: ["Perfetto, cerca voli per Roma allora"])
    func unmarked(said: String) async throws {
        let judge = FakeJudge([.forAssistant])
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let rig = try await make([said + "."], judge: judge, planner: planner, observations: true)
        #expect(await rig.sayPartial(said, segment: 1, covers: true))
        #expect(await eventually { judge.calls.map(\.transcript) == [said] })
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.count == 1 && planner.runs.count == 1)
        #expect(rig.harness.journal.details.last??.judgedEarly == true)
    }

    @Test("The sentence goes on: what was asked is void, and the whole of it is judged")
    func goesOn() async throws {
        let whole = "cerca voli per Roma domani mattina"
        let judge = FakeJudge([.notForAssistant, .forAssistant])
        let rig = try await make([whole], judge: judge)
        #expect(await rig.sayPartial(Self.likely, segment: 1, covers: true))
        #expect(await eventually { judge.calls.count == 1 })
        #expect(await rig.sayPartial("cerca voli per Roma domani", segment: 1))
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.map(\.transcript) == [Self.likely, whole])
        #expect(rig.harness.journal.details.last??.judgedEarly == false)
    }

    @Test("A clear no drops it as ever, with one question")
    func dropped() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await make([Self.likely], judge: judge)
        #expect(await rig.sayPartial(Self.likely, segment: 1, covers: true))
        #expect(await eventually { judge.calls.count == 1 })
        #expect(await rig.hearIgnored(0))
        #expect(judge.calls.count == 1 && rig.events.records.isEmpty)
    }

    @Test("Never asked early: words still coming, people talking, only the owner, chatter, half of the calls used", arguments: ["silence", "people", "owner", "chatter", "calls"])
    func never(what: String) async throws {
        let judge = FakeJudge([.forAssistant])
        let rig = try await make([], judge: judge, voices: what == "owner" ? FakeVoices([.owner]) : nil)
        let now = rig.harness.clock.current
        if what == "owner" { #expect(rig.session.setOnlyOwner(true)) }
        rig.session.shared.withLock { state in
            if what == "people" { state.openMic.peopleTalkingAt = now }
            if what == "calls" { for _ in 0..<10 { _ = state.openMic.takeJudgeCall(now: now, limit: 20) } }
        }
        #expect(await rig.sayPartial(what == "chatter" ? "Ieri sono andato al mare con Luca." : Self.likely, segment: 1, covers: what != "silence"))
        await still()
        #expect(judge.calls.isEmpty)
    }

    @Test("At most twice in a sentence")
    func twice() async throws {
        let judge = FakeJudge([.forAssistant])
        let rig = try await make([], judge: judge)
        for (count, text) in ["cerca voli per Roma", "cerca voli per Roma domani", "cerca voli per Roma domani sera"].enumerated() {
            #expect(await rig.sayPartial(text, segment: 1, covers: true))
            #expect(await eventually { judge.calls.count == min(count + 1, 2) })
        }
        await still()
        #expect(judge.calls.count == 2)
    }

    @Test("In conversation the owner's voice would settle it, but may come out unsure: the judge is asked at the first silence all the same")
    func ownerUnsure() async throws {
        let judge = FakeJudge([.forAssistant])
        let rig = try await make([Self.likely], judge: judge, voices: FakeVoices([.unsure(leansToOwner: true)]))
        rig.session.openConversationWindow()
        #expect(await rig.sayPartial(Self.likely, segment: 1, covers: true))
        #expect(await eventually { judge.calls.count == 1 })
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.count == 1)
        #expect(rig.harness.journal.details.last??.judgedEarly == true)
    }

    @Test("Somebody else's voice, known at the end: the judge hears of it")
    func otherVoice() async throws {
        let judge = FakeJudge([.forAssistant, .notForAssistant])
        let rig = try await make([Self.likely], judge: judge, voices: FakeVoices([.other(1)]))
        #expect(await rig.sayPartial(Self.likely, segment: 1, covers: true))
        #expect(await eventually { judge.calls.count == 1 })
        #expect(await rig.hearIgnored(0))
        #expect(judge.calls.map(\.speaker) == [nil, .someoneElse])
    }

    @Test("A certain order needs no judge: its screen is ready when it ends")
    func certain() async throws {
        let order = "OnlySky, cerca un regalo su Amazon."
        let (judge, capturer) = (FakeJudge([.forAssistant]), FakeCapturer(frame: PlannerSample.frame))
        let planner = FakePlanner([], outcome: .done(summary: "Ecco."))
        let rig = try await make([order], judge: judge, planner: planner, observations: true, capturer: capturer)
        #expect(await rig.sayPartial(order, segment: 1, covers: true))
        #expect(await eventually { capturer.captures == 1 })
        #expect(planner.runs.isEmpty)
        let reads = rig.harness.reader.calls
        #expect(await rig.hearTurn(0))
        #expect(judge.calls.isEmpty && planner.runs.count == 1)
        #expect(capturer.captures == 1 && rig.harness.reader.calls == reads)
    }
}
