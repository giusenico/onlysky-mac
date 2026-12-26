// «Cerca pasta in questa pagina»: where the words are typed, and where they are not.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let relaxed = SafetyGate(policy: SafetyPolicy(excludedBundleIDs: ["com.example.vault"], profile: .relaxed))
private let find = Action.key(KeyChord(modifiers: [.cmd], key: "f"))
private let pasta = Action.type(element: nil, text: "pasta")
private func handler(_ planner: FakePlanner) -> PlannerEscalation { testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())) }
private func field(_ role: String, _ label: String, x: Int = 100, y: Int = 100) -> UIElement {
    UIElement(id: 9, role: role, label: label, value: nil, frame: CGRect(x: x, y: y, width: 200, height: 24), enabled: true, focused: true, secure: false)
}

@Suite("Words found in the page")
struct FindRunTests {
    private static let chat = field("AXTextArea", "Scrivi un messaggio", y: 600)

    /// `after`: what has the cursor once ⌘F is pressed, `lateMs` later.
    private func run(_ said: String = "Cerca pasta in questa pagina", before: UIElement? = chat, after: UIElement?, lateMs: Int = 0, hasPlanner: Bool = true) async -> (Harness, FakePlanner) {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let pressedAt = Locked<Date?>(nil)
        let planner = FakePlanner([], outcome: .done(summary: "Trovata."))
        let harness = Harness(
            mode: .act,
            reader: FakeReader { _ in
                let isThere = pressedAt.current.map { clock.current.timeIntervalSince($0) * 1_000 >= Double(lateMs) } == true
                return PlannerSample.snapshot(app: "Safari", bundleID: "com.apple.Safari", elements: ((isThere ? after : before).map { [$0] } ?? []) + [PlannerSample.elements[2], PlannerSample.elements[3]])
            },
            actor: FakeActor(resolving: { action, _ in
                if action == find { pressedAt.withLock { $0 = clock.current } }
                return .ok
            }),
            gate: relaxed, escalation: hasPlanner ? handler(planner) : nil, clock: clock, capturer: FakeCapturer(frame: PlannerSample.frame), screen: FakeScreen(clock: clock, takesMs: 20)
        )
        await harness.run(said, advancingAfter: 0)
        return (harness, planner)
    }

    @Test("⌘F, then the words where the cursor is seen, and no Return", arguments: [
        field("AXSearchField", ""), field("AXTextField", "Trova"), field("AXTextField", "Find in page"), field("AXTextField", "Testo da trovare", x: 700, y: 20),
    ])
    func types(_ after: UIElement) async {
        for (before, lateMs) in [(Self.chat, 0), (Self.chat, 300)] {
            let (harness, planner) = await run(before: before, after: after, lateMs: lateMs)
            #expect(harness.actor.performed == [find, pasta])
            #expect(planner.runs.isEmpty && harness.confirmer.asked.isEmpty && harness.events.failures.isEmpty)
        }
    }

    @Test("In English too, and with nothing holding the cursor before")
    func english() async {
        let (harness, _) = await run("Find pasta on this page", before: nil, after: field("AXTextField", "Find"))
        #expect(harness.actor.performed == [find, pasta])
    }

    @Test("The cursor stayed where it was, went to the address, to a password or nowhere: nothing is typed, the planner goes on", arguments: [
        chat, nil, field("AXTextField", "Indirizzo e ricerca"), field("AXButton", "Trova"),
        UIElement(id: 9, role: "AXTextField", label: "Trova", value: nil, frame: CGRect(x: 1, y: 1, width: 9, height: 9), enabled: true, focused: true, secure: true),
    ])
    func unseen(_ after: UIElement?) async throws {
        let (harness, planner) = await run(after: after)
        #expect(harness.actor.performed == [find])
        #expect(planner.runs.map(\.goal) == ["Cerca pasta in questa pagina"])
        #expect(try #require(planner.alreadyDone.first ?? nil).contains("«pasta»"))
        let (alone, _) = await run(after: after, hasPlanner: false)
        #expect(alone.actor.performed == [find] && alone.events.failures == [Messages.findFieldUnknown])
    }

    @Test("A page's own search field that had the cursor all along is not the one of ⌘F")
    func ownSearch() async {
        let own = field("AXSearchField", "Cerca nel sito")
        let (harness, planner) = await run(before: own, after: own)
        #expect(harness.actor.performed == [find] && planner.runs.count == 1)
    }
}
