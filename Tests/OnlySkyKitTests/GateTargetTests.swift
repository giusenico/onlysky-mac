// The target Kit passes to the safety gate (focused element, hit-test, #N from the table).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Safety gate target")
struct GateTargetTests {
    private func run(_ line: String, mode: ExecutionMode = .act) async -> (Harness, FakeScorer) {
        let scorer = FakeScorer(risk: 0.0)
        let harness = Harness(mode: mode, executor: FakeExecutor(lines: [line]), scorer: scorer)
        await harness.run(Sample.modelUtterance)
        return (harness, scorer)
    }

    @Test("key return: the target is the focused element")
    func keyReturnUsesFocused() async {
        let (harness, scorer) = await run("key return")
        #expect(scorer.received.map(\.target?.id) == [6])
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [], key: "return"))])
    }

    @Test("type \"x\" without an element: the target is the focused element")
    func typeWithoutElementUsesFocused() async {
        let (harness, scorer) = await run("type \"x\"")
        #expect(scorer.received.map(\.target?.id) == [6])
        #expect(harness.actor.performed == [.type(element: nil, text: "x")])
    }

    @Test("click x y (from the planner hook): the target is the smallest element containing the point")
    func clickPointHitTest() async {
        let scorer = FakeScorer(risk: 0.0)
        let hook = FakeEscalation(performing: [.clickPoint(x: 30, y: 25)])
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["escalate"]), scorer: scorer, escalation: hook)
        await harness.run(Sample.modelUtterance)
        // #1 Avanti (10,10 80x30) and #7 the whole window both contain (30,25): the smaller one wins.
        #expect(scorer.received.map(\.target?.id) == [1])
        #expect(harness.actor.performed == [.clickPoint(x: 30, y: 25)])
    }

    @Test("click x y from the executor is refused: reserved for the planner")
    func executorClickPointRefused() async {
        let (harness, scorer) = await run("click 30 25")
        #expect(scorer.received.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.willPerform.isEmpty)
        #expect(harness.events.skips.contains { $0.contains("riservati al planner") })
    }

    // MARK: - Activation keys with nothing focused

    private var unfocused: UISnapshot {
        Sample.snapshot(elements: Sample.elements.map {
            UIElement(id: $0.id, role: $0.role, label: $0.label, value: $0.value, frame: $0.frame,
                      enabled: $0.enabled, focused: false, secure: $0.secure)
        })
    }

    @Test("key return with no focused element: one confirmation (the gate's own, even with a decider scoring 0); denied → not performed")
    func activationKeyWithoutFocusAsks() async {
        let harness = Harness(mode: .act, reader: FakeReader(unfocused), executor: FakeExecutor(lines: ["key return"]), confirm: false, scorer: FakeScorer(risk: 0.0))
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.reason) == ["tasto di attivazione senza elemento a fuoco noto"])
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.count == 1)
    }

    @Test("key space with no focused element, approved → performed once")
    func activationKeyWithoutFocusApproved() async {
        let harness = Harness(mode: .act, reader: FakeReader(unfocused), executor: FakeExecutor(lines: ["key space"]), confirm: true)
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.map(\.reason) == ["tasto di attivazione senza elemento a fuoco noto"])
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [], key: "space"))])
    }

    @Test("Other keys with no focused element, and return with a focused one, ask nothing")
    func otherKeysDoNotAsk() async {
        let harness = Harness(mode: .act, reader: FakeReader(unfocused), executor: FakeExecutor(lines: ["key tab"]))
        await harness.run(Sample.modelUtterance)
        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [], key: "tab"))])

        let (focused, _) = await run("key return")
        #expect(focused.confirmer.asked.isEmpty)
    }

    @Test("Dry-run shows the confirmation that would be asked for")
    func activationKeyDryRun() async {
        let harness = Harness(mode: .dryRun, reader: FakeReader(unfocused), executor: FakeExecutor(lines: ["key return"]))
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.isEmpty)
        #expect(harness.events.skips.contains("Guida: richiederebbe conferma — tasto di attivazione senza elemento a fuoco noto"))
    }

    @Test("press #3: the target is element 3 of the table")
    func pressUsesElement() async {
        let (_, scorer) = await run("press #3")
        #expect(scorer.received.map(\.target?.id) == [3])
    }

    @Test("press #999 (absent): skipped, no gate call that allows it, no perform")
    func absentElementSkipped() async {
        let (harness, scorer) = await run("press #999")
        #expect(scorer.received.isEmpty)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.willPerform.isEmpty)
        #expect(harness.events.skips.contains { $0.contains("#999") })
    }

    @Test("Resolver: no focused element → nil target; point outside every element → nil")
    func resolverNilCases() {
        let unfocused = Sample.snapshot(elements: Sample.elements.map {
            UIElement(id: $0.id, role: $0.role, label: $0.label, value: $0.value, frame: $0.frame,
                      enabled: $0.enabled, focused: false, secure: $0.secure)
        })
        #expect(TargetResolver.resolve(.key(KeyChord(modifiers: [], key: "return")), in: unfocused, modelSnapshot: nil) == .target(nil))
        #expect(TargetResolver.hitTest(x: 5_000, y: 5_000, in: Sample.snapshot()) == nil)
        #expect(TargetResolver.resolve(.press(999), in: Sample.snapshot(), modelSnapshot: nil) == .missing(999))
        #expect(TargetResolver.resolve(.scroll(.down, amount: 3), in: Sample.snapshot(), modelSnapshot: nil) == .target(nil))
    }

    @Test("Resolver: #N re-resolved against a newer snapshot by role and label")
    func resolverStaleRule() {
        let model = Sample.snapshot()
        let same = Sample.snapshot(takenAt: 2_000)
        let renamed = Sample.snapshot(replacing: element(3, "AXButton", "Elimina", x: 100, y: 10, width: 80, height: 30), takenAt: 3_000)
        let moved = Sample.snapshot(replacing: element(3, "AXButton", "Salva", x: 400, y: 400, width: 80, height: 30), takenAt: 4_000)

        #expect(TargetResolver.resolve(.press(3), in: same, modelSnapshot: model) == .target(same.element(3)))
        #expect(TargetResolver.resolve(.press(3), in: renamed, modelSnapshot: model) == .stale(3))
        // Role, label, secure and enabled decide here; the frame is checked by the actor itself.
        #expect(TargetResolver.resolve(.press(3), in: moved, modelSnapshot: model) == .target(moved.element(3)))
        #expect(TargetResolver.resolve(.press(999), in: same, modelSnapshot: model) == .missing(999))
    }

    @Test("Resolver: a disabled or newly secure element, or a table of another app, is stale")
    func resolverStaleIdentityAndApp() {
        let model = Sample.snapshot()
        let disabled = Sample.snapshot(replacing: element(3, "AXButton", "Salva", x: 100, y: 10, width: 80, height: 30, enabled: false), takenAt: 2_000)
        let secure = Sample.snapshot(replacing: element(6, "AXTextField", "Nome", x: 10, y: 100, width: 300, height: 24, focused: true, secure: true), takenAt: 2_000)
        let otherApp = Sample.snapshot(app: "Safari", bundleID: "com.apple.Safari", takenAt: 3_000)

        #expect(TargetResolver.resolve(.press(3), in: disabled, modelSnapshot: model) == .stale(3))
        #expect(TargetResolver.resolve(.type(element: 6, text: "x"), in: secure, modelSnapshot: model) == .stale(6))
        #expect(TargetResolver.resolve(.press(3), in: otherApp, modelSnapshot: model) == .stale(3))
    }
}
