// The planner's own `request_confirmation` is bound to the control the owner saw. With a
// target the panel shows the real control (label, role, frame from the live hit-test) and the model's summary
// as OnlySky's description; the approval then covers only the next action, and only a pointer action whose
// control (a drag: its drop end) is that same control. Anything else is judged as usual and shows its own
// panel when the gate asks for one. An approval never overrides a denial; it is consumed by the next action
// whatever it is. Without a target the panel still appears and binds nothing.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private enum Bound {
    static let summary = "Chiudo il banner dei cookie"
    /// Inside WebSample's unlabeled group only: the live hit-test decides what is there.
    static let pointA = CGPoint(x: 400, y: 250)
    static let clickA = Action.clickPoint(x: 400, y: 250)
    static let pointB = CGPoint(x: 450, y: 280)
    static let clickB = Action.clickPoint(x: 450, y: 280)
    static let deleteAccount = element(0, "AXButton", "Elimina account", x: 430, y: 270, width: 90, height: 20)
    static let returnKey = Action.key(KeyChord(modifiers: [], key: "return"))
    /// A web chat whose composer the table does not report as focused (common in web apps): strict asks for
    /// a Return there (activation with no known focus); relaxed lets it through.
    static let chatField = element(2, "AXTextArea", "Messaggio", x: 300, y: 400, width: 300, height: 40)

    static func chat() -> UISnapshot {
        Sample.snapshot(app: "Safari", bundleID: "com.apple.Safari", title: "Chat", elements: [WebSample.elements[2], chatField])
    }
}

/// One planner run, bounded (3 s); at the bound any held panel is released and the session cancelled.
private func boundedRun(_ harness: Harness) async -> Bool {
    let before = harness.events.records.count
    let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
    let finished = await harness.events.waitForTurns(before + 1)
    if !finished {
        harness.confirmer.release?.signal()
        harness.session.cancel()
    }
    _ = await turnFinished(turn, harness)
    harness.advance(seconds: 5)
    return finished
}

private func rig(
    _ steps: [FakePlanner.Step], live: [UIElement?], profile: SafetyProfile = .strict, confirm: Bool = true,
    reader: FakeReader = FakeReader(WebSample.snapshot()), overlays: Bool = false, hold: Bool = false
) -> (harness: Harness, actor: FakeActor, planner: FakePlanner, overlays: FakeOverlays) {
    let actor = WebSample.actor(live: live)
    let fake = FakeOverlays(order: actor.order)
    let planner = FakePlanner(steps)
    let harness = visionHarness(
        planner: planner, reader: reader, actor: actor, profile: profile, confirm: confirm, hold: hold,
        overlays: overlays ? fake : nil
    )
    return (harness, actor, planner, fake)
}

@Suite("Planner approval — the panel shows the real control")
struct PlannerApprovalPanelTests {
    @Test("With a target: the live control's label, role and frame on the request; the summary as OnlySky's description")
    func panelShowsControl() async throws {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA)], live: [WebSample.buy], overlays: true)
        #expect(await boundedRun(r.harness))
        let request = try #require(r.harness.confirmer.asked.first)
        #expect(PlannerConfirmationText.summary(in: request) == Bound.summary)
        #expect(request.reason == PlannerConfirmationText.heading)
        #expect(request.targetLabel == "Acquista ora")
        #expect(request.targetRole == "AXButton")
        #expect(request.targetFrame == WebSample.buy.frame)
        #expect(request.appName == Sample.appName)
        #expect(PlannerConfirmationText.isBound(request))
        // Judged like a click: the overlays cleared, then the live hit-test, before the panel.
        #expect(Array(r.actor.order.current.prefix(3)) == ["points", "clear", "live"])
        #expect(r.overlays.calls.current.first == [Bound.pointA])
        #expect(r.actor.liveCalls.current.first == Bound.pointA)
    }

    @Test("Without a target: the summary only, nothing bound")
    func panelWithoutTarget() async throws {
        let r = rig([.confirmAt(Bound.summary, nil)], live: [WebSample.buy])
        #expect(await boundedRun(r.harness))
        let request = try #require(r.harness.confirmer.asked.first)
        #expect(PlannerConfirmationText.summary(in: request) == Bound.summary)
        #expect(request.targetLabel == nil && request.targetRole == nil && request.targetFrame == nil)
        #expect(!PlannerConfirmationText.isBound(request))
        #expect(r.actor.liveCalls.current.isEmpty)
    }

    @Test("Nothing identifiable at the target (or OnlySky's own window, which reads the same): the summary only, nothing bound")
    func nothingIdentifiable() async throws {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)], live: [])
        #expect(await boundedRun(r.harness))
        let request = try #require(r.harness.confirmer.asked.first)
        #expect(!PlannerConfirmationText.isBound(request))
        // Strict: the click on a point nothing identifies asks for itself.
        #expect(r.harness.confirmer.asked.count == 2)
        #expect(r.actor.performed == [Bound.clickA])
    }

    @Test("An excluded app in front at the request: refused, no panel, the run stops")
    func excludedAppRefused() async {
        let excludedNow = Locked(false)
        let reader = FakeReader { _ in
            excludedNow.current ? WebSample.snapshot(bundleID: "com.1password.1password", app: "1Password") : WebSample.snapshot()
        }
        let r = rig(
            [.call { excludedNow.withLock { $0 = true } }, .confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)],
            live: [WebSample.buy], reader: reader
        )
        #expect(await boundedRun(r.harness))
        #expect(r.planner.confirmations == [.stopped])
        #expect(r.harness.confirmer.asked.isEmpty)
        #expect(r.actor.performed.isEmpty)
        #expect(r.harness.events.failures.contains(Messages.excludedApp))
    }

    @Test("Secure input on at the request: refused, no panel, the run stops")
    func secureInputRefused() async throws {
        let secure = Locked(false)
        let planner = FakePlanner([.call { secure.withLock { $0 = true } }, .confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)])
        let actor = WebSample.actor(live: [WebSample.buy])
        let harness = Harness(
            mode: .act, reader: FakeReader(WebSample.snapshot()), actor: actor, confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), secureInput: SecureInputProbe { secure.current }
        )
        #expect(await boundedRun(harness))
        #expect(planner.confirmations == [.stopped])
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed.isEmpty)
        #expect(harness.events.spoken.contains(Messages.secureInputOn))
    }

    @Test("Every confirmation names the control's role (the App's fallback when it has no label); `==` compares it")
    func targetRoleEverywhere() async throws {
        let r = rig([.perform(Bound.clickA)], live: [WebSample.buy], profile: .relaxed, confirm: false)
        #expect(await boundedRun(r.harness))
        let request = try #require(r.harness.confirmer.asked.first)
        #expect(request.targetLabel == "Acquista ora")
        #expect(request.targetRole == "AXButton")
        #expect(!PlannerConfirmationText.isBound(request))

        let base = ConfirmationRequest(action: Bound.clickA, targetLabel: nil, appName: "Safari", reason: "r", targetFrame: nil)
        let withRole = ConfirmationRequest(action: Bound.clickA, targetLabel: nil, appName: "Safari", reason: "r", targetFrame: nil, targetRole: "AXButton")
        #expect(base.targetRole == nil)
        #expect(base != withRole)
        #expect(withRole == ConfirmationRequest(action: Bound.clickA, targetLabel: nil, appName: "Safari", reason: "r", targetFrame: nil, targetRole: "AXButton"))
    }

    @Test("The command line shows the control first, then OnlySky's description")
    func terminalPrompt() {
        let bound = PlannerConfirmationText.request(summary: "Chiudo il banner", appName: "Safari", control: WebSample.buy)
        #expect(TerminalText.confirmationPrompt(bound)
            == "\(PlannerConfirmationText.heading) (Safari): «Acquista ora» — descrizione di OnlySky: Chiudo il banner\nConfermi? [s/N] ")
        let unlabelled = element(0, "AXButton", "", x: 1, y: 1, width: 10, height: 10)
        let byRole = PlannerConfirmationText.request(summary: "Chiudo", appName: "Safari", control: unlabelled)
        #expect(TerminalText.confirmationPrompt(byRole)
            == "\(PlannerConfirmationText.heading) (Safari): un pulsante — descrizione di OnlySky: Chiudo\nConfermi? [s/N] ")
    }
}

@Suite("Planner approval — it covers only the next action on the control the owner saw")
struct PlannerApprovalCoverageTests {
    @Test("Approved A, then a click on A: no second panel; journaled as approved via the planner's request")
    func sameControl() async throws {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)], live: [WebSample.buy])
        #expect(await boundedRun(r.harness))
        #expect(r.planner.confirmations == [.approved])
        #expect(r.harness.confirmer.asked.count == 1)
        #expect(r.actor.performed == [Bound.clickA])
        let details = try #require(r.harness.journal.details.first ?? nil)
        #expect(details.confirmations.first??.code == TurnRun.plannerRequestedCode)
        #expect(details.confirmations.last??.code == "sensitive_word")
        #expect(details.confirmations.last??.via == TurnRun.plannerRequestedCode)
    }

    @Test("Approved A, then a click on B (always asks): B's own panel")
    func otherControl() async throws {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickB)], live: [WebSample.buy, Bound.deleteAccount])
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 2)
        let second = try #require(r.harness.confirmer.asked.last)
        #expect(second.targetLabel == "Elimina account")
        #expect(PlannerConfirmationText.summary(in: second) == nil)
        #expect(r.harness.journal.details.first??.confirmations.last??.via == nil)
    }

    @Test("Approved A, then Return in a web chat: judged as usual (its own panel whenever the gate asks)", arguments: [SafetyProfile.strict, .relaxed])
    func keyPressJudgedNormally(_ profile: SafetyProfile) async {
        let alone = rig([.perform(Bound.returnKey)], live: [WebSample.buy], profile: profile, reader: FakeReader(Bound.chat()))
        #expect(await boundedRun(alone.harness))
        let ownPanels = alone.harness.confirmer.asked.count
        if profile == .strict { #expect(ownPanels == 1) }

        let r = rig(
            [.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.returnKey)], live: [WebSample.buy], profile: profile,
            reader: FakeReader(Bound.chat())
        )
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 1 + ownPanels)
    }

    @Test("Approved with no target, then a click that always asks: its own panel")
    func noTargetCoversNothing() async {
        let r = rig([.confirmAt(Bound.summary, nil), .perform(Bound.clickA)], live: [WebSample.buy])
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 2)
        #expect(r.actor.performed == [Bound.clickA])
    }

    @Test("A drag: covered when the approved control is its drop end and the summary names what is dragged, not when it is the dragged item")
    func dragDropEnd() async {
        let drag = GestureSample.drag
        // What ends there was never said: the drag shows its own panel.
        let unnamed = rig(
            [.confirmAt(Bound.summary, GestureSample.drop), .perform(drag)],
            live: [GestureSample.trash, GestureSample.photo, GestureSample.trash, GestureSample.photo, GestureSample.trash]
        )
        #expect(await boundedRun(unnamed.harness))
        #expect(unnamed.harness.confirmer.asked.count == 2)
        let onDrop = rig(
            [.confirmAt("Sposto foto.jpg nel Cestino", GestureSample.drop), .perform(drag)], live: [GestureSample.trash, GestureSample.photo, GestureSample.trash]
        )
        #expect(await boundedRun(onDrop.harness))
        #expect(onDrop.harness.confirmer.asked.count == 1)
        #expect(onDrop.actor.performed == [drag])

        // The drag's own panel, then its re-check after the approval reads both ends live again.
        let onItem = rig(
            [.confirmAt(Bound.summary, GestureSample.start), .perform(drag)],
            live: [GestureSample.photo, GestureSample.photo, GestureSample.trash, GestureSample.photo, GestureSample.trash]
        )
        #expect(await boundedRun(onItem.harness))
        #expect(onItem.harness.confirmer.asked.count == 2)
        #expect(onItem.actor.performed == [drag])
    }

    @Test("The control at the point changed between the approval and the click: not covered, its own panel")
    func elementChanged() async throws {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)], live: [WebSample.cancel, WebSample.buy])
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 2)
        #expect(r.harness.confirmer.asked.last?.targetLabel == "Acquista ora")
    }

    @Test("Not reusable: the second action on the same control asks again")
    func notReusable() async {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA), .perform(Bound.clickA)], live: [WebSample.buy])
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 2)
        #expect(r.actor.performed == [Bound.clickA, Bound.clickA])
    }

    @Test("Consumed by the next action whatever it is: a scroll in between leaves nothing for the click")
    func consumedByAnyAction() async {
        let r = rig(
            [.confirmAt(Bound.summary, Bound.pointA), .perform(.scroll(.down, amount: 3)), .perform(Bound.clickA)],
            live: [WebSample.buy], profile: .relaxed
        )
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 2)
    }

    @Test("An approval never overrides a denial: approved «Svuota il cestino», then a click on it is still denied")
    func denialStands() async {
        let emptyTrash = element(0, "AXButton", "Svuota il cestino", x: 430, y: 270, width: 90, height: 20)
        let r = rig([.confirmAt(Bound.summary, Bound.pointB), .perform(Bound.clickB)], live: [emptyTrash])
        #expect(await boundedRun(r.harness))
        #expect(r.planner.confirmations == [.approved])
        #expect(r.harness.confirmer.asked.count == 1)
        #expect(r.actor.performed.isEmpty)
        #expect(r.harness.events.denials.count == 1)
    }
}

// An approval that says it sends («Sto per inviare a Nadia…») covers the next key or unnamed click that sends, in the same app and window and with the same text in the field.
@Suite("Planner approval — one approval for one send")
struct PlannerSendApprovalTests {
    private static let sending = "Sto per inviare a Nadia su Telegram il messaggio «Ci sentiamo dopo?»."
    private static let send = Action.key(KeyChord(modifiers: [], key: "return"))

    private static func chat(_ text: String = "Ci sentiamo dopo?", title: String = "Nadia", app: String = "Telegram", bundleID: String = "ru.keepcoder.Telegram") -> UISnapshot {
        let field = UIElement(id: 1, role: "AXTextArea", label: "Messaggio", value: text, frame: CGRect(x: 300, y: 700, width: 400, height: 24),
                              enabled: true, focused: true, secure: false)
        return Sample.snapshot(app: app, bundleID: bundleID, title: title, elements: [field])
    }

    /// `after`: the table from the moment of the approval on.
    private func run(_ steps: [FakePlanner.Step], after: UISnapshot = chat(), confirm: Bool = true) async -> (Harness, FakeActor) {
        let approved = Locked(false)
        let reader = FakeReader { _ in approved.current ? after : Self.chat() }
        var steps = steps
        steps.insert(.call { approved.withLock { $0 = true } }, at: 1)
        let r = rig(steps, live: [], profile: .relaxed, confirm: confirm, reader: reader)
        #expect(await boundedRun(r.harness))
        return (r.harness, r.actor)
    }

    @Test("The Return that sends what was approved is not asked again, and is journaled as approved by that panel")
    func covered() async {
        let (harness, actor) = await run([.confirmAt(Self.sending, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.count == 1)
        #expect(actor.performed == [Self.send])
        #expect(harness.journal.details.first??.confirmations.last??.code == "message_send")
        #expect(harness.journal.details.first??.confirmations.last??.via == TurnRun.plannerRequestedCode)
    }

    @Test("A send button the app does not name: the same")
    func unnamedButton() async {
        let write = Action.type(element: nil, text: "Ci sentiamo dopo?")
        let click = Action.clickPoint(x: 1_100, y: 710)
        let r = rig([.perform(write), .confirmAt(Self.sending, CGPoint(x: 1_100, y: 710)), .perform(click)], live: [], profile: .relaxed, reader: FakeReader(Self.chat()))
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.count == 1)
        #expect(r.actor.performed == [write, click])
    }

    @Test("Asked again when the panel said nothing about sending", arguments: [
        "Chiudo il banner dei cookie", "Sto per premere Invio.", "", "Sto per cancellare l'invito a Marta.", "Sto per annullare la spedizione.",
        "Sto per eliminare «ti mando tutto domani».", "Sto per cancellare il mandato", "I'm about to delete “send it tomorrow”.",
        "Sto per eliminare la bozza: il messaggio non verrà inviato.", "Scarto la bozza invece di inviarla", "Elimino la bozza da inviare a Marta",
        "Blocco Marta: non potrà più mandarti messaggi", "Annullo il messaggio che verrà inviato domani", "Archivio la mail da mandare a Luca", "Salvo la bozza prima di inviarla",
        "Programmo la mail per inviarla domani alle 9", "Discard the draft instead of sending it", "Il messaggio non sarà ancora inviato", "Chiudo senza inviare",
    ])
    func otherSummary(_ summary: String) async {
        let (harness, _) = await run([.confirmAt(summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.count == 2)
    }

    @Test("However the summary says that it sends", arguments: [
        "Sto per inviare «Ciao» a Nadia su Signal", "Invio il messaggio a Marta", "Mando la mail a Luca?", "Sto per rispondere a Nadia.", "Rispondo «ok» a Marta",
        "Sto per spedirlo a Marta", "Inoltro la mail a Luca", "About to send “Hi” to Nadia", "Replying to Marta",
        "Sto per premere Invio per inviare il messaggio a Marta", "Sto per inviare a Marta la mail senza oggetto", "Il messaggio «non vengo» verrà inviato a Marta",
        "Marta non ha risposto. Sto per inviare «ci sei?»",
    ])
    func saysSending(_ summary: String) async {
        let (harness, _) = await run([.confirmAt(summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.count == 1)
    }

    @Test("What is sent and the summary does not say is on the panel, whole", arguments: [
        ("Invio il messaggio a Marta", "Ci sentiamo dopo?"), (Self.sending, nil), ("Chiudo il banner dei cookie", nil),
    ] as [(String, String?)])
    func shown(_ summary: String, _ text: String?) async {
        let (harness, _) = await run([.confirmAt(summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.first?.sentText == text)
    }

    @Test("Where the field cannot be read, what OnlySky wrote is shown, the recipient too")
    func shownFromDraft() async {
        let mute = UIElement(id: 1, role: "AXTextArea", label: "Messaggio", value: nil, frame: CGRect(x: 300, y: 700, width: 400, height: 24),
                             enabled: true, focused: true, secure: false)
        let table = Sample.snapshot(app: "Telegram", bundleID: "ru.keepcoder.Telegram", title: "Nadia", elements: [mute])
        let steps: [FakePlanner.Step] = [
            .perform(.type(element: nil, text: "Marta Rossi")), .perform(.type(element: nil, text: "Ecco i dati")),
            .confirmAt("Invio il messaggio a Marta", nil), .perform(Self.send),
        ]
        let r = rig(steps, live: [], profile: .relaxed, reader: FakeReader(table))
        #expect(await boundedRun(r.harness))
        #expect(r.harness.confirmer.asked.map(\.sentText) == ["Marta Rossi\nEcco i dati"])
    }

    @Test("Another click on what was approved is another action: more than one, with the other button, with a modifier", arguments: [
        Action.pointerClick(x: 1_100, y: 710, button: .left, count: 2, modifiers: []), .pointerClick(x: 1_100, y: 710, button: .right, count: 1, modifiers: []),
        .pointerClick(x: 1_100, y: 710, button: .left, count: 1, modifiers: [.alt]),
    ])
    func otherClicks(click: Action) {
        let button = WebSample.buy
        let approval = PlannerApproval(control: button, send: nil, bundleID: "a.b", windowTitle: "x", summary: "Compro il biglietto")
        #expect(!approval.isSameClick(click))
        #expect(approval.isSameClick(.clickPoint(x: 1_100, y: 710)) && approval.isSameClick(.pointerClick(x: 1_100, y: 710, button: .left, count: 1, modifiers: [])))
    }

    @Test("Asked again in another chat, in another app, with another text")
    func elsewhere() async {
        for after in [Self.chat(title: "Marta"), Self.chat(app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp"), Self.chat("Ti odio")] {
            let (harness, _) = await run([.confirmAt(Self.sending, nil), .perform(Self.send)], after: after)
            #expect(harness.confirmer.asked.count == 2)
        }
    }

    @Test("One send only, and only the very next action; a refusal covers nothing")
    func once() async {
        #expect(await run([.confirmAt(Self.sending, nil), .perform(Self.send), .perform(Self.send)]).0.confirmer.asked.count == 2)
        #expect(await run([.confirmAt(Self.sending, nil), .perform(.type(element: nil, text: "altro")), .perform(Self.send)]).0.confirmer.asked.count == 2)
        let (refused, actor) = await run([.confirmAt(Self.sending, nil), .perform(Self.send)], confirm: false)
        #expect(refused.confirmer.asked.count == 2)
        #expect(actor.performed.isEmpty)
    }

    @Test("It covers a send, nothing else")
    func onlySending() async {
        let (harness, _) = await run([.confirmAt(Self.sending, nil), .perform(.key(KeyChord(modifiers: [.cmd], key: "q")))])
        #expect(harness.confirmer.asked.count == 2)
    }
}

@Suite("Planner approval — denial, timeout and stop are unchanged with a target")
struct PlannerApprovalAnswerTests {
    @Test("Denied: the planner is told, nothing is bound, the click asks for itself (and is denied)")
    func denied() async {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)], live: [WebSample.buy], confirm: false)
        #expect(await boundedRun(r.harness))
        #expect(r.planner.confirmations == [.denied])
        #expect(r.harness.confirmer.asked.count == 2)
        #expect(r.actor.performed.isEmpty)
    }

    @Test("No answer in Kit's 120 s: timedOut, nothing bound")
    func timedOut() async {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA)], live: [WebSample.buy], hold: true)
        let turn = Task { await r.harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { r.harness.confirmer.entered.isOpen })
        r.harness.advance(seconds: 121)
        #expect(await eventually { r.planner.confirmations == [.timedOut] })
        r.harness.confirmer.release?.signal()
        #expect(await turnFinished(turn, r.harness))
        #expect(r.harness.journal.details.first??.confirmations.first??.result == .timeout)
    }

    @Test("A stop while the panel is up: .stopped, nothing runs")
    func stopped() async {
        let r = rig([.confirmAt(Bound.summary, Bound.pointA), .perform(Bound.clickA)], live: [WebSample.buy], hold: true)
        let turn = Task { await r.harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { r.harness.confirmer.entered.isOpen })
        await r.harness.session.handle(utterance: "stop")
        #expect(await eventually { r.planner.confirmations == [.stopped] })
        r.harness.confirmer.release?.signal()
        #expect(await turnFinished(turn, r.harness))
        #expect(r.actor.performed.isEmpty)
    }
}
