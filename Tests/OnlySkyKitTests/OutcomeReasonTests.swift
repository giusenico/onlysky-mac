// The journal says why an action was not performed (`outcomeReasons`, one per outcome: a fixed code plus the visible message).
// The screenshot-reference check and the slow-decider re-check compare what the action depends on: app only for a point click, a
// scroll and a ⌘/⌃ chord; app and focused element for Return, Tab, plain keys and focused typing.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

enum BrowserSample {
    static let newTab = Action.key(KeyChord(modifiers: [.cmd], key: "t"))
    static let nextTab = Action.key(KeyChord(modifiers: [.ctrl], key: "tab"))
    static let returnKey = Action.key(KeyChord(modifiers: [], key: "return"))

    /// The planner's elements with nothing focused, plus `extra`.
    static func page(
        _ extra: [UIElement] = [], title: String = "YouTube", app: String = "Google Chrome",
        bundleID: String = "com.google.Chrome", takenAt: TimeInterval
    ) -> UISnapshot {
        let unfocused = PlannerSample.elements.map { item in
            UIElement(id: item.id, role: item.role, label: item.label, value: item.value, frame: item.frame,
                      enabled: item.enabled, focused: false, secure: item.secure)
        }
        return Sample.snapshot(app: app, bundleID: bundleID, title: title, elements: unfocused + extra, takenAt: takenAt)
    }

    /// The page's web area, focused (Chrome moves focus there while a page loads).
    static let webArea = element(5, "AXWebArea", "YouTube", x: 0, y: 80, width: 1280, height: 700, focused: true)

    /// No focus at the turn and at the screenshot; the web area focused right before the action.
    static var focusAppears: [UISnapshot] {
        [page(takenAt: 1_000), page(takenAt: 2_000), page([webArea], takenAt: 3_000)]
    }
}

@Suite("Why an action was not performed")
struct OutcomeReasonTests {
    // MARK: - Helpers

    /// The last record's reasons, checked to be one per outcome.
    private func reasons(_ harness: Harness, sourceLocation: SourceLocation = #_sourceLocation) -> [String] {
        guard let record = harness.journal.records.last, let reasons = harness.journal.reasons.last ?? nil else {
            Issue.record("no record with outcome reasons", sourceLocation: sourceLocation)
            return []
        }
        #expect(reasons.count == record.outcomes.count, "reasons \(reasons) vs outcomes \(record.outcomes)", sourceLocation: sourceLocation)
        return reasons
    }

    private func outcomes(_ harness: Harness) -> [String] {
        harness.journal.records.last?.outcomes ?? []
    }

    // MARK: - Entries

    @Test("An entry is «code: message», the message clipped to 200 characters; actor-stale is the code alone")
    func entryFormat() {
        #expect(OutcomeReason.elementMissing.entry("riga saltata") == "element-missing: riga saltata")
        #expect(OutcomeReason.actorStale.entry(nil) == "actor-stale")
        let long = OutcomeReason.denied.entry(String(repeating: "x", count: 300))
        #expect(long.hasPrefix("denied: xxx"))
        #expect(long.count - "denied: ".count == 200)
        #expect(OutcomeReason.allCases.map(\.rawValue) == [
            "screen-changed-since-screenshot", "element-changed", "element-missing", "focus-changed-during-check",
            "actor-stale", "changed-after-approval", "changed-after-confirmation", "excluded-app", "secure-input",
            "not-frontmost", "screen-unreadable", "denied", "confirmation-denied", "confirmation-timeout",
            "look-only", "owner-spoke", "not-their-words", "elsewhere",
        ])
    }

    @Test("Performed and dry-run outcomes carry an empty reason")
    func emptyReasons() async {
        let acting = Harness(mode: .act, executor: FakeExecutor(lines: ["press #3", "press #4"]))
        await acting.run(Sample.modelUtterance)
        #expect(outcomes(acting) == ["ok", "ok"])
        #expect(reasons(acting) == ["", ""])

        let dry = Harness(mode: .dryRun, executor: FakeExecutor(lines: ["press #3"]))
        await dry.run(Sample.modelUtterance)
        #expect(outcomes(dry) == ["dryRun"])
        #expect(reasons(dry) == [""])
    }

    // MARK: - Stale

    @Test("screen-changed-since-screenshot: the focus moved between the screenshot and `key return`")
    func screenChangedReason() async {
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), FocusSample.dialog])
        let harness = plannerHarness(planner: FakePlanner([.capture, .perform(FocusSample.returnKey)]), reader: reader, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(outcomes(harness) == ["staleTarget"])
        #expect(reasons(harness) == ["screen-changed-since-screenshot: \(Messages.screenChangedSinceScreenshot)"])
    }

    @Test("element-changed: `#N` is another element in the fresh table")
    func elementChangedReason() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let renumbered = Sample.snapshot(
            elements: [element(1, "AXButton", "Nuovo banner", x: 500, y: 500, width: 80, height: 30)]
                + Sample.elements.map { item in
                    UIElement(id: item.id + 1, role: item.role, label: item.label, value: item.value, frame: item.frame,
                              enabled: item.enabled, focused: item.focused, secure: item.secure)
                },
            takenAt: 2_000
        )
        let executor = SlowExecutor(scripts: [["press #3"], ["done"]], clock: clock, seconds: 1.5)
        let harness = Harness(mode: .act, reader: FakeReader(sequence: [Sample.snapshot(), renumbered]), executor: executor, clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(outcomes(harness) == ["staleTarget"])
        #expect(reasons(harness) == ["element-changed: \(Messages.changedElement(3))"])
    }

    @Test("element-missing: `#N` not in the table → a «skipped» entry (it had none), the next line still runs")
    func elementMissingReason() async {
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #99", "press #3"]))
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.journal.records.last?.actions == ["press #99", "press #3"])
        #expect(outcomes(harness) == ["skipped", "ok"])
        #expect(reasons(harness) == ["element-missing: \(Messages.missingElement(99))", ""])
    }

    @Test("focus-changed-during-check: the focus moved while a slow decider answered")
    func focusChangedReason() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let reader = FakeReader(sequence: [Sample.snapshot(), PointApprovalTests.messageFocused])
        let executor = FakeExecutor([[.text("type \"ciao\"")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor, scorer: PointApprovalTests.SlowScorer(clock: clock), clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(outcomes(harness) == ["staleTarget"])
        #expect(reasons(harness) == ["focus-changed-during-check: \(Messages.focusChangedBeforeAction)"])
    }

    @Test("actor-stale: the platform answered stale and gave no reason: the code alone")
    func actorStaleReason() async {
        let actor = FakeActor { action, _ in action == .press(3) ? .staleTarget : .ok }
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor([[.text("press #3")], [.text("done")]]))
        await harness.run(Sample.modelUtterance)

        #expect(outcomes(harness) == ["staleTarget"])
        #expect(reasons(harness) == ["actor-stale"])
    }

    @Test("actor-stale: why the platform refused goes with the code")
    func actorStaleWhy() async {
        let actor = FakeActor { action, _ in action == .press(3) ? .staleTarget : .ok }
        actor.refusal.withLock { $0 = "point: unreadable" }
        let harness = Harness(mode: .act, actor: actor, executor: FakeExecutor([[.text("press #3")], [.text("done")]]))
        await harness.run(Sample.modelUtterance)

        #expect(reasons(harness) == ["actor-stale: point: unreadable"])
    }

    // MARK: - After a confirmation

    @Test("changed-after-approval: the conversation switched behind the panel, or the platform answered stale after it")
    func changedAfterApprovalReason() async {
        let switched = Harness(
            mode: .act,
            reader: FakeReader(sequence: [PointApprovalTests.titled("Chat con Anna", takenAt: 1_000), PointApprovalTests.titled("Chat con Marco", takenAt: 2_000)]),
            executor: FakeExecutor(lines: ["type \"ciao\""]), confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await switched.run(Sample.modelUtterance)
        #expect(outcomes(switched) == ["denied: \(Messages.changedAfterApproval)"])
        #expect(reasons(switched) == ["changed-after-approval: \(Messages.changedAfterApproval)"])

        let actor = FakeActor { _, _ in .staleTarget }
        let platform = Harness(mode: .act, actor: actor, confirm: true)
        await platform.run("clicca Invia")
        #expect(actor.performed == [.press(5)])
        #expect(outcomes(platform) == ["denied: \(Messages.changedAfterApproval)"])
        #expect(reasons(platform) == ["changed-after-approval: \(Messages.changedAfterApproval)"])
    }

    @Test("changed-after-confirmation: approved, but the re-check asks for another confirmation")
    func changedAfterConfirmationReason() async {
        let changed = PlannerSample.snapshot(elements: PlannerSample.elements.map { item in
            item.id == 4 ? element(4, "AXButton", "Salva", x: 200, y: 200, width: 80, height: 30, value: "Elimina tutto") : item
        }, takenAt: 4_000)
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), PlannerSample.snapshot(takenAt: 3_000), changed])
        let harness = plannerHarness(
            planner: FakePlanner([.capture, .perform(PlannerSample.onSalva)]), reader: reader, confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await harness.run(Sample.modelUtterance)

        let entries = reasons(harness)
        #expect(entries.count == 1)
        #expect(entries.first?.hasPrefix("changed-after-confirmation: Dopo la conferma l'azione richiede un'altra verifica") == true)
        #expect(outcomes(harness).first?.hasPrefix("denied: Dopo la conferma") == true)
    }

    @Test("denied after the panel: the re-check finds a denied label on the approved element")
    func deniedAfterConfirmationReason() async {
        let changed = PlannerSample.snapshot(elements: PlannerSample.elements.map { item in
            item.id == 4 ? element(4, "AXButton", "Salva", x: 200, y: 200, width: 80, height: 30, value: "Svuota il cestino") : item
        }, takenAt: 4_000)
        let reader = FakeReader(sequence: [PlannerSample.snapshot(), PlannerSample.snapshot(takenAt: 2_000), PlannerSample.snapshot(takenAt: 3_000), changed])
        let harness = plannerHarness(
            planner: FakePlanner([.capture, .perform(PlannerSample.onSalva)]), reader: reader, confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        let reason = harness.events.denials.last?.1 ?? ""
        #expect(reason.hasPrefix("azione vietata"))
        #expect(outcomes(harness) == ["denied: \(reason)"])
        #expect(reasons(harness) == ["denied: \(reason)"])
    }

    @Test("not-frontmost: the app never came back after the confirmation → a «skipped» entry")
    func notFrontmostReason() async {
        let panel = Sample.snapshot(app: "OnlySky", bundleID: "local.onlysky.app", elements: [], takenAt: 1_500)
        let reader = FakeReader { index in index == 0 ? Sample.snapshot() : panel }
        let harness = Harness(mode: .act, reader: reader, confirm: true)
        await harness.run("clicca Invia")

        #expect(harness.actor.performed.isEmpty)
        let failure = harness.events.failures.last ?? ""
        #expect(failure.contains("non è tornata in primo piano"))
        #expect(harness.journal.records.last?.actions == ["press #5"])
        #expect(outcomes(harness) == ["skipped"])
        #expect(reasons(harness) == ["not-frontmost: \(failure)"])
    }

    // MARK: - Excluded app, secure input, unreadable screen

    @Test("excluded-app: the frontmost app became excluded mid-run → a «skipped» entry; a `type` text is redacted")
    func excludedAppReason() async {
        let excluded = ExcludedAppTests.excluded(Sample.elements, takenAt: 2_000)
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [Sample.snapshot(), excluded]),
            executor: FakeExecutor(lines: ["press #3", "type \"segreto\""])
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.press(3)])
        #expect(harness.journal.records.last?.actions == ["press #3", "type <redacted>"])
        #expect(outcomes(harness) == ["ok", "skipped"])
        #expect(reasons(harness) == ["", "excluded-app: \(Messages.excludedApp)"])
    }

    @Test("secure-input: before the gate, refused by the platform, and turned on while the panel was up")
    func secureInputReasons() async {
        let before = Harness(mode: .act, secureInput: SecureInputTests.on)
        await before.run("scorri giù")
        #expect(outcomes(before) == ["skipped"])
        #expect(reasons(before) == ["secure-input: \(Messages.secureInputOn)"])

        let actor = FakeActor { action, _ in action == .press(4) ? .failed(SecureInputProbe.refusalMessage) : .ok }
        let refused = Harness(mode: .act, actor: actor, executor: FakeExecutor(lines: ["press #3", "press #4", "press #5"]))
        await refused.run(Sample.modelUtterance)
        #expect(outcomes(refused) == ["ok", "failed: \(SecureInputProbe.refusalMessage)"])
        #expect(reasons(refused) == ["", "secure-input: \(Messages.secureInputOn)"])

        let probes = Locked(0)
        let probe = SecureInputProbe { probes.withLock { count in count += 1; return count > 1 } }
        let duringPanel = Harness(mode: .act, confirm: true, secureInput: probe)
        await duringPanel.run("clicca Invia")
        #expect(duringPanel.actor.performed.isEmpty)
        #expect(outcomes(duringPanel) == ["skipped"])
        #expect(reasons(duringPanel) == ["secure-input: \(Messages.secureInputOn)"])
    }

    @Test("screen-unreadable: an input action without a readable screen → a «skipped» entry")
    func screenUnreadableReason() async {
        let harness = Harness(mode: .act, reader: FakeReader(error: PlatformError.permissionMissing(.accessibility)))
        await harness.run("scorri giù")

        let failure = harness.events.failures.last ?? ""
        #expect(harness.actor.performed.isEmpty)
        #expect(outcomes(harness) == ["skipped"])
        // The visible message is longer than 200 characters: the entry keeps its first 199 and an ellipsis.
        #expect(failure.count > OutcomeReason.maxMessageLength)
        #expect(reasons(harness) == ["screen-unreadable: \(failure.prefix(OutcomeReason.maxMessageLength - 1))…"])
    }

    // MARK: - Denials

    @Test("denied: the gate refused; the reason is the one shown")
    func deniedReason() async {
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["type #2 \"segreto\""]))
        await harness.run(Sample.modelUtterance)

        #expect(outcomes(harness) == ["denied: digitazione in un campo password"])
        #expect(reasons(harness) == ["denied: digitazione in un campo password"])
    }

    @Test("confirmation-denied: the user said no")
    func confirmationDeniedReason() async {
        let harness = Harness(mode: .act, confirm: false)
        await harness.run("clicca Invia")

        let note = harness.events.denials.first?.1 ?? ""
        #expect(note.hasPrefix("non confermata"))
        #expect(outcomes(harness) == ["denied: \(note)"])
        #expect(reasons(harness) == ["confirmation-denied: \(note)"])
    }

    @Test("confirmation-timeout: nobody answered within 120 s")
    func confirmationTimeoutReason() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["press #5"]), clock: clock, holdConfirmation: true)
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await harness.confirmer.entered.wait()
        clock.withLock { $0 = $0.addingTimeInterval(121) }
        let ended = await eventually { harness.session.state != .awaitingConfirmation }
        if !ended { harness.confirmer.release?.signal() }
        await turn.value
        _ = await harness.events.waitForTurns(1)

        let note = Messages.notConfirmed(Messages.confirmationTimedOut)
        #expect(outcomes(harness) == ["denied: \(note)"])
        #expect(reasons(harness) == ["confirmation-timeout: \(note)"])
    }

    // MARK: - The screenshot-reference check

    @Test("Same app: the reference check compares the focus only for actions that depend on it")
    func sameScreenByAction() {
        let shot = BrowserSample.page(takenAt: 1_000)
        let focused = BrowserSample.page([BrowserSample.webArea], takenAt: 2_000)
        let otherApp = BrowserSample.page([BrowserSample.webArea], app: "Safari", bundleID: "com.apple.Safari", takenAt: 2_000)
        let appOnly: [Action] = [
            BrowserSample.newTab, BrowserSample.nextTab, .key(KeyChord(modifiers: [.cmd, .shift], key: "t")),
            .key(KeyChord(modifiers: [.cmd], key: "return")), PlannerSample.onSalva, .scroll(.down, amount: 2),
        ]
        for action in appOnly {
            #expect(TurnRun.sameScreen(shot, focused, for: action), "\(action)")
            #expect(!TurnRun.sameScreen(shot, otherApp, for: action), "\(action)")
        }
        let focusBound: [Action] = [
            BrowserSample.returnKey, .key(KeyChord(modifiers: [], key: "tab")), .key(KeyChord(modifiers: [], key: "space")),
            .key(KeyChord(modifiers: [.shift], key: "a")), .key(KeyChord(modifiers: [.alt], key: "left")),
            .type(element: nil, text: "ciao"), .press(4), .type(element: 2, text: "ciao"),
        ]
        for action in focusBound {
            #expect(!TurnRun.sameScreen(shot, focused, for: action), "\(action)")
            #expect(TurnRun.sameScreen(shot, BrowserSample.page(takenAt: 2_000), for: action), "\(action)")
        }
    }

    @Test("Screenshot without focus, then focus on the web area: `key cmd+t` is performed, `key return` is stale")
    func focusAppearsOnWebArea() async {
        let chord = plannerHarness(planner: FakePlanner([.capture, .perform(BrowserSample.newTab)]), reader: FakeReader(sequence: BrowserSample.focusAppears))
        await chord.run(Sample.modelUtterance)
        #expect(chord.actor.performed == [BrowserSample.newTab])
        #expect(chord.actor.snapshots == [BrowserSample.focusAppears[2]])
        #expect(chord.events.skips.isEmpty)
        #expect(reasons(chord) == [""])

        let planner = FakePlanner([.capture, .perform(BrowserSample.returnKey)])
        let plain = plannerHarness(planner: planner, reader: FakeReader(sequence: BrowserSample.focusAppears))
        await plain.run(Sample.modelUtterance)
        #expect(plain.actor.performed.isEmpty)
        #expect(planner.results == [.performed(.staleTarget)])
        #expect(plain.events.skips == [Messages.screenChangedSinceScreenshot])
        #expect(reasons(plain) == ["screen-changed-since-screenshot: \(Messages.screenChangedSinceScreenshot)"])
    }

    @Test("A ⌃ chord, a point click and a scroll need the same app only; focused typing still needs the same focus")
    func otherClassesAgainstTheReference() async {
        for action in [BrowserSample.nextTab, PlannerSample.onSalva, Action.scroll(.down, amount: 2)] {
            let harness = plannerHarness(planner: FakePlanner([.capture, .perform(action)]), reader: FakeReader(sequence: BrowserSample.focusAppears))
            await harness.run(Sample.modelUtterance)
            #expect(harness.actor.performed == [action], "\(action)")
            #expect(harness.events.skips.isEmpty, "\(action)")
        }

        let typing = Action.type(element: nil, text: "ciao")
        let planner = FakePlanner([.capture, .perform(typing)])
        let harness = plannerHarness(planner: planner, reader: FakeReader(sequence: BrowserSample.focusAppears))
        await harness.run(Sample.modelUtterance)
        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results == [.performed(.staleTarget)])
    }

    @Test("Another app in front between the screenshot and `key cmd+t` → stale, nothing performed")
    func chordInAnotherApp() async {
        let safari = BrowserSample.page(app: "Safari", bundleID: "com.apple.Safari", takenAt: 3_000)
        let reader = FakeReader(sequence: [BrowserSample.page(takenAt: 1_000), BrowserSample.page(takenAt: 2_000), safari])
        let planner = FakePlanner([.capture, .perform(BrowserSample.newTab)])
        let harness = plannerHarness(planner: planner, reader: reader)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(planner.results == [.performed(.staleTarget)])
        #expect(reasons(harness) == ["screen-changed-since-screenshot: \(Messages.screenChangedSinceScreenshot)"])
    }

    // MARK: - The re-check after a slow decider

    @Test("Slow decider, page loading (title and focus changed): `key cmd+t` performed on the fresh table")
    func chordAfterSlowDecider() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let loading = Sample.snapshot(title: "Caricamento…", takenAt: 1_000)
        let loaded = Sample.snapshot(title: "YouTube", elements: PointApprovalTests.messageFocused.elements, takenAt: 2_000)
        let reader = FakeReader(sequence: [loading, loaded])
        let scorer = PointApprovalTests.SlowScorer(clock: clock)
        let harness = Harness(mode: .act, reader: reader, executor: FakeExecutor(lines: ["key cmd+t"]), scorer: scorer, clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(scorer.calls == 1)
        #expect(reader.calls == 2)
        #expect(harness.actor.performed == [BrowserSample.newTab])
        #expect(harness.actor.snapshots == [loaded])
        #expect(harness.events.skips.isEmpty)
    }

    @Test("Slow decider: `key return` with only the window title changed is still stale (a switched conversation)")
    func returnAfterSlowDeciderTitleChanged() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let reader = FakeReader(sequence: [PointApprovalTests.titled("Chat con Anna", takenAt: 1_000), PointApprovalTests.titled("Chat con Marco", takenAt: 2_000)])
        let executor = FakeExecutor([[.text("key return")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor, scorer: PointApprovalTests.SlowScorer(clock: clock), clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.skips.contains(Messages.focusChangedBeforeAction))
        #expect(reasons(harness).first == "focus-changed-during-check: \(Messages.focusChangedBeforeAction)")
    }

    @Test("Slow decider: another app in front before `key cmd+t` → not performed (focus-changed-during-check)")
    func chordAfterSlowDeciderOtherApp() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let notes = Sample.snapshot(app: "Note", bundleID: "com.apple.Notes", takenAt: 2_000)
        let reader = FakeReader(sequence: [Sample.snapshot(), notes])
        let executor = FakeExecutor([[.text("key cmd+t")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor, scorer: PointApprovalTests.SlowScorer(clock: clock), clock: clock)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed.isEmpty)
        #expect(reasons(harness).first == "focus-changed-during-check: \(Messages.focusChangedBeforeAction)")
    }

    @Test("Slow decider: a ⌘ chord is judged again on the fresh focus (⌘V onto a password field that took focus → denied)")
    func chordRejudgedOnFreshFocus() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let passwordFocused = Sample.snapshot(elements: Sample.elements.map { item in
            UIElement(id: item.id, role: item.role, label: item.label, value: item.value, frame: item.frame,
                      enabled: item.enabled, focused: item.id == 2, secure: item.secure)
        }, takenAt: 2_000)
        let reader = FakeReader(sequence: [Sample.snapshot(), passwordFocused])
        let executor = FakeExecutor([[.text("key cmd+v")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor, scorer: PointApprovalTests.SlowScorer(clock: clock), clock: clock)
        await harness.run("incolla qui il testo copiato")

        #expect(harness.actor.performed.isEmpty)
    }
}

@Suite("A text written in a messaging app, then a click on something the app does not describe")
struct UndescribedSendTests {
    private func run(_ steps: [Action], field: String = "Messaggio", confirm: Bool = false) async -> Harness {
        let elements = [element(1, "AXTextField", field, x: 300, y: 700, width: 400, height: 24, focused: true)]
        let table = UISnapshot(appName: "Telegram", bundleID: "ru.keepcoder.Telegram", windowTitle: "Luca", elements: elements,
                               takenAt: Date(timeIntervalSince1970: 1_000))
        let planner = FakePlanner([.capture] + steps.map { .perform($0) })
        let harness = Harness(
            mode: .act, reader: FakeReader(table), confirm: confirm, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)
        return harness
    }

    private let write = Action.type(element: nil, text: "arrivo tardi")
    private let click = Action.clickPoint(x: 1_100, y: 710)

    @Test("asked before the first click; once approved, the text is gone and the next click is free")
    func asked() async {
        let refused = await run([write, click])
        #expect(refused.confirmer.asked.map(\.action) == [click])
        #expect(refused.actor.performed == [write])
        let approved = await run([write, click, click], confirm: true)
        #expect(approved.confirmer.asked.count == 1)
        #expect(approved.actor.performed == [write, click, click])
    }

    @Test("a wait in between changes nothing; with nothing written, or written in the search, it is not asked")
    func others() async {
        #expect(await run([write, .wait(ms: 100), click]).confirmer.asked.count == 1)
        #expect(await run([click]).confirmer.asked.isEmpty)
        #expect(await run([write, click], field: "Cerca").confirmer.asked.isEmpty)
    }
}
