// N1/N2: what runs after an approval is the element the ring showed. An approved `#N` is performed against
// the APPROVED table (Platform re-reads that row's retained element, or answers stale → denied), while the
// fresh read after the panel closes is the context (same app, not excluded, secure input off, the focused
// element unchanged). The panel outlines nothing for ⌘/⌃ chords.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Approved target: the element the user approved")
struct ApprovedTargetTests {
    /// Sample table whose list rows from #8 are look-alike «Invia» buttons (one per draft), 30 pt apart. The
    /// draft each one belongs to is in `value`, standing for the Accessibility element behind the row (which
    /// the table's role, label and frame cannot tell apart).
    static func drafts(_ names: [String] = ["bozza-1", "bozza-2", "bozza-3"], takenAt: TimeInterval) -> UISnapshot {
        var elements = Sample.elements.filter { $0.id < 8 }
        for (index, name) in names.enumerated() {
            elements.append(element(8 + index, "AXButton", "Invia", x: 10, y: Double(150 + 30 * index), width: 120, height: 24, value: name))
        }
        let rows = names
        let next = 8 + rows.count
        for id in next..<(next + 10) {
            elements.append(element(id, "AXButton", "Voce \(id - next)", x: 400, y: Double(150 + 30 * (id - next)), width: 120, height: 24))
        }
        return Sample.snapshot(elements: elements, takenAt: takenAt)
    }

    /// Platform's lookup, emulated: `#N` names the row of the table it is given; that row's element is acted
    /// on while the live screen still shows it (same draft) within 40 pt, else `.staleTarget`.
    static func platform(live: UISnapshot, actedOn: Locked<[String?]>) -> FakeActor {
        FakeActor(resolving: { action, table in
            guard case .press(let id) = action, let row = table?.element(id) else { return .ok }
            guard let now = live.elements.first(where: { $0.value == row.value && $0.label == row.label }),
                  abs(now.frame.midY - row.frame.midY) <= 40 else { return .staleTarget }
            actedOn.withLock { $0.append(now.value) }
            return .ok
        })
    }

    @Test("A draft inserted above during the wait: #9 acts on the approved draft, never on the neighbour now at #9")
    func rowInsertedAbove() async {
        let approved = Self.drafts(takenAt: 1_000)
        let fresh = Self.drafts(["bozza-0", "bozza-1", "bozza-2", "bozza-3"], takenAt: 2_000)
        // In the fresh table #9 is the neighbour, identical in role, label and frame: no table check can tell.
        #expect(fresh.element(9)?.frame == approved.element(9)?.frame)
        #expect(fresh.element(9)?.value == "bozza-1")
        let actedOn = Locked<[String?]>([])
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [approved, fresh]), actor: Self.platform(live: fresh, actedOn: actedOn),
            executor: FakeExecutor(lines: ["press #9"]), confirm: true
        )
        await harness.run(Sample.modelUtterance)

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed == [.press(9)])
        #expect(harness.actor.snapshots == [approved])
        #expect(actedOn.current == ["bozza-2"])
    }

    @Test("The platform finds the approved element gone or moved too far (stale) → denied, nothing performed, no re-plan")
    func staleAfterApproval() async {
        let approved = Self.drafts(takenAt: 1_000)
        let fresh = Self.drafts(["bozza-0", "bozza-1", "bozza-2", "bozza-3"], takenAt: 2_000)
        let actor = FakeActor { _, _ in .staleTarget }
        let executor = FakeExecutor(lines: ["press #9", "press #10"])
        let harness = Harness(mode: .act, reader: FakeReader(sequence: [approved, fresh]), actor: actor, executor: executor, confirm: true)
        await harness.run(Sample.modelUtterance)

        #expect(actor.performed == [.press(9)])                      // the one attempt, refused by the platform
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
        #expect(!harness.events.all.contains(.performed(.press(9), .staleTarget)))
        #expect(executor.calls == 1)
        #expect(harness.events.failures.isEmpty)
        #expect(harness.journal.records.first?.outcomes == ["denied: \(Messages.changedAfterApproval)"])
    }

    @Test("The approved draft removed during the wait (the next one moved up into its place) → denied, nothing performed")
    func elementRemoved() async {
        let approved = Self.drafts(takenAt: 1_000)
        let fresh = Self.drafts(["bozza-1", "bozza-3"], takenAt: 2_000)
        let actedOn = Locked<[String?]>([])
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [approved, fresh]), actor: Self.platform(live: fresh, actedOn: actedOn),
            executor: FakeExecutor(lines: ["press #9"]), confirm: true
        )
        await harness.run(Sample.modelUtterance)

        #expect(actedOn.current.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
        #expect(!harness.events.all.contains { if case .performed(_, .ok) = $0 { return true } else { return false } })
    }

    @Test("A draft inserted above, but the approved row is not a look-alike of the one now at #9 → denied before acting")
    func distinctRowShifted() async {
        let approved = Sample.snapshot()
        var shifted = Sample.elements.filter { $0.id < 5 }
        shifted.append(element(5, "AXButton", "Bozza nuova", x: 280, y: 10, width: 80, height: 30))
        shifted += Sample.elements.filter { $0.id > 5 }
        let harness = Harness(
            mode: .act, reader: FakeReader(sequence: [approved, Sample.snapshot(elements: shifted, takenAt: 2_000)]), confirm: true
        )
        await harness.run("clicca Invia")

        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.denials.map(\.1) == [Messages.changedAfterApproval])
    }

    @Test("Focused typing: the focused field moved during the wait → denied; unchanged → performed on the fresh table")
    func focusedField() async {
        let original = Sample.snapshot()
        let moved = Sample.snapshot(
            replacing: element(6, "AXTextField", "Nome", x: 10, y: 140, width: 300, height: 24, value: "Mario", focused: true),
            takenAt: 2_000
        )
        let denied = Harness(
            mode: .act, reader: FakeReader(sequence: [original, moved]),
            executor: FakeExecutor(lines: ["type \"ciao\""]), confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await denied.run(Sample.modelUtterance)
        #expect(denied.actor.performed.isEmpty)
        #expect(denied.events.denials.map(\.1) == [Messages.changedAfterApproval])

        let same = Sample.snapshot(takenAt: 2_000)
        let performed = Harness(
            mode: .act, reader: FakeReader(sequence: [original, same]),
            executor: FakeExecutor(lines: ["type \"ciao\""]), confirm: true, scorer: FakeScorer(risk: 0.9)
        )
        await performed.run(Sample.modelUtterance)
        #expect(performed.actor.performed == [.type(element: nil, text: "ciao")])
        #expect(performed.actor.snapshots == [same])
    }

    @Test("Secure input turned on while the panel was up → the secure-input line, nothing performed")
    func secureInputDuringWait() async {
        let probes = Locked(0)
        let probe = SecureInputProbe { probes.withLock { count in count += 1; return count > 1 } }
        let harness = Harness(mode: .act, confirm: true, secureInput: probe)
        await harness.run("clicca Invia")

        #expect(harness.confirmer.asked.count == 1)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.spoken == [Messages.secureInputOn])
    }

    // MARK: - What the panel outlines

    @Test("⌘/⌃ chords outline nothing; Return, Tab, Space, plain keys and typing outline the focused element")
    func confirmationFrames() {
        let focused = Sample.elements[5]
        func frame(_ modifiers: Set<Modifier>, _ key: String) -> CGRect? {
            TurnRun.confirmationFrame(for: .key(KeyChord(modifiers: modifiers, key: key)), target: focused)
        }
        #expect(frame([.cmd], "s") == nil)
        #expect(frame([.ctrl], "c") == nil)
        #expect(frame([.cmd, .shift], "z") == nil)
        #expect(frame([.ctrl, .alt], "delete") == nil)
        #expect(frame([], "return") == focused.frame)
        #expect(frame([], "tab") == focused.frame)
        #expect(frame([.shift], "tab") == focused.frame)
        #expect(frame([], "space") == focused.frame)
        #expect(frame([.alt], "a") == focused.frame)
        #expect(TurnRun.confirmationFrame(for: .type(element: nil, text: "ciao"), target: focused) == focused.frame)
        #expect(TurnRun.confirmationFrame(for: .press(5), target: Sample.elements[4]) == Sample.elements[4].frame)
    }

    @Test("A ⌘ chord's confirmation request carries no frame (the panel shows «Posizione non disponibile»)")
    func commandChordRequest() async {
        let harness = Harness(mode: .act, executor: FakeExecutor(lines: ["key cmd+backspace"]), confirm: false, scorer: FakeScorer(risk: 0.9))
        await harness.run(Sample.modelUtterance)

        let asked = harness.confirmer.asked.first
        #expect(asked?.action == .key(KeyChord(modifiers: [.cmd], key: "delete")))
        #expect(asked != nil && asked?.targetFrame == nil)
    }
}
