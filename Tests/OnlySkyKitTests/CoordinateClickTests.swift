// Coordinate clicks judged on the live control under the point (both profiles), the re-check after
// an approval, the planner's own `request_confirmation`, and planner runs that end before the request is done.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

/// A web page as the table sees it: few rows, and an unlabeled group over the content.
enum WebSample {
    static let elements = [
        element(1, "AXButton", "Elimina", x: 100, y: 100, width: 80, height: 30),
        element(2, "AXTextField", "Cerca", x: 300, y: 100, width: 200, height: 24, focused: true),
        element(3, "AXGroup", "", x: 0, y: 0, width: 520, height: 320),
        element(4, "AXButton", "Salva", x: 200, y: 200, width: 80, height: 30),
    ]
    /// Inside the group only.
    static let point = Action.clickPoint(x: 400, y: 250)
    static let search = element(0, "AXButton", "Cerca", x: 380, y: 240, width: 60, height: 20)
    static let buy = element(0, "AXButton", "Acquista ora", x: 380, y: 240, width: 90, height: 20)
    static let cancel = element(0, "AXButton", "Annulla", x: 380, y: 240, width: 90, height: 20)

    static func snapshot(elements: [UIElement] = elements, title: String? = "Documento", bundleID: String = Sample.bundleID, app: String = Sample.appName) -> UISnapshot {
        Sample.snapshot(app: app, bundleID: bundleID, title: title, elements: elements)
    }

    static func actor(live: [UIElement?], outcome: @escaping @Sendable (Action, Int) -> ActionOutcome = { _, _ in .ok }) -> FakeActor {
        let actor = FakeActor(outcome: outcome)
        actor.liveAnswers.withLock { $0 = live }
        return actor
    }
}

@Suite("Coordinate clicks on the live control")
struct LivePointClickTests {
    @Test("Relaxed: an unlabeled group in the table, a live «Cerca» button → runs without a panel, expecting that button")
    func liveSearchRuns() async {
        let actor = WebSample.actor(live: [WebSample.search])
        let planner = FakePlanner([.perform(WebSample.point)])
        let harness = visionHarness(planner: planner, reader: FakeReader(WebSample.snapshot()), actor: actor, profile: .relaxed)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed == [WebSample.point])
        #expect(actor.pointExpectations.current == [WebSample.search])
        #expect(actor.liveCalls.current == [CGPoint(x: 400, y: 250)])
        // The session's note names the live control, not «un punto dello schermo».
        await harness.run(Sample.modelUtterance)
        #expect(planner.contexts.last??.contains("clic su «Cerca»") == true)
    }

    @Test("Relaxed: a live «Acquista ora» → confirmation with Core's sensitive_word code; denied, nothing clicked")
    func liveBuyAsks() async throws {
        let actor = WebSample.actor(live: [WebSample.buy])
        let harness = visionHarness(planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot()), actor: actor, profile: .relaxed)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.confirmer.asked.first?.targetLabel == "Acquista ora")
        #expect(actor.performed.isEmpty)
        let entry = try #require(harness.journal.details.first??.confirmations.first ?? nil)
        #expect(entry.code == "sensitive_word")
        #expect(entry.result == .denied)
    }

    @Test("Approved, then the platform finds another control at the click → stale, denied, changedAt platform")
    func platformStale() async throws {
        let actor = WebSample.actor(live: [WebSample.buy]) { action, _ in
            if case .clickPoint = action { return .staleTarget }
            return .ok
        }
        let harness = visionHarness(
            planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot()), actor: actor,
            profile: .relaxed, confirm: true
        )
        await harness.run(Sample.modelUtterance)
        #expect(actor.pointExpectations.current == [WebSample.buy])
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
        let entry = try #require(harness.journal.details.first??.confirmations.first ?? nil)
        #expect(entry.result == .changedAfterApproval)
        #expect(entry.changedAt == "platform")
    }

    @Test("Approved, then Kit's re-check finds another control at the point → refused before the click, changedAt recheck")
    func recheckStale() async throws {
        let actor = WebSample.actor(live: [WebSample.buy, WebSample.cancel])
        let harness = visionHarness(
            planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot()), actor: actor,
            profile: .relaxed, confirm: true
        )
        await harness.run(Sample.modelUtterance)
        #expect(actor.performed.isEmpty)
        let entry = try #require(harness.journal.details.first??.confirmations.first ?? nil)
        #expect(entry.result == .changedAfterApproval)
        #expect(entry.changedAt == "recheck")
    }

    @Test("Nothing identifiable live: relaxed runs (expecting nothing there); strict asks (with Core's code: the unlabeled group under the point)")
    func nilLiveElement() async throws {
        let relaxedActor = WebSample.actor(live: [])
        let relaxed = visionHarness(planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot()), actor: relaxedActor, profile: .relaxed)
        await relaxed.run(Sample.modelUtterance)
        #expect(relaxed.confirmer.asked.isEmpty)
        #expect(relaxedActor.pointExpectations.current == [nil])

        let strictActor = WebSample.actor(live: [])
        let strict = visionHarness(planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot()), actor: strictActor, profile: .strict)
        await strict.run(Sample.modelUtterance)
        #expect(strict.confirmer.asked.count == 1)
        #expect(strictActor.performed.isEmpty)
        #expect(strict.journal.details.first??.confirmations.first??.code == GateReasonCode.unlabeledElement.rawValue)
    }

    @Test("Strict: a point the hit-test identifies is judged like a table element (an ordinary button: no panel)")
    func strictLiveIdentified() async {
        let actor = WebSample.actor(live: [WebSample.search])
        let harness = visionHarness(planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot()), actor: actor, profile: .strict)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.isEmpty)
        #expect(actor.performed == [WebSample.point])
    }

    @Test("Sensitive app or terminal: an unidentified point asks in the relaxed profile too", arguments: [
        ("com.apple.systempreferences", "Impostazioni di Sistema"), ("com.example.ops", "Terminale Pro"), ("com.mitchellh.ghostty", "Ghostty"),
    ])
    func sensitiveAsks(_ app: (String, String)) async {
        let actor = WebSample.actor(live: [])
        let harness = visionHarness(
            planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(WebSample.snapshot(bundleID: app.0, app: app.1)),
            actor: actor, profile: .relaxed
        )
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == 1)
        #expect(actor.performed.isEmpty)
        // A terminal Core does not list (named by its app) is Kit's own rule, journaled with Kit's code.
        if app.0 == "com.example.ops" {
            #expect(harness.journal.details.first??.confirmations.first??.code == TurnRun.unidentifiedPointCode)
        }
    }

    @Test("In a pane of System Settings where nothing can be lost, an unidentified point runs", arguments: [("Aspetto", 0), ("Privacy e sicurezza", 1)])
    func harmlessPane(_ title: String, asked: Int) async {
        let actor = WebSample.actor(live: [])
        let table = WebSample.snapshot(bundleID: "com.apple.systempreferences", app: "Impostazioni di Sistema")
        let pane = UISnapshot(appName: table.appName, bundleID: table.bundleID, windowTitle: title, elements: table.elements, takenAt: table.takenAt)
        let harness = visionHarness(planner: FakePlanner([.perform(WebSample.point)]), reader: FakeReader(pane), actor: actor, profile: .relaxed)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == asked)
        #expect(actor.performed == (asked == 0 ? [WebSample.point] : []))
    }

    @Test("A point the table identifies needs no hit-test and keeps the platform's row check")
    func tableIdentified() async {
        let actor = WebSample.actor(live: [WebSample.search])
        let harness = visionHarness(
            planner: FakePlanner([.perform(.clickPoint(x: 230, y: 215))]), reader: FakeReader(WebSample.snapshot()), actor: actor, profile: .relaxed
        )
        await harness.run(Sample.modelUtterance)
        #expect(actor.liveCalls.current.isEmpty)
        #expect(actor.pointExpectations.current.isEmpty)
        #expect(actor.performed == [.clickPoint(x: 230, y: 215)])
    }
}

@Suite("The re-check after approving a coordinate click")
struct PointRecheckTests {
    private static let other = element(3, "AXWebArea", "", x: 0, y: 0, width: 600, height: 400)

    /// Strict (every unidentified point asks), approved; the table read after the panel is `after`.
    private func approve(after: UISnapshot, live: [UIElement?] = []) async -> (Harness, FakeActor) {
        let actor = WebSample.actor(live: live)
        let before = WebSample.snapshot()
        let reader = FakeReader { index in index < 2 ? before : after }
        let harness = visionHarness(planner: FakePlanner([.perform(WebSample.point)]), reader: reader, actor: actor, profile: .strict, confirm: true)
        await harness.run(Sample.modelUtterance)
        return (harness, actor)
    }

    @Test("Unidentified before and after, another container around the point → runs (no «elemento cambiato»)")
    func otherContainerRuns() async {
        let after = WebSample.snapshot(elements: WebSample.elements.map { $0.id == 3 ? Self.other : $0 })
        let (harness, actor) = await approve(after: after)
        #expect(actor.performed == [WebSample.point])
        #expect(harness.events.denials.isEmpty)
    }

    @Test("The same labelled control moved by less than 40 pt → runs; a different labelled control → refused")
    func labelledControl() async {
        let approvedButton = element(5, "AXButton", "Iscriviti", x: 380, y: 240, width: 80, height: 20)
        let point = Action.clickPoint(x: 400, y: 250)
        for (moved, runs) in [(element(5, "AXButton", "Iscriviti", x: 370, y: 232, width: 80, height: 30), true),
                              (element(5, "AXButton", "Elimina account", x: 380, y: 240, width: 80, height: 20), false)] {
            let actor = FakeActor()
            let before = WebSample.snapshot(elements: WebSample.elements + [approvedButton])
            let after = WebSample.snapshot(elements: WebSample.elements + [moved])
            let reader = FakeReader { index in index < 2 ? before : after }
            // «Iscriviti» asks in strict («abbonati»-like words do not; the sensitive app makes it ask).
            let harness = visionHarness(
                planner: FakePlanner([.perform(point)]), reader: reader, actor: actor, profile: .strict,
                sensitive: [Sample.bundleID], confirm: true
            )
            await harness.run(Sample.modelUtterance)
            #expect(harness.confirmer.asked.count == 1)
            #expect(actor.performed == (runs ? [point] : []))
            if !runs { #expect(harness.journal.details.first??.confirmations.first??.changedAt == "recheck") }
        }
    }

    @Test("A labelled control appeared under a point that was unidentified → refused")
    func controlAppeared() async {
        let after = WebSample.snapshot(elements: WebSample.elements + [element(6, "AXLink", "Compra", x: 390, y: 245, width: 40, height: 10)])
        let (harness, actor) = await approve(after: after)
        #expect(actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
    }

    @Test("Another window (title) after the panel → refused")
    func otherWindow() async {
        let (harness, actor) = await approve(after: WebSample.snapshot(title: "Altra scheda"))
        #expect(actor.performed.isEmpty)
        #expect(harness.journal.details.first??.confirmations.first??.changedAt == "recheck")
    }
}

/// Calls the planner's confirmation once from inside a session (dry-run reaches no real planner).
final class ConfirmingHandler: SessionEscalationHandling, @unchecked Sendable {
    let answers = Locked<[PlannerConfirmation]>([])
    let canPlan = true
    let summary: String

    init(summary: String) {
        self.summary = summary
    }

    func run(_ request: EscalationRequest, in context: EscalationContext) async {
        let answer = await context.confirm(summary, nil)
        answers.withLock { $0.append(answer) }
    }
}

@Suite("The planner's request_confirmation")
struct PlannerConfirmationTests {
    static let summary = "Sto per eliminare il file «bozza»: procedo?"

    @Test("Approved without a target → the panel shows the summary under the heading; it binds nothing, so the next action that asks shows its own panel")
    func approvedWithoutTargetBindsNothing() async throws {
        let actor = FakeActor()
        let planner = FakePlanner([.confirm(Self.summary), .perform(.press(1))])
        let harness = visionHarness(planner: planner, actor: actor, confirm: true)
        await harness.run(Sample.modelUtterance)
        #expect(planner.confirmations == [.approved])
        #expect(harness.confirmer.asked.count == 2)
        let request = try #require(harness.confirmer.asked.first)
        #expect(PlannerConfirmationText.summary(in: request) == Self.summary)
        #expect(request.reason == PlannerConfirmationText.heading)
        #expect(actor.performed == [.press(1)])
        let details = try #require(harness.journal.details.first ?? nil)
        #expect(harness.journal.records.first?.actions.first == TurnRun.plannerConfirmationLine)
        #expect(details.confirmations.first??.code == TurnRun.plannerRequestedCode)
        #expect(details.confirmations.first??.result == .approved)
        #expect(details.confirmations.last??.code == "sensitive_word")
        #expect(details.confirmations.last??.via == nil)
    }

    @Test("The command line shows the heading, the app and the cleaned summary; an action's prompt is unchanged")
    func terminalPrompt() {
        let request = PlannerConfirmationText.request(summary: "Pago \u{1B}[31m12 €", appName: "Safari")
        #expect(TerminalText.confirmationPrompt(request) == "\(PlannerConfirmationText.heading) (Safari): Pago 12 €\nConfermi? [s/N] ")
        let action = ConfirmationRequest(action: .say("ciao"), targetLabel: nil, appName: "Safari", reason: "altro", targetFrame: nil)
        #expect(PlannerConfirmationText.summary(in: action) == nil)
        #expect(TerminalText.confirmationPrompt(action).hasPrefix("conferma richiesta: "))
    }

    @Test("A press on a table row is not a pointer action: never covered, each asks for itself")
    func pressNeverCovered() async {
        let actor = FakeActor()
        let planner = FakePlanner([.confirm(Self.summary), .perform(.press(1)), .perform(.press(1))])
        let harness = visionHarness(planner: planner, actor: actor, confirm: true)
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.count == 3)
        #expect(actor.performed == [.press(1), .press(1)])
    }

    @Test("Denied → the planner is told; its approval is not granted, so the action still asks (and is denied)")
    func denied() async {
        let actor = FakeActor()
        let planner = FakePlanner([.confirm(Self.summary), .perform(.press(1))])
        let harness = visionHarness(planner: planner, actor: actor, confirm: false)
        await harness.run(Sample.modelUtterance)
        #expect(planner.confirmations == [.denied])
        #expect(harness.events.skips.contains(Messages.plannerNotConfirmed(timedOut: false)))
        #expect(actor.performed.isEmpty)
        #expect(harness.journal.details.first??.confirmations.first??.result == .denied)
    }

    @Test("No answer in Kit's 120 s → timedOut, the planner is told")
    func timedOut() async {
        let planner = FakePlanner([.confirm(Self.summary)])
        let harness = visionHarness(planner: planner, confirm: true, hold: true)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { harness.confirmer.entered.isOpen })
        harness.advance(seconds: 121)
        #expect(await eventually { planner.ended.isOpen })
        harness.confirmer.release?.signal()
        #expect(await turnFinished(turn, harness))
        #expect(planner.confirmations == [.timedOut])
        #expect(harness.journal.details.first??.confirmations.first??.result == .timeout)
    }

    @Test("Dry-run: nothing asked, .denied, the would-be question shown and journaled")
    func dryRun() async {
        let handler = ConfirmingHandler(summary: Self.summary)
        let harness = visionHarness(mode: .dryRun, planner: nil, escalation: handler)
        await harness.run(Sample.modelUtterance)
        #expect(handler.answers.current == [.denied])
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.events.skips.contains(Messages.dryRunPlannerConfirmation(Self.summary)))
        #expect(harness.journal.details.first??.confirmations.first??.result == .dryRun)
    }

    @Test("A stop word while the panel is up stops the run: the planner gets .stopped, nothing runs")
    func stopWordDuringPanel() async {
        let actor = FakeActor()
        let planner = FakePlanner([.confirm(Self.summary), .perform(.press(4))])
        let harness = visionHarness(planner: planner, actor: actor, confirm: true, hold: true)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { harness.confirmer.entered.isOpen })
        await harness.session.handle(utterance: "stop")
        #expect(await eventually { planner.ended.isOpen })
        harness.confirmer.release?.signal()
        #expect(await turnFinished(turn, harness))
        #expect(planner.confirmations == [.stopped])
        #expect(actor.performed.isEmpty)
    }
}

@Suite("A planner run that ends before the request is done")
struct PlannerEndingTests {
    @Test("No reply after two actions (a silent stop): a visible line with the count, «continua» resumes")
    func endedWithoutReply() async throws {
        let planner = FakePlanner(
            [.perform(.clickPoint(x: 230, y: 215)), .perform(.wait(ms: 3_000))],
            outcome: .done(summary: nil), ending: .endedWithoutReply
        )
        let harness = visionHarness(planner: planner)
        await harness.run(Sample.modelUtterance)
        let line = Messages.plannerEndedWithoutReply(performed: 1)
        #expect(harness.events.spoken.last == line)
        #expect(!harness.events.spoken.contains("Fatto."))
        #expect(harness.events.failures.isEmpty)
        let details = try #require(harness.journal.details.first ?? nil)
        #expect(details.ended == "stopped:no-reply")
        #expect(details.reply == line)

        // «continua» goes straight back to the planner, with the note on the stopped turn.
        await harness.run("continua")
        #expect(planner.runs.count == 2)
        #expect(planner.contexts.last??.contains(Messages.memoryNoReply) == true)
    }

    @Test("A planner stop with no text: one line with what happened and the count; with text: the text, then that line (no .failed either way)")
    func stoppedEndings() async throws {
        let reason = "Mi sono fermato: tre risposte di fila senza nessuna azione eseguita."
        let silent = visionHarness(planner: FakePlanner([.perform(.scroll(.down, amount: 2))], outcome: .stopped(reason), ending: .idleTurns))
        await silent.run(Sample.modelUtterance)
        #expect(silent.events.spoken.last == Messages.plannerEndedEarly(reason, performed: 1, resumable: true))
        #expect(silent.events.failures.isEmpty)
        #expect(silent.journal.records.first?.error == reason)
        #expect(silent.journal.details.first??.ended == "stopped:idle-turns")

        let narrated = visionHarness(planner: FakePlanner([], outcome: .stopped(reason), ending: .screenshotLoop, finalText: "Controllo la pagina"))
        await narrated.run(Sample.modelUtterance)
        // Simpler interface: one reply, the model's text first, then Kit's line; never `.failed`.
        #expect(narrated.events.spoken.last == "Controllo la pagina — " + Messages.plannerEndedEarly(reason, performed: 0, resumable: true))
        #expect(narrated.events.failures.isEmpty)
        #expect(narrated.journal.records.first?.error == reason)
    }

    @Test("A refusal is not resumable: no «continua» hint")
    func refusedNotResumable() async {
        let message = "Il modello ha rifiutato la richiesta."
        let harness = visionHarness(planner: FakePlanner([], outcome: .failed(message), ending: .refused))
        await harness.run(Sample.modelUtterance)
        let line = harness.events.spoken.last ?? ""
        #expect(line.contains(message) && !line.contains("continua"))
    }

    @Test("Every ending leaves a visible line", arguments: [
        PlannerEnding.endedWithoutReply, .truncated, .paused, .refused, .contextFull, .unexpectedStop, .idleTurns, .screenshotLoop,
        .stillWaiting, .twoDenials, .unreachable,
    ])
    func everyEndingVisible(_ ending: PlannerEnding) async {
        let outcome: PlannerOutcome = ending == .endedWithoutReply ? .done(summary: nil) : .stopped("Mi sono fermato.")
        let harness = visionHarness(planner: FakePlanner([], outcome: outcome, ending: ending))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.spoken.count >= 2)   // «Guardo lo schermo.» and the line
        #expect(harness.events.spoken.last != plannerStart)
        #expect(harness.journal.details.first??.ended == PlannerEnded.name(for: ending))
    }

    @Test("ended: done, asked, a Kit limit, dry-run; other routes have none")
    func endedValues() async {
        let done = visionHarness(planner: FakePlanner(outcome: .done(summary: "Fatto tutto."), ending: .replied))
        await done.run(Sample.modelUtterance)
        #expect(done.journal.details.first??.ended == "done")

        let asked = visionHarness(planner: FakePlanner(outcome: .ask("Quale?")))
        await asked.run(Sample.modelUtterance)
        #expect(asked.journal.details.first??.ended == "asked")

        let meter = CostMeter()
        let scroll = FakePlanner.Step.perform(.scroll(.down, amount: 1))
        let limited = visionHarness(planner: FakePlanner([scroll, .spend(sonnetSpend(usd: 0.6)), scroll], meter: meter), limits: halfDollar, costMeter: meter)
        await limited.run(Sample.modelUtterance)
        #expect(limited.journal.details.first??.ended == "limit:spend")

        // Dry-run runs the planner as a guide («Guida»): it ends like any planner run.
        let dry = visionHarness(mode: .dryRun, planner: FakePlanner())
        await dry.run(Sample.modelUtterance)
        #expect(dry.journal.details.first??.ended == "done")
        #expect(dry.journal.details.first??.guided == true)

        let executor = Harness(mode: .act, executor: FakeExecutor(lines: ["press #4"]))
        await executor.run(Sample.modelUtterance)
        #expect(executor.journal.details.first??.ended == nil)
    }
}
