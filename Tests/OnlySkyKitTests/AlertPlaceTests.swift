// What an alert has the Mac do by itself is for where it was asked (`AlertPlace`), waits for a click after a sound, and is over at «ferma».
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private func table(_ app: String, _ bundleID: String, _ title: String, host: String? = nil) -> UISnapshot {
    let text = UIElement(id: 1, role: "AXTextArea", label: "", value: "Appunti di oggi", frame: CGRect(x: 100, y: 100, width: 300, height: 30), enabled: true, focused: true, secure: false)
    return UISnapshot(appName: app, bundleID: bundleID, windowTitle: title, elements: [text], takenAt: Date(timeIntervalSince1970: 1_000), pageHost: host)
}

private let notes = table("TextEdit", "com.apple.TextEdit", "Appunti")
private let shop = table("Safari", "com.apple.Safari", "Cassa", host: "shop.example.com")

private func escalation(_ planner: FakePlanner = FakePlanner([])) -> PlannerEscalation {
    testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
}

@Suite("Orders for later: where they were given")
struct AlertPlaceTests {
    private let front = Locked(notes), desk = AlertDesk()

    private func make(_ planner: FakePlanner = FakePlanner([])) throws -> Harness {
        let harness = Harness(
            mode: .act, reader: FakeReader { [front] _ in front.current }, actor: FakeActor(), confirm: true, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: escalation(planner), capturer: FakeCapturer(frame: PlannerSample.frame), wiring: desk.wiring(), tuning: AlertDesk.quick
        )
        try harness.session.start(preparingVoice: false)
        return harness
    }

    /// Said on `asked`; an hour later `then` is in front.
    private func later(_ said: String, on asked: UISnapshot = notes, then now: UISnapshot) async throws -> Harness {
        front.withLock { $0 = asked }
        let harness = try make()
        await harness.ask(said)
        #expect(harness.session.alerts.count == 1)
        front.withLock { $0 = now }
        harness.advance(seconds: 3_601)
        #expect(await harness.events.waitForTurns(1), "\(harness.events.told)")
        return harness
    }

    @Test("In another app nothing of it is done, and it is said once, aloud too", arguments: [
        "fra un'ora premi invio", "fra un'ora incolla", "fra un'ora taglia", "fra un'ora cancella tutto", "fra un'ora chiudi la scheda",
        "fra un'ora annulla", "fra un'ora ricarica la pagina", "fra un'ora premi spazio",
    ])
    func anotherApp(_ said: String) async throws {
        let harness = try await later(said, then: shop)
        let line = Messages.alertElsewhere(said)
        #expect(harness.actor.performed.isEmpty && harness.confirmer.asked.isEmpty)
        #expect(await eventually { harness.events.told.last == line && harness.speaker.spoken.last == line })
        #expect(harness.events.told.count { $0 == line } == 1 && harness.events.failures.isEmpty && harness.session.alerts.isEmpty)
    }

    @Test("In the same app, on another page or document: what writes, sends or closes is not done, the rest is")
    func anotherPage() async throws {
        let other = table("Safari", "com.apple.Safari", "Cassa", host: "other.example.com"), letter = table("TextEdit", "com.apple.TextEdit", "Lettera")
        for (said, asked, now) in [("fra un'ora premi invio", shop, other), ("fra un'ora incolla", notes, letter), ("fra un'ora chiudi la scheda", shop, other)] {
            #expect(try await later(said, on: asked, then: now).actor.performed.isEmpty, "\(said)")
        }
        #expect(try await later("fra un'ora ricarica la pagina", on: shop, then: other).actor.performed.count == 1)
    }

    @Test("Where it was asked it is done: another page of the same site, the same document since changed")
    func samePlace() async throws {
        let page = table("Safari", "com.apple.Safari", "Carrello", host: "shop.example.com"), changed = table("TextEdit", "com.apple.TextEdit", "Appunti — Modificato")
        #expect(try await later("fra un'ora incolla", on: shop, then: page).actor.performed.count == 1)
        #expect(try await later("fra un'ora premi invio", on: notes, then: changed).actor.performed.count == 1)
    }

    @Test("A terminal's title tells what runs in it: in the same app it is done, with the click that the gate asks for there", arguments: ["fra un'ora premi invio", "fra un'ora incolla", "fra un'ora premi spazio"])
    func terminal(_ said: String) async throws {
        let building = table("Terminale", "com.apple.Terminal", "OnlySky — swift-build — 120×40"), ended = table("Terminale", "com.apple.Terminal", "OnlySky — -zsh — 120×40")
        let harness = try await later(said, on: building, then: ended)
        #expect(harness.actor.performed.count == 1 && harness.confirmer.asked.count == 1, "\(harness.events.told)")
        #expect(try await later(said, on: building, then: shop).actor.performed.isEmpty)
    }

    @Test("How many are new or unread is not the window's name", arguments: [
        ("com.apple.mail", "In entrata – 23 messaggi, 2 non letti", "In entrata – 24 messaggi"), ("com.tinyspeck.slackmacgap", "Marta (DM) - Acme - Slack", "Marta (DM) - Acme - 1 new item - Slack"),
        ("com.apple.mail", "Inbox – 1,204 messages, 3 unread", "Inbox – 1,205 messages, 4 unread"), ("net.whatsapp.WhatsApp", "WhatsApp", "(3) WhatsApp"), ("net.whatsapp.WhatsApp", "WhatsApp (2)", "WhatsApp (3)"),
        ("com.apple.TextEdit", "Appunti", "Appunti — Modificato"),
    ])
    func counts(app: String, before: String, after: String) { #expect(isSame(app, before, after), "\(before) → \(after)") }

    @Test("Another name is another window, with a number in it too", arguments: [
        ("com.apple.mail", "In entrata – 23 messaggi", "Bozze – 23 messaggi"), ("com.tinyspeck.slackmacgap", "Marta (DM) - Acme - Slack", "Luca (DM) - Acme - Slack"),
        ("com.apple.TextEdit", "Relazione (1).txt", "Relazione (2).txt"), ("com.apple.TextEdit", "3 nuovi clienti", "4 nuovi clienti"), ("com.apple.TextEdit", "2 messaggi", "3 messaggi"),
    ])
    func otherNames(app: String, before: String, after: String) { #expect(!isSame(app, before, after), "\(before) → \(after)") }

    private func isSame(_ app: String, _ before: String, _ after: String) -> Bool {
        let gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
        return AlertPlace(table("App", app, before), gate: gate).isSame(as: AlertPlace(table("App", app, after), gate: gate), for: .page)
    }

    @Test("A scroll, a page turn, the sound and an app to open are for anywhere", arguments: ["fra un'ora scorri giù", "fra un'ora premi pagina giù", "fra un'ora alza il volume", "fra un'ora apri Safari"])
    func anywhere(_ said: String) async throws {
        #expect(try await later(said, then: shop).actor.performed.count == 1)
    }

    @Test("With OnlySky's own window in front it is not known where: none is set, and it says what to do")
    func ownWindow() async throws {
        desk.front.withLock { $0 = FrontWindow(bundleID: CaptureGuard.ownBundleID, appName: "OnlySky", frame: .zero) }
        let harness = try make()
        await harness.ask("fra un'ora premi invio")
        #expect(harness.events.told == [Messages.alertNeedsPlace] && harness.session.alerts.isEmpty)
        await harness.ask("fra un'ora scorri giù")
        #expect(harness.session.alerts.count == 1)
    }

    @Test("One that the planner has set is for the same place")
    func byThePlanner() async throws {
        let harness = try make(FakePlanner([.setAlert(PlannerAlert(.textAppears("Build succeeded", app: "Terminale"), acts: true))]))
        let said = "quando finisce la build premi invio"
        await harness.run(said)
        #expect(harness.session.alerts.map(\.text) == [said])
        front.withLock { $0 = shop }
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await harness.events.waitForTurns(2))
        #expect(await eventually { harness.events.told.last == Messages.alertElsewhere(said) })
        #expect(harness.actor.performed.isEmpty)
    }

    @Test("«Avvisami» leaves nothing that acts, whatever the model says", arguments: [
        "avvisami quando finisce la build", "dimmi quando finisce la build", "let me know when the build ends",
        "voglio sapere quando finisce la build", "quando finisce la build voglio saperlo", "mandami una notifica quando finisce la build", "quando finisce la build dimmi qualcosa", "I want to know when the build ends", "when the build ends say so",
    ])
    func onlyToBeTold(_ said: String) async throws {
        let planner = FakePlanner([.setAlert(PlannerAlert(.textAppears("Build succeeded", app: "Terminale"), acts: true))], later: [.perform(PlannerSample.onSalva)])
        let harness = try make(planner)
        await harness.run(said)
        #expect(harness.journal.records.first?.outcomes == ["ok: text_appears, tell"])
        desk.windows.show(["Build succeeded"], in: AlertDesk.terminal)
        #expect(await eventually { harness.session.alerts.isEmpty && !harness.events.told.isEmpty })
        #expect(await desk.looksAgain(\.lockLooks) && planner.runs.count == 1 && harness.actor.performed.isEmpty)
    }
}

@Suite("Orders at a sound")
struct SoundOrderTests {
    private func make(_ texts: String..., confirm: Bool = true, planner: FakePlanner = FakePlanner([]), hold: Bool = false) async throws -> ListeningRig {
        let desk = AlertDesk()
        let rig = try await ListeningRig.make(
            texts, judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(notes), confirm: confirm, escalation: escalation(planner), holdConfirmation: hold,
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { deps in
                desk.wiring()(&deps)
                deps.gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
            }, tuning: AlertDesk.quick
        )
        await rig.hear(0)
        // It is said that it is set, and a clap over OnlySky's own voice is not heard.
        #expect(await eventually { rig.session.alerts.count == 1 && rig.harness.speaker.spoken.count == 1 }, "\(rig.events.told)")
        return rig
    }

    private func clap(_ rig: ListeningRig) async {
        // After OnlySky's own voice, and the rest between two times.
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.speaking == 0 } })
        rig.harness.advance(seconds: 60)
        rig.listener.sound("clap")
    }

    private func clap(_ rig: ListeningRig, turns: Int) async {
        await clap(rig)
        #expect(await rig.events.waitForTurns(turns))
    }

    @Test("What cannot be taken back waits for a click, each time", arguments: ["premi invio", "incolla", "taglia", "chiudi la scheda", "premi canc", "premi spazio", "annulla"])
    func asks(_ order: String) async throws {
        let rig = try await make("OnlySky, ogni volta che batto le mani \(order)")
        for times in 1...2 {
            await clap(rig, turns: times)
            #expect(rig.harness.confirmer.asked.count == times && rig.harness.actor.performed.count == times)
        }
        let refused = try await make("OnlySky, ogni volta che batto le mani \(order)", confirm: false)
        await clap(refused, turns: 1)
        #expect(refused.harness.confirmer.asked.count == 1 && refused.harness.actor.performed.isEmpty)
    }

    /// «Chiudi la finestra» is certain only with the screen read (`FrontAppPhrases`), and an order for later is read before: a planner carries it out.
    @Test("Closing the window waits for one too, by its own button as by ⌘W")
    func closesWindow() {
        for action in [WindowButton.close.action, .key(KeyChord(modifiers: [.cmd], key: "w"))] {
            #expect(TurnRun.cannotBeTakenBack(action) && AlertReach(action) == .page, "\(action)")
        }
        #expect(!TurnRun.cannotBeTakenBack(.key(KeyChord(modifiers: [], key: "pagedown"))))
    }

    /// Space presses the button that has the focus.
    @Test("Space and undo wait for one too")
    func spaceAndUndo() {
        #expect(TurnRun.cannotBeTakenBack(.key(KeyChord(modifiers: [], key: "space"))) && TurnRun.cannotBeTakenBack(.key(KeyChord(modifiers: [.cmd], key: "z"))))
    }

    @Test("A scroll and the sound do not", arguments: ["scorri giù", "alza il volume", "torna indietro"])
    func doesNotAsk(_ order: String) async throws {
        let rig = try await make("OnlySky, ogni volta che batto le mani \(order)")
        await clap(rig, turns: 1)
        #expect(rig.harness.confirmer.asked.isEmpty && rig.harness.actor.performed.count == 1)
    }

    @Test("«Ferma» right after it has acted takes it away, and says so")
    func stopped() async throws {
        let rig = try await make("OnlySky, ogni volta che batto le mani scorri giù", "Ferma.")
        await clap(rig, turns: 1)
        rig.harness.advance(seconds: 9)
        await rig.hear(1)
        #expect(await eventually { rig.session.alerts.isEmpty })
        #expect(await eventually { rig.events.told.last?.hasPrefix("Avviso tolto: ") == true && rig.harness.speaker.spoken.last == rig.events.told.last })
        #expect(await eventually { rig.listener.soundsAskedFor == [] })
    }

    @Test("«Ferma» while it acts does too")
    func stoppedMeanwhile() async throws {
        let rig = try await make("OnlySky, ogni volta che batto le mani premi invio", "Ferma.", hold: true)
        await clap(rig)
        #expect(await eventually { rig.harness.confirmer.asked.count == 1 })
        await rig.hear(1)
        rig.harness.confirmer.release?.signal()
        #expect(await eventually { rig.session.alerts.isEmpty && rig.events.told.last?.hasPrefix("Avviso tolto: ") == true })
        #expect(rig.harness.actor.performed.isEmpty)
    }

    @Test("Later, or said of another task, it leaves it")
    func leftAlone() async throws {
        let rig = try await make("OnlySky, ogni volta che batto le mani scorri giù", "Ferma.")
        await clap(rig, turns: 1)
        rig.harness.advance(seconds: 11)
        await rig.session.handle(utterance: "ferma")
        #expect(rig.session.alerts.count == 1)
        await clap(rig, turns: 3)
        await rig.session.handle(utterance: "alza il volume")
        await rig.session.handle(utterance: "ferma")
        #expect(rig.session.alerts.count == 1)
    }
}
